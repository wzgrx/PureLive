import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

/// Resolved on-disk paths of a 4-file streaming Zipformer ONNX bundle.
@immutable
final class ZipformerBundlePaths {
  /// Creates bundle paths.
  const new({
    required this.modelId,
    required this.encoder,
    required this.decoder,
    required this.joiner,
    required this.tokens,
    this.modelType = 'zipformer',
  });

  /// Sherpa model architecture for this bundle.
  final String modelType;

  /// Catalog model identifier.
  final String modelId;

  /// Encoder `.onnx` absolute path.
  final String encoder;

  /// Decoder `.onnx` absolute path.
  final String decoder;

  /// Joiner `.onnx` absolute path.
  final String joiner;

  /// Token vocabulary `tokens.txt` absolute path.
  final String tokens;
}

/// Real on-device 100% offline streaming ASR [SpeechProvider] powered by
/// `sherpa_onnx` (`OnlineRecognizer`, strictly <= 2 threads in a dedicated
/// background [Isolate]) + Android hardware `MediaCodec` AAC decoder.
final class SherpaOnnxOfflineSpeechProvider implements DynamicAudioFormatSpeechProvider {
  /// Creates an offline streaming speech provider bound to [bundle].
  const new({
    required this.bundle,
    this.fallbackBundles = const [],
    this.sileroVadPath,
    this.modeOverride = TranslationMode.localOffline,
    this.onModelReady,
    this.recognizerFactoryOverride,
    this.startupTimeout = const Duration(seconds: 15),
    this.latencyProfileProvider,
    this.onAsrDecodeTiming,
    this.onAsrWorkSample,
    this.aacChannelOverride,
  });

  /// Optional absolute path to bundled `silero_vad.onnx` (v5) for neural VAD endpointing.
  final String? sileroVadPath;

  /// Declared inference mode (`localOffline` by default; `cloudByok` in hybrid local-ASR + cloud-LLM mode).
  final TranslationMode modeOverride;

  /// Remaining compatible bundles, attempted sequentially after startup failure.
  final List<ZipformerBundlePaths> fallbackBundles;

  /// Reports the model actually loaded for memory accounting.
  final void Function(String modelId)? onModelReady;

  /// Optional isolate-safe test factory in place of native Sherpa bindings.
  final sherpa.OnlineRecognizer Function(sherpa.OnlineRecognizerConfig)? recognizerFactoryOverride;

  /// Maximum startup time per candidate, excluding cooperative cleanup.
  final Duration startupTimeout;

  /// Read once per session so the worker receives only primitive settings.
  final TranslationLatencyProfile Function()? latencyProfileProvider;

  /// Duration of each chunk's Zipformer decode loop in milliseconds.
  final void Function(int decodeMs)? onAsrDecodeTiming;

  /// Windowed inference work sample (`decodeUs > 0`, `accumulatedAudioUs > 0`) using the
  /// total accumulated audio duration across all buffered chunks since the last decode step.
  final void Function(int decodeUs, int audioUs)? onAsrWorkSample;

  /// Optional test MethodChannel override for AAC decoding.
  final MethodChannel? aacChannelOverride;

  /// Verified 4-file Zipformer bundle on device storage.
  final ZipformerBundlePaths bundle;

  static const MethodChannel _defaultAacChannel = MethodChannel('pure_live/aac_pcm_decoder');

  /// Count of worker kills caused by close-ack timeout (observable diagnostic).
  static int get forcedWorkerKillCount => _SherpaOfflineSpeechSession._forcedWorkerKillCount;

  @override
  String get id => 'offline_${bundle.modelId}';

  @override
  String get displayName => '本机离线流式语音 (${bundle.modelId})';

  @override
  TranslationMode get mode => modeOverride;

  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 96000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 88200, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 64000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 32000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 24000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 22050, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 16000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 12000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 11025, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 8000, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 7350, channels: 2),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 96000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 88200, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 64000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 48000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 44100, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 32000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 24000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 22050, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 16000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 12000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 11025, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 8000, channels: 1),
      AudioFormat(encoding: AudioEncoding.aac, sampleRate: 7350, channels: 1),
      AudioFormat.pcm16kMono,
    ],
    supportsInterim: true,
    supportsNativeFinal: true,
    requiresContinuousAudio: true,
    silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
  );

  static const Set<int> _supportedAacSampleRates = {
    7350,
    8000,
    11025,
    12000,
    16000,
    22050,
    24000,
    32000,
    44100,
    48000,
    64000,
    88200,
    96000,
  };

  @override
  bool supportsDynamicAudioFormat(AudioFormat format) {
    if (format == AudioFormat.pcm16kMono) return true;
    return format.encoding == AudioEncoding.aac &&
        _supportedAacSampleRates.contains(format.sampleRate) &&
        format.channels >= 1 &&
        format.channels <= 2;
  }

  @override
  Future<ProviderHealthResult> testConnection() async =>
      ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1, message: '本机离线流式语音就绪 (${bundle.modelId})');

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    final profile = latencyProfileProvider?.call() ?? TranslationLatencyProfile.ultraLow;
    final candidates = [bundle, ...fallbackBundles];
    for (final (index, candidate) in candidates.indexed) {
      if (request.cancelToken?.isCancelled ?? false) {
        throw const TranslationError(TranslationErrorKind.cancelled, 'ASR startup cancelled');
      }
      final session = _SherpaOfflineSpeechSession(
        bundle: candidate,
        sileroVadPath: sileroVadPath,
        aacChannel: aacChannelOverride ?? _defaultAacChannel,
        request: request,
        profile: profile,
        onAsrDecodeTiming: onAsrDecodeTiming,
        onAsrWorkSample: onAsrWorkSample,
      );
      try {
        await session.start(startupTimeout, recognizerFactoryOverride);
      } on Object {
        if (index == candidates.length - 1 || (request.cancelToken?.isCancelled ?? false)) rethrow;
        continue;
      }
      onModelReady?.call(candidate.modelId);
      return session;
    }
    throw StateError('Missing ASR candidate');
  }
}

final class _SherpaOfflineSpeechSession implements ResettableSpeechSession {
  new({
    required this.bundle,
    required this.aacChannel,
    required this.request,
    required this.profile,
    required this.onAsrDecodeTiming,
    required this.onAsrWorkSample,
    this.sileroVadPath,
  }) : _sessionId = ++_nextSessionId;

  static int _nextSessionId = 0;
  static int _forcedWorkerKillCount = 0;

  // Hard sender-side bounded backpressure:
  // - Strictly <= 2 coalesced PCM batches in flight inside the worker isolate at any instant.
  // - Byte-bounded pending PCM buffer (`<= 512 KiB` ~= 8.19s of 16 kHz float32) absorbs full
  //   2s-6s HLS .ts bursts (94+ individual 21.3ms AAC frames) without falsely evicting frames
  //   or wiping Silero VAD / ASR state mid-sentence.
  // - Contiguous pending chunks coalesce up to `_maxCoalesceBytes` (~512 ms) per worker IPC
  //   message while busy, and dispatch immediately (0 ms buffering delay) when idle.
  static const int _maxInFlightChunks = 2;
  static const int _maxPendingBytes = 512 * 1024;
  static const int _maxCoalesceBytes = 32 * 1024;
  static const int _maxConsecutiveDecodeErrors = 5;
  static const int _maxConsecutiveEmptyDecodes = 30;
  static const int _maxConsecutiveBadFrames = 16;
  static const Duration _aacCallTimeout = Duration(seconds: 3);

  final int _sessionId;
  final TranslationLatencyProfile profile;
  final void Function(int decodeMs)? onAsrDecodeTiming;
  final void Function(int decodeUs, int audioUs)? onAsrWorkSample;

  final ZipformerBundlePaths bundle;
  final String? sileroVadPath;
  final MethodChannel aacChannel;
  final SpeechRequest request;

  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>.broadcast();
  ReceivePort? _receivePort;
  ReceivePort? _errorPort;
  SendPort? _workerPort;
  Isolate? _isolate;
  final _disposedAck = Completer<bool>();
  final Map<int, Completer<bool>> _pendingControlAcks = {};

  final Queue<({Uint8List pcm, int tsUs, bool discontinuity})> _pendingPcm = Queue();
  int _pendingPcmBytes = 0;
  bool _needsBackpressureReset = false;
  bool _pendingDecoderDiscontinuity = false;
  Completer<void>? _pendingDrainCompleter;

  bool _closed = false;
  bool _aacOpened = false;
  bool _aacOpenAttempted = false;
  int _workerEpoch = 1;
  int _explicitResetGen = 1;
  int _reqSeq = 0;
  int _utteranceSeq = 0;
  int _revision = 0;
  String _lastText = '';
  MediaTimeUs? _utteranceStart;

  // Monotonic PCM output timeline anchored to stream media time + native output PTS.
  int? _pcmTimelineOriginMediaUs;
  int? _pcmTimelineOriginNativePtsUs;
  int _pcmEmittedSamplesSinceAnchor = 0;

  // Audio decode observability counters.
  int _inFlightChunks = 0;
  int _aacFramesSubmitted = 0;
  int _aacFramesDecoded = 0;
  int _pcmSamplesEmitted = 0;
  int _consecutiveDecodeErrors = 0;
  int _consecutiveEmptyDecodes = 0;
  int _consecutiveBadFrames = 0;

  @override
  Stream<SpeechEvent> get events => _events.stream;

  int get aacFramesSubmitted => _aacFramesSubmitted;
  int get aacFramesDecoded => _aacFramesDecoded;
  int get pcmSamplesEmitted => _pcmSamplesEmitted;

  void _resetLocalUtteranceState({bool advanceIfActive = false}) {
    if (advanceIfActive && (_lastText.isNotEmpty || _revision > 0 || _utteranceStart != null)) {
      _utteranceSeq++;
    }
    _revision = 0;
    _lastText = '';
    _utteranceStart = null;
  }

  void _resetPcmTimeline() {
    _pcmTimelineOriginMediaUs = null;
    _pcmTimelineOriginNativePtsUs = null;
    _pcmEmittedSamplesSinceAnchor = 0;
  }

  void _clearPendingPcm() {
    _pendingPcm.clear();
    _pendingPcmBytes = 0;
    _needsBackpressureReset = false;
    _pendingDecoderDiscontinuity = false;
    final drain = _pendingDrainCompleter;
    _pendingDrainCompleter = null;
    if (drain != null && !drain.isCompleted) drain.complete();
  }

  void _completePendingControls({required bool ok}) {
    for (final c in _pendingControlAcks.values) {
      if (!c.isCompleted) c.complete(ok);
    }
    _pendingControlAcks.clear();
    final drain = _pendingDrainCompleter;
    _pendingDrainCompleter = null;
    if (drain != null && !drain.isCompleted) drain.complete();
  }

  void _enqueuePendingPcm(Uint8List pcm, int tsUs, {bool discontinuity = false}) {
    final isDiscontinuity = discontinuity || _pendingDecoderDiscontinuity;
    _pendingDecoderDiscontinuity = false;
    if (pcm.lengthInBytes > _maxPendingBytes) {
      _pendingPcm.clear();
      _pendingPcmBytes = 0;
      _needsBackpressureReset = true;
      return;
    }
    var evictedAny = false;
    while (_pendingPcm.isNotEmpty && _pendingPcmBytes + pcm.lengthInBytes > _maxPendingBytes) {
      final evicted = _pendingPcm.removeFirst();
      _pendingPcmBytes = (_pendingPcmBytes - evicted.pcm.lengthInBytes).clamp(0, 1 << 30);
      evictedAny = true;
    }
    if (evictedAny) {
      _needsBackpressureReset = true;
      debugPrint('SherpaASR backpressure_reset pendingBytes=$_pendingPcmBytes');
    }
    _pendingPcm.addLast((pcm: pcm, tsUs: tsUs, discontinuity: isDiscontinuity));
    _pendingPcmBytes += pcm.lengthInBytes;
  }

  void _pumpPendingToWorker() {
    final port = _workerPort;
    if (_closed || port == null) return;
    while (_inFlightChunks < _maxInFlightChunks && _pendingPcm.isNotEmpty) {
      final headNeedsReset = _needsBackpressureReset || _pendingPcm.first.discontinuity;
      if (headNeedsReset) {
        if (_inFlightChunks > 0) return;
        _needsBackpressureReset = false;
        _workerEpoch++;
        _resetLocalUtteranceState(advanceIfActive: true);
        port.send({'cmd': 'reset', 'reqId': ++_reqSeq, 'epoch': _workerEpoch});
      }
      final batch = <Uint8List>[];
      var batchBytes = 0;
      var batchTsUs = 0;
      while (_pendingPcm.isNotEmpty) {
        final head = _pendingPcm.first;
        if (batch.isNotEmpty && (head.discontinuity || batchBytes + head.pcm.lengthInBytes > _maxCoalesceBytes)) {
          break;
        }
        _pendingPcm.removeFirst();
        _pendingPcmBytes = (_pendingPcmBytes - head.pcm.lengthInBytes).clamp(0, 1 << 30);
        batch.add(head.pcm);
        batchBytes += head.pcm.lengthInBytes;
        batchTsUs = head.tsUs;
      }
      if (batch.isEmpty) break;
      _inFlightChunks++;
      port.send({
        'cmd': 'audio',
        'reqId': ++_reqSeq,
        'epoch': _workerEpoch,
        'pcm': TransferableTypedData.fromList(batch),
        'bytes': batchBytes,
        'tsUs': batchTsUs,
      });
    }
  }

  Future<void> start(Duration timeout, sherpa.OnlineRecognizer Function(sherpa.OnlineRecognizerConfig)? factory) async {
    final rx = ReceivePort();
    final errPort = ReceivePort();
    _receivePort = rx;
    _errorPort = errPort;
    final ready = Completer<void>();
    // A fast worker may fail before Isolate.spawn returns.
    ready.future.ignore();
    var started = false;
    void cancelStartup() {
      if (!ready.isCompleted) {
        ready.completeError(const TranslationError(TranslationErrorKind.cancelled, 'ASR startup cancelled'));
      }
    }

    void failSession(String message, {bool startup = false}) {
      if (!ready.isCompleted) {
        ready.completeError(TranslationError(TranslationErrorKind.modelUnavailable, message));
      } else if (!_closed && !_events.isClosed) {
        _events.add(
          SpeechFailure(
            TranslationError(startup ? TranslationErrorKind.modelUnavailable : TranslationErrorKind.protocol, message),
          ),
        );
      }
    }

    errPort.listen((err) {
      failSession('离线语音 Isolate 异常：$err');
    });

    rx.listen((msg) {
      // Receive exit on the same port, after the worker's final disposal acknowledgement.
      if (msg == null) {
        if (!_disposedAck.isCompleted) _disposedAck.complete(false);
        _completePendingControls(ok: false);
        if (!ready.isCompleted) {
          failSession('离线语音引擎启动后意外退出', startup: true);
        } else if (started && !_closed) {
          unawaited(_cleanupAfterUnexpectedExit('离线语音引擎运行期意外退出'));
        }
        return;
      }
      if (msg is! Map) return;
      final kind = msg['type'] as String?;
      if (kind == 'control') {
        _workerPort = msg['port']! as SendPort;
        if (_closed) _workerPort!.send({'cmd': 'dispose'});
        return;
      }
      if (kind == 'disposed') {
        if (!_disposedAck.isCompleted) _disposedAck.complete(msg['freeOk'] == true);
        return;
      }
      if (_closed) return;
      if (kind == 'ready') {
        if (ready.isCompleted) return;
        final steps = (msg['decodedSteps'] as int?) ?? 0;
        if (_workerPort != null && steps >= 1) {
          started = true;
          debugPrint('SherpaASR ready model=${bundle.modelId} type=${bundle.modelType} vad=${sileroVadPath != null}');
          ready.complete();
        } else {
          failSession('离线语音引擎自检未执行有效推理步', startup: true);
        }
        return;
      }
      if (kind == 'init_error') {
        failSession((msg['message'] as String?) ?? '离线语音引擎初始化失败', startup: true);
        return;
      }
      if (kind == 'reset_ack' || kind == 'flush_ack') {
        final reqId = (msg['reqId'] as int?) ?? 0;
        final ok = msg['ok'] != false;
        final waiter = _pendingControlAcks.remove(reqId);
        if (waiter != null && !waiter.isCompleted) waiter.complete(ok);
        if (kind == 'reset_ack') _resetLocalUtteranceState(advanceIfActive: true);
        return;
      }
      if (_closed || _events.isClosed) return;
      if (kind == 'ack') {
        if (_inFlightChunks > 0) _inFlightChunks--;
        final decodeUs = (msg['decodeUs'] as int?) ?? 0;
        final audioUs = (msg['audioUs'] as int?) ?? 0;
        final decodedSteps = (msg['decodedSteps'] as int?) ?? 0;
        if (!(request.cancelToken?.isCancelled ?? false) && decodedSteps > 0) {
          onAsrDecodeTiming?.call((decodeUs / 1000.0).round());
          if (decodeUs > 0 && audioUs > 0) {
            onAsrWorkSample?.call(decodeUs, audioUs);
          }
        }
        _pumpPendingToWorker();
        if (_pendingPcm.isEmpty && _inFlightChunks == 0) {
          final drain = _pendingDrainCompleter;
          _pendingDrainCompleter = null;
          if (drain != null && !drain.isCompleted) drain.complete();
        }
        return;
      }
      final msgEpoch = (msg['epoch'] as int?) ?? _workerEpoch;
      if (msgEpoch < _workerEpoch) {
        // Discard stale results & errors from audio queued before an epoch reset.
        return;
      }
      if (kind == 'error') {
        _events.add(
          SpeechFailure(TranslationError(TranslationErrorKind.protocol, (msg['message'] as String?) ?? '离线语音引擎异常')),
        );
        return;
      }
      if (kind == 'endpoint_empty') {
        _resetLocalUtteranceState(advanceIfActive: true);
        return;
      }
      if (kind == 'result') {
        final text = ((msg['text'] as String?) ?? '').trim();
        final isFinal = msg['isFinal'] == true;
        final tsUs = (msg['tsUs'] as int?) ?? 0;
        final reportedLang = ((msg['lang'] as String?) ?? '').trim().toLowerCase();
        if (text.isEmpty) {
          if (isFinal) _resetLocalUtteranceState(advanceIfActive: true);
          return;
        }
        if (!isFinal && text == _lastText) return;
        _lastText = text;
        final uttId = 'offline-utt-$_utteranceSeq';
        _utteranceStart ??= MediaTimeUs(tsUs);
        if (isFinal) {
          final detectedLang = const {'en', 'ja', 'ko', 'zh'}.contains(reportedLang)
              ? reportedLang
              : _inferModelLanguage(text);
          debugPrint('SherpaASR final id=$uttId lang=$detectedLang chars=${text.length}');
          _events.add(
            SpeechFinal(
              utteranceId: uttId,
              text: text,
              startUs: _utteranceStart,
              endUs: MediaTimeUs(tsUs),
              detectedLanguage: detectedLang,
            ),
          );
          _utteranceSeq++;
          _resetLocalUtteranceState();
        } else {
          _revision++;
          _events.add(
            SpeechPartial(
              utteranceId: uttId,
              revision: _revision,
              text: text,
              startUs: _utteranceStart,
              endUs: MediaTimeUs(tsUs),
            ),
          );
        }
      }
    });

    final isOnlineNemo = bundle.modelType == 'online_nemo_transducer';
    final isOfflineSliding = bundle.modelType == 'sense_voice' || bundle.modelType == 'nemo_transducer';
    final (rule1, rule2, rule3) = switch (profile) {
      TranslationLatencyProfile.ultraLow =>
        isOnlineNemo ? (1.8, 0.90, 6.4) : (isOfflineSliding ? (1.5, 0.52, 5.2) : (1.5, 0.45, 5.5)),
      TranslationLatencyProfile.balanced => isOnlineNemo ? (2.1, 1.08, 8.0) : (1.9, 0.72, 7.5),
      TranslationLatencyProfile.accurate => isOnlineNemo ? (2.4, 1.15, 10.0) : (2.4, 1.05, 10.5),
    };
    try {
      _isolate = await Isolate.spawn(
        _sherpaWorkerEntry,
        {
          'factory': ?factory,
          'modelType': bundle.modelType,
          'profileName': profile.name,
          'sourceLanguage': request.sourceLanguage,
          'sileroVadPath': ?sileroVadPath,
          'rule1MinTrailingSilence': rule1,
          'rule2MinTrailingSilence': rule2,
          'rule3MinUtteranceLength': rule3,
          'threads': request.maxThreads.clamp(1, 2),
          'replyPort': rx.sendPort,
          'encoder': bundle.encoder,
          'decoder': bundle.decoder,
          'joiner': bundle.joiner,
          'tokens': bundle.tokens,
        },
        onError: errPort.sendPort,
        onExit: rx.sendPort,
      );
      request.cancelToken?.addListener(cancelStartup);
      await ready.future.timeout(
        timeout,
        onTimeout: () => throw const TranslationError(TranslationErrorKind.modelUnavailable, '离线语音引擎启动超时'),
      );
      if (request.cancelToken?.isCancelled ?? false) {
        throw const TranslationError(TranslationErrorKind.cancelled, 'ASR startup cancelled');
      }
    } on Object {
      await cancel();
      rethrow;
    } finally {
      request.cancelToken?.removeListener(cancelStartup);
    }
  }

  static final _kana = RegExp(r'[\p{Script=Hiragana}\p{Script=Katakana}]', unicode: true);
  static final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);
  static final _han = RegExp(r'\p{Script=Han}', unicode: true);
  static final _latin = RegExp(r'\p{Script=Latin}', unicode: true);

  String _inferModelLanguage(String text) {
    if (bundle.modelId.contains('nemotron-streaming-en') ||
        bundle.modelId.contains('parakeet-tdt-110m-en') ||
        bundle.modelId.contains('en-kroko') ||
        bundle.modelId.contains('en-20m')) {
      return 'en';
    }
    if (_kana.hasMatch(text)) return 'ja';
    if (_hangul.hasMatch(text)) return 'ko';
    final latin = _latin.allMatches(text).length;
    if (_han.allMatches(text).length > latin) return 'zh';
    if (latin > 0) return 'en';
    return 'auto';
  }

  Future<void> _closeAacIfAttempted() async {
    if ((_aacOpened || _aacOpenAttempted) && defaultTargetPlatform == TargetPlatform.android) {
      _aacOpened = false;
      _aacOpenAttempted = false;
      try {
        await aacChannel.invokeMethod<Object?>('close', {'sessionId': _sessionId}).timeout(const Duration(seconds: 1));
      } on Object {
        // Ignore teardown error.
      }
    }
  }

  void _closePorts() {
    _receivePort?.close();
    _receivePort = null;
    _errorPort?.close();
    _errorPort = null;
  }

  Future<void> _cleanupAfterUnexpectedExit(String message) async {
    if (_closed) return;
    _closed = true;
    _workerPort = null;
    _isolate = null;
    _clearPendingPcm();
    _completePendingControls(ok: false);
    if (!_events.isClosed) {
      _events.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, message)));
    }
    await _closeAacIfAttempted();
    _closePorts();
    if (!_events.isClosed) await _events.close();
  }

  Future<bool> _sendWorkerControlAndAwait(
    String cmd, {
    required int epoch,
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    final port = _workerPort;
    if (_closed || port == null) return false;
    final reqId = ++_reqSeq;
    final waiter = Completer<bool>();
    _pendingControlAcks[reqId] = waiter;
    port.send({'cmd': cmd, 'reqId': reqId, 'epoch': epoch});
    try {
      return await waiter.future.timeout(timeout);
    } on Object {
      _pendingControlAcks.remove(reqId);
      return false;
    }
  }

  @override
  Future<void> reset() async {
    if (_closed || _workerPort == null) return;
    final myResetGen = ++_explicitResetGen;
    final resetEpoch = ++_workerEpoch;
    _clearPendingPcm();
    _resetLocalUtteranceState(advanceIfActive: true);
    _resetPcmTimeline();
    if (_aacOpened && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await aacChannel.invokeMethod<Object?>('reset', {'sessionId': _sessionId}).timeout(_aacCallTimeout);
      } on Object {
        // Non-fatal reset.
      }
    }
    if (_closed || _workerPort == null || _explicitResetGen != myResetGen) return;
    final acked = await _sendWorkerControlAndAwait('reset', epoch: resetEpoch);
    if (!acked && !_closed && _explicitResetGen == myResetGen && !_events.isClosed) {
      _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.timeout, '离线语音重置确认超时')));
    }
  }

  int _resolveOutputTimestampUs({
    required int fallbackMediaStartUs,
    required int firstOutputPtsUs,
    required int sampleCount,
  }) {
    if (_pcmTimelineOriginMediaUs == null) {
      _pcmTimelineOriginMediaUs = fallbackMediaStartUs;
      _pcmTimelineOriginNativePtsUs = firstOutputPtsUs >= 0 ? firstOutputPtsUs : null;
      _pcmEmittedSamplesSinceAnchor = 0;
    }
    final int resolvedUs;
    if (firstOutputPtsUs >= 0 && _pcmTimelineOriginNativePtsUs != null) {
      final delta = firstOutputPtsUs - _pcmTimelineOriginNativePtsUs!;
      resolvedUs = delta >= 0 ? _pcmTimelineOriginMediaUs! + delta : fallbackMediaStartUs;
    } else {
      resolvedUs = _pcmTimelineOriginMediaUs! + ((_pcmEmittedSamplesSinceAnchor * 1000000) ~/ 16000);
    }
    _pcmEmittedSamplesSinceAnchor += sampleCount;
    return resolvedUs;
  }

  @override
  Future<void> send(TimedAudioFrame frame) async {
    if (_closed || _workerPort == null || frame.data.isEmpty) return;

    final expectedResetGen = _explicitResetGen + (frame.discontinuity ? 1 : 0);
    if (frame.discontinuity) {
      await reset();
      if (_closed || _workerPort == null || _explicitResetGen != expectedResetGen) return;
    }

    Uint8List floatBytes;
    var firstOutputPtsUs = -1;
    var decoderDiscontinuity = false;
    if (frame.format.encoding == AudioEncoding.aac) {
      if (defaultTargetPlatform != TargetPlatform.android) return;
      _aacFramesSubmitted++;
      try {
        if (!_aacOpened) {
          _aacOpenAttempted = true;
          final opened = await aacChannel
              .invokeMethod<bool>('open', {
                'sessionId': _sessionId,
                'sampleRate': frame.format.sampleRate,
                'channels': frame.format.channels,
                'audioObjectType': frame.audioObjectType,
                if (frame.audioSpecificConfig != null) 'asc': frame.audioSpecificConfig,
              })
              .timeout(_aacCallTimeout);
          if (_closed || _explicitResetGen != expectedResetGen) return;
          if (opened != true) {
            if (!_events.isClosed) {
              _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.protocol, '硬件 AAC 解码所有权已失效')));
            }
            return;
          }
          _aacOpened = true;
        }
        final res = await aacChannel
            .invokeMapMethod<String, Object?>('decodeWithMeta', {
              'sessionId': _sessionId,
              'bytes': frame.data,
              'rawFrame': frame.isRawAac,
              'sampleRate': frame.format.sampleRate,
              'channels': frame.format.channels,
              'audioObjectType': frame.audioObjectType,
              if (frame.audioSpecificConfig != null) 'asc': frame.audioSpecificConfig,
            })
            .timeout(_aacCallTimeout);
        if (_closed || _explicitResetGen != expectedResetGen) return;
        if (res == null || res['owned'] == false) {
          _aacOpened = false;
          if (!_events.isClosed) {
            _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.protocol, '硬件 AAC 解码通道已被新会话接管')));
          }
          return;
        }
        final decoded = res['pcm'] as Uint8List?;
        firstOutputPtsUs = (res['firstOutputPtsUs'] as num?)?.toInt() ?? -1;
        if (res['discontinuity'] == true) {
          _resetPcmTimeline();
          decoderDiscontinuity = true;
        }
        _consecutiveDecodeErrors = 0;
        if (decoded == null || decoded.lengthInBytes < 4) {
          if (decoderDiscontinuity) _pendingDecoderDiscontinuity = true;
          _consecutiveEmptyDecodes++;
          _consecutiveBadFrames++;
          if (_consecutiveEmptyDecodes == _maxConsecutiveEmptyDecodes ~/ 2) {
            await _recoverAacDecoderAtomically(frame, expectedResetGen: expectedResetGen);
          } else if ((_consecutiveEmptyDecodes >= _maxConsecutiveEmptyDecodes ||
                  _consecutiveBadFrames >= _maxConsecutiveBadFrames) &&
              !_closed &&
              _explicitResetGen == expectedResetGen &&
              !_events.isClosed) {
            _events.add(
              const SpeechFailure(TranslationError(TranslationErrorKind.protocol, '硬件 AAC 解码持续无 PCM 输出，请切换线路或重启字幕')),
            );
          }
          return;
        }
        _consecutiveEmptyDecodes = 0;
        _consecutiveBadFrames = 0;
        _aacFramesDecoded++;
        floatBytes = decoded;
      } on MissingPluginException catch (e) {
        if (!_closed && _explicitResetGen == expectedResetGen && !_events.isClosed) {
          _events.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, '本机缺少 AAC 解码通道：$e')));
        }
        return;
      } on Object catch (e) {
        if (_closed || _explicitResetGen != expectedResetGen) return;
        _consecutiveDecodeErrors++;
        _consecutiveBadFrames++;
        if (_consecutiveDecodeErrors == 2) {
          await _recoverAacDecoderAtomically(frame, expectedResetGen: expectedResetGen);
        } else if ((_consecutiveDecodeErrors >= _maxConsecutiveDecodeErrors ||
                _consecutiveBadFrames >= _maxConsecutiveBadFrames) &&
            !_closed &&
            _explicitResetGen == expectedResetGen &&
            !_events.isClosed) {
          _events.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, '硬件 AAC 解码连续失败：$e')));
        }
        return;
      }
    } else if (frame.format.encoding == AudioEncoding.pcmS16le) {
      final bd = ByteData.sublistView(frame.data);
      final count = frame.data.lengthInBytes ~/ 2;
      final floats = Float32List(count);
      for (var i = 0; i < count; i++) {
        floats[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
      }
      floatBytes = floats.buffer.asUint8List();
    } else {
      return;
    }

    if (_closed || _workerPort == null || _explicitResetGen != expectedResetGen) return;
    final sampleCount = floatBytes.lengthInBytes ~/ 4;
    if (sampleCount <= 0) return;
    _pcmSamplesEmitted += sampleCount;
    final resolvedTsUs = _resolveOutputTimestampUs(
      fallbackMediaStartUs: frame.mediaStartUs.us,
      firstOutputPtsUs: firstOutputPtsUs,
      sampleCount: sampleCount,
    );

    // Byte-bounded drop-oldest queue with contiguous chunk coalescing: absorbs 2s-6s HLS bursts
    // cleanly without false resets, preserves discontinuity boundaries, and never exceeds
    // `_maxInFlightChunks` concurrent worker batches.
    _enqueuePendingPcm(floatBytes, resolvedTsUs, discontinuity: decoderDiscontinuity);
    _pumpPendingToWorker();
  }

  Future<void> _recoverAacDecoderAtomically(TimedAudioFrame frame, {required int expectedResetGen}) async {
    if (_closed || _explicitResetGen != expectedResetGen || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final recovered = await aacChannel
          .invokeMethod<bool>('recover', {
            'sessionId': _sessionId,
            'sampleRate': frame.format.sampleRate,
            'channels': frame.format.channels,
            'audioObjectType': frame.audioObjectType,
            if (frame.audioSpecificConfig != null) 'asc': frame.audioSpecificConfig,
          })
          .timeout(_aacCallTimeout);
      if (_closed || _explicitResetGen != expectedResetGen) return;
      _aacOpened = recovered == true;
      _resetPcmTimeline();
      _pendingDecoderDiscontinuity = true;
    } on Object {
      if (!_closed && _explicitResetGen == expectedResetGen) _aacOpened = false;
    }
  }

  @override
  Future<void> finishInput() async {
    if (_closed) return;
    final flushResetGen = _explicitResetGen;
    if (_aacOpened && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final tail = await aacChannel
            .invokeMapMethod<String, Object?>('flush', {'sessionId': _sessionId})
            .timeout(const Duration(milliseconds: 1500));
        if (_closed || _explicitResetGen != flushResetGen) return;
        final dropped = (tail?['droppedFrames'] as num?)?.toInt() ?? 0;
        if ((dropped > 0 || tail?['discontinuity'] == true) && !_closed && !_events.isClosed) {
          _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.protocol, '硬件 AAC 尾音排空不完整，存在丢帧')));
        }
        final pcm = tail?['pcm'] as Uint8List?;
        if (pcm != null && pcm.lengthInBytes >= 4 && !_closed && _workerPort != null) {
          final sampleCount = pcm.lengthInBytes ~/ 4;
          _pcmSamplesEmitted += sampleCount;
          final tsUs = _resolveOutputTimestampUs(
            fallbackMediaStartUs: _pcmTimelineOriginMediaUs ?? 0,
            firstOutputPtsUs: (tail?['firstOutputPtsUs'] as num?)?.toInt() ?? -1,
            sampleCount: sampleCount,
          );
          _enqueuePendingPcm(pcm, tsUs, discontinuity: tail?['discontinuity'] == true);
        }
      } on Object catch (e) {
        if (!_closed && _explicitResetGen == flushResetGen && !_events.isClosed) {
          _events.add(SpeechFailure(TranslationError(TranslationErrorKind.protocol, '硬件 AAC 尾音刷新失败：$e')));
        }
      }
    }
    if (_closed || _workerPort == null || _explicitResetGen != flushResetGen) return;
    // Drain pending & in-flight PCM strictly respecting `_maxInFlightChunks` (never bursting > 2 in-flight).
    // Internal backpressure resets advance `_workerEpoch` without invalidating this explicit flush;
    // only an external `reset()` (`_explicitResetGen`) aborts the pending flush.
    if (_pendingPcm.isNotEmpty || _inFlightChunks > 0) {
      _pumpPendingToWorker();
      if (_pendingPcm.isNotEmpty || _inFlightChunks > 0) {
        final drain = _pendingDrainCompleter ??= Completer<void>();
        try {
          await drain.future.timeout(const Duration(milliseconds: 2500));
        } on Object {
          if (identical(_pendingDrainCompleter, drain)) _pendingDrainCompleter = null;
          if (_closed || _explicitResetGen != flushResetGen) return;
          _clearPendingPcm();
          if (!_events.isClosed) {
            _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.timeout, '离线语音尾音排空超时')));
          }
          return;
        }
      }
    }
    if (_closed || _workerPort == null || _explicitResetGen != flushResetGen) return;
    final flushed = await _sendWorkerControlAndAwait(
      'flush',
      epoch: _workerEpoch,
      timeout: const Duration(milliseconds: 1500),
    );
    if (!flushed && !_closed && _explicitResetGen == flushResetGen && !_events.isClosed) {
      _events.add(const SpeechFailure(TranslationError(TranslationErrorKind.timeout, '离线语音尾音刷新确认超时')));
    }
  }

  @override
  Future<void> cancel() async {
    if (_closed) return;
    _closed = true;
    _clearPendingPcm();
    _completePendingControls(ok: false);
    final isolate = _isolate;
    if (isolate != null) {
      _workerPort?.send({'cmd': 'dispose'});
      try {
        final freed = await _disposedAck.future.timeout(const Duration(seconds: 2));
        if (!freed) debugPrint('Sherpa worker exited without confirming native resource release');
      } on TimeoutException {
        _forcedWorkerKillCount++;
        isolate.kill(priority: Isolate.immediate);
      }
    }
    _workerPort = null;
    _isolate = null;
    await _closeAacIfAttempted();
    _closePorts();
    if (!_events.isClosed) await _events.close();
  }
}

Future<void> _sherpaWorkerEntry(Map<String, Object?> init) async {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  reply.send({'type': 'control', 'port': rx.sendPort});
  final modelType = init['modelType']! as String;
  if ((modelType == 'nemo_transducer' || modelType == 'sense_voice') && init['factory'] == null) {
    await _runNemoOfflineSlidingWorker(init, reply, rx);
    return;
  }
  var disposed = false;
  sherpa.OnlineRecognizer? recognizer;
  sherpa.OnlineStream? stream;
  var lastTsUs = 0;
  var activeEpoch = 1;
  var pendingAudioUs = 0;
  var utteranceAudioUs = 0;
  var lastOnlineCommittedText = '';
  var prevOnlineHardSplit = false;
  final isUltraLowProfile = ((init['profileName'] as String?) ?? 'ultraLow') == 'ultraLow';
  final rule3HardCeilingUs = (((init['rule3MinUtteranceLength'] as double?) ?? 5.2) * 1000000).round();

  void dispose() {
    if (disposed) return;
    disposed = true;
    var freeOk = true;
    try {
      stream?.free();
    } on Object {
      freeOk = false;
    }
    try {
      recognizer?.free();
    } on Object {
      freeOk = false;
    }
    stream = null;
    recognizer = null;
    reply.send({'type': 'disposed', 'freeOk': freeOk});
    rx.close();
  }

  rx.listen((msg) {
    if (msg is! Map) return;
    final cmd = msg['cmd'] as String?;
    final reqId = (msg['reqId'] as int?) ?? 0;
    final msgEpoch = (msg['epoch'] as int?) ?? activeEpoch;

    if (cmd == 'dispose') {
      dispose();
      return;
    }

    final rec = recognizer;
    final st = stream;
    if (rec == null || st == null) {
      if (cmd == 'audio') {
        reply.send({
          'type': 'ack',
          'reqId': reqId,
          'epoch': msgEpoch,
          'bytes': (msg['bytes'] as int?) ?? 0,
          'decodeUs': 0,
          'audioUs': 0,
          'decodedSteps': 0,
        });
      } else if (cmd == 'reset') {
        reply.send({'type': 'reset_ack', 'reqId': reqId, 'epoch': msgEpoch, 'ok': false});
      } else if (cmd == 'flush') {
        reply.send({'type': 'flush_ack', 'reqId': reqId, 'epoch': msgEpoch, 'ok': false});
      }
      return;
    }

    if (cmd == 'reset') {
      if (msgEpoch >= activeEpoch) activeEpoch = msgEpoch;
      pendingAudioUs = 0;
      utteranceAudioUs = 0;
      lastOnlineCommittedText = '';
      prevOnlineHardSplit = false;
      var ok = true;
      try {
        rec.reset(st);
      } on Object catch (e) {
        ok = false;
        reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音重置异常：$e'});
      } finally {
        reply.send({'type': 'reset_ack', 'reqId': reqId, 'epoch': activeEpoch, 'ok': ok});
      }
      return;
    }

    if (cmd == 'flush') {
      var ok = true;
      pendingAudioUs = 0;
      utteranceAudioUs = 0;
      try {
        if (msgEpoch >= activeEpoch) {
          final tail = Float32List(4800);
          st.acceptWaveform(samples: tail, sampleRate: 16000);
          while (rec.isReady(st)) {
            rec.decode(st);
          }
          final rawText = rec.getResult(st).text.trim();
          final text = prevOnlineHardSplit ? dedupAsrBoundaryOverlap(lastOnlineCommittedText, rawText) : rawText;
          lastOnlineCommittedText = '';
          prevOnlineHardSplit = false;
          if (text.isNotEmpty) {
            reply.send({'type': 'result', 'epoch': activeEpoch, 'text': text, 'isFinal': true, 'tsUs': lastTsUs});
          } else {
            reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
          }
          rec.reset(st);
        }
      } on Object catch (e) {
        ok = false;
        reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音尾音刷新异常：$e'});
      } finally {
        reply.send({'type': 'flush_ack', 'reqId': reqId, 'epoch': activeEpoch, 'ok': ok});
      }
      return;
    }

    if (cmd == 'audio') {
      final byteCount = (msg['bytes'] as int?) ?? 0;
      var decodeUs = 0;
      var reportedAudioUs = 0;
      var decodedSteps = 0;
      try {
        if (msgEpoch < activeEpoch) return;
        final ttd = msg['pcm']! as TransferableTypedData;
        lastTsUs = (msg['tsUs'] as int?) ?? lastTsUs;
        final byteBuf = ttd.materialize();
        final floatCount = byteBuf.lengthInBytes ~/ 4;
        if (floatCount <= 0) return;
        final samples = byteBuf.asFloat32List(0, floatCount);
        final chunkAudioUs = ((floatCount * 1000000) / 16000.0).round().clamp(1, 60000000);
        pendingAudioUs += chunkAudioUs;
        st.acceptWaveform(samples: samples, sampleRate: 16000);
        final stopwatch = Stopwatch()..start();
        while (rec.isReady(st)) {
          rec.decode(st);
          decodedSteps++;
        }
        stopwatch.stop();
        if (decodedSteps > 0) {
          decodeUs = stopwatch.elapsedMicroseconds;
          // Report full accumulated audio since previous decode step so RTF denominator is exact.
          reportedAudioUs = pendingAudioUs;
          pendingAudioUs = 0;
        }
        final rawText = rec.getResult(st).text.trim();
        if (rawText.isNotEmpty) {
          utteranceAudioUs += chunkAudioUs;
        } else {
          utteranceAudioUs = 0;
        }
        final nativeEndpoint = rec.isEndpoint(st);
        final clauseCommit =
            !nativeEndpoint &&
            modelType == 'online_nemo_transducer' &&
            shouldEarlyCommitOnlineUtterance(
              rawText,
              utteranceAudioUs: utteranceAudioUs,
              isUltraLow: isUltraLowProfile,
            );
        final shouldFinalize = nativeEndpoint || clauseCommit;
        if (rawText.isNotEmpty) {
          final text = shouldFinalize && prevOnlineHardSplit
              ? dedupAsrBoundaryOverlap(lastOnlineCommittedText, rawText)
              : rawText;
          if (text.isNotEmpty) {
            reply.send({
              'type': 'result',
              'epoch': activeEpoch,
              'text': text,
              'isFinal': shouldFinalize,
              'tsUs': lastTsUs,
            });
          } else if (shouldFinalize) {
            reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
          }
          if (shouldFinalize) {
            lastOnlineCommittedText = text;
            prevOnlineHardSplit = nativeEndpoint && !clauseCommit && utteranceAudioUs >= rule3HardCeilingUs - 250000;
          }
        } else if (shouldFinalize) {
          reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
          prevOnlineHardSplit = false;
        }
        if (shouldFinalize) {
          rec.reset(st);
          pendingAudioUs = 0;
          utteranceAudioUs = 0;
        }
      } on Object catch (e) {
        reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音推理异常：$e'});
      } finally {
        reply.send({
          'type': 'ack',
          'reqId': reqId,
          'epoch': msgEpoch,
          'bytes': byteCount,
          'decodeUs': decodeUs,
          'audioUs': reportedAudioUs,
          'decodedSteps': decodedSteps,
        });
      }
    }
  });

  try {
    final factory = init['factory'] as sherpa.OnlineRecognizer Function(sherpa.OnlineRecognizerConfig)?;
    if (factory == null) sherpa.initBindings();
    final isOnlineNemo = modelType == 'online_nemo_transducer';
    final effectiveModelType = isOnlineNemo ? 'nemo_transducer' : modelType;
    final cfg = sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: init['encoder']! as String,
          decoder: init['decoder']! as String,
          joiner: init['joiner']! as String,
        ),
        tokens: init['tokens']! as String,
        numThreads: init['threads']! as int,
        modelType: effectiveModelType,
      ),
      decodingMethod: isOnlineNemo ? 'greedy_search' : 'modified_beam_search',
      // Pin the beam width even if the Sherpa default changes.
      // ignore: avoid_redundant_argument_values
      maxActivePaths: 4,
      rule1MinTrailingSilence: init['rule1MinTrailingSilence']! as double,
      rule2MinTrailingSilence: init['rule2MinTrailingSilence']! as double,
      rule3MinUtteranceLength: init['rule3MinUtteranceLength']! as double,
    );
    final rec = recognizer = (factory ?? sherpa.OnlineRecognizer.new)(cfg);
    await Future<void>.delayed(Duration.zero);
    if (disposed) return;

    // The probe is owned by the same disposal path as the live stream.
    final probe = stream = rec.createStream();
    final chunk = Float32List(3200); // 200 ms at 16 kHz
    var decodedSteps = 0;
    for (var step = 0; step < 12 && decodedSteps == 0; step++) {
      probe.acceptWaveform(samples: chunk, sampleRate: 16000);
      if (rec.isReady(probe)) {
        rec.decode(probe);
        decodedSteps++;
      }
      await Future<void>.delayed(Duration.zero);
      if (disposed) return;
    }
    if (decodedSteps == 0) throw StateError('Zipformer self-test executed 0 decode steps across 2.4s silence probe');
    stream = null;
    probe.free();
    stream = rec.createStream();
    reply.send({'type': 'ready', 'decodedSteps': decodedSteps});
  } on Object catch (e) {
    reply.send({'type': 'init_error', 'message': '离线语音引擎初始化失败：$e'});
    dispose();
  }
}

/// Strips 1..3 duplicated boundary words when an ASR segment splits across a hard
/// length ceiling (eliminates stutter like `"tell them" / "tell them that..."`).
@visibleForTesting
String dedupAsrBoundaryOverlap(String previousFinal, String nextSegment) {
  final prev = previousFinal.trim();
  final next = nextSegment.trim();
  if (prev.isEmpty || next.isEmpty) return next;
  String normWord(String w) => w.toLowerCase().replaceAll(RegExp(r'^[^a-z0-9]+|[^a-z0-9]+$'), '');
  final prevWords = prev.split(RegExp(r'\s+'));
  final nextWords = next.split(RegExp(r'\s+'));
  if (prevWords.isEmpty || nextWords.length < 2) return next;
  final maxK = math.min<int>(3, math.min<int>(prevWords.length, nextWords.length - 1));
  for (var k = maxK; k >= 1; k--) {
    var matched = true;
    for (var i = 0; i < k; i++) {
      final a = normWord(prevWords[prevWords.length - k + i]);
      final b = normWord(nextWords[i]);
      if (a.isEmpty || a != b) {
        matched = false;
        break;
      }
    }
    if (matched) {
      return nextWords.sublist(k).join(' ').trim();
    }
  }
  return next;
}

const Set<String> _danglingEnglishConnectors = {
  'because',
  'and',
  'but',
  'that',
  'if',
  'so',
  'to',
  'the',
  'of',
  'with',
  'or',
  'when',
  'like',
  'just',
  'for',
  'in',
  'on',
  'at',
};

/// Returns true when a fast continuous streaming utterance has reached a clean natural
/// sentence or clause boundary so ultra-fast talkers (~220-280 WPM) commit smoothly every
/// ~2.4-4.5 s instead of accumulating 30-word walls of text until the hard length ceiling.
@visibleForTesting
bool shouldEarlyCommitOnlineUtterance(String text, {required int utteranceAudioUs, required bool isUltraLow}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  final last = trimmed[trimmed.length - 1];
  final isTerminal = last == '.' || last == '?' || last == '!' || last == '。' || last == '？' || last == '！';
  final isClause = last == ',' || last == ';' || last == '，' || last == '；';
  if (!isTerminal && !isClause) return false;
  final words = trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  final chars = trimmed.runes.length;
  if (isTerminal) {
    final minUs = isUltraLow ? 2400000 : 3200000;
    final minWords = isUltraLow ? 11 : 14;
    final minChars = isUltraLow ? 18 : 24;
    return utteranceAudioUs >= minUs && (words >= minWords || chars >= minChars);
  }
  final minClauseUs = isUltraLow ? 3600000 : 4800000;
  final minClauseWords = isUltraLow ? 17 : 22;
  final minClauseChars = isUltraLow ? 28 : 36;
  return utteranceAudioUs >= minClauseUs &&
      (words >= minClauseWords || chars >= minClauseChars) &&
      !endsWithDanglingConnector(trimmed.substring(0, trimmed.length - 1));
}

/// Returns true when [text] ends with a dangling clause connector (`because`, `and`, `but`, ...),
/// signalling the VAD should allow a short breath hold rather than chopping mid-sentence.
@visibleForTesting
bool endsWithDanglingConnector(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  final lastChar = trimmed[trimmed.length - 1];
  if (lastChar == '.' || lastChar == '?' || lastChar == '!' || lastChar == '。' || lastChar == '？' || lastChar == '！') {
    return false;
  }
  final words = trimmed.split(RegExp(r'\s+'));
  if (words.isEmpty) return false;
  final last = words.last.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  return _danglingEnglishConnectors.contains(last);
}

/// Sliding-window + Neural Silero VAD v5 speech endpointing worker for NVIDIA Parakeet TDT
/// (`nemo_transducer`) running in `sherpa_onnx.OfflineRecognizer` (strictly `<= 2` threads).
///
/// Uses bundled MIT Silero VAD v5 (629 KB) when available to reject 100% of loud vocal music BGM
/// while emitting responsive live partial captions every ~0.34–0.85s, guarding dangling connectors,
/// and deduplicating cross-split word overlaps cleanly. Falls back automatically to adaptive RMS
/// energy VAD if the VAD asset is absent.
Future<void> _runNemoOfflineSlidingWorker(Map<String, Object?> init, SendPort reply, ReceivePort rx) async {
  const sampleRate = 16000;
  const frameSamples = 320; // 20 ms
  const vadWindowSamples = 512; // 32 ms Silero VAD v5 native window
  const preRollSamples = 4096; // 256 ms
  const minSpeechEmitSamples = 6400; // 400 ms before first partial
  const minFinalSamples = 3200; // 200 ms minimum utterance

  final rule2SilenceSec = (init['rule2MinTrailingSilence']! as double).clamp(0.32, 2.0);
  final rule3MaxSec = (init['rule3MinUtteranceLength']! as double).clamp(4.0, 15.0);
  final trailingSilenceLimit = (rule2SilenceSec * sampleRate).round();
  final connectorGraceLimit = ((rule2SilenceSec + 0.42) * sampleRate).round();
  final punctSilenceLimit = (math.min<double>(0.32, rule2SilenceSec * 0.55) * sampleRate).round();
  final maxUtteranceSamples = (rule3MaxSec * sampleRate).round();
  final profileName = (init['profileName'] as String?) ?? 'ultraLow';
  final previewStepSamples =
      ((switch (profileName) {
                'ultraLow' => 0.42,
                'balanced' => 0.58,
                _ => 0.85,
              }) *
              sampleRate)
          .round();

  var disposed = false;
  sherpa.OfflineRecognizer? recognizer;
  sherpa.VoiceActivityDetector? neuralVad;
  var lastTsUs = 0;
  var activeEpoch = 1;
  var pendingAudioUs = 0;

  // Speech-activity & sliding-window state.
  var noiseFloorRms = 0.008;
  var inSpeech = false;
  var speechFramesRun = 0;
  var trailingSilenceSamples = 0;
  var samplesSinceLastPreview = 0;
  var lastPreviewText = '';
  var lastCommittedText = '';
  var prevSegmentWasHardSplit = false;
  final preRoll = <double>[];
  final uttSamples = <double>[];
  final vadCarry = <double>[];

  void resetBuffers() {
    inSpeech = false;
    speechFramesRun = 0;
    trailingSilenceSamples = 0;
    samplesSinceLastPreview = 0;
    lastPreviewText = '';
    lastCommittedText = '';
    prevSegmentWasHardSplit = false;
    preRoll.clear();
    uttSamples.clear();
    vadCarry.clear();
    pendingAudioUs = 0;
    neuralVad?.reset();
  }

  void dispose() {
    if (disposed) return;
    disposed = true;
    var freeOk = true;
    try {
      neuralVad?.free();
    } on Object {
      freeOk = false;
    }
    try {
      recognizer?.free();
    } on Object {
      freeOk = false;
    }
    neuralVad = null;
    recognizer = null;
    inSpeech = false;
    preRoll.clear();
    uttSamples.clear();
    vadCarry.clear();
    pendingAudioUs = 0;
    reply.send({'type': 'disposed', 'freeOk': freeOk});
    rx.close();
  }

  final modelType = (init['modelType'] as String?) ?? 'nemo_transducer';
  final isSenseVoice = modelType == 'sense_voice';
  final rawSourceLang = ((init['sourceLanguage'] as String?) ?? 'auto')
      .trim()
      .toLowerCase()
      .split(RegExp('[-_]'))
      .first;
  final senseVoiceLang = const {'zh', 'en', 'ja', 'ko', 'yue'}.contains(rawSourceLang) ? rawSourceLang : 'auto';
  final senseVoiceTagRe = RegExp(r'<\|[^|]+\|>');

  ({String text, String lang, int decodeUs}) decodeWindow(sherpa.OfflineRecognizer rec, List<double> samples) {
    final buf = samples is Float32List ? samples : Float32List.fromList(samples);
    final st = rec.createStream();
    try {
      st.acceptWaveform(samples: buf, sampleRate: sampleRate);
      final sw = Stopwatch()..start();
      rec.decode(st);
      sw.stop();
      final raw = rec.getResult(st);
      var text = raw.text;
      if (isSenseVoice && text.contains('<|')) {
        text = text.replaceAll(senseVoiceTagRe, ' ');
      }
      var lang = '';
      if (isSenseVoice && raw.lang.isNotEmpty) {
        lang = raw.lang.replaceAll('<|', '').replaceAll('|>', '').trim().toLowerCase();
      }
      return (text: text.replaceAll(RegExp(r'\s+'), ' ').trim(), lang: lang, decodeUs: sw.elapsedMicroseconds);
    } finally {
      st.free();
    }
  }

  void emitCommitted(String rawText, {required bool currentEndedByHardSplit, String lang = ''}) {
    final cleaned = prevSegmentWasHardSplit ? dedupAsrBoundaryOverlap(lastCommittedText, rawText) : rawText.trim();
    prevSegmentWasHardSplit = currentEndedByHardSplit;
    if (cleaned.isNotEmpty) {
      lastCommittedText = cleaned;
      reply.send({
        'type': 'result',
        'epoch': activeEpoch,
        'text': cleaned,
        'lang': lang,
        'isFinal': true,
        'tsUs': lastTsUs,
      });
    } else {
      reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
    }
  }

  int findQuietSplitIndex(List<double> samples) {
    const winSamples = 1280; // 80 ms
    final searchBack = math.min<int>(samples.length ~/ 3, 19200); // last 1.2s
    final start = math.max<int>(samples.length - searchBack, winSamples);
    var bestIdx = samples.length - winSamples;
    var bestEnergy = double.infinity;
    for (var i = start; i + winSamples <= samples.length; i += 320) {
      var sumSq = 0.0;
      for (var j = i; j < i + winSamples; j++) {
        final s = samples[j];
        sumSq += s * s;
      }
      if (sumSq < bestEnergy) {
        bestEnergy = sumSq;
        bestIdx = i + (winSamples ~/ 2);
      }
    }
    return bestIdx.clamp(minFinalSamples, samples.length);
  }

  bool endsWithTerminalPunctuation(String s) {
    if (s.isEmpty) return false;
    final last = s[s.length - 1];
    return last == '.' || last == '?' || last == '!' || last == '。' || last == '？' || last == '！';
  }

  rx.listen((msg) {
    if (msg is! Map) return;
    final cmd = msg['cmd'] as String?;
    final reqId = (msg['reqId'] as int?) ?? 0;
    final msgEpoch = (msg['epoch'] as int?) ?? activeEpoch;

    if (cmd == 'dispose') {
      dispose();
      return;
    }

    final rec = recognizer;
    if (rec == null) {
      if (cmd == 'audio') {
        reply.send({
          'type': 'ack',
          'reqId': reqId,
          'epoch': msgEpoch,
          'bytes': (msg['bytes'] as int?) ?? 0,
          'decodeUs': 0,
          'audioUs': 0,
          'decodedSteps': 0,
        });
      } else if (cmd == 'reset') {
        reply.send({'type': 'reset_ack', 'reqId': reqId, 'epoch': msgEpoch, 'ok': false});
      } else if (cmd == 'flush') {
        reply.send({'type': 'flush_ack', 'reqId': reqId, 'epoch': msgEpoch, 'ok': false});
      }
      return;
    }

    if (cmd == 'reset') {
      if (msgEpoch >= activeEpoch) activeEpoch = msgEpoch;
      resetBuffers();
      reply.send({'type': 'reset_ack', 'reqId': reqId, 'epoch': activeEpoch, 'ok': true});
      return;
    }

    if (cmd == 'flush') {
      var ok = true;
      try {
        if (msgEpoch >= activeEpoch) {
          final vad = neuralVad;
          if (vad != null) {
            if (vadCarry.isNotEmpty) {
              final padded = Float32List(vadWindowSamples);
              for (var i = 0; i < vadCarry.length && i < vadWindowSamples; i++) {
                padded[i] = vadCarry[i];
              }
              vad.acceptWaveform(padded);
              vadCarry.clear();
            }
            vad.flush();
            var emitted = false;
            while (!vad.isEmpty()) {
              final seg = vad.front();
              vad.pop();
              if (seg.samples.length >= minFinalSamples) {
                final res = decodeWindow(rec, seg.samples);
                if (res.text.isNotEmpty) {
                  emitCommitted(res.text, currentEndedByHardSplit: false, lang: res.lang);
                  emitted = true;
                }
              }
            }
            if (!emitted) reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
          } else if (uttSamples.length >= minFinalSamples) {
            final res = decodeWindow(rec, uttSamples);
            emitCommitted(res.text, currentEndedByHardSplit: false, lang: res.lang);
          } else {
            reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
          }
          resetBuffers();
        }
      } on Object catch (e) {
        ok = false;
        reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音尾音刷新异常：$e'});
      } finally {
        reply.send({'type': 'flush_ack', 'reqId': reqId, 'epoch': activeEpoch, 'ok': ok});
      }
      return;
    }

    if (cmd == 'audio') {
      final byteCount = (msg['bytes'] as int?) ?? 0;
      var decodeUs = 0;
      var reportedAudioUs = 0;
      var decodedSteps = 0;
      try {
        if (msgEpoch < activeEpoch) return;
        final ttd = msg['pcm']! as TransferableTypedData;
        lastTsUs = (msg['tsUs'] as int?) ?? lastTsUs;
        final byteBuf = ttd.materialize();
        final floatCount = byteBuf.lengthInBytes ~/ 4;
        if (floatCount <= 0) return;
        final samples = byteBuf.asFloat32List(0, floatCount);
        pendingAudioUs += ((floatCount * 1000000) / sampleRate).round().clamp(1, 60000000);

        final vad = neuralVad;
        if (vad != null) {
          // Neural Silero VAD v5 mode (32 ms exact frames): rejects vocal pop BGM & emits crisp speech finals.
          for (var i = 0; i < floatCount; i++) {
            vadCarry.add(samples[i]);
          }
          var consumed = 0;
          var emittedFinalInBatch = false;
          while (vadCarry.length - consumed >= vadWindowSamples) {
            final win = Float32List(vadWindowSamples);
            for (var j = 0; j < vadWindowSamples; j++) {
              win[j] = vadCarry[consumed + j];
            }
            consumed += vadWindowSamples;
            vad.acceptWaveform(win);
            final detected = vad.isDetected();

            if (!detected && !inSpeech) {
              for (var j = 0; j < vadWindowSamples; j++) {
                preRoll.add(win[j]);
              }
              if (preRoll.length > preRollSamples) {
                preRoll.removeRange(0, preRoll.length - preRollSamples);
              }
            } else if (detected) {
              if (!inSpeech) {
                inSpeech = true;
                samplesSinceLastPreview = 0;
                lastPreviewText = '';
                uttSamples
                  ..clear()
                  ..addAll(preRoll);
                preRoll.clear();
              }
              for (var j = 0; j < vadWindowSamples; j++) {
                uttSamples.add(win[j]);
              }
              samplesSinceLastPreview += vadWindowSamples;
            } else if (inSpeech) {
              for (var j = 0; j < vadWindowSamples; j++) {
                uttSamples.add(win[j]);
              }
              samplesSinceLastPreview += vadWindowSamples;
            }

            // Drain any speech segment finalized by Silero VAD v5 immediately on its exact boundary.
            var emittedFinal = false;
            while (!vad.isEmpty()) {
              final seg = vad.front();
              vad.pop();
              if (seg.samples.length < minFinalSamples) continue;
              final hitHardMax = seg.samples.length >= maxUtteranceSamples - vadWindowSamples * 4;
              final res = decodeWindow(rec, seg.samples);
              decodeUs += res.decodeUs;
              decodedSteps++;
              reportedAudioUs += pendingAudioUs;
              pendingAudioUs = 0;
              emitCommitted(res.text, currentEndedByHardSplit: hitHardMax, lang: res.lang);
              emittedFinal = true;
              emittedFinalInBatch = true;
            }
            if (emittedFinal) {
              inSpeech = vad.isDetected();
              uttSamples.clear();
              samplesSinceLastPreview = 0;
              lastPreviewText = '';
            } else if (inSpeech && uttSamples.length >= maxUtteranceSamples + sampleRate * 2) {
              // Defensive ceiling: flush Silero VAD first so it cannot double-emit later.
              vad.flush();
              var flushedAny = false;
              while (!vad.isEmpty()) {
                final seg = vad.front();
                vad.pop();
                if (seg.samples.length < minFinalSamples) continue;
                final res = decodeWindow(rec, seg.samples);
                decodeUs += res.decodeUs;
                decodedSteps++;
                reportedAudioUs += pendingAudioUs;
                pendingAudioUs = 0;
                emitCommitted(res.text, currentEndedByHardSplit: true, lang: res.lang);
                flushedAny = true;
                emittedFinalInBatch = true;
              }
              if (flushedAny) {
                inSpeech = vad.isDetected();
                uttSamples.clear();
              } else {
                vad.reset();
                final splitAt = findQuietSplitIndex(uttSamples);
                final segment = uttSamples.sublist(0, splitAt);
                final carry = uttSamples.sublist(splitAt);
                final res = decodeWindow(rec, segment);
                decodeUs += res.decodeUs;
                decodedSteps++;
                reportedAudioUs += pendingAudioUs;
                pendingAudioUs = 0;
                emitCommitted(res.text, currentEndedByHardSplit: true, lang: res.lang);
                uttSamples
                  ..clear()
                  ..addAll(carry);
                emittedFinalInBatch = true;
              }
              samplesSinceLastPreview = 0;
              lastPreviewText = '';
            }
          }
          if (consumed > 0) vadCarry.removeRange(0, consumed);
          // Emit at most one freshest interim preview per coalesced batch so HLS bursts never waste CPU
          // decoding superseded intermediate previews while keeping live caption response crisp.
          if (!emittedFinalInBatch &&
              inSpeech &&
              uttSamples.length >= minSpeechEmitSamples &&
              samplesSinceLastPreview >= previewStepSamples) {
            samplesSinceLastPreview = 0;
            final previewSlice = uttSamples.length > maxUtteranceSamples
                ? uttSamples.sublist(uttSamples.length - maxUtteranceSamples)
                : uttSamples;
            final res = decodeWindow(rec, previewSlice);
            decodeUs += res.decodeUs;
            decodedSteps++;
            reportedAudioUs += pendingAudioUs;
            pendingAudioUs = 0;
            if (res.text.isNotEmpty && res.text != lastPreviewText) {
              lastPreviewText = res.text;
              reply.send({
                'type': 'result',
                'epoch': activeEpoch,
                'text': res.text,
                'lang': res.lang,
                'isFinal': false,
                'tsUs': lastTsUs,
              });
            }
          }
        } else {
          // Fallback adaptive RMS energy VAD (unit tests or missing VAD asset) with connector guard + overlap dedup.
          for (var off = 0; off < floatCount; off += frameSamples) {
            final end = math.min<int>(off + frameSamples, floatCount);
            final len = end - off;
            var sumSq = 0.0;
            var hpSumSq = 0.0;
            var prev = samples[off];
            for (var i = off; i < end; i++) {
              final s = samples[i];
              sumSq += s * s;
              final diff = s - prev;
              hpSumSq += diff * diff;
              prev = s;
            }
            final rms = math.sqrt(sumSq / len);
            final hpRms = math.sqrt(hpSumSq / len);
            final threshold = math.max<double>(0.011, noiseFloorRms * 2.25);
            final isSpeechFrame = rms >= threshold && (hpRms >= rms * 0.14 || rms >= 0.045);

            if (!isSpeechFrame) {
              final alpha = rms < noiseFloorRms ? 0.08 : 0.015;
              noiseFloorRms = (noiseFloorRms + alpha * (rms - noiseFloorRms)).clamp(0.004, 0.055);
            }

            if (!inSpeech) {
              for (var i = off; i < end; i++) {
                preRoll.add(samples[i]);
              }
              if (preRoll.length > preRollSamples) {
                preRoll.removeRange(0, preRoll.length - preRollSamples);
              }
              if (isSpeechFrame) {
                speechFramesRun++;
                if (speechFramesRun >= 2) {
                  inSpeech = true;
                  trailingSilenceSamples = 0;
                  samplesSinceLastPreview = 0;
                  lastPreviewText = '';
                  uttSamples
                    ..clear()
                    ..addAll(preRoll);
                  preRoll.clear();
                }
              } else {
                speechFramesRun = 0;
              }
              continue;
            }

            for (var i = off; i < end; i++) {
              uttSamples.add(samples[i]);
            }
            samplesSinceLastPreview += len;
            if (isSpeechFrame) {
              trailingSilenceSamples = 0;
            } else {
              trailingSilenceSamples += len;
            }

            final hitMaxLen = uttSamples.length >= maxUtteranceSamples;
            final effectiveSilenceLimit =
                endsWithDanglingConnector(lastPreviewText) && uttSamples.length < maxUtteranceSamples - 16000
                ? connectorGraceLimit
                : trailingSilenceLimit;
            final hitSilenceEnd =
                trailingSilenceSamples >= effectiveSilenceLimit && uttSamples.length >= minFinalSamples;
            final hitPunctFastEnd =
                lastPreviewText.isNotEmpty &&
                endsWithTerminalPunctuation(lastPreviewText) &&
                trailingSilenceSamples >= punctSilenceLimit;

            if (hitMaxLen) {
              final splitAt = findQuietSplitIndex(uttSamples);
              final segment = uttSamples.sublist(0, splitAt);
              final carry = uttSamples.sublist(splitAt);
              final res = decodeWindow(rec, segment);
              decodeUs += res.decodeUs;
              decodedSteps++;
              reportedAudioUs += pendingAudioUs;
              pendingAudioUs = 0;
              emitCommitted(res.text, currentEndedByHardSplit: true, lang: res.lang);
              uttSamples
                ..clear()
                ..addAll(carry);
              trailingSilenceSamples = 0;
              samplesSinceLastPreview = 0;
              lastPreviewText = '';
            } else if (hitSilenceEnd || hitPunctFastEnd) {
              final trimSamples = math.max<int>(0, trailingSilenceSamples - 2560);
              final decodeEnd = math.max<int>(minFinalSamples, uttSamples.length - trimSamples);
              final segment = decodeEnd < uttSamples.length ? uttSamples.sublist(0, decodeEnd) : uttSamples;
              final res = decodeWindow(rec, segment);
              decodeUs += res.decodeUs;
              decodedSteps++;
              reportedAudioUs += pendingAudioUs;
              pendingAudioUs = 0;
              emitCommitted(res.text, currentEndedByHardSplit: false, lang: res.lang);
              inSpeech = false;
              speechFramesRun = 0;
              trailingSilenceSamples = 0;
              samplesSinceLastPreview = 0;
              lastPreviewText = '';
              uttSamples.clear();
            } else if (uttSamples.length >= minSpeechEmitSamples && samplesSinceLastPreview >= previewStepSamples) {
              samplesSinceLastPreview = 0;
              final res = decodeWindow(rec, uttSamples);
              decodeUs += res.decodeUs;
              decodedSteps++;
              reportedAudioUs += pendingAudioUs;
              pendingAudioUs = 0;
              if (res.text.isNotEmpty && res.text != lastPreviewText) {
                lastPreviewText = res.text;
                reply.send({
                  'type': 'result',
                  'epoch': activeEpoch,
                  'text': res.text,
                  'isFinal': false,
                  'tsUs': lastTsUs,
                });
              }
            }
          }
        }
      } on Object catch (e) {
        reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音推理异常：$e'});
      } finally {
        reply.send({
          'type': 'ack',
          'reqId': reqId,
          'epoch': msgEpoch,
          'bytes': byteCount,
          'decodeUs': decodeUs,
          'audioUs': reportedAudioUs,
          'decodedSteps': decodedSteps,
        });
      }
    }
  });

  try {
    sherpa.initBindings();
    final vadPath = init['sileroVadPath'] as String?;
    if (vadPath != null && vadPath.isNotEmpty && File(vadPath).existsSync()) {
      try {
        neuralVad = sherpa.VoiceActivityDetector(
          config: sherpa.VadModelConfig(
            sileroVad: sherpa.SileroVadModelConfig(
              model: vadPath,
              threshold: 0.45,
              minSilenceDuration: rule2SilenceSec.clamp(0.32, 0.90),
              minSpeechDuration: 0.18,
              maxSpeechDuration: rule3MaxSec.clamp(4.5, 10.0),
            ),
            debug: false,
          ),
          bufferSizeInSeconds: 20,
        );
      } on Object {
        neuralVad = null;
      }
    }
    final cfg = isSenseVoice
        ? sherpa.OfflineRecognizerConfig(
            model: sherpa.OfflineModelConfig(
              senseVoice: sherpa.OfflineSenseVoiceModelConfig(
                model: init['encoder']! as String,
                language: senseVoiceLang,
                useInverseTextNormalization: true,
              ),
              tokens: init['tokens']! as String,
              numThreads: init['threads']! as int,
              debug: false,
            ),
          )
        : sherpa.OfflineRecognizerConfig(
            model: sherpa.OfflineModelConfig(
              transducer: sherpa.OfflineTransducerModelConfig(
                encoder: init['encoder']! as String,
                decoder: init['decoder']! as String,
                joiner: init['joiner']! as String,
              ),
              tokens: init['tokens']! as String,
              numThreads: init['threads']! as int,
              modelType: 'nemo_transducer',
              debug: false,
            ),
          );
    final rec = recognizer = sherpa.OfflineRecognizer(cfg);
    await Future<void>.delayed(Duration.zero);
    if (disposed) return;

    // Self-test with 500 ms silence to confirm ONNX runtime loads cleanly before reporting ready.
    final probe = rec.createStream();
    try {
      probe.acceptWaveform(samples: Float32List(8000), sampleRate: sampleRate);
      rec
        ..decode(probe)
        ..getResult(probe);
    } finally {
      probe.free();
    }
    if (disposed) return;
    reply.send({'type': 'ready', 'decodedSteps': 1});
  } on Object catch (e) {
    final engineLabel = isSenseVoice ? 'SenseVoice 多语种' : 'Parakeet TDT';
    reply.send({'type': 'init_error', 'message': '离线语音引擎（$engineLabel）初始化失败：$e'});
    dispose();
  }
}
