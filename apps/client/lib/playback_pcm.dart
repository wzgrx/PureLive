import 'dart:async';
import 'dart:collection';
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
  PlaybackPcm._(this._file, this._relay, this._position, this._binary, this._rate);

  static bool get supported =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux || Platform.isIOS;

  static PlaybackPcm? forInput({
    required LocalPlaylist? relay,
    required Uri? localFile,
    required Duration? Function() position,
    String executable = 'ffmpeg',
    double Function()? playbackRate,
  }) {
    if (!supported) return null;
    if (relay is ObservableLocalPlaylist) {
      return PlaybackPcm._(null, relay, position, executable, playbackRate);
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
    return PlaybackPcm._(File.fromUri(localFile), null, position, executable, playbackRate);
  }

  final File? _file;
  final ObservableLocalPlaylist? _relay;
  final Duration? Function() _position;
  final String _binary;
  LocalMediaAudioSource? _pcm;
  Process? _process;
  Timer? _wait;
  RecordingPcmReader? _native;
  final double Function()? _rate;
  final _pending = ListQueue<HlsObservedSegment>();
  int _pendingBytes = 0;
  int _pendingUs = 0;

  bool get _indexed => _relay is ArchivePlaylist;
  void _clearPending() {
    _pending.clear();
    _pendingBytes = _pendingUs = 0;
  }

  bool _enqueue(HlsObservedSegment segment) {
    // The player can request several pieces at once. Bound both memory and
    // time so a fast VOD download never turns into an unbounded speech bill.
    if (_pending.length >= 5 || _pendingBytes + segment.bytes.length > (20 << 20) ||
        (_pending.isNotEmpty && _pendingUs + segment.durationUs > 20000000)) {
      return false;
    }
    _pending.addLast(segment);
    _pendingBytes += segment.bytes.length;
    _pendingUs += segment.durationUs;
    return true;
  }

  HlsObservedSegment? _dequeue() {
    if (_pending.isEmpty) return null;
    final next = _pending.removeFirst();
    _pendingBytes -= next.bytes.length;
    _pendingUs -= next.durationUs;
    return next;
  }

  HlsObservedSegmentObserver? _receiver;
  HlsObservedSegment? _seekHead;
  bool _awaitingPicture = false;

  void _observe(HlsObservedSegmentObserver receive) {
    final attached = _receiver != null;
    _receiver = receive;
    if (attached) return;
    final generation = _serial;
    _relay!.setObservedSegmentObserver((segment) {
      if (generation == _serial) _receiver?.call(segment);
    });
  }

  /// Keep the first requested archive part and the usual bounded lookahead
  /// while the previous recognizer stops. No conversion, upload or second
  /// media request is allowed until open() supplies a confirmed playhead.
  void prepareArchiveSeek(Duration target) {
    if (_closed || !_indexed || _receiver == null) return;
    _stop();
    _awaitingPicture = true;
    _wait = Timer(const Duration(seconds: 15), cancelArchiveSeek);
    final at = target.inMicroseconds;
    _observe((part) {
      if (part.bytes.isEmpty || part.durationUs <= 0) return;
      final head = _seekHead;
      if (head == null) {
        if (part.mediaStartUs <= at && at < part.mediaStartUs + part.durationUs &&
            part.bytes.length <= (8 << 20)) {
          _seekHead = part;
        }
        return;
      }
      final previous = _pending.lastOrNull ?? head;
      if (part.sequence == previous.sequence + 1) _enqueue(part);
    });
  }

  void cancelArchiveSeek() {
    if (_awaitingPicture) _stop();
  }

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
    hasReliableMediaPts: _relay == null || _indexed,
    supportsTimeshift: _relay == null || _indexed,
  );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed ||
        !capabilities.supportedFormats.contains(request.preferredFormat)) {
      return Stream.value(
        AudioSourceEnded(epoch: request.epoch, reason: 'unavailable', unexpected: true),
      );
    }
    final start = _position();
    final head = _seekHead;
    final tail = _pending.lastOrNull ?? head;
    final resume = _awaitingPicture && start != null &&
        (head == null || (start.inMicroseconds >= head.mediaStartUs - 150000 &&
            start.inMicroseconds < tail!.mediaStartUs + tail.durationUs));
    if (resume) {
      _wait?.cancel();
      _awaitingPicture = false;
      _seekHead = null;
    } else {
      _stop();
    }
    if (start == null) {
      return Stream.value(
        AudioSourceEnded(epoch: request.epoch, reason: 'playback_transition', unexpected: false),
      );
    }
    final serial = _serial;
    final pcm = _pcm = LocalMediaAudioSource(
      format: request.preferredFormat,
      sourceKind: capabilities.kind,
      hasReliableMediaPts: _relay == null || _indexed,
      supportsTimeshift: _relay == null || _indexed,
      onCaptureStopped: () {
        if (serial == _serial) _stop();
      },
    );
    pcm.setMediaPosition(MediaTimeUs(start.inMicroseconds));
    final events = pcm.open(request);
    final pace = _PcmPace(pcm.format.bytesPerSecond, _rate,
        _indexed || _file != null ? _position : null);
    var busy = false;
    int? lastSequence = resume ? tail?.sequence : null;

    void fail(String reason) {
      if (_serial != serial || !pcm.isCapturing) return;
      _releaseInputs();
      unawaited(pcm.finishInput(reason: reason, unexpected: true));
    }

    void waitForMedia() {
      _wait?.cancel();
      const idle = Duration(seconds: 15);
      final relay = _relay;
      final direct = relay is DirectLivePlaylist ? relay as DirectLivePlaylist : null;
      final initialBytes = direct?.observedBytes;
      void timeout() => fail('live_audio_timeout');
      _wait = Timer(idle, () {
        // An in-flight first segment may arrive slowly while video is
        // already playing. Allow one extra interval only for real progress.
        if (lastSequence == null && direct != null && direct.observedBytes != initialBytes) {
          _wait = Timer(idle, timeout);
        } else {
          timeout();
        }
      });
    }

    Future<void> convert(HlsObservedSegment? segment) async {
      busy = true;
      try {
        do {
          final current = segment;
          final archive = _relay;
          if (current != null && archive is ArchivePlaylist) {
            final usable = await pace.alignArchive(pcm, current);
            if (serial != _serial || !pcm.isCapturing) return;
            if (usable) await _convert(serial, pcm, current, start, pace);
            if (serial != _serial || !pcm.isCapturing) return;
            if (current.mediaStartUs + current.durationUs >= (archive as ArchivePlaylist).length.inMicroseconds) {
              _releaseInputs();
              await pcm.finishInput();
              return;
            }
          } else {
            await _convert(serial, pcm, current, start, pace);
          }
          if (serial != _serial || !pcm.isCapturing) return;
          segment = _dequeue();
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
      _observe((segment) {
        if (serial != _serial || !pcm.isCapturing || segment.bytes.isEmpty) {
          return;
        }
        _wait?.cancel();
        final previous = lastSequence;
        // Never continue a billed stream across a hole or a timeline switch.
        if (previous != null &&
            ((!_indexed && segment.discontinuity) || segment.sequence != previous + 1)) {
          fail('live_audio_discontinuity');
          return;
        }
        lastSequence = segment.sequence;
        if (busy) {
          if (!_enqueue(segment)) fail('live_audio_backlog');
        } else {
          unawaited(convert(segment));
        }
      });
      if (resume && head != null) {
        _wait?.cancel();
        unawaited(convert(head));
      }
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
    final mp4 = segment?.includesMp4Init == true || _relay?.fragmentedFlv == true;
    if (Platform.isIOS) {
      await _convertApple(serial, pcm, data, local, start, pace, mp4);
      return;
    }
    // Force a binary demuxer for network bytes. Never interpret a manifest
    // or a remote filename as an FFmpeg input.
    final format = mp4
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
      Uint8List? data, File? file, Duration start, _PcmPace pace, bool mp4) async {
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
        if (mp4) {
          // HLS or FLV rewind supplied a validated init with this fragment.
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
    _awaitingPicture = false;
    _seekHead = null;
    if (_receiver != null) {
      _receiver = null;
      _relay?.setObservedSegmentObserver(null);
    }
    _clearPending();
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
  _PcmPace(this.bytesPerSecond, this.rate, this.playhead);
  final Duration? Function()? playhead;
  final int bytesPerSecond;
  final double Function()? rate;
  final _elapsed = Stopwatch();
  double _dueUs = 0;
  int _skipBytes = 0;

  double get _speed {
    final value = rate?.call() ?? 1.0;
    return value.isFinite && value > 0 ? value.clamp(0.1, 8.0).toDouble() : 1.0;
  }

  // A relay can download the next part long before it appears on screen.
  // Count a stall only while the decoder fails to advance. Slow motion and
  // healthy prefetch must not consume a fixed 15-second wall-clock deadline.
  Future<int?> _waitForPicture(LocalMediaAudioSource pcm, int earliestUs) async {
    final read = playhead!;
    var latest = -1;
    final idle = Stopwatch()..start();
    while (pcm.isCapturing) {
      final now = read()?.inMicroseconds;
      if (now != null && now >= earliestUs) return now;
      if (now != null && now > latest) {
        latest = now;
        idle.reset();
      }
      if (idle.elapsed >= const Duration(seconds: 15)) {
        throw const FormatException('Playback clock stalled');
      }
      await Future<void>.delayed(const Duration(milliseconds: 80));
    }
    return null;
  }

  Future<bool> alignArchive(LocalMediaAudioSource pcm, HlsObservedSegment part) async {
    // Never send decoder preroll to the recognizer.
    final now = await _waitForPicture(pcm, part.mediaStartUs - 150000);
    if (now == null || !pcm.isCapturing || part.mediaStartUs + part.durationUs <= now) return false;
    final skipUs = (now - part.mediaStartUs).clamp(0, part.durationUs);
    _skipBytes = skipUs * (bytesPerSecond ~/ 2) ~/ 1000000 * 2;
    final start = part.mediaStartUs + skipUs;
    if (part.discontinuity || (start - pcm.currentMediaPositionUs.us).abs() > 80000) {
      pcm.bridge?.markDiscontinuity(newMediaStartUs: MediaTimeUs(start));
      _dueUs = 0;
      _elapsed.reset();
    }
    return true;
  }

  Future<void> push(LocalMediaAudioSource pcm, Uint8List chunk) async {
    final skip = _skipBytes.clamp(0, chunk.length);
    _skipBytes -= skip;
    if (skip == chunk.length) return;
    if (!_elapsed.isRunning) _elapsed.start();
    for (var pos = skip; pos < chunk.length && pcm.isCapturing;) {
      final delay = _dueUs.round() - _elapsed.elapsedMicroseconds;
      if (delay > 0) {
        await Future<void>.delayed(Duration(microseconds: delay));
      } else if (delay < -150000) {
        // Re-anchor after a stall instead of draining a backlog in a burst.
        _elapsed.reset();
        _dueUs = 0;
      }
      if (!pcm.isCapturing) return;
      // Limit look-ahead to one playback poll plus scheduling slack.
      // Do not run through a buffered file while video is stalled. Live
      // segments without an absolute media origin keep wall-clock pacing.
      final read = playhead;
      if (read != null) {
        final next = pcm.bridge?.nextMediaTimeUs.us ?? pcm.currentMediaPositionUs.us;
        final earliest = next - (600000 * _speed).round();
        final visible = read()?.inMicroseconds;
        if (visible == null || visible < earliest) {
          if (await _waitForPicture(pcm, earliest) == null || !pcm.isCapturing) return;
          _elapsed.reset();
          _dueUs = 0;
        }
      }
      final end = (pos + bytesPerSecond ~/ 25).clamp(pos, chunk.length);
      pcm.pushPcm(Uint8List.sublistView(chunk, pos, end));
      _dueUs += (end - pos) * 1000000 / bytesPerSecond / _speed;
      pos = end;
    }
  }
}
