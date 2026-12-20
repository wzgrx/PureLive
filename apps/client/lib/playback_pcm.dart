import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/astra_media.dart' show LocalMediaAudioSource;

/// A bounded, passive tap. No second request to the platform and no capture
/// of system audio. Each conversion belongs to one playback generation.
final class PlaybackPcm implements AudioSource {
  PlaybackPcm._(this._file, this._relay, this._position, this._binary);

  static PlaybackPcm? forInput({
    required LocalPlaylist? relay,
    required Uri? localFile,
    required Duration Function() position,
    String executable = 'ffmpeg',
  }) {
    if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux))
      return null;
    if (relay is ObservableLocalPlaylist) {
      return PlaybackPcm._(null, relay, position, executable);
    }
    if (localFile == null ||
        localFile.scheme != 'file' ||
        localFile.host.isNotEmpty ||
        !RegExp(
          r'\.(mp4|mov|mkv|flv|ts|webm|mp3|wav|aac|m4a|ogg|flac)$',
          caseSensitive: false,
        ).hasMatch(localFile.path)) {
      return null;
    }
    return PlaybackPcm._(File.fromUri(localFile), null, position, executable);
  }

  final File? _file;
  final ObservableLocalPlaylist? _relay;
  final Duration Function() _position;
  final String _binary;
  LocalMediaAudioSource? _pcm;
  Process? _process;
  HlsObservedSegment? _pending;
  bool _closed = false;
  int _serial = 0;

  @override
  AudioSourceCapabilities get capabilities => AudioSourceCapabilities(
    kind: _relay == null
        ? AudioSourceKind.localMedia
        : _relay.fragmentedFlv
        ? AudioSourceKind.flvAudioTap
        : AudioSourceKind.hlsSegment,
    supportedFormats: const [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono],
    hasReliableMediaPts: _relay == null,
    supportsTimeshift: _relay == null,
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed ||
        !capabilities.supportedFormats.contains(request.preferredFormat)) {
      return Stream.value(
        AudioSourceEnded(epoch: request.epoch, reason: 'unavailable'),
      );
    }
    _stop();
    final serial = _serial;
    final pcm = _pcm = LocalMediaAudioSource(
      format: request.preferredFormat,
      sourceKind: capabilities.kind,
      hasReliableMediaPts: _relay == null,
      supportsTimeshift: _relay == null,
      onCaptureStopped: () {
        if (serial == _serial) _stop();
      },
    );
    final start = _position();
    pcm.setMediaPosition(MediaTimeUs(start.inMicroseconds));
    final events = pcm.open(request);
    var busy = false;
    Future<void> convert(HlsObservedSegment? segment) async {
      busy = true;
      try {
        do {
          _pending = null;
          await _convert(serial, pcm, segment, start);
          if (serial != _serial) return;
          segment = _pending;
        } while (segment != null);
        if (_file != null) await pcm.finishInput();
      } catch (_) {
        if (serial == _serial) {
          _relay?.setObservedSegmentObserver(null);
          await pcm.finishInput(reason: 'pcm_decode_unavailable');
        }
      } finally {
        busy = false;
      }
    }

    if (_relay != null) {
      _relay.setObservedSegmentObserver((segment) {
        if (serial != _serial || !pcm.isCapturing || segment.bytes.isEmpty)
          return;
        if (busy) {
          // Stop rather than bill the user for an out-of-sync transcript.
          if (_pending != null || segment.discontinuity) {
            _relay.setObservedSegmentObserver(null);
            _pending = null;
            _process?.kill();
            unawaited(pcm.finishInput(reason: 'live_audio_discontinuity'));
          } else {
            _pending = segment;
          }
        } else {
          unawaited(convert(segment));
        }
      });
    } else {
      unawaited(convert(null));
    }
    return events;
  }

  Future<void> _convert(
    int serial,
    LocalMediaAudioSource pcm,
    HlsObservedSegment? segment,
    Duration start,
  ) async {
    final data = segment?.bytes;
    final local = _file;
    // Force a binary demuxer for network bytes. Never interpret a manifest
    // or a remote filename as an FFmpeg input.
    final format = _relay?.fragmentedFlv == true
        ? 'mov'
        : data != null &&
              data.length >= 2 &&
              data[0] == 0xff &&
              data[1] & 0xf6 == 0xf0
        ? 'aac'
        : 'mpegts';
    final process = await Process.start(_binary, [
      '-hide_banner',
      '-loglevel',
      'error',
      '-nostdin',
      '-protocol_whitelist',
      local == null ? 'pipe' : 'file,pipe',
      '-re',
      if (local != null && start > Duration.zero) ...[
        '-ss',
        (start.inMicroseconds / 1e6).toString(),
      ],
      if (local == null) ...['-f', format],
      '-i',
      local?.absolute.path ?? 'pipe:0',
      '-map',
      '0:a:0',
      '-vn',
      '-sn',
      '-dn',
      '-ac',
      '1',
      '-ar',
      pcm.format.sampleRate.toString(),
      '-f',
      's16le',
      'pipe:1',
    ]);
    if (serial != _serial || !pcm.isCapturing) {
      process.kill();
      return;
    }
    _process = process;
    unawaited(process.stderr.drain<void>().catchError((Object _) {}));
    // Feed stdin concurrently with stdout. A full OS pipe must never stall playback.
    if (data != null) process.stdin.add(data);
    unawaited(
      process.stdin.close().then<void>(
        (_) {},
        onError: (Object _) {
          process.kill();
        },
      ),
    );
    var received = false;
    try {
      await for (final chunk in process.stdout.timeout(
        const Duration(seconds: 12),
      )) {
        if (serial != _serial || !pcm.isCapturing) return;
        received = true;
        pcm.pushPcm(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
      }
      if (await process.exitCode != 0 || !received)
        throw const FormatException('No audio');
    } finally {
      if (identical(_process, process)) _process = null;
      process.kill();
    }
  }

  void _stop() {
    ++_serial;
    if (_pcm != null) _relay?.setObservedSegmentObserver(null);
    _pending = null;
    _process?.kill();
    _process = null;
    final pcm = _pcm;
    _pcm = null;
    if (pcm != null) unawaited(pcm.close());
  }

  @override
  Future<void> close() async {
    _closed = true;
    _stop();
  }
}
