import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/cloud_pcm_resampler.dart';
import 'package:pure_live/platform/desktop_ffmpeg_aac_decoder.dart';
import 'package:pure_live/platform/offline_vad_segmenter.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Evaluates PCM synchronously with Silero or the local energy detector.
final class CloudAacVadGate {
  /// Creates a local VAD gate for Cloud BYOK audio frames.
  new({required SilenceGateLevel level, this._sileroVadPath, this._vadBackendOverride})
    : _fallback = ZeroBloatLocalVad(level: level) {
    _vad = _vadBackendOverride ?? _openSilero();
  }

  final String? _sileroVadPath;
  final NeuralVadBackend? _vadBackendOverride;
  final _carry = Float32RingBuffer(512);
  ZeroBloatLocalVad _fallback;
  NeuralVadBackend? _vad;
  bool _disposed = false;
  String? _fallbackReason;

  /// Whether neural Silero VAD is active (rather than pure-Dart RMS fallback).
  bool get isNeuralVadActive => _vad != null;

  /// Diagnostic reason when neural VAD fell back to energy detection, if any.
  String? get vadFallbackNotice => _fallbackReason;

  NeuralVadBackend? _openSilero() {
    final path = _sileroVadPath;
    _fallbackReason = null;
    if (path == null || Platform.environment.containsKey('FLUTTER_TEST')) return null;
    if (!File(path).existsSync()) {
      _fallbackReason = 'silero_model_missing';
      return null;
    }
    try {
      sherpa.initBindings();
      final policy = VadPolicy.resolve(profile: TranslationLatencyProfile.balanced, silenceGateLevel: _fallback.level);
      final detector = sherpa.VoiceActivityDetector(
        config: sherpa.VadModelConfig(
          sileroVad: sherpa.SileroVadModelConfig(
            model: path,
            threshold: policy.threshold,
            minSpeechDuration: policy.minSpeechDurationSec,
          ),
          debug: false,
        ),
        bufferSizeInSeconds: 20,
      );
      return SherpaNeuralVadBackend(detector);
    } on Object catch (error) {
      _fallbackReason = ['silero_init_failed', error].join(': ');
      return null;
    }
  }

  /// Updates the silence gate strictness and recreates the neural VAD threshold.
  void updateLevel(SilenceGateLevel nextLevel) {
    if (_disposed || _fallback.level == nextLevel) return;
    _fallback = ZeroBloatLocalVad(level: nextLevel);
    if (_vadBackendOverride == null) {
      _vad?.free();
      _vad = _openSilero();
    }
    reset();
  }

  /// Clears acoustic history at a stream boundary.
  void reset() {
    _carry.clear();
    _fallback.reset();
    _vad?.reset();
  }

  /// Returns no decision for encoded audio that needs a decoder.
  bool? evaluatePcmIfSupported(TimedAudioFrame frame) =>
      ZeroBloatLocalVad.canEvaluate(frame) ? evaluatePcm(frame) : null;

  /// Evaluates mono 16 kHz Float32 samples from the desktop decoder.
  bool evaluatePcmBytes(Uint8List bytes, int tsUs) => evaluatePcm(
    TimedAudioFrame(
      epoch: const TranslationEpoch(),
      sequence: 0,
      mediaStartUs: MediaTimeUs(tsUs),
      durationUs: _pcmDurationUs(bytes),
      format: const AudioFormat(encoding: AudioEncoding.pcmF32, sampleRate: 16000, channels: 1),
      data: bytes,
    ),
  );

  /// Detects speech in a decoded PCM frame.
  bool evaluatePcm(TimedAudioFrame frame) {
    if (_disposed) return true;
    final vad = _vad;
    if (vad == null) return _fallback.processFrame(frame).isSpeech;
    var evaluated = false;
    var speech = false;
    for (final window in vadWindows(mono16k(frame), vad.windowSize, _carry)) {
      vad.acceptWaveform(window);
      evaluated = true;
      speech |= vad.isDetected();
      while (!vad.isEmpty()) {
        vad.popSegment();
      }
    }
    return evaluated ? speech : vad.isDetected();
  }

  /// Downmixes and resamples PCM to mono 16 kHz Float32 samples.
  ///
  /// When [phaseState] is supplied (`[fractionalSrcPos, lastSrcRate]`), preserves
  /// fractional resampling phase across consecutive frames so non-divisible frame
  /// sizes (e.g. 128 samples at 48 kHz) never drift over long sessions.
  static Float32List mono16k(TimedAudioFrame frame, {List<double>? phaseState}) {
    final format = frame.format;
    final bytes = frame.data;
    if (format.sampleRate <= 0 || format.channels <= 0 || format.bytesPerSample <= 0) return Float32List(0);
    if (format.encoding == AudioEncoding.pcmF32 &&
        format.channels == 1 &&
        format.sampleRate == 16000 &&
        bytes.offsetInBytes % 4 == 0 &&
        bytes.length % 4 == 0) {
      return Float32List.sublistView(bytes);
    }
    final data = ByteData.sublistView(bytes);
    final stride = format.channels * format.bytesPerSample;
    final totalFrames = bytes.length ~/ stride;
    if (totalFrames <= 0) return Float32List(0);
    final step = format.sampleRate / 16000.0;
    var pos = 0.0;
    if (phaseState != null) {
      if (phaseState[1] != format.sampleRate.toDouble()) {
        phaseState[0] = 0.0;
        phaseState[1] = format.sampleRate.toDouble();
      }
      pos = phaseState[0];
    }
    final out = <double>[];
    while (pos < totalFrames) {
      final srcFrame = pos.floor().clamp(0, totalFrames - 1);
      var offset = srcFrame * stride;
      var sum = 0.0;
      for (var c = 0; c < format.channels; c++, offset += format.bytesPerSample) {
        sum += format.encoding == AudioEncoding.pcmS16le
            ? data.getInt16(offset, Endian.little) / 32768
            : data.getFloat32(offset, Endian.little);
      }
      out.add(sum / format.channels);
      pos += step;
    }
    if (phaseState != null) {
      phaseState[0] = pos - totalFrames;
    }
    return Float32List.fromList(out);
  }

  /// Releases native neural VAD handles.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _vad?.free();
    _vad = null;
  }
}

int _pcmDurationUs(Uint8List bytes) => (bytes.length ~/ 4) * 1000000 ~/ 16000;

const _defaultAacChannel = MethodChannel('pure_live/aac_pcm_decoder');

Uint8List _pcm16le(Uint8List bytes) {
  final input = ByteData.sublistView(bytes);
  final output = ByteData((bytes.length ~/ 4) * 2);
  for (var i = 0; i < output.lengthInBytes; i += 2) {
    final sample = input.getFloat32(i * 2, Endian.little);
    output.setInt16(i, (sample * 32768).round().clamp(-32768, 32767), Endian.little);
  }
  return output.buffer.asUint8List();
}

final class _PendingAac {
  new(this.frame, this.enqueuedAt)
    : endUs = frame.mediaStartUs.us + math.max(1, frame.durationUs),
      coveredUs = frame.mediaStartUs.us;

  final TimedAudioFrame frame;
  final int endUs;
  final Duration enqueuedAt;
  int coveredUs;
  bool speechSeen = false;
}

/// Delays cloud AAC until local PCM covers its full interval (or stalls past a
/// bounded fail-open timeout), emitting every frame strictly once in FIFO order.
final class CloudVadAudioSource implements AudioSource {
  /// Decorates a relay-owned source without taking ownership of it or the VAD.
  new({
    required this.upstream,
    required this._gate,
    this._failOpenTimeout = const Duration(milliseconds: 800),
    this._aacDecoderOverride,
    this.emitDecodedPcm16k = false,
    this.emitDecodedPcm24k = false,
    this._aacChannelOverride,
  });

  static const int _preRollBudgetUs = 256000;
  static const int _maxPreRollFrames = 12;
  static const int _maxPendingFrames = 24;
  static const int _maxPcmDecoderRetries = 3;

  /// The relay tap, reused across speech sessions.
  final AudioSource upstream;

  /// Deliver AAC and PCM as signed 16 kHz mono PCM for PCM-only providers.
  final bool emitDecodedPcm16k;

  /// Deliver AAC and PCM resampled to signed 24 kHz mono PCM (OpenAI Realtime GA).
  final bool emitDecodedPcm24k;

  bool get _emitDecodedPcm => emitDecodedPcm16k || emitDecodedPcm24k;
  AudioFormat get _targetPcmFormat => emitDecodedPcm24k ? AudioFormat.pcm24kMono : AudioFormat.pcm16kMono;
  final Pcm16kTo24kResampler _pcm24kResampler = Pcm16kTo24kResampler();
  final MethodChannel? _aacChannelOverride;
  MethodChannel get _aacChannel => _aacChannelOverride ?? _defaultAacChannel;
  int? _nativeSessionId;
  int? _nativePtsOriginUs;
  int? _nativeExpectedInputEndUs;
  final _pendingNativePtsUs = Queue<({int ptsUs, int durationUs})>();
  int _pendingNativeConsumedUs = 0;
  int _nativeStartUs = 0;
  int _nativeSamples = 0;
  int _pcmSeq = 0;
  final List<double> _pcmResamplePhase = [0.0, 0.0];
  bool _pendingPcmDiscontinuity = false;
  final CloudAacVadGate _gate;
  final Duration _failOpenTimeout;
  final Future<void> Function(TimedAudioFrame, void Function(Uint8List pcmBytes, int tsUs))? _aacDecoderOverride;

  final _pendingAac = Queue<_PendingAac>();
  final _preRollHold = Queue<TimedAudioFrame>();
  final _decisions = Expando<bool>();
  final _clock = Stopwatch()..start();

  StreamController<AudioEvent>? _output;
  StreamSubscription<AudioEvent>? _subscription;
  DesktopFfmpegAacDecoder? _decoder;
  Timer? _timer;
  TranslationEpoch? _epoch;
  int? _speechUntilUs;
  int _generation = 0;
  bool _decoderFailed = false;
  int _pcmDecoderRetries = 0;
  bool _closed = false;

  @override
  AudioSourceCapabilities get capabilities {
    final caps = upstream.capabilities;
    if (!_emitDecodedPcm || caps.supportsFormat(_targetPcmFormat)) return caps;
    if (!caps.supportedFormats.any((format) => format.encoding == AudioEncoding.aac || format.bytesPerSample > 0)) {
      return caps;
    }
    return AudioSourceCapabilities(
      kind: caps.kind,
      supportedFormats: [_targetPcmFormat, ...caps.supportedFormats],
      hasReliableMediaPts: caps.hasReliableMediaPts,
      requiresZeroExtraUpstream: caps.requiresZeroExtraUpstream,
      supportsTimeshift: caps.supportsTimeshift,
      supportsSeparatedDashAudio: caps.supportsSeparatedDashAudio,
      minMediaStartUs: caps.minMediaStartUs,
      maxMediaEndUs: caps.maxMediaEndUs,
    );
  }

  /// Consumes the decision for this specific delivery, or evaluates PCM inline.
  bool? takeDecision(TimedAudioFrame frame) {
    final decision = _decisions[frame];
    _decisions[frame] = null;
    return decision ?? _gate.evaluatePcmIfSupported(frame);
  }

  @override
  Stream<AudioEvent> open(AudioRequest request) {
    if (_closed) return const Stream.empty();
    if (_output != null) throw StateError('Cloud VAD capture is already active');
    final output = StreamController<AudioEvent>();
    output
      ..onListen = () {
        if (_closed || _output != null) {
          unawaited(output.close());
          return;
        }
        _output = output;
        _decoderFailed = false;
        _pcmDecoderRetries = 0;
        _epoch = request.epoch;
        _subscription = upstream
            .open(request)
            .listen(
              _onEvent,
              onError: output.addError,
              onDone: () async {
                if (_emitDecodedPcm) await _drainDecoder();
                if (identical(output, _output)) await _finish();
              },
            );
      }
      ..onPause = () {
        _subscription?.pause();
      }
      ..onResume = () {
        _subscription?.resume();
      }
      ..onCancel = () async {
        if (!identical(output, _output)) return;
        _preRollHold.clear();
        _pendingAac.clear();
        await _finish();
      };
    return output.stream;
  }

  void _onEvent(AudioEvent event) {
    if (_emitDecodedPcm && event is AudioSourceEnded) {
      _subscription!.pause(_drainDecoder(event));
      return;
    }
    if (event is! AudioFrameEvent) {
      if (event is AudioGap) _pendingPcmDiscontinuity = true;
      if (event is AudioGap || event is AudioSourceEnded) unawaited(_reset());
      _output!.add(event);
      return;
    }
    final frame = event.frame;
    if (frame.discontinuity || frame.epoch != _epoch) {
      _pendingPcmDiscontinuity = true;
      if (frame.epoch == _epoch && _nativeSessionId != null && frame.format.encoding == AudioEncoding.aac) {
        // The serialized decode resets the active native session before feeding this frame.
        _gate.reset();
      } else {
        unawaited(_reset());
      }
      _epoch = frame.epoch;
    }
    if (frame.format.encoding != AudioEncoding.aac) {
      if (_decoder != null || _nativeSessionId != null || _pendingAac.isNotEmpty || _preRollHold.isNotEmpty) {
        unawaited(_reset());
      }
      if (!_emitDecodedPcm) {
        _output!.add(event);
      } else if (frame.format == AudioFormat.pcm16kMono) {
        final speech = _gate.evaluatePcm(frame);
        final outFrame = _consumePcmDiscontinuity() && !frame.discontinuity
            ? TimedAudioFrame(
                epoch: frame.epoch,
                sequence: frame.sequence,
                mediaStartUs: frame.mediaStartUs,
                durationUs: frame.durationUs,
                format: frame.format,
                data: frame.data,
                discontinuity: true,
                sampleIndex: frame.sampleIndex,
                anchor: frame.anchor,
              )
            : frame;
        _emit(emitDecodedPcm24k ? _pcm24kResampler.resampleFrame(outFrame) : outFrame, speech);
      } else if (emitDecodedPcm24k && frame.format == AudioFormat.pcm24kMono) {
        final speech = _gate.evaluatePcm(frame);
        final outFrame = _consumePcmDiscontinuity() && !frame.discontinuity
            ? TimedAudioFrame(
                epoch: frame.epoch,
                sequence: frame.sequence,
                mediaStartUs: frame.mediaStartUs,
                durationUs: frame.durationUs,
                format: frame.format,
                data: frame.data,
                discontinuity: true,
                sampleIndex: frame.sampleIndex,
                anchor: frame.anchor,
              )
            : frame;
        _emit(outFrame, speech);
      } else if (ZeroBloatLocalVad.canEvaluate(frame)) {
        final samples = CloudAacVadGate.mono16k(frame, phaseState: _pcmResamplePhase);
        if (samples.isNotEmpty) _onPcm(Uint8List.sublistView(samples), frame.mediaStartUs.us);
      }
      return;
    }
    if (_emitDecodedPcm) {
      // Serialize native open/decode and drain the last frame before upstream EOF.
      if (!_decoderFailed) _subscription!.pause(_decode(frame, _generation));
      return;
    }
    if (_decoderFailed ||
        (_aacDecoderOverride == null && !(Platform.isWindows || Platform.isLinux || Platform.isMacOS))) {
      _output!.add(event);
      return;
    }

    if (_pendingAac.length >= _maxPendingFrames) {
      _drainPreRoll(speech: false);
      _emit(_pendingAac.removeFirst().frame, null);
      _timer?.cancel();
      _timer = null;
    }
    _pendingAac.add(_PendingAac(frame, _clock.elapsed));
    _scheduleTimeout();
    unawaited(_decode(frame, _generation));
  }

  void _scheduleTimeout() {
    if (_pendingAac.isEmpty) return;
    final remaining = _failOpenTimeout - (_clock.elapsed - _pendingAac.first.enqueuedAt);
    final delay = remaining.isNegative ? Duration.zero : remaining;
    _timer ??= Timer(delay, () => unawaited(_reset()));
  }

  Future<void> _decode(TimedAudioFrame frame, int initialGeneration) async {
    var generation = initialGeneration;

    Future<void> fail() async {
      if (generation != _generation) return;
      if (!_emitDecodedPcm) {
        await _reset(failed: true);
      } else if (_pcmDecoderRetries < _maxPcmDecoderRetries) {
        _pcmDecoderRetries++;
        _pendingPcmDiscontinuity = true;
        await _resetDecoderOnly();
      } else {
        _output?.addError(StateError('AAC decoding failed'));
        await _finish(failed: true);
      }
    }

    try {
      final decode = _aacDecoderOverride;
      if (decode != null) {
        await decode(frame, (bytes, tsUs) {
          if (generation == _generation) _onPcm(bytes, tsUs);
        });
        return;
      }
      if (_emitDecodedPcm && (_aacChannelOverride != null || Platform.isAndroid || Platform.isIOS)) {
        var opening = _nativeSessionId == null;
        final tsUs = frame.mediaStartUs.us;
        final expected = _nativeExpectedInputEndUs;
        final jumped = frame.discontinuity || (expected != null && (tsUs - expected).abs() > 100000);
        if (jumped && !opening) {
          bool? resetOk;
          try {
            resetOk = await _aacChannel.invokeMethod<bool>('reset', {'sessionId': _nativeSessionId!});
          } on Object {
            resetOk = false;
          }
          if (generation != _generation) return;
          if (resetOk != true) {
            await _resetDecoderOnly();
            if (_generation != generation + 1) return;
            generation = _generation;
            opening = true;
          }
        }
        if (opening || jumped) {
          _resetNativeTimeline(tsUs);
          if (jumped) _pendingPcmDiscontinuity = true;
        }
        final args = {
          'sessionId': _nativeSessionId ??= allocateNativeAacDecoderSessionId(),
          'sampleRate': frame.format.sampleRate,
          'channels': frame.format.channels,
          'audioObjectType': frame.audioObjectType,
          if (frame.audioSpecificConfig != null) 'asc': frame.audioSpecificConfig,
        };
        if (opening) {
          final opened = await _aacChannel.invokeMethod<bool>('open', args);
          if (generation != _generation) return;
          if (opened != true) {
            await fail();
            return;
          }
        }
        if (_pendingNativePtsUs.length >= 16) {
          _pendingNativePtsUs.removeFirst();
          _pendingNativeConsumedUs = 0;
        }
        final durationUs = frame.durationUs > 0 ? frame.durationUs : 21333;
        _pendingNativePtsUs.add((ptsUs: tsUs, durationUs: durationUs));
        _nativeExpectedInputEndUs = tsUs + durationUs;
        await _nativePcm('decodeWithMeta', {
          ...args,
          'bytes': frame.data,
          'rawFrame': frame.isRawAac,
          'ptsUs': tsUs,
        }, generation);
        return;
      }
      final decoder = _decoder ??= DesktopFfmpegAacDecoder(
        onPcm: (bytes, tsUs) {
          if (generation == _generation) _onPcm(bytes, tsUs);
        },
        onError: (_) => unawaited(fail()),
      );
      await decoder.addFrame(frame);
    } on Object {
      await fail();
    }
  }

  void _resetNativeTimeline(int startUs) {
    _nativeStartUs = startUs;
    _nativeSamples = 0;
    _nativePtsOriginUs = null;
    _nativeExpectedInputEndUs = null;
    _pendingNativePtsUs.clear();
    _pendingNativeConsumedUs = 0;
  }

  Future<void> _nativePcm(String method, Map<String, Object?> args, int generation) async {
    final result = await _aacChannel.invokeMapMethod<String, Object?>(method, args);
    if (generation != _generation) return;
    if (result == null || result['owned'] == false) throw StateError('AAC decoder session lost');
    if (result['discontinuity'] == true) {
      _pendingPcmDiscontinuity = true;
      _nativePtsOriginUs = null;
      _nativeSamples = 0;
    }
    final bytes = result['pcm'] as Uint8List?;
    if (bytes == null || bytes.isEmpty) return;
    final outDurUs = _pcmDurationUs(bytes);
    final pts = result['firstOutputPtsUs'] as int? ?? -1;
    final hasInput = _pendingNativePtsUs.isNotEmpty;
    final queuedPts = hasInput
        ? _pendingNativePtsUs.first.ptsUs + _pendingNativeConsumedUs
        : _nativeStartUs + (_nativeSamples * 1000000 ~/ 16000);
    // A single output can span several access units, or only part of one.
    if (hasInput) {
      _pendingNativeConsumedUs += outDurUs;
      while (_pendingNativePtsUs.isNotEmpty && _pendingNativeConsumedUs >= _pendingNativePtsUs.first.durationUs) {
        _pendingNativeConsumedUs -= _pendingNativePtsUs.removeFirst().durationUs;
      }
    }
    if (_nativePtsOriginUs == null && pts >= 0) {
      _nativePtsOriginUs = pts;
      _nativeStartUs = queuedPts;
      _nativeSamples = 0;
    }
    final origin = _nativePtsOriginUs;
    final int tsUs;
    if (origin != null && pts >= origin) {
      tsUs = _nativeStartUs + (pts - origin);
      _nativeSamples += bytes.length ~/ 4;
    } else {
      tsUs = queuedPts;
      if (hasInput) {
        _nativePtsOriginUs = null;
        _nativeStartUs = tsUs + outDurUs;
        _nativeSamples = 0;
      } else {
        _nativeSamples += bytes.length ~/ 4;
      }
    }
    _onPcm(bytes, tsUs);
  }

  Future<void> _drainDecoder([AudioSourceEnded? end]) async {
    final generation = _generation;
    final id = _nativeSessionId;
    try {
      if (id != null) await _nativePcm('flush', {'sessionId': id}, generation);
      await _decoder?.finishInput();
    } on Object catch (error) {
      if (generation == _generation) _output!.addError(error);
    }
    if (end != null && generation == _generation) {
      unawaited(_reset());
      _output!.add(end);
    }
  }

  bool _consumePcmDiscontinuity() {
    final pending = _pendingPcmDiscontinuity;
    _pendingPcmDiscontinuity = false;
    return pending;
  }

  void _onPcm(Uint8List bytes, int tsUs) {
    if (bytes.length < 4 || _output == null) return;
    final pcmEndUs = tsUs + _pcmDurationUs(bytes);
    final speech = _gate.evaluatePcmBytes(bytes, tsUs);
    if (_emitDecodedPcm) {
      final pcm16 = TimedAudioFrame(
        epoch: _epoch!,
        sequence: ++_pcmSeq,
        mediaStartUs: MediaTimeUs(tsUs),
        durationUs: _pcmDurationUs(bytes),
        format: AudioFormat.pcm16kMono,
        data: _pcm16le(bytes),
        discontinuity: _consumePcmDiscontinuity(),
      );
      _emit(emitDecodedPcm24k ? _pcm24kResampler.resampleFrame(pcm16) : pcm16, speech);
      _pcmDecoderRetries = 0;
      return;
    }
    if (speech) _speechUntilUs = pcmEndUs + 350000;

    for (final entry in _pendingAac) {
      final startUs = entry.frame.mediaStartUs.us;
      if (tsUs <= entry.coveredUs + 1000 && pcmEndUs > entry.coveredUs) {
        entry.coveredUs = pcmEndUs;
      }
      final overlapsSpeech = speech && startUs < pcmEndUs && entry.endUs > tsUs;
      final inHangover = _speechUntilUs != null && startUs < _speechUntilUs!;
      if (overlapsSpeech || inHangover) entry.speechSeen = true;
    }

    while (_pendingAac.isNotEmpty) {
      final head = _pendingAac.first;
      if (head.speechSeen) {
        _pendingAac.removeFirst();
        _drainPreRoll(speech: true);
        _emit(head.frame, true);
      } else if (head.coveredUs >= head.endUs) {
        _pendingAac.removeFirst();
        _preRollHold.add(head.frame);
        final cutoffUs = head.endUs - _preRollBudgetUs;
        while (_preRollHold.isNotEmpty &&
            (_preRollHold.length > _maxPreRollFrames || _preRollHold.first.mediaStartUs.us < cutoffUs)) {
          _emit(_preRollHold.removeFirst(), false);
        }
      } else {
        break;
      }
    }
    _timer?.cancel();
    _timer = null;
    _scheduleTimeout();
  }

  void _drainPreRoll({required bool speech}) {
    while (_preRollHold.isNotEmpty) {
      _emit(_preRollHold.removeFirst(), speech);
    }
  }

  void _emit(TimedAudioFrame frame, bool? speech) {
    _decisions[frame] = speech;
    _output!.add(AudioFrameEvent(frame));
  }

  Future<void> _reset({bool failed = false}) async {
    _timer?.cancel();
    _timer = null;
    if (_output != null) {
      _drainPreRoll(speech: false);
      while (_pendingAac.isNotEmpty) {
        _emit(_pendingAac.removeFirst().frame, null);
      }
    } else {
      _preRollHold.clear();
      _pendingAac.clear();
    }
    _speechUntilUs = null;
    _pcmResamplePhase[0] = 0.0;
    _pcmResamplePhase[1] = 0.0;
    _pcm24kResampler.reset();
    _decoderFailed = failed;
    _gate.reset();
    await _resetDecoderOnly();
  }

  Future<void> _resetDecoderOnly() async {
    _generation++;
    _resetNativeTimeline(0);
    final decoder = _decoder;
    _decoder = null;
    final id = _nativeSessionId;
    _nativeSessionId = null;
    if (id != null) {
      try {
        await _aacChannel.invokeMethod<void>('close', {'sessionId': id});
      } on Object {
        // A failed native session may already be gone.
      }
    }
    await decoder?.close();
  }

  Future<void> _finish({bool failed = false}) async {
    final output = _output;
    if (output == null) return;
    _pendingPcmDiscontinuity = false;
    final cleanup = _reset(failed: failed);
    _output = null;
    final subscription = _subscription;
    _subscription = null;
    await subscription?.cancel();
    if (output.hasListener) await output.close();
    await cleanup;
  }

  @override
  Future<void> close() {
    _closed = true;
    return _finish();
  }
}
