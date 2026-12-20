import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:astra_adapters/playlist_relay.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/astra_media.dart' show LocalMediaAudioSource, MpegTsAudioDemuxer;
import 'package:flutter/services.dart' show MethodChannel;

import 'recording_pcm.dart';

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
    if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux || Platform.isIOS))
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
  Timer? _wait;
  RecordingPcmReader? _native;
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
        AudioSourceEnded(epoch: request.epoch, reason: 'unavailable', unexpected: true),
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
    final pace = _PcmPace(pcm.format.bytesPerSecond);
    var busy = false;
    int? lastSequence;

    void fail(String reason) {
      if (_serial != serial || !pcm.isCapturing) return;
      _releaseInputs();
      unawaited(pcm.finishInput(reason: reason, unexpected: true));
    }

    void waitForMedia() {
      _wait?.cancel();
      _wait = Timer(const Duration(seconds: 15), () => fail('live_audio_timeout'));
    }

    Future<void> convert(HlsObservedSegment? segment) async {
      busy = true;
      try {
        do {
          _pending = null;
          await _convert(serial, pcm, segment, start, pace);
          if (serial != _serial || !pcm.isCapturing) return;
          segment = _pending;
        } while (segment != null);
        if (_file != null) {
          await pcm.finishInput();
        } else {
          waitForMedia();
        }
      } catch (_) {
        fail('pcm_decode_unavailable');
      } finally {
        busy = false;
      }
    }

    if (_relay != null) {
      waitForMedia();
      _relay.setObservedSegmentObserver((segment) {
        if (serial != _serial || !pcm.isCapturing || segment.bytes.isEmpty) {
          return;
        }
        _wait?.cancel();
        final previous = lastSequence;
        // Never continue a billed stream across a hole or a timeline switch.
        if (_pending != null || (previous != null &&
            (segment.discontinuity || segment.sequence != previous + 1))) {
          fail('live_audio_discontinuity');
          return;
        }
        lastSequence = segment.sequence;
        if (busy) {
          _pending = segment;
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
    _PcmPace pace,
  ) async {
    final data = segment?.bytes;
    final local = _file;
    if (Platform.isIOS) {
      await _convertApple(serial, pcm, data, local, start, pace);
      return;
    }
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
    var received = false;
    try {
      if (data != null) process.stdin.add(data);
      unawaited(
        process.stdin.close().then<void>(
          (_) {},
          onError: (Object _) {
            process.kill();
          },
        ),
      );
      await for (final chunk in process.stdout.timeout(
        const Duration(seconds: 12),
      )) {
        if (serial != _serial || !pcm.isCapturing) return;
        received = true;
        await pace.push(pcm, chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
      }
      if (await process.exitCode != 0 || !received)
        throw const FormatException('No audio');
    } finally {
      if (identical(_process, process)) _process = null;
      process.kill();
    }
  }

  Future<void> _convertApple(int serial, LocalMediaAudioSource pcm,
      Uint8List? data, File? file, Duration start, _PcmPace pace) async {
    final reader = RecordingPcmReader(
      channel: const MethodChannel('astra/playback-pcm'),
    );
    _native = reader;
    try {
      final rate = pcm.format.sampleRate;
      final Stream<Uint8List> decoded;
      if (file != null) {
        decoded = reader.read(file, start.inMicroseconds, rate: rate);
      } else {
        if (data == null || data.isEmpty || data.length > 16 * 1024 * 1024) {
          throw const FormatException('Live segment outside decoder limit');
        }
        if (_relay?.fragmentedFlv == true) {
          // Rewind muxing attached the init atom to this independent fragment.
          decoded = reader.readFragment(data, 'mp4', rate);
        } else {
          final audio = const MpegTsAudioDemuxer().demux(data);
          if (!audio.supported || audio.units.isEmpty) {
            throw const FormatException('No supported audio in the live segment');
          }
          final adts = BytesBuilder(copy: false);
          for (final unit in audio.units) {
            adts.add(unit.data);
          }
          decoded = reader.readFragment(adts.takeBytes(), 'aac', rate);
        }
      }
      var received = false;
      await for (final chunk in decoded.timeout(const Duration(seconds: 12))) {
        if (serial != _serial || !pcm.isCapturing) return;
        if (chunk.isEmpty) continue;
        received = true;
        await pace.push(pcm, chunk);
      }
      if (!received) throw const FormatException('No audio');
    } finally {
      if (identical(_native, reader)) _native = null;
      await reader.close();
    }
  }

  void _releaseInputs() {
    _wait?.cancel();
    _wait = null;
    if (_pcm != null) _relay?.setObservedSegmentObserver(null);
    _pending = null;
    _process?.kill();
    _process = null;
    final reader = _native;
    _native = null;
    if (reader != null) unawaited(reader.close());
  }

  void _stop() {
    ++_serial;
    _releaseInputs();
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

/// Pace both decoders against one session clock. Restarting a real-time
/// decoder per segment would accumulate process startup latency indefinitely.
final class _PcmPace {
  _PcmPace(this.bytesPerSecond);
  final int bytesPerSecond;
  final _elapsed = Stopwatch();
  int _bytes = 0;

  Future<void> push(LocalMediaAudioSource pcm, Uint8List chunk) async {
    if (!_elapsed.isRunning) _elapsed.start();
    for (var pos = 0; pos < chunk.length && pcm.isCapturing;) {
      final delay = _bytes * 1000000 ~/ bytesPerSecond - _elapsed.elapsedMicroseconds;
      if (delay > 0) {
        await Future<void>.delayed(Duration(microseconds: delay));
      } else if (delay < -150000) {
        // Re-anchor after a stall instead of draining a backlog in a burst.
        _elapsed.reset();
        _bytes = 0;
      }
      if (!pcm.isCapturing) return;
      final end = (pos + bytesPerSecond ~/ 25).clamp(pos, chunk.length);
      pcm.pushPcm(Uint8List.sublistView(chunk, pos, end));
      _bytes += end - pos;
      pos = end;
    }
  }
}
