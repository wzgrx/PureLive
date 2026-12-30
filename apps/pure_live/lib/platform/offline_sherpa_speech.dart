import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/platform/asr_glossary_corrector.dart';
import 'package:pure_live/platform/asr_isolate_pool.dart';
import 'package:pure_live/platform/asr_text_overlap.dart';
import 'package:pure_live/platform/desktop_ffmpeg_aac_decoder.dart';
import 'package:pure_live/platform/offline_tinyasr_ffi.dart';
import 'package:pure_live/platform/offline_vad_segmenter.dart';
import 'package:pure_live/platform/peel_text_formatter.dart';
import 'package:pure_live/platform/tinylid_router.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

export 'package:pure_live/platform/asr_text_overlap.dart';

bool _isSlidingModel(String type) =>
    const {'sense_voice', 'paraformer', 'nemo_transducer', 'dolphin', 'peel_transducer', 'tinyasr_tzf'}.contains(type);

bool _isPunctuatedStreamingModel(String modelType, String modelId) {
  if (modelType == 'online_nemo_transducer') return true;
  final id = modelId.toLowerCase();
  return modelType == 'zipformer2' && id.contains('x-asr') && id.contains('punct');
}

int _samplesUs(int samples) => samples * 1000000 ~/ 16000;

/// Resolved on-disk paths of a Sherpa ASR bundle.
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
    this.bpeVocab = '',
    this.tinyLidModelPath,
  });

  /// Optional BPE vocabulary for Peel.
  final String bpeVocab;

  /// Installed language detector for automatic TinyASR routing.
  final String? tinyLidModelPath;

  /// Sherpa model architecture for this bundle.
  final String modelType;

  /// Whether this recognizer uses VAD and offline sliding windows.
  bool get isOfflineSliding => _isSlidingModel(modelType);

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

/// Runs local speech recognition in a dedicated isolate.
final class SherpaOnnxOfflineSpeechProvider implements DynamicAudioFormatSpeechProvider {
  /// Creates an offline streaming speech provider bound to [bundle].
  const new({
    required this.bundle,
    this.fallbackBundles = const [],
    this.tinyLidModelPath,
    this.sileroVadPath,
    this.punctModelPath,
    this.bundleFingerprint,
    this.modeOverride = TranslationMode.localOffline,
    this.onModelReady,
    this.configEpochProvider,
    this.recognizerFactoryOverride,
    this.startupTimeout = const Duration(seconds: 15),
    this.latencyProfileProvider,
    this.silenceGateLevelProvider,
    this.onVadStatus,
    this.onAsrDecodeTiming,
    this.onAsrWorkSample,
    this.aacChannelOverride,
  });

  /// Overrides the installed detector for automatic language routing.
  final String? tinyLidModelPath;

  /// Optional absolute path to bundled `silero_vad.onnx` (v6.3) for neural VAD endpointing.
  final String? sileroVadPath;

  /// Optional CT-Transformer model for final Chinese captions.
  final String? punctModelPath;

  /// Identifies bundle revisions installed at the same paths.
  final String? bundleFingerprint;

  /// Declared inference mode (`localOffline` by default; `cloudByok` in hybrid local-ASR + cloud-LLM mode).
  final TranslationMode modeOverride;

  /// Remaining compatible bundles, attempted sequentially after startup failure.
  final List<ZipformerBundlePaths> fallbackBundles;

  /// Read at open time because a provider may be reused by a later room.
  final int Function()? configEpochProvider;

  /// Reports the model actually loaded for memory accounting.
  final void Function(String modelId)? onModelReady;

  /// Optional isolate-safe test factory in place of native Sherpa bindings.
  final sherpa.OnlineRecognizer Function(sherpa.OnlineRecognizerConfig)? recognizerFactoryOverride;

  /// Maximum startup time per candidate, excluding cooperative cleanup.
  final Duration startupTimeout;

  /// Read once per session so the worker receives only primitive settings.
  final TranslationLatencyProfile Function()? latencyProfileProvider;

  /// Defaults to standard sensitivity when the host supplies no preference.
  final SilenceGateLevel Function()? silenceGateLevelProvider;

  /// Reports the detector actually loaded by the selected recognizer.
  final void Function({required bool active, String? fallbackReason})? onVadStatus;

  /// Duration of each chunk's Zipformer decode loop in milliseconds.
  final void Function(int decodeMs)? onAsrDecodeTiming;

  /// Windowed inference work sample (`decodeUs > 0`, `accumulatedAudioUs > 0`) using the
  /// total accumulated audio duration across all buffered chunks since the last decode step.
  final void Function(int decodeUs, int audioUs)? onAsrWorkSample;

  /// Optional test MethodChannel override for AAC decoding.
  final MethodChannel? aacChannelOverride;

  /// Verified Sherpa bundle on device storage.
  final ZipformerBundlePaths bundle;

  static const MethodChannel _defaultAacChannel = MethodChannel('pure_live/aac_pcm_decoder');

  static final Set<_SherpaSpeechSession> _activeSessions = {};
  static int _shutdownEpoch = 0;

  /// Retains one compatible native recognizer between sessions.
  static final AsrIsolatePool warmPool = AsrIsolatePool();

  /// Stops active and starting isolates before the desktop VM exits.
  static Future<void> disposeAllActive() async {
    _shutdownEpoch++;
    await Future.wait([warmPool.beginShutdown(), ..._activeSessions.toList().map((session) => session.cancel())]);
  }

  /// Count of worker kills caused by close-ack timeout (observable diagnostic).
  static int get forcedWorkerKillCount => _SherpaSpeechSession._forcedWorkerKillCount;

  @override
  String get id => ['offline', bundle.modelId].join('_');

  @override
  String get displayName => '本机离线流式语音 (${bundle.modelId})';

  @override
  TranslationMode get mode => modeOverride;

  @override
  SpeechCapabilities get capabilities => _capabilities;

  static final _capabilities = SpeechCapabilities(
    modes: const {SpeechMode.streamingAsr},
    acceptedFormats: List.unmodifiable([
      for (final channels in [2, 1])
        for (final rate in [96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350])
          AudioFormat(encoding: AudioEncoding.aac, sampleRate: rate, channels: channels),
      AudioFormat.pcm16kMono,
    ]),
    supportsInterim: true,
    supportsNativeFinal: true,
    requiresContinuousAudio: true,
    silencePolicy: SilenceHandlingPolicy.preserveSilenceContext,
  );

  @override
  bool supportsDynamicAudioFormat(AudioFormat format) => capabilities.acceptedFormats.contains(format);

  @override
  Future<ProviderHealthResult> testConnection() async {
    final paths = [
      bundle.encoder,
      if (bundle.modelType != 'tinyasr_tzf') bundle.tokens,
      if (bundle.modelType == 'peel_transducer') bundle.bpeVocab,
      if (!const {'sense_voice', 'paraformer', 'dolphin', 'tinyasr_tzf'}.contains(bundle.modelType)) ...[
        bundle.decoder,
        bundle.joiner,
      ],
    ];
    for (final path in paths) {
      final file = File(path);
      try {
        if (file.existsSync() && file.lengthSync() > 0) continue;
      } on FileSystemException {
        // A bundle may be removed between the two checks.
      }
      return ProviderHealthResult(
        ok: false,
        authenticated: true,
        latencyMs: 1,
        errorKind: TranslationErrorKind.modelUnavailable,
        message: '离线语音模型文件缺失或损坏: $path',
      );
    }
    return ProviderHealthResult(ok: true, authenticated: true, latencyMs: 1, message: '本机离线流式语音就绪 (${bundle.modelId})');
  }

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    final configEpoch = configEpochProvider?.call();
    final shutdownEpoch = _shutdownEpoch;
    final profile = latencyProfileProvider?.call() ?? TranslationLatencyProfile.ultraLow;
    final silenceGateLevel = silenceGateLevelProvider?.call() ?? SilenceGateLevel.standard;
    final candidates = [bundle, ...fallbackBundles];
    for (final (index, candidate) in candidates.indexed) {
      if (shutdownEpoch != _shutdownEpoch || (request.cancelToken?.isCancelled ?? false)) {
        throw const TranslationError(TranslationErrorKind.cancelled, 'ASR startup cancelled');
      }
      final session = _SherpaSpeechSession(
        bundle: candidate,
        sileroVadPath: sileroVadPath,
        punctModelPath: punctModelPath,
        bundleFingerprint: bundleFingerprint,
        aacChannel: aacChannelOverride ?? _defaultAacChannel,
        request: request,
        profile: profile,
        silenceGateLevel: silenceGateLevel,
        onAsrDecodeTiming: onAsrDecodeTiming,
        onAsrWorkSample: onAsrWorkSample,
      );
      _activeSessions.add(session);
      try {
        await session.start(startupTimeout, recognizerFactoryOverride, tinyLidModelPath);
      } on Object {
        if (index == candidates.length - 1 || (request.cancelToken?.isCancelled ?? false)) rethrow;
        continue;
      }
      if (shutdownEpoch != _shutdownEpoch ||
          (request.cancelToken?.isCancelled ?? false) ||
          configEpochProvider?.call() != configEpoch) {
        await session.cancel();
        throw const TranslationError(TranslationErrorKind.cancelled, 'ASR startup superseded');
      }
      onModelReady?.call(candidate.modelId);
      onVadStatus?.call(active: session.vadActive, fallbackReason: session.vadFallbackReason);
      return session;
    }
    throw StateError('Missing ASR candidate');
  }
}

final class _SherpaSpeechSession implements ResettableSpeechSession {
  new({
    required this.bundle,
    required this.aacChannel,
    required this.request,
    required this.profile,
    required this.silenceGateLevel,
    required this.onAsrDecodeTiming,
    required this.onAsrWorkSample,
    this.sileroVadPath,
    this.punctModelPath,
    this.bundleFingerprint,
  }) : _sessionId = allocateNativeAacDecoderSessionId();

  static int _forcedWorkerKillCount = 0;

  // Coalesce up to 512 ms per batch and absorb HLS bursts of up to 8.19 s at 16 kHz.
  static const int _maxInFlightChunks = 2;
  static const int _maxPendingBytes = 512 * 1024;
  static const int _maxCoalesceBytes = 32 * 1024;
  static const int _maxConsecutiveDecodeErrors = 5;
  static const int _maxConsecutiveEmptyDecodes = 30;
  static const int _maxConsecutiveBadFrames = 16;
  static const Duration _aacCallTimeout = Duration(seconds: 3);

  final int _sessionId;
  final TranslationLatencyProfile profile;
  final SilenceGateLevel silenceGateLevel;
  bool vadActive = false;
  String? vadFallbackReason;
  final void Function(int decodeMs)? onAsrDecodeTiming;
  final void Function(int decodeUs, int audioUs)? onAsrWorkSample;

  final ZipformerBundlePaths bundle;
  final String? sileroVadPath;
  final String? punctModelPath;
  final String? bundleFingerprint;
  final MethodChannel aacChannel;
  final SpeechRequest request;
  DesktopFfmpegAacDecoder? _desktopAacDecoder;

  final StreamController<SpeechEvent> _events = StreamController<SpeechEvent>.broadcast();
  RawReceivePort? _receivePort;
  RawReceivePort? _errorPort;
  WarmAsrWorkerEntry? _entry;
  bool _failed = false;
  SendPort? _workerPort;
  Isolate? _isolate;
  final _spawned = Completer<void>();
  Future<void>? _closing;
  var _disposedAck = Completer<bool>();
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
  final Queue<int> _pendingNativeAacInputPtsUs = Queue<int>();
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
    _pendingNativeAacInputPtsUs.clear();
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
      debugPrint('SherpaASR backpressure reset');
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
      final batchTsUs = _pendingPcm.first.tsUs;
      while (_pendingPcm.isNotEmpty) {
        final head = _pendingPcm.first;
        if (batch.isNotEmpty && (head.discontinuity || batchBytes + head.pcm.lengthInBytes > _maxCoalesceBytes)) {
          break;
        }
        _pendingPcm.removeFirst();
        _pendingPcmBytes = (_pendingPcmBytes - head.pcm.lengthInBytes).clamp(0, 1 << 30);
        batch.add(head.pcm);
        batchBytes += head.pcm.lengthInBytes;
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

  // Keep model identity and endpoint settings identical for new and pooled workers.
  Map<String, Object?> _workerConfig() {
    final isPunctuatedStreaming = _isPunctuatedStreamingModel(bundle.modelType, bundle.modelId);
    final (rule1, rule2) = switch (profile) {
      TranslationLatencyProfile.ultraLow => isPunctuatedStreaming ? (1.8, 0.90) : (1.5, 0.45),
      TranslationLatencyProfile.balanced => isPunctuatedStreaming ? (2.1, 1.08) : (1.9, 0.72),
      TranslationLatencyProfile.accurate => isPunctuatedStreaming ? (2.4, 1.15) : (2.4, 1.05),
    };
    return {
      'modelId': bundle.modelId,
      'modelType': bundle.modelType,
      'profileName': profile.name,
      'silenceGateLevel': silenceGateLevel.name,
      'sourceLanguage': request.resolvedAsrLanguage,
      'sileroVadPath': ?sileroVadPath,
      'punctModelPath': ?punctModelPath,
      'rule1MinTrailingSilence': rule1,
      'rule2MinTrailingSilence': rule2,
      'threads': defaultTargetPlatform == TargetPlatform.android
          ? request.maxThreads.clamp(1, 2)
          : request.maxThreads.clamp(1, (Platform.numberOfProcessors ~/ 4).clamp(2, 4)),
      'encoder': bundle.encoder,
      'decoder': bundle.decoder,
      'joiner': bundle.joiner,
      'tokens': bundle.tokens,
    };
  }

  Future<void> start(
    Duration timeout,
    sherpa.OnlineRecognizer Function(sherpa.OnlineRecognizerConfig)? factory,
    String? tinyLidModelPath,
  ) async {
    final ready = Completer<void>();
    // A fast worker may fail before Isolate.spawn returns.
    ready.future.ignore();
    var started = false;
    void cancelStartup() {
      if (!ready.isCompleted) {
        ready.completeError(const TranslationError(TranslationErrorKind.cancelled, 'ASR startup cancelled'));
      }
    }

    void failSession(String message) {
      _failed = true;
      // A failed warm probe must leave startup pending for the fresh isolate.
      if (!started && _entry != null) return _completePendingControls(ok: false);
      if (!ready.isCompleted) {
        ready.completeError(TranslationError(TranslationErrorKind.modelUnavailable, message));
      } else if (!_closed) {
        _failure(message);
      }
    }

    void onError(Object? error) => failSession('离线语音 Isolate 异常：$error');

    void onMessage(Object? msg) {
      if (msg == null) {
        if (!_disposedAck.isCompleted) _disposedAck.complete(false);
        _completePendingControls(ok: false);
        _isolate = null;
        if (!_closed) failSession('离线语音引擎意外退出');
        if (started) unawaited(cancel());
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
        if (_closed) cancelStartup();
        if (!_disposedAck.isCompleted) _disposedAck.complete(msg['freeOk'] == true);
        return;
      }
      if (kind == 'error') _failed = true;
      if (kind == 'discard_ack' || kind == 'reset_ack' || kind == 'flush_ack' || kind == 'ping_ack') {
        final ok = msg['ok'] == true && (kind != 'discard_ack' || !_failed);
        _pendingControlAcks.remove(msg['reqId'])?.complete(ok);
        if (kind == 'reset_ack') _resetLocalUtteranceState(advanceIfActive: true);
        return;
      }
      if (_closed) return;
      if (kind == 'ready') {
        if (ready.isCompleted) return;
        final steps = (msg['decodedSteps'] as int?) ?? 0;
        if (_workerPort != null && steps >= 1) {
          started = true;
          vadActive = msg['vadActive'] == true;
          vadFallbackReason = msg['vadFallbackReason'] as String?;
          debugPrint('SherpaASR ready model=${bundle.modelId} vad=$vadActive fallback=$vadFallbackReason');
          ready.complete();
        } else {
          failSession('离线语音引擎自检未执行有效推理步');
        }
        return;
      }
      if (kind == 'init_error') {
        failSession((msg['message'] as String?) ?? '离线语音引擎初始化失败');
        return;
      }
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
        _failure((msg['message'] as String?) ?? '离线语音引擎异常');
        return;
      }
      if (kind == 'endpoint_empty') {
        _resetLocalUtteranceState(advanceIfActive: true);
        return;
      }
      if (kind == 'result') {
        final raw = (msg['text'] as String? ?? '').trim();
        final text = AsrGlossaryCorrector.repairSameScriptTerms(raw, request.glossary);
        final isFinal = msg['isFinal'] == true;
        if (text.isEmpty) {
          if (isFinal) _resetLocalUtteranceState(advanceIfActive: true);
          return;
        }
        if (!isFinal && text == _lastText) return;
        _lastText = text;
        final seq = _utteranceSeq;
        final uttId = 'offline-utt-$seq';
        final tsUs = msg['tsUs'] as int? ?? 0;
        final start = MediaTimeUs(msg['startUs'] as int? ?? _utteranceStart?.us ?? tsUs);
        final end = MediaTimeUs(math.max(start.us + 1, msg['endUs'] as int? ?? tsUs));
        _utteranceStart = start;
        if (isFinal) {
          final lang = (msg['lang'] as String? ?? '').trim().toLowerCase();
          _events.add(
            SpeechFinal(
              utteranceId: uttId,
              text: text,
              startUs: start,
              endUs: end,
              detectedLanguage: _languageTag.hasMatch(lang) ? lang : _inferModelLanguage(text),
            ),
          );
          _utteranceSeq++;
          _resetLocalUtteranceState();
        } else {
          _events.add(SpeechPartial(utteranceId: uttId, revision: ++_revision, text: text, startUs: start, endUs: end));
        }
      }
    }

    final config = _workerConfig();
    if (bundle.modelType == 'tinyasr_tzf') config['tinyLidModelPath'] = tinyLidModelPath ?? bundle.tinyLidModelPath;
    if (bundle.modelType == 'peel_transducer') config['bpeVocab'] = bundle.bpeVocab;
    if (bundle.modelType == 'peel_transducer' || bundle.modelType == 'tinyasr_tzf') {
      config['hotwords'] = request.glossary.keys.take(128).toList();
    }
    try {
      final poolKey = jsonEncode([bundle.modelId, bundleFingerprint, config]);
      final warm = factory == null ? SherpaOnnxOfflineSpeechProvider.warmPool.take(poolKey) : null;
      if (warm != null) {
        _entry = warm;
        _workerPort = warm.controlPort;
        _isolate = warm.isolate;
        vadActive = warm.vadActive;
        vadFallbackReason = warm.vadFallbackReason;
        warm
          ..onMessage = onMessage
          ..onError = onError;
        final alive =
            warm.isAlive &&
            await _sendWorkerControlAndAwait('ping', epoch: 1, timeout: const Duration(milliseconds: 500));
        if (alive) {
          started = true;
          ready.complete();
          _spawned.complete();
          return;
        }
        await _disposeWorker();
        _disposedAck = Completer<bool>();
        _entry = null;
        _workerPort = null;
        _isolate = null;
        _failed = false;
      }
      // Bind the startup ports once, then transfer their handlers to the native lease.
      final rx = _receivePort = RawReceivePort(onMessage);
      final err = _errorPort = RawReceivePort(onError);
      _isolate = await Isolate.spawn(
        _sherpaWorkerEntry,
        {...config, 'factory': ?factory, 'replyPort': rx.sendPort},
        onError: err.sendPort,
        onExit: rx.sendPort,
      );
      _spawned.complete();
      if (_closed) cancelStartup();
      request.cancelToken?.addListener(cancelStartup);
      await ready.future.timeout(
        timeout,
        onTimeout: () => throw const TranslationError(TranslationErrorKind.modelUnavailable, '离线语音引擎启动超时'),
      );
      if (_closed || (request.cancelToken?.isCancelled ?? false)) {
        throw const TranslationError(TranslationErrorKind.cancelled, 'ASR startup cancelled');
      }
      if (factory == null) {
        _entry =
            WarmAsrWorkerEntry(
                key: poolKey,
                workerId: _sessionId,
                isolate: _isolate!,
                controlPort: _workerPort!,
                receivePort: ReceivePort.fromRawReceivePort(rx),
                errorPort: ReceivePort.fromRawReceivePort(err),
                vadActive: vadActive,
                vadFallbackReason: vadFallbackReason,
              )
              ..onMessage = onMessage
              ..onError = onError;
      }
    } on Object {
      _failed = true;
      if (!_spawned.isCompleted) _spawned.complete();
      await cancel();
      rethrow;
    } finally {
      request.cancelToken?.removeListener(cancelStartup);
    }
  }

  static final _languageTag = RegExp(r'^[a-z]{2,3}$');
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
    final explicit = request.resolvedAsrLanguage.trim().toLowerCase().split(RegExp('[-_]')).first;
    if (_kana.hasMatch(text)) return 'ja';
    if (_hangul.hasMatch(text)) return 'ko';
    if (RegExp(r'\p{Script=Thai}', unicode: true).hasMatch(text)) return 'th';
    if (RegExp(r'\p{Script=Cyrillic}', unicode: true).hasMatch(text)) return explicit == 'uk' ? 'uk' : 'ru';
    if (RegExp(r'\p{Script=Arabic}', unicode: true).hasMatch(text)) return 'ar';
    if (RegExp(r'\p{Script=Devanagari}', unicode: true).hasMatch(text)) return 'hi';
    final latin = _latin.allMatches(text).length;
    if (_han.allMatches(text).length > latin) return explicit == 'yue' || explicit == 'ja' ? explicit : 'zh';
    const latinLanguages = {
      'fr',
      'es',
      'de',
      'it',
      'pt',
      'nl',
      'pl',
      'sv',
      'vi',
      'id',
      'ms',
      'tl',
      'da',
      'fi',
      'hu',
      'cs',
      'sk',
      'ro',
      'hr',
      'sl',
      'et',
      'lv',
      'lt',
      'mt',
      'en',
    };
    if (latin > 0) return latinLanguages.contains(explicit) ? explicit : 'en';
    return _languageTag.hasMatch(explicit) ? explicit : 'auto';
  }

  bool get _usesNativeAac =>
      defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> _closeAacIfAttempted() async {
    final desktopDec = _desktopAacDecoder;
    _desktopAacDecoder = null;
    if (desktopDec != null) {
      await desktopDec.close();
    }
    if ((_aacOpened || _aacOpenAttempted) && _usesNativeAac) {
      _aacOpened = false;
      _aacOpenAttempted = false;
      try {
        await aacChannel.invokeMethod<Object?>('close', {'sessionId': _sessionId}).timeout(const Duration(seconds: 1));
      } on Object {
        // Ignore teardown error.
      }
    }
  }

  void _failure(String message, [TranslationErrorKind kind = TranslationErrorKind.protocol]) {
    _failed = true;
    if (!_closed) _events.add(SpeechFailure(TranslationError(kind, message)));
  }

  Future<bool> _sendWorkerControlAndAwait(
    String cmd, {
    required int epoch,
    bool poolRelease = false,
    Duration timeout = const Duration(milliseconds: 800),
  }) async {
    final port = _workerPort;
    if ((_closed && cmd != 'discard') || port == null) return false;
    final reqId = ++_reqSeq;
    final waiter = Completer<bool>();
    _pendingControlAcks[reqId] = waiter;
    port.send({'cmd': cmd, 'reqId': reqId, 'epoch': epoch, if (poolRelease) 'poolRelease': true});
    try {
      return await waiter.future.timeout(timeout);
    } on TimeoutException {
      _failed = true;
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
    if (_desktopAacDecoder != null) {
      await _desktopAacDecoder!.reset();
    }
    if (_aacOpened && _usesNativeAac) {
      try {
        await aacChannel.invokeMethod<Object?>('reset', {'sessionId': _sessionId}).timeout(_aacCallTimeout);
      } on Object {
        // Non-fatal reset.
      }
    }
    if (_closed || _workerPort == null || _explicitResetGen != myResetGen) return;
    final acked = await _sendWorkerControlAndAwait('reset', epoch: resetEpoch);
    if (!acked && !_closed && _explicitResetGen == myResetGen && !_events.isClosed) {
      _failure('离线语音重置确认超时', TranslationErrorKind.timeout);
    }
  }

  int _resolveOutputTimestampUs({
    required int fallbackMediaStartUs,
    required int firstOutputPtsUs,
    required int sampleCount,
  }) {
    // Anchor the first output to the oldest buffered input, even if its native
    // timestamp is relative to codec startup rather than the media timeline.
    final originUs = _pcmTimelineOriginMediaUs ??= fallbackMediaStartUs;
    if (_pcmEmittedSamplesSinceAnchor == 0 && firstOutputPtsUs >= 0) {
      _pcmTimelineOriginNativePtsUs = firstOutputPtsUs;
    }
    final emitted = _pcmEmittedSamplesSinceAnchor;
    _pcmEmittedSamplesSinceAnchor += sampleCount;
    final nativeOriginUs = _pcmTimelineOriginNativePtsUs;
    if (nativeOriginUs == null || firstOutputPtsUs < 0) {
      return originUs + _samplesUs(emitted);
    }
    final deltaUs = firstOutputPtsUs - nativeOriginUs;
    return deltaUs < 0 ? fallbackMediaStartUs : originUs + deltaUs;
  }

  int _takeNativeAacInputPtsUs(int fallbackUs) =>
      _pendingNativeAacInputPtsUs.isNotEmpty ? _pendingNativeAacInputPtsUs.removeFirst() : fallbackUs;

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
    var fallbackMediaStartUs = frame.mediaStartUs.us;
    var decoderDiscontinuity = false;
    if (frame.format.encoding == AudioEncoding.aac) {
      if (!_usesNativeAac) {
        _aacFramesSubmitted++;
        final decoder = _desktopAacDecoder ??= DesktopFfmpegAacDecoder(
          onPcm: (pcm, mediaTsUs) {
            if (_closed || _workerPort == null || pcm.lengthInBytes < 4) return;
            final samples = pcm.lengthInBytes ~/ 4;
            _aacFramesDecoded++;
            _pcmSamplesEmitted += samples;
            final resolvedUs = _resolveOutputTimestampUs(
              fallbackMediaStartUs: mediaTsUs,
              firstOutputPtsUs: -1,
              sampleCount: samples,
            );
            _enqueuePendingPcm(pcm, resolvedUs);
            _pumpPendingToWorker();
          },
          onError: (msg) {
            if (!_closed && !_events.isClosed) {
              _failure(msg);
            }
          },
        );
        await decoder.addFrame(frame);
        return;
      }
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
              _failure('硬件 AAC 解码所有权已失效');
            }
            return;
          }
          _aacOpened = true;
        }
        // MediaCodec may buffer several inputs before producing the first PCM.
        _pendingNativeAacInputPtsUs.addLast(frame.mediaStartUs.us);
        if (_pendingNativeAacInputPtsUs.length > 16) _pendingNativeAacInputPtsUs.removeFirst();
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
            _failure('硬件 AAC 解码通道已被新会话接管');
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
            _failure('硬件 AAC 解码持续无 PCM 输出，请切换线路或重启字幕');
          }
          return;
        }
        _consecutiveEmptyDecodes = 0;
        _consecutiveBadFrames = 0;
        _aacFramesDecoded++;
        fallbackMediaStartUs = _takeNativeAacInputPtsUs(frame.mediaStartUs.us);
        floatBytes = decoded;
      } on MissingPluginException catch (e) {
        if (!_closed && _explicitResetGen == expectedResetGen && !_events.isClosed) {
          _failure('本机缺少 AAC 解码通道：$e');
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
          _failure('硬件 AAC 解码连续失败：$e');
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
      fallbackMediaStartUs: fallbackMediaStartUs,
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
    if (_closed || _explicitResetGen != expectedResetGen || !_usesNativeAac) return;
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
    if (_desktopAacDecoder != null) {
      await _desktopAacDecoder!.finishInput();
      if (_closed || _explicitResetGen != flushResetGen) return;
    }
    if (_aacOpened && _usesNativeAac) {
      try {
        final tail = await aacChannel
            .invokeMapMethod<String, Object?>('flush', {'sessionId': _sessionId})
            .timeout(const Duration(milliseconds: 1500));
        if (_closed || _explicitResetGen != flushResetGen) return;
        final dropped = (tail?['droppedFrames'] as num?)?.toInt() ?? 0;
        if ((dropped > 0 || tail?['discontinuity'] == true) && !_closed && !_events.isClosed) {
          _failure('硬件 AAC 尾音排空不完整，存在丢帧');
        }
        final pcm = tail?['pcm'] as Uint8List?;
        if (pcm != null && pcm.lengthInBytes >= 4 && !_closed && _workerPort != null) {
          final sampleCount = pcm.lengthInBytes ~/ 4;
          _pcmSamplesEmitted += sampleCount;
          final tsUs = _resolveOutputTimestampUs(
            fallbackMediaStartUs: _takeNativeAacInputPtsUs(_pcmTimelineOriginMediaUs ?? 0),
            firstOutputPtsUs: (tail?['firstOutputPtsUs'] as num?)?.toInt() ?? -1,
            sampleCount: sampleCount,
          );
          _enqueuePendingPcm(pcm, tsUs, discontinuity: tail?['discontinuity'] == true);
        }
      } on Object catch (e) {
        if (!_closed && _explicitResetGen == flushResetGen && !_events.isClosed) {
          _failure('硬件 AAC 尾音刷新失败：$e');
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
            _failure('离线语音尾音排空超时', TranslationErrorKind.timeout);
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
      _failure('离线语音尾音刷新确认超时', TranslationErrorKind.timeout);
    }
  }

  @override
  Future<void> cancel() => _closing ??= _close().whenComplete(() {
    SherpaOnnxOfflineSpeechProvider._activeSessions.remove(this);
  });

  Future<void> _close() async {
    _closed = true;
    _clearPendingPcm();
    _completePendingControls(ok: false);
    await _spawned.future;
    final entry = _entry;
    if (entry != null && !_failed && _isolate != null) {
      await SherpaOnnxOfflineSpeechProvider.warmPool.release(
        entry,
        resetWorker: () => _sendWorkerControlAndAwait('discard', epoch: 1, poolRelease: true),
        disposeWorker: _disposeWorker,
      );
    } else {
      await _disposeWorker();
    }
    await _closeAacIfAttempted();
    await _events.close();
  }

  Future<void> _disposeWorker() async {
    final isolate = _isolate;
    if (isolate != null && (_entry?.isAlive ?? true)) {
      // An idle slot has no lease callbacks. Restore the disposal acknowledgement route.
      _entry?.onMessage = (msg) {
        if (!_disposedAck.isCompleted && (msg == null || msg is Map && msg['type'] == 'disposed')) {
          _disposedAck.complete(msg is Map && msg['freeOk'] == true);
        }
      };
      _workerPort?.send({'cmd': 'dispose'});
      try {
        final freed = await _disposedAck.future.timeout(const Duration(seconds: 2));
        if (!freed) debugPrint('Sherpa worker exited without confirming native resource release');
      } on TimeoutException {
        _forcedWorkerKillCount++;
        isolate.kill(priority: Isolate.immediate);
      }
    }
    _entry?.receivePort.close();
    _entry?.errorPort.close();
    if (_entry == null) {
      _receivePort?.close();
      _errorPort?.close();
    }
  }
}

VadTuningConfig _vadPolicy(Map<String, Object?> init) => VadPolicy.resolve(
  profile: TranslationLatencyProfile.values.byName(init['profileName']! as String),
  silenceGateLevel: SilenceGateLevel.values.byName(init['silenceGateLevel']! as String),
  effectiveAsrLanguage: init['sourceLanguage']! as String,
  modelType: init['modelType']! as String,
);

(NeuralVadBackend?, String?) _openVad(String? path, VadTuningConfig policy, {required double threshold}) {
  if (path == null || path.isEmpty || !File(path).existsSync()) return (null, 'silero_model_missing');
  try {
    final detector = sherpa.VoiceActivityDetector(
      config: sherpa.VadModelConfig(
        sileroVad: sherpa.SileroVadModelConfig(
          model: path,
          threshold: threshold,
          minSilenceDuration: policy.minSilenceDurationSec,
          minSpeechDuration: policy.minSpeechDurationSec,
          maxSpeechDuration: policy.maxSpeechDurationSec,
        ),
        debug: false,
      ),
      bufferSizeInSeconds: 20,
    );
    return (SherpaNeuralVadBackend(detector), null);
  } on Object catch (error) {
    return (null, ['silero_init_failed', error].join(': '));
  }
}

Future<void> _sherpaWorkerEntry(Map<String, Object?> init) async {
  final reply = init['replyPort']! as SendPort;
  final rx = ReceivePort();
  reply.send({'type': 'control', 'port': rx.sendPort});
  final factory = init['factory'] as sherpa.OnlineRecognizer Function(sherpa.OnlineRecognizerConfig)?;
  final modelType = init['modelType']! as String;
  final policy = _vadPolicy(init);
  final vadPath = init['sileroVadPath'] as String?;
  final encoder = init['encoder']! as String;
  final tokens = init['tokens']! as String;
  final threads = init['threads']! as int;
  var disposed = false;
  final releases = <void Function()>[];
  var activeEpoch = 1;
  int? epochMediaOriginUs;
  var fedSamplesSinceEpoch = 0;
  var streamStartSample = 0;
  var pendingAudioUs = 0;
  late VadStep Function(Float32List samples) processAudio;
  late void Function(String cmd) control;
  sherpa.OfflinePunctuation? punct;
  final overlap = AsrSplitOverlap();

  void dispose() {
    if (disposed) return;
    disposed = true;
    var freeOk = true;
    for (final free in releases.reversed) {
      try {
        free();
      } on Object {
        freeOk = false;
      }
    }
    reply.send({'type': 'disposed', 'freeOk': freeOk});
    rx.close();
  }

  String punctuate(String text) {
    final model = punct;
    if (model == null ||
        !_SherpaSpeechSession._han.hasMatch(text) ||
        _SherpaSpeechSession._kana.hasMatch(text) ||
        RegExp(r'[。？！.?!]$').hasMatch(text) ||
        RegExp(r'[^\s\p{P}]', unicode: true).allMatches(text).length < 4) {
      return text;
    }
    try {
      final result = model.addPunct(text).trim();
      if (result.isEmpty) return text;
      final strip = RegExp(r'[\s\p{P}]', unicode: true);
      if (result.replaceAll(strip, '').toLowerCase() != text.replaceAll(strip, '').toLowerCase()) {
        return text;
      }
      return result;
    } on Object {
      return text;
    }
  }

  void emit(VadStep step) {
    for (final result in step.emissions) {
      final originUs = epochMediaOriginUs!;
      final mediaEndUs = originUs + _samplesUs(fedSamplesSinceEpoch);
      final startUs = math.min(originUs + _samplesUs(result.startSample), mediaEndUs - 1);
      // Decoder flush padding is synthetic, even for a sub-millisecond final suffix.
      final endUs = math.min(mediaEndUs, startUs + math.max(1000, _samplesUs(result.sampleCount)));
      reply.send({
        'type': 'result',
        'epoch': activeEpoch,
        'text': result.isFinal ? punctuate(result.text) : result.text,
        'lang': result.lang,
        'isFinal': result.isFinal,
        'startUs': startUs,
        'endUs': endUs,
      });
    }
    if (step.endpointEmpty) {
      overlap.reset();
      reply.send({'type': 'endpoint_empty', 'epoch': activeEpoch});
    }
  }

  void handleControl(Map<Object?, Object?> msg, String cmd, int epoch) {
    // Only a warm-pool handoff may rewind the epoch for a new session.
    final accepted = epoch >= activeEpoch || (cmd == 'discard' && msg['poolRelease'] == true);
    var ok = false;
    try {
      if (accepted) {
        activeEpoch = epoch;
        control(cmd);
        ok = true;
      }
    } on Object catch (e) {
      reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音控制异常：$e'});
    } finally {
      if (accepted) {
        epochMediaOriginUs = null;
        fedSamplesSinceEpoch = streamStartSample = pendingAudioUs = 0;
        overlap.reset();
      }
      final ack = switch (cmd) {
        'discard' => 'discard_ack',
        'flush' => 'flush_ack',
        _ => 'reset_ack',
      };
      reply.send({'type': ack, 'reqId': msg['reqId'], 'epoch': activeEpoch, 'ok': ok});
    }
  }

  rx.listen((msg) {
    if (msg is! Map || disposed) return;
    final cmd = msg['cmd']! as String;
    if (cmd == 'dispose') return dispose();
    final epoch = msg['epoch']! as int;
    final reqId = msg['reqId'];
    if (cmd == 'ping') return reply.send({'type': 'ping_ack', 'reqId': reqId, 'ok': true});
    if (cmd != 'audio') return handleControl(msg, cmd, epoch);
    VadStep? step;
    var audioUs = 0;
    try {
      if (epoch < activeEpoch) return;
      final pcm = (msg['pcm']! as TransferableTypedData).materialize().asFloat32List();
      if (pcm.isEmpty) return;
      final tsUs = msg['tsUs']! as int;
      epochMediaOriginUs ??= tsUs.clamp(0, 1 << 62);
      fedSamplesSinceEpoch += pcm.length;
      step = processAudio(pcm);
      emit(step);
      if (step.decodedSteps > 0) {
        audioUs = pendingAudioUs;
        pendingAudioUs = 0;
      }
    } on Object catch (e) {
      overlap.reset();
      reply.send({'type': 'error', 'epoch': activeEpoch, 'message': '离线语音推理异常：$e'});
    } finally {
      reply.send({
        'type': 'ack',
        'reqId': reqId,
        'epoch': epoch,
        'decodeUs': step?.decodeUs ?? 0,
        'audioUs': audioUs,
        'decodedSteps': step?.decodedSteps ?? 0,
      });
    }
  });

  Future<void> runSlidingWorker() async {
    final language = resolveEffectiveAsrLanguage(configuredSourceLanguage: init['sourceLanguage']! as String);
    final peel = modelType == 'peel_transducer';
    final hotwords = init['hotwords'] as List<String>? ?? const [];
    late final sherpa.OfflineRecognizer rec;
    TinyAsrNativeModel? tinyModel;
    TinyLidRouter? router;
    late final List<String> languages;
    String? detected;
    if (modelType == 'tinyasr_tzf') {
      final api = PureLiveTinyAsrLibrary.open();
      tinyModel = TinyAsrNativeModel.load(api, encoder, threads: threads);
      releases.add(tinyModel.dispose);
      languages = tinyModel.languages;
      if (languages.isEmpty || (language != 'auto' && !languages.contains(language))) {
        throw StateError('TinyASR bundle does not support explicit language: $language');
      }
      final path = init['tinyLidModelPath'] as String?;
      if (language == 'auto' && languages.length > 1 && path != null) {
        final lid = TinyLidNativeModel.load(api, path, threads: threads);
        releases.add(lid.dispose);
        router = TinyLidRouter(
          predictor: (pcm, codes) => lid.predictSpeech(pcm, candidates: codes),
          candidates: languages,
        );
        releases.add(router.close);
      }
    } else {
      String? hotwordsPath;
      if (peel && hotwords.isNotEmpty) {
        final dir = Directory.systemTemp.createTempSync('peel-');
        releases.add(() => dir.deleteSync(recursive: true));
        hotwordsPath = await PeelTextFormatter.writeHotwordsFile(dir, hotwords);
        if (disposed) return;
      }
      final model = sherpa.OfflineModelConfig(
        tokens: tokens,
        numThreads: threads,
        debug: false,
        paraformer: sherpa.OfflineParaformerModelConfig(model: modelType == 'paraformer' ? encoder : ''),
        dolphin: sherpa.OfflineDolphinModelConfig(model: modelType == 'dolphin' ? encoder : ''),
        senseVoice: sherpa.OfflineSenseVoiceModelConfig(
          model: modelType == 'sense_voice' ? encoder : '',
          language: const {'zh', 'en', 'ja', 'ko', 'yue'}.contains(language) ? language : 'auto',
          useInverseTextNormalization: true,
        ),
        transducer: sherpa.OfflineTransducerModelConfig(
          encoder: peel || modelType == 'nemo_transducer' ? encoder : '',
          decoder: init['decoder']! as String,
          joiner: init['joiner']! as String,
        ),
        modelType: peel
            ? 'transducer'
            : modelType == 'nemo_transducer'
            ? modelType
            : '',
        modelingUnit: peel ? 'bpe' : '',
        bpeVocab: init['bpeVocab'] as String? ?? '',
      );
      rec = sherpa.OfflineRecognizer(
        sherpa.OfflineRecognizerConfig(
          model: model,
          decodingMethod: peel ? 'modified_beam_search' : 'greedy_search',
          hotwordsFile: hotwordsPath ?? '',
          hotwordsScore: 1,
        ),
      );
      releases.add(rec.free);
    }
    await Future<void>.delayed(Duration.zero);
    if (disposed) return;

    VadDecodeResult decodeWindow(Float32List samples, {bool? hardSplit, int? start}) {
      final window = hardSplit == null ? samples : overlap.window(samples, start: start);
      final buf = window is Float32List ? window : Float32List.fromList(window);
      if (tinyModel != null) {
        final sw = Stopwatch()..start();
        if (start != null) {
          final chunk = TinyLidSpeechChunk(
            pcm: buf,
            mediaStartUs: _samplesUs(start),
            durationUs: _samplesUs(buf.length),
          );
          detected = router?.addSpeech(chunk).lockedLanguage;
        }
        final targetLang = languages.contains(language)
            ? language
            : languages.contains(detected)
            ? detected!
            : languages.first;
        final text = tinyModel.decodeSegment(
          buf,
          language: targetLang,
          hotwords: hotwords,
          finalPunct: hardSplit == null,
        );
        return (text: text, lang: targetLang, decodeUs: sw.elapsedMicroseconds);
      }
      final st = rec.createStream();
      try {
        st.acceptWaveform(samples: peel ? PeelTextFormatter.padWindow(buf) : buf, sampleRate: 16000);
        final sw = Stopwatch()..start();
        rec.decode(st);
        sw.stop();
        final raw = rec.getResult(st);
        if (peel) {
          final text = PeelTextFormatter.tidy(raw.text, finalOutput: hardSplit == null);
          final result = hardSplit == null ? text : overlap.commit(text, samples, hardSplit: hardSplit, start: start);
          return (text: result, lang: 'en', decodeUs: sw.elapsedMicroseconds);
        }
        return overlap.resolve(
          raw,
          samples,
          modelType: modelType,
          decodeUs: sw.elapsedMicroseconds,
          strict: init['silenceGateLevel'] == SilenceGateLevel.strict.name,
          hardSplit: hardSplit,
          start: start,
        );
      } finally {
        st.free();
      }
    }

    decodeWindow(Float32List(8000));
    final path = init['punctModelPath'] as String?;
    if (const {'paraformer', 'dolphin'}.contains(modelType) && path != null && File(path).existsSync()) {
      try {
        punct = sherpa.OfflinePunctuation(
          config: sherpa.OfflinePunctuationConfig(
            model: sherpa.OfflinePunctuationModelConfig(ctTransformer: path, debug: false),
          ),
        );
        releases.add(punct!.free);
      } on Object {
        // Punctuation is optional. Keep recognizer output intact on load failure.
      }
    }
    final (backend, reason) = _openVad(vadPath, policy, threshold: policy.threshold);
    final vad = OfflineVadSegmenter(policy: policy, language: language, neuralVad: backend, decodeWindow: decodeWindow);
    releases.add(vad.dispose);
    processAudio = (samples) {
      pendingAudioUs += _samplesUs(samples.length);
      return vad.processAudio(samples);
    };
    control = (cmd) {
      if (cmd != 'flush') {
        router?.reset();
        detected = null;
      }
      if (cmd == 'discard') return vad.discard();
      emit(cmd == 'flush' ? vad.flush() : vad.reset());
    };
    reply.send({'type': 'ready', 'decodedSteps': 1, 'vadActive': backend != null, 'vadFallbackReason': reason});
  }

  try {
    if (factory == null) {
      sherpa.initBindings();
      if (_isSlidingModel(modelType)) return await runSlidingWorker();
    }
    final isOnlineNemo = modelType == 'online_nemo_transducer';
    final isPunctuatedStreaming = _isPunctuatedStreamingModel(modelType, init['modelId'] as String? ?? '');
    final cfg = sherpa.OnlineRecognizerConfig(
      model: sherpa.OnlineModelConfig(
        transducer: sherpa.OnlineTransducerModelConfig(
          encoder: encoder,
          decoder: init['decoder']! as String,
          joiner: init['joiner']! as String,
        ),
        tokens: tokens,
        numThreads: threads,
        modelType: isOnlineNemo ? 'nemo_transducer' : modelType,
      ),
      decodingMethod: isPunctuatedStreaming ? 'greedy_search' : 'modified_beam_search',
      maxActivePaths: isPunctuatedStreaming ? 1 : 4,
      rule1MinTrailingSilence: init['rule1MinTrailingSilence']! as double,
      rule2MinTrailingSilence: init['rule2MinTrailingSilence']! as double,
      rule3MinUtteranceLength: policy.maxSpeechDurationSec,
    );
    final rec = (factory ?? sherpa.OnlineRecognizer.new)(cfg);
    releases.add(rec.free);
    await Future<void>.delayed(Duration.zero);
    if (disposed) return;
    final probe = rec.createStream();
    releases.add(probe.free);
    final chunk = Float32List(3200);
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
    releases.removeLast()();
    var st = rec.createStream();
    var streamFinalized = false;
    // A flush replaces the stream, so release the current instance at shutdown.
    releases.add(() => st.free());
    ShadowVadSpeechGate? shadowGate;
    String? fallbackReason;
    if (isPunctuatedStreaming && factory == null) {
      final (backend, reason) = _openVad(vadPath, policy, threshold: policy.shadowThreshold);
      fallbackReason = reason;
      if (backend != null) {
        shadowGate = ShadowVadSpeechGate(vad: backend, policy: policy);
        releases.add(shadowGate.dispose);
      }
    }

    final rule3Us = (policy.maxSpeechDurationSec * 1000000).round();
    int? utteranceStartSample;
    var utteranceAudioUs = 0;
    var committedPrefixLen = 0;
    var committedPrefix = '';
    var lastOnlineCommittedText = '';
    var pendingHypothesis = false;
    var streamSamples = 0;

    void resetStream() {
      if (streamFinalized) {
        // Sherpa's reset does not reopen input after inputFinished().
        st.free();
        st = rec.createStream();
        streamFinalized = false;
      } else {
        rec.reset(st);
      }
      streamStartSample = fedSamplesSinceEpoch;
      committedPrefixLen = streamSamples = utteranceAudioUs = 0;
      committedPrefix = '';
      utteranceStartSample = null;
      pendingHypothesis = false;
    }

    String remaining(String rawText) {
      if (committedPrefixLen == 0) return dedupAsrBoundaryOverlap(lastOnlineCommittedText, rawText);
      if (committedPrefixLen <= rawText.length && rawText.startsWith(committedPrefix)) {
        return rawText.substring(committedPrefixLen).trimLeft();
      }
      if (committedPrefix.startsWith(rawText)) return '';
      // Revised punctuation or joined/split words can shift boundaries in a cumulative hypothesis:
      // walk normalized code units in rawText so partial-word edits (e.g. "work." -> "workflow")
      // never swallow the trailing suffix.
      final strip = RegExp(r'[^\p{L}\p{N}]', unicode: true);
      final targetNorm = committedPrefix.replaceAll(strip, '').toLowerCase();
      if (targetNorm.isNotEmpty) {
        final acc = StringBuffer();
        for (final match in RegExp(r'[\p{L}\p{N}]', unicode: true).allMatches(rawText)) {
          acc.write(match.group(0)!.toLowerCase());
          final cur = acc.toString();
          if (cur == targetNorm) return rawText.substring(match.end).trimLeft();
          if (!targetNorm.startsWith(cur)) break;
        }
      }
      return dedupAsrBoundaryOverlap(lastOnlineCommittedText, rawText);
    }

    VadStep decode(Float32List samples, {bool flush = false}) {
      final step = VadStep();
      st.acceptWaveform(samples: samples, sampleRate: 16000);
      if (flush) {
        streamFinalized = true;
        st.inputFinished();
      }
      final watch = Stopwatch()..start();
      while (rec.isReady(st)) {
        rec.decode(st);
        step.decodedSteps++;
      }
      step.decodeUs = watch.elapsedMicroseconds;
      final rawText = cleanAsrText(rec.getResult(st).text);
      final deltaText = remaining(rawText);
      pendingHypothesis = deltaText.isNotEmpty;
      final nativeEndpoint = flush || rec.isEndpoint(st);
      final clauseCommit =
          !nativeEndpoint &&
          isPunctuatedStreaming &&
          shouldEarlyCommitOnlineUtterance(
            deltaText,
            utteranceAudioUs: utteranceAudioUs,
            isUltraLow: init['profileName'] == 'ultraLow',
          );
      final mediaSamplesFed = fedSamplesSinceEpoch;
      if (deltaText.isNotEmpty && mediaSamplesFed > 0) {
        final start = utteranceStartSample ??= flush
            ? streamStartSample
            : math.max(streamStartSample, mediaSamplesFed - samples.length);
        final count = math.max(1, mediaSamplesFed - start);
        step.emit(
          (text: deltaText, lang: '', decodeUs: step.decodeUs),
          isFinal: nativeEndpoint || clauseCommit,
          startSample: start,
          sampleCount: count,
        );
      } else if (nativeEndpoint) {
        step.endpointEmpty = true;
      }
      if (clauseCommit) {
        // Preserve the transducer cache. Only the uncommitted suffix belongs to the next caption.
        committedPrefix = rawText;
        committedPrefixLen = rawText.length;
        lastOnlineCommittedText = deltaText;
        utteranceStartSample = streamStartSample = fedSamplesSinceEpoch;
        utteranceAudioUs = 0;
        pendingHypothesis = false;
      } else if (nativeEndpoint) {
        lastOnlineCommittedText = !flush && _samplesUs(streamSamples) >= rule3Us - 250000 ? deltaText : '';
        resetStream();
      }
      return step;
    }

    processAudio = (pcm) {
      final gate = shadowGate;
      final wasPaused = gate?.isPaused ?? false;
      final samples = gate == null ? pcm : gate.filterChunk(pcm, hasActiveHypothesis: pendingHypothesis);
      if (samples == null) {
        utteranceStartSample = null;
        utteranceAudioUs = 0;
        return VadStep();
      }
      final chunkStart = fedSamplesSinceEpoch - pcm.length;
      if (wasPaused || gate?.vad?.isDetected() == true || gate == null && pcm.any((s) => s.abs() >= 0.01)) {
        utteranceStartSample ??= chunkStart;
      }
      if (utteranceStartSample != null) utteranceAudioUs += _samplesUs(pcm.length);
      pendingAudioUs += _samplesUs(samples.length);
      streamSamples += samples.length;
      return decode(samples);
    };
    control = (cmd) {
      shadowGate?.reset();
      if (cmd == 'flush') {
        emit(decode(Float32List(12800), flush: true));
      } else {
        lastOnlineCommittedText = '';
        resetStream();
      }
    };
    reply.send({
      'type': 'ready',
      'decodedSteps': decodedSteps,
      'vadActive': shadowGate != null,
      'vadFallbackReason': fallbackReason,
    });
  } on Object catch (e) {
    reply.send({'type': 'init_error', 'message': '离线语音引擎初始化失败：$e'});
    dispose();
  }
}
