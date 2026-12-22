import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';

import 'android_flv.dart';
import 'audio_pipeline.dart';

/// Audio-only subscription to Media3 or a compatible Android FLV stream.
/// Closing captions never closes playback.
final class AndroidPlaybackAudio implements AudioSource {
  AndroidPlaybackAudio(this._readyOutput, {
    MethodChannel channel = const MethodChannel('astra/media'),
    this.flv,
  }) : _channel = channel;

  final Future<int?> Function() _readyOutput;
  final MethodChannel _channel;
  final AndroidFlvPipe? flv;
  static int _nextToken = 0;
  _Capture? _capture;
  bool _closed = false;

  @override
  AudioSourceCapabilities get capabilities => flv != null
      ? const AudioSourceCapabilities(
          kind: AudioSourceKind.flvAudioTap,
          supportedFormats: [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono],
        )
      : const AudioSourceCapabilities(
          kind: AudioSourceKind.playerPcm,
          supportedFormats: [AudioFormat.pcm16kMono, AudioFormat.pcm24kMono],
          supportsTimeshift: true,
          supportsSeparatedDashAudio: true,
        );

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed || !capabilities.supportedFormats.contains(request.preferredFormat)) {
      return Stream.value(AudioSourceEnded(
        epoch: request.epoch, reason: 'android_pcm_unavailable', unexpected: true,
      ));
    }
    final previous = _capture;
    if (previous != null) unawaited(previous.stop());
    final capture = _Capture(_channel, _readyOutput, ++_nextToken, request, flv);
    _capture = capture;
    return capture.events;
  }

  @override
  Future<void> close() async {
    _closed = true;
    final capture = _capture;
    _capture = null;
    await capture?.stop();
  }
}

final class _Capture {
  _Capture(this.port, this.readyOutput, this.token, this.request, this.flv);

  final AndroidFlvPipe? flv;

  final MethodChannel port;
  final Future<int?> Function() readyOutput;
  final int token;
  final AudioRequest request;
  late final queue = BoundedAudioQueue(
    maxDurationUs: 960000,
    onListen: () => unawaited(_run()),
    onCancel: () => unawaited(stop()),
  );
  Stream<AudioEvent> get events => queue.events;
  Map<String, int>? _identity;
  bool _stopped = false;
  TimedPcmBridge? _bridge;

  Future<void> stop({bool failed = false}) async {
    if (_stopped) return;
    _stopped = true;
    final identity = _identity;
    if (identity != null) {
      flv?.detach(token);
      // Delivery is ordered per channel. The native token check also
      // protects a replacement lease against late cancellation.
      port.invokeMethod<void>('pcmStop', identity).ignore();
    }
    _bridge = null;
    unawaited(queue.close(
      epoch: request.epoch,
      reason: failed ? 'android_pcm_unavailable' : 'player_pcm_closed',
      unexpected: failed,
    ));
  }

  Future<void> _run() async {
    if (_stopped) return;
    try {
      final id = await readyOutput().timeout(const Duration(seconds: 12));
      if (_stopped) return;
      if (id == null) throw StateError('Output closed');
      final identity = _identity = {'id': id, 'token': token};
      flv?.attach(token, request);
      await port.invokeMethod<void>('pcmStart', {
        ...identity, 'rate': request.preferredFormat.sampleRate,
      }).timeout(const Duration(seconds: 3));
      final silence = Stopwatch()..start();
      while (!_stopped) {
        final input = flv;
        if (input != null && !input.owns(token)) {
          await stop();
          return;
        }
        final batch = await port.invokeListMethod<Object?>('pcmRead',
            input == null ? identity : <String, Object>{...identity, ...input.pull(token)})
            .timeout(const Duration(seconds: 3));
        if (_stopped) return;
        if (batch == null || (input != null && !input.owns(token))) {
          await _bridge?.finishInput(reason: 'playback_ended');
          await stop();
          return;
        }
        if (batch.isNotEmpty) silence.reset();
        if (silence.elapsed > const Duration(seconds: 12)) {
          throw StateError('No decoded PCM');
        }
        for (final value in batch) {
          if (_stopped) return;
          if (value case [final int pts, final Uint8List bytes, final bool gap]) {
            _write(pts, bytes, gap);
          } else {
            throw const FormatException('Invalid Android audio block');
          }
        }
        // At most one outstanding channel call, even when the UI is busy.
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    } catch (_) {
      await stop(failed: true);
    }
  }

  void _write(int pts, Uint8List data, bool gap) {
    final format = request.preferredFormat;
    if (pts < 0 || data.length != format.bytesPerSecond ~/ 25) {
      throw const FormatException('Unexpected audio timing or size');
    }
    final previous = _bridge;
    final bridge = _bridge ??= TimedPcmBridge(
      epoch: request.epoch,
      initialAnchor: TimelineAnchor(
        epoch: request.epoch,
        sourceTimeUs: SourceTimeUs(pts),
        mediaTimeUs: MediaTimeUs(pts),
        monotonicTimeUs: MonotonicTimeUs(TranslationClock.nowUs()),
      ),
      format: format,
      frameDurationMs: request.frameDurationMs > 0 ? request.frameDurationMs : 20,
      queue: queue,
    );
    if (previous != null && (gap || (pts - bridge.nextMediaTimeUs.us).abs() > 80000)) {
      queue.clear();
      bridge.markDiscontinuity(newMediaStartUs: MediaTimeUs(pts));
    }
    bridge.pushPcmBytes(data);
  }
}
