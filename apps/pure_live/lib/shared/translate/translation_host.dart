import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:pure_live/app/bootstrap.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/logic/background_playback.dart' show PictureInPicture;
import 'package:pure_live/platform/apple_speech_analyzer.dart';
import 'package:pure_live/platform/apple_translation.dart';
import 'package:pure_live/platform/cloud_aac_vad_gate.dart';
import 'package:pure_live/platform/offline_hymt_translator.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/platform/overlay_window.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/translate/desktop_companion_host_controller.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart' as helpers show exchangeCompanionPairingCode;
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';
import 'package:pure_live/shared/translate/translation_playback_clock_bridge.dart';
import 'package:pure_live/shared/translate/translation_qa_trace.dart';
import 'package:pure_live/shared/translate/translation_room_binding.dart';

export 'package:pure_live/shared/translate/translation_room_binding.dart';

/// Application-wide Riverpod host orchestrating live translation, MultiView single-lease,
/// chat/SC read-only sidecar translation, background/lock circuit breaker, real device
/// offline guardrails, and recording `.srt` post-processing.
///
/// Strictly lazy: while [preferences] has `enabled == false`, zero session controllers,
/// zero audio taps, zero subtitle listeners, and zero recorder subscriptions exist.
/// All lifecycle mutations (attach, detach, activate, teardown, prefs, foreground/background)
/// are strictly serialized via [_enqueueLifecycle] to eliminate async races.
final class TranslationHost extends ChangeNotifier with WidgetsBindingObserver {
  /// Creates a translation host bound to [store] and optional [recorder].
  new({
    required this.store,
    this.recorder,
    this.buildFlavor = TranslationBuildFlavor.pureLiveAi,
    TranslationHttpClient? httpClient,
    Directory? modelRootDir,
    OfflineTranslateBridge offlineBridge = const OfflineTranslateBridge(),
    String Function(Uri uri)? modelDownloadProxyResolver,
    this.onLiveSegmentThroughput,
    this.observeLifecycle = true,
    bool Function()? isExternalMiniWindowVisible,
    List<Listenable>? externalMiniWindowListenables,
  }) : _isExternalMiniWindowVisible =
           isExternalMiniWindowVisible ?? (() => OverlayWindow.active.value || PictureInPicture.active.value),
       _externalMiniWindowListenables = observeLifecycle
           ? externalMiniWindowListenables ?? [OverlayWindow.active, PictureInPicture.active]
           : const [],
       _injectedHttp = httpClient {
    for (final listenable in _externalMiniWindowListenables) {
      listenable.addListener(_onExternalMiniWindowChanged);
    }
    offline = TranslationOfflineController(
      modelRootDir: modelRootDir ?? Directory('${Directory.systemTemp.path}${Platform.pathSeparator}purelive_models'),
      bridge: offlineBridge,
      proxyResolver: modelDownloadProxyResolver,
      onChanged: () {
        if (_disposed) return;
        if (_prefs.enabled &&
            (_prefs.mode == TranslationMode.localOffline || _prefs.mode == TranslationMode.cloudByok) &&
            _controller != null) {
          unawaited(_enqueueLifecycle(_reconcileOfflineModelSelection));
        }
        notifyListeners();
      },
    );
    companionServer = DesktopCompanionHostController(
      offline: offline,
      onChanged: () {
        if (!_disposed) notifyListeners();
      },
      resolveOfflineText: _acquireHyMtForCompanion,
      releaseOfflineText: _releaseHyMtForCompanion,
      resolveCloudText: () => buildCloudTextTranslator(
        cloud: _cloud,
        secrets: store.translation.secrets,
        http: _http ??= _injectedHttp ?? IoTranslationHttpClient(),
      ),
      resolveCloudSpeech: () => buildCloudSpeechProvider(
        cloud: _cloud,
        secrets: store.translation.secrets,
        http: _http ??= _injectedHttp ?? IoTranslationHttpClient(),
      ),
    );
    ready = _hydrateInitialState();
    unawaited(ready);
  }

  /// Coordinator for on-device ML Kit offline language packs and runnable open-source ASR bundles.
  late final TranslationOfflineController offline;

  /// Built-in desktop Companion v1 server controller (lazy; strictly idle until started).
  late final DesktopCompanionHostController companionServer;

  Future<TextTranslator?> _acquireHyMtForCompanion() async {
    final hy = offline.resolveHyMtConfig(_prefs, 'auto');
    if (hy == null) return null;
    _transientHyMtUses++;
    var delivered = false;
    try {
      final loaded = await _hyMtEngine.ensureLoaded(hy.path, modelId: hy.modelId, threads: hy.threads);
      if (!loaded) return null;
      delivered = true;
      return _offlineText;
    } finally {
      if (!delivered) await _releaseHyMtForCompanion();
    }
  }

  Future<void> _releaseHyMtForCompanion() async {
    _transientHyMtUses = (_transientHyMtUses - 1).clamp(0, 1 << 20);
    final runtimeNeedsHyMt =
        _prefs.enabled &&
        _controller != null &&
        _prefs.mode == TranslationMode.localOffline &&
        !_isBackgrounded &&
        _boundHyMtPath != null;
    if (_transientHyMtUses == 0 && !runtimeNeedsHyMt) {
      await _hyMtEngine.unload();
    }
  }

  /// Completes once initial persisted preferences and masked secrets have hydrated.
  late final Future<void> ready;

  static const String _customFontMetaKey = 'translation.custom_font.v1';
  static const String _cloudMetaKey = 'translation.cloud.v1';
  static const String _preferredAsrMetaKey = 'translation.offline.preferred_asr.v1';
  static const String _preferredHyMtMetaKey = 'translation.offline.preferred_hymt.v1';
  static const String _hyMtEnabledMetaKey = 'translation.offline.hymt_enabled.v1';
  static const int _maxRetainedRecordingJobs = 64;

  /// Persistent app store (`store.translation` + device-local `store.translation.secrets`).
  final LiveStore store;

  /// Optional live recorder watched for `playback > recording > translation` arbitration.
  final Recorder? recorder;

  /// Distribution flavor (`standard` ships 0 ONNX; `pureLiveAi` admits local offline).
  final TranslationBuildFlavor buildFlavor;

  /// Optional callback invoked with real live-stream CDN segment download throughput.
  final void Function({
    required String site,
    required int bytes,
    required int elapsedMs,
    DateTime? downloadStartedAt,
    DateTime? downloadCompletedAt,
    int? downloadRouteEpoch,
    String? sampleKey,
  })?
  onLiveSegmentThroughput;

  /// Whether to register a [WidgetsBindingObserver] for background circuit-breaking.
  final bool observeLifecycle;
  final bool Function() _isExternalMiniWindowVisible;
  final List<Listenable> _externalMiniWindowListenables;

  final TranslationHttpClient? _injectedHttp;

  TranslationPreferences _prefs = const TranslationPreferences();
  TranslationPreferences? _appliedPrefs;
  CloudProviderSelection _cloud = const CloudProviderSelection();
  TranslationRuntimeSnapshot _snapshot = const TranslationRuntimeSnapshot();
  LiveCaptionEntry? _activeCaption;
  bool _positionEditing = false;
  String? _boundAsrModelId;
  String? _boundAsrRuntimeKey;
  String? _boundHyMtPath;
  bool _isBackgrounded = false;
  bool _appLifecycleBackgrounded = false;
  bool get _effectiveBackground => _appLifecycleBackgrounded && !_isExternalMiniWindowVisible();
  bool _audioObservationUnavailable = false;
  bool _testingConnection = false;
  String _connectionSummary = '尚未测试连接';
  String? _lastOfflineWarmUpWarning;
  String _maskedApiKey = '未配置';
  String _maskedSpeechApiKey = '未配置';
  String _companionHost = '';
  bool _companionConnected = false;
  bool _lifecycleBound = false;
  bool _disposed = false;
  int _prefsWriteEpoch = 0;
  int _cloudWriteEpoch = 0;
  int _roomAttachEpoch = 0;
  int _providerConfigEpoch = 0;
  int _runtimeEpoch = 0;
  final Queue<({Future<void> Function() run})> _lifecycleQueue = Queue();
  bool _lifecycleDraining = false;

  TranslationTimingStats _timings = TranslationTimingStats();
  int? _lastAsrDecodeMs;
  double? _lastRtf;
  DateTime? _lastRtfAt;
  Timer? _telemetryTimer;
  Timer? _guardrailTimer;
  Timer? _hwDecRetryTimer;
  final Stopwatch _sinceTelemetryUpdate = Stopwatch();
  final OfflineHyMtEngine _hyMtEngine = OfflineHyMtEngine();
  int _transientHyMtUses = 0;
  final AppleNativeTextTranslator _appleText = const AppleNativeTextTranslator();
  late final _offlineText = OnDeviceOfflineTextTranslator(bridge: offline.bridge, hyMtEngine: _hyMtEngine);
  final TranslationQaTraceRecorder _qaTrace = TranslationQaTraceRecorder();
  String? _lastTracedCaptionSig;
  final Set<String> _tracedAsrFinalIds = {};

  /// Whether embedded HY-MT is loaded and actively accelerating offline translations.
  bool get isHyMtActive => _hyMtEngine.isReady;

  bool _neuralVadActive = false;
  String? _vadFallbackNotice;
  CloudAacVadGate? _cloudVadGate;
  CloudVadAudioSource? _cloudVadSource;

  /// Whether neural Silero VAD is currently active for the running speech session.
  bool get isNeuralVadActive => _neuralVadActive;

  /// Non-null diagnostic notice when neural VAD fell back to energy detection.
  String? get vadFallbackNotice => _vadFallbackNotice;

  void _onVadStatus({required bool active, String? fallbackReason}) {
    if (_disposed) return;
    if (_neuralVadActive != active || _vadFallbackNotice != fallbackReason) {
      _neuralVadActive = active;
      _vadFallbackNotice = fallbackReason;
      notifyListeners();
    }
  }

  Future<void> _resetVad() async {
    final source = _cloudVadSource;
    _cloudVadSource = null;
    final gate = _cloudVadGate;
    _cloudVadGate = null;
    _neuralVadActive = false;
    _vadFallbackNotice = null;
    await source?.close();
    await gate?.dispose();
  }

  // Cached active provider instances to avoid spurious teardowns and support clean detach.
  TextTranslator? _activeTextTranslator;
  SpeechProvider? _activeSpeechProvider;
  String? _activeSpeechKey;
  bool _hybridLocalAsrBlockedByGuardrail = false;

  bool get _usesLocalSherpaAsr =>
      _prefs.mode == TranslationMode.localOffline || _activeSpeechProvider is SherpaOnnxOfflineSpeechProvider;

  // Lazy runtime components (all null when OFF).
  TranslationHttpClient? _http;
  IoTranslationHttpClient? _pinnedCompanionHttp;
  String _pinnedCompanionFp = '';
  MediaResourceArbiter? _arbiter;
  TranslationBudgetGuard? _sharedBudgetGuard;
  TranslationSessionController? _controller;
  StreamSubscription<TranslationRuntimeSnapshot>? _stateSub;
  StreamSubscription<LiveCaptionEntry?>? _captionSub;
  StreamSubscription<MessageTranslation>? _msgSub;
  StreamSubscription<List<RecordTask>>? _recorderSub;
  StreamSubscription<Object?>? _inputSub;
  final Set<String> _activeRecordingIds = {};

  // Room, MultiView & relay attachment state.
  TranslationRoomBinding? _attachedRoom;
  final Map<TranslationRoomBinding, Set<Object>> _roomOwnersByBinding =
      Map<TranslationRoomBinding, Set<Object>>.identity();
  String _boundCtrlRoomKey = '';
  TranslationMultiviewState? _lastMultiviewState;
  Object? _lastBoundInput;
  bool? _lastKnownLiveHwDecode;
  final Set<String> _attemptedDirectReopenKeys = {};
  final RelayAudioTapBinding _relayBinding = RelayAudioTapBinding();
  // Clock telemetry is independent of whether the room exposes an audio relay.
  final TranslationPlaybackClockBridge _playbackClockBridge = TranslationPlaybackClockBridge();
  int _roomInputGen = 0;
  int _hwDecPollSeq = 0;
  int _guardrailPollSeq = 0;

  // Recording subtitle export queue.
  RecordingSubtitleExporter? _recordingExporter;
  final Map<String, RecordingSubtitleJobState> _recordingJobs = {};
  int _activeRecordingExports = 0;

  /// Serializes all host lifecycle mutations via a synchronous-start FIFO queue
  /// so attach/detach/activate/teardown/background transitions never overlap,
  /// without chaining `Future.then` across mismatched Dart zones.
  Future<T> _enqueueLifecycle<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _lifecycleQueue.add((
      run: () async {
        try {
          final result = await action();
          if (!completer.isCompleted) completer.complete(result);
        } on Object catch (err, st) {
          if (!completer.isCompleted) completer.completeError(err, st);
        }
      },
    ));
    if (!_lifecycleDraining) {
      unawaited(_drainLifecycleQueue());
    }
    return completer.future;
  }

  Future<void> _drainLifecycleQueue() async {
    if (_lifecycleDraining) return;
    _lifecycleDraining = true;
    try {
      while (_lifecycleQueue.isNotEmpty) {
        final next = _lifecycleQueue.removeFirst();
        await next.run();
      }
    } finally {
      _lifecycleDraining = false;
      if (_lifecycleQueue.isNotEmpty) {
        unawaited(_drainLifecycleQueue());
      }
    }
  }

  String _customFontPath = '';

  /// Device-local file registered as PureLiveCustomSubtitle, or empty if unavailable.
  String get customFontPath => _customFontPath;

  /// Display name derived locally from the selected file.
  String get customFontName => path.basename(_customFontPath);

  Future<void> _loadCustomFont(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final loader = FontLoader('PureLiveCustomSubtitle')..addFont(Future.syncValue(ByteData.sublistView(bytes)));
    await loader.load();
  }

  /// Registers the selected file and saves its path only in device metadata.
  Future<void> importCustomFontFile(String filePath) async {
    await ready;
    await _enqueueLifecycle(() async {
      if (_disposed) return;
      final absolute = File(filePath).absolute.path;
      await _loadCustomFont(absolute);
      if (_disposed) return;
      await store.meta.set(_customFontMetaKey, absolute);
      _customFontPath = absolute;
      if (!_disposed) notifyListeners();
    });
  }

  /// Forgets the local selection without deleting the user's font.
  Future<void> clearCustomFont() async {
    await ready;
    await _enqueueLifecycle(() async {
      if (_disposed) return;
      await store.meta.set(_customFontMetaKey, null);
      _customFontPath = '';
      if (!_disposed) notifyListeners();
    });
  }

  /// Current portable translation preferences (default OFF).
  TranslationPreferences get preferences => _prefs;

  /// Whether live media streams should prefer an observable loopback relay
  /// so direct-route platforms (Bilibili, Douyin, Huya, Douyu) expose audio for ASR.
  bool get needsObservableRelay =>
      _prefs.enabled && !_isBackgrounded && _prefs.inputSource != TranslationInputSource.existingSubtitleOnly;

  /// Whether the current direct stream cannot be converted to an observable relay
  /// (e.g. unsupported protocol or direct even after bounded single-attempt reopen).
  bool get audioObservationUnavailable => _audioObservationUnavailable;

  /// Non-secret cloud provider preset and model selection.
  CloudProviderSelection get cloudSelection => _cloud;

  /// Current runtime snapshot.
  TranslationRuntimeSnapshot get snapshot => _snapshot;

  /// Current active on-screen caption (null when OFF or cleared).
  LiveCaptionEntry? get activeCaption => _prefs.enabled ? _activeCaption : null;

  /// Injects an active caption snapshot in tests without starting native ASR.
  @visibleForTesting
  void debugSetActiveCaptionForTest(LiveCaptionEntry? caption) {
    _activeCaption = caption;
    if (!_disposed) notifyListeners();
  }

  /// Whether caption position drag-edit mode is active.
  bool get positionEditing => _positionEditing;

  /// Whether a `testConnection()` probe is running.
  bool get testingConnection => _testingConnection;

  /// Latest human-readable connection test result.
  String get connectionSummary => _connectionSummary;

  /// Latest non-fatal warning from background offline ML Kit warm-up, if any.
  String? get offlineWarmUpWarning => _lastOfflineWarmUpWarning;

  /// UI-safe masked preview of the configured text provider API key.
  String get maskedApiKey => _maskedApiKey;

  /// UI-safe masked preview of the active speech provider API key.
  String get maskedSpeechApiKey => _maskedSpeechApiKey;

  /// Configured LAN Companion host URL (device-local).
  String get companionHost => _companionHost;

  /// Whether the LAN Companion host passed its latest health probe.
  bool get companionConnected => _companionConnected;

  /// Whether the live session controller is currently allocated (strictly false while OFF).
  bool get isRuntimeActive => _controller != null;

  /// Room retained until its last owner detaches.
  TranslationRoomBinding? get attachedRoom => _attachedRoom;

  /// Generation of the current room attachment.
  int get roomAttachEpoch => _roomAttachEpoch;

  /// Generation of the current provider configuration.
  int get providerConfigEpoch => _providerConfigEpoch;

  /// Whether the active translation session has a valid live playback clock.
  bool get isPlaybackClockSynced => _controller?.hasLivePlaybackClock ?? false;

  /// Whether the attached room currently has a live observable media relay attached.
  bool get hasObservableAudioInput => _attachedRoom?.translationMediaInput is ObservableMediaInput;

  /// Rolling live translation latency (TTFT, total ms) and 0 ms cache/fast-path metrics.
  TranslationLatencyMetrics get latencyMetrics => _controller?.latencyMetrics ?? const TranslationLatencyMetrics();

  /// Most recent successful translation, including quick translations while idle.
  int? get lastTranslateLatencyMs => _timings.lastTranslateLatencyMs;

  /// Exponentially weighted translation latency in milliseconds.
  int? get avgTranslateLatencyMs => _timings.avgTranslateLatencyMs;

  /// Time spent decoding the latest offline speech chunk.
  int? get lastAsrDecodeMs => _lastAsrDecodeMs;

  /// Most recent measured ASR real-time factor (`decodeUs / audioUs`).
  double? get lastAsrRtf => _lastRtf;

  /// Number of translations served synchronously.
  int get fastPathHitCount => _timings.fastPathHitCount;

  /// Total completed translation samples.
  int get totalTranslatedCount => _timings.totalTranslatedCount;

  /// Percentage of completed translations that bypassed inference.
  int get fastPathHitRatePercent =>
      totalTranslatedCount == 0 ? 0 : (100 * fastPathHitCount / totalTranslatedCount).round().clamp(0, 100);

  /// Compact translation latency, preserving a real zero-millisecond hit.
  String get activeLatencyBadgeText => lastTranslateLatencyMs == null ? '待机' : '${lastTranslateLatencyMs}ms';

  void _scheduleTelemetryUpdate() {
    if (_disposed || _telemetryTimer != null) return;
    final delay = _sinceTelemetryUpdate.isRunning
        ? const Duration(milliseconds: 250) - _sinceTelemetryUpdate.elapsed
        : Duration.zero;
    _telemetryTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      _telemetryTimer = null;
      if (_disposed) return;
      _sinceTelemetryUpdate
        ..reset()
        ..start();
      notifyListeners();
    });
  }

  void _recordAsrDecode(int decodeMs) {
    if (_disposed || !_prefs.enabled || !_usesLocalSherpaAsr) return;
    _lastAsrDecodeMs = decodeMs;
    if (_prefs.showLatencyHud) _scheduleTelemetryUpdate();
  }

  void _recordAsrWorkSample(int decodeUs, int audioUs) {
    if (_disposed || !_prefs.enabled || !_usesLocalSherpaAsr) return;
    if (decodeUs <= 0 || audioUs <= 0) return;
    _lastRtf = decodeUs / audioUs;
    _lastRtfAt = DateTime.now();
    final ctrl = _controller;
    if (ctrl != null && _prefs.mode == TranslationMode.localOffline) {
      unawaited(ctrl.reportOfflineTelemetry(inferenceDurationUs: decodeUs, audioDurationUs: audioUs));
    } else if (_prefs.mode == TranslationMode.cloudByok && _lastRtf! > OfflineGuardrailSpec.maxSustainedRtf) {
      unawaited(_pollDeviceGuardrails());
    }
  }

  /// Committed transcript entries for the current room.
  List<LiveCaptionEntry> get transcriptEntries {
    _syncCanonicalRoomKeyIfChanged();
    final ctrl = _controller;
    final room = _attachedRoom;
    if (ctrl == null || room == null) return const [];
    return ctrl.transcriptStore.entriesFor(room.room.identityKey);
  }

  /// Committed transcript entries for a specific [roomKey].
  List<LiveCaptionEntry> transcriptEntriesFor(String roomKey) {
    _syncCanonicalRoomKeyIfChanged();
    final ctrl = _controller;
    if (ctrl == null || roomKey.isEmpty) return const [];
    return ctrl.transcriptStore.entriesFor(roomKey);
  }

  /// Active room key, if attached.
  String get activeRoomKey => _attachedRoom?.room.identityKey ?? '';

  /// Active room platform ID, if attached.
  String get activeRoomPlatform => _attachedRoom?.room.platform ?? '';

  /// Returns an HTTP client honoring peer-certificate SHA-256 pinning for LAN Companion,
  /// or `null` once this host is disposed (preventing post-dispose socket/client leaks).
  TranslationHttpClient? _httpForCompanion(String tlsFingerprint) {
    if (_disposed) return null;
    if (_injectedHttp != null) return _injectedHttp;
    final fp = normalizeTlsFingerprint(tlsFingerprint);
    if (fp.isEmpty) return _http ??= IoTranslationHttpClient();
    if (_pinnedCompanionHttp != null && _pinnedCompanionFp == fp) return _pinnedCompanionHttp!;
    _pinnedCompanionHttp?.close();
    final pinned = IoTranslationHttpClient(expectedTlsFingerprint: fp);
    _pinnedCompanionHttp = pinned;
    _pinnedCompanionFp = fp;
    return pinned;
  }

  String _asrLanguageFor(TranslationPreferences prefs) => resolveEffectiveAsrLanguage(
    configuredSourceLanguage: prefs.sourceLanguage,
    platformId: _attachedRoom?.room.platform ?? '',
    roomTitle: _attachedRoom?.room.title ?? '',
  );

  /// ASR hint for the current room, independent of text translation preferences.
  String get activeEffectiveAsrLanguage => _asrLanguageFor(_prefs);

  /// Whether the current configuration selects local speech recognition.
  @visibleForTesting
  bool get usesLocalAsr => _useLocalAsr(_prefs.mode);

  bool _useLocalAsr(TranslationMode mode) =>
      mode == TranslationMode.localOffline ||
      (mode == TranslationMode.cloudByok &&
          !_cloud.hasDecoupledSpeechProvider &&
          buildFlavor == TranslationBuildFlavor.pureLiveAi &&
          !_hybridLocalAsrBlockedByGuardrail &&
          _cloud.realtimeWsUrl.isEmpty &&
          (_cloud.useDeepL ||
              _cloud.textPreset == OpenAiProviderPreset.llamaServer ||
              _cloud.textPreset == OpenAiProviderPreset.ollama ||
              _cloud.textPreset == OpenAiProviderPreset.deepseek ||
              _cloud.textPreset == OpenAiProviderPreset.opencodeGo ||
              _cloud.textPreset == OpenAiProviderPreset.opencodeGoFast ||
              _cloud.textPreset == OpenAiProviderPreset.qwen ||
              _cloud.textPreset == OpenAiProviderPreset.gemini));

  String? _desiredAsrKey(TranslationPreferences prefs) {
    if (!_useLocalAsr(prefs.mode)) return null;
    final language = _asrLanguageFor(prefs);
    return offline.activeAsrRuntimeKey(
      selected: offline.resolveInstalledAsrBundle(sourceLanguage: language),
      effectiveAsrLanguage: language,
    );
  }

  /// Evaluates ASR candidate & HY-MT path drift strictly inside the serialized
  /// FIFO lifecycle queue so rapid `A -> B -> A` switches never lose updates.
  Future<void> _reconcileOfflineModelSelection() async {
    if (_disposed || !_prefs.enabled || _controller == null) return;
    if (_prefs.mode != TranslationMode.localOffline && _prefs.mode != TranslationMode.cloudByok) return;
    final desiredAsrKey = _desiredAsrKey(_prefs);
    final desiredHyMtPath = _prefs.mode == TranslationMode.localOffline
        ? offline.resolveInstalledHyMtModelPath()
        : null;
    if (desiredAsrKey != _boundAsrRuntimeKey || desiredHyMtPath != _boundHyMtPath) {
      _attemptedDirectReopenKeys.clear();
      _audioObservationUnavailable = false;
      await _configureActiveProviders();
      await _coordinateAudioReadiness();
    }
  }

  /// Syncs canonical room identity key in place when `getRoomDetail()` resolves
  /// a video ID or short room ID into a canonical channel/room ID after attach.
  void _syncCanonicalRoomKeyIfChanged() {
    final ctrl = _controller;
    final room = _attachedRoom;
    if (_disposed || ctrl == null || room == null || _boundCtrlRoomKey.isEmpty) return;
    final currentKey = room.room.identityKey;
    if (currentKey.isEmpty || currentKey == _boundCtrlRoomKey) return;
    _boundCtrlRoomKey = currentKey;
    ctrl.syncCanonicalRoomKey(roomKey: currentKey, roomTitle: room.room.title, streamerName: room.room.nick);
  }

  /// Pins a specific installed offline ASR model (`''` restores automatic selection).
  /// Strictly serialized via [_enqueueLifecycle] so rapid switches persist and bind in order.
  Future<void> setPreferredAsrModelId(String modelId) {
    final clean = modelId.trim();
    return _enqueueLifecycle(() async {
      if (_disposed) return;
      await store.meta.set(_preferredAsrMetaKey, clean.isEmpty ? null : clean);
      if (_disposed) return;
      offline.setPreferredAsrModelId(clean);
      await _reconcileOfflineModelSelection();
    });
  }

  /// Persists a device-local HY-MT pin and rebinds the active model.
  Future<void> setPreferredHyMtModelId(String modelId) => _enqueueLifecycle(() async {
    final clean = modelId.trim();
    if (_disposed || clean == offline.preferredHyMtModelId) return;
    await store.meta.set(_preferredHyMtMetaKey, clean.isEmpty ? null : clean);
    if (_disposed) return;
    _hyMtEngine.resetCache();
    OnDeviceOfflineTextTranslator.clearCache();
    _clearDanmakuTranslationCache();
    offline.setPreferredHyMtModelId(clean);
    await _reconcileOfflineModelSelection();
  });

  /// Enables or disables embedded HY-MT without deleting installed models.
  /// Strictly serialized via [_enqueueLifecycle] so rapid toggles persist and bind in order.
  Future<void> setHyMtEnabled({required bool enabled}) => _enqueueLifecycle(() async {
    if (_disposed) return;
    await store.meta.set(_hyMtEnabledMetaKey, enabled ? 'true' : 'false');
    if (_disposed) return;
    if (!enabled) {
      OnDeviceOfflineTextTranslator.clearCache();
      _clearDanmakuTranslationCache();
    }
    offline.setHyMtEnabled(enabled: enabled);
    await _reconcileOfflineModelSelection();
  });

  /// Latest recording subtitle job state for [recordingId].
  RecordingSubtitleJobState? recordingJobFor(String recordingId) => _recordingJobs[recordingId];

  /// Active guardrail banner, if any.
  GuardBannerModel? get activeGuardBanner => deriveTranslationGuardBanner(_snapshot, enabled: _prefs.enabled);

  Future<void> _hydrateInitialState() async {
    final pEpoch = _prefsWriteEpoch;
    final cEpoch = _cloudWriteEpoch;
    final TranslationPreferences loaded;
    final String? rawCloud;
    try {
      loaded = await store.translation.load();
      rawCloud = await store.meta.get(_cloudMetaKey);
    } on Object {
      return;
    }
    if (_disposed) return;
    if (_prefsWriteEpoch == pEpoch) {
      _prefs = buildFlavor == TranslationBuildFlavor.standard && loaded.mode == TranslationMode.localOffline
          ? loaded.copyWith(mode: TranslationMode.cloudByok, enabled: false)
          : loaded;
    }
    if (_cloudWriteEpoch == cEpoch && rawCloud != null && rawCloud.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawCloud);
        if (decoded is Map<String, Object?>) _cloud = CloudProviderSelection.fromJson(decoded);
      } on Object {
        // Ignore malformed local metadata.
      }
    }
    try {
      final prefAsr = await store.meta.get(_preferredAsrMetaKey);
      final prefHyMt = await store.meta.get(_preferredHyMtMetaKey);
      final hyMtRaw = await store.meta.get(_hyMtEnabledMetaKey);
      if (!_disposed) {
        offline.hydrateLocalOverrides(
          preferredAsrModelId: prefAsr ?? '',
          preferredHyMtModelId: prefHyMt ?? '',
          hyMtEnabled: hyMtRaw != 'false',
        );
      }
    } on Object {
      // Ignore unavailable local model override metadata.
    }
    try {
      final filePath = await store.meta.get(_customFontMetaKey);
      if (filePath != null && filePath.isNotEmpty && !_disposed) {
        await _loadCustomFont(filePath);
        _customFontPath = filePath;
      }
    } on Object {
      // A moved or unreadable font must not prevent translation startup.
    }
    if (_disposed) return;
    await _refreshMaskedSecrets();
    if (_prefs.enabled && !_disposed) {
      unawaited(offline.refresh());
      await _enqueueLifecycle(_activateRuntime);
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _refreshMaskedSecrets() async {
    final secrets = store.translation.secrets;
    final cloud = _cloud;
    final key = await secrets.readApiKey(cloud.textProviderKey);
    final speechKey = cloud.hasDecoupledSpeechProvider
        ? await secrets.readApiKey(speechSecretKey(cloud, secrets))
        : key;
    final comp = await secrets.readCompanionCredentials();
    if (cloud != _cloud) return;
    _maskedApiKey = (key == null || key.isEmpty) ? '未配置' : secrets.maskSecret(key);
    _maskedSpeechApiKey = (speechKey == null || speechKey.isEmpty) ? '未配置' : secrets.maskSecret(speechKey);
    _companionHost = comp?.host ?? '';
  }

  /// Estimated cloud spend for today (in cents).
  int get estimatedDailyCostCents => _sharedBudgetGuard?.dailyCostCents.round() ?? 0;

  /// Estimated cloud spend for the current live session (in cents).
  int get estimatedSessionCostCents => _sharedBudgetGuard?.sessionCostCents.round() ?? 0;

  // Flying danmaku shares the regular chat channel without changing the saved chat switch.
  static TranslationPreferences _sessionPreferences(TranslationPreferences prefs) =>
      prefs.danmakuDisplayMode != TranslationDisplayMode.sourceOnly && !prefs.translateVisibleChat
      ? prefs.copyWith(translateVisibleChat: true)
      : prefs;

  /// Persists [next] preferences and refreshes active translation providers ONLY when needed.
  Future<void> updatePreferences(TranslationPreferences next) async {
    final slangChanged =
        next.builtInSlangEnabled != _prefs.builtInSlangEnabled ||
        !listEquals(next.enabledSlangPacks, _prefs.enabledSlangPacks);
    if (next.glossaryRevision != _prefs.glossaryRevision ||
        slangChanged ||
        next.targetLanguage != _prefs.targetLanguage ||
        next.sourceLanguage != _prefs.sourceLanguage ||
        next.mode != _prefs.mode) {
      _clearDanmakuTranslationCache();
    }
    if (next.glossaryRevision != _prefs.glossaryRevision || slangChanged) {
      OnDeviceOfflineTextTranslator.clearCache();
    }
    final writeEpoch = ++_prefsWriteEpoch;
    final sanitized = buildFlavor == TranslationBuildFlavor.standard && next.mode == TranslationMode.localOffline
        ? next.copyWith(mode: TranslationMode.cloudByok)
        : next;
    _prefs = sanitized;
    await store.translation.save(sanitized);
    if (_disposed || writeEpoch != _prefsWriteEpoch) return;
    await _enqueueLifecycle(() async {
      if (_disposed || writeEpoch != _prefsWriteEpoch) return;
      final applied = _appliedPrefs;
      if (!sanitized.enabled) {
        _positionEditing = false;
        _appliedPrefs = null;
        await _teardownLiveRuntime();
        _appliedPrefs = sanitized;
      } else {
        final ctrl = _controller;
        if (ctrl == null) {
          _appliedPrefs = null;
          await _activateRuntime();
          if (_disposed || writeEpoch != _prefsWriteEpoch) return;
        } else {
          final needsProviderReconfig =
              applied == null ||
              applied.mode != sanitized.mode ||
              applied.sourceLanguage != sanitized.sourceLanguage ||
              applied.targetLanguage != sanitized.targetLanguage ||
              applied.inputSource != sanitized.inputSource ||
              applied.silenceGateLevel != sanitized.silenceGateLevel ||
              applied.latencyProfile != sanitized.latencyProfile ||
              _desiredAsrKey(sanitized) != _boundAsrRuntimeKey;
          if (applied == null || applied.mode != sanitized.mode || applied.latencyProfile != sanitized.latencyProfile) {
            _lastAsrDecodeMs = null;
            _lastRtf = null;
          }
          // Invalidate `_appliedPrefs` BEFORE `ctrl.updatePreferences(sanitized)` whenever provider
          // reconfiguration is needed so a superseding A->B->A update never skips `_configureActiveProviders`.
          if (needsProviderReconfig) {
            _appliedPrefs = null;
          }
          await ctrl.updatePreferences(_sessionPreferences(sanitized), deferReconcile: needsProviderReconfig);
          if (_disposed || writeEpoch != _prefsWriteEpoch) return;
          if (needsProviderReconfig) {
            await _configureActiveProviders(prefsOverride: sanitized);
            if (_disposed || writeEpoch != _prefsWriteEpoch) return;
          }
          final nextCtrlKey = _danmakuConfigKeyOf(sanitized);
          if (_ctrlDanmakuConfigKey != nextCtrlKey) {
            _ctrlDanmakuConfigKey = nextCtrlKey;
            _clearDanmakuTranslationCache();
          }
          _syncGuardrailTimer();
        }
        _appliedPrefs = sanitized;
        await _coordinateAudioReadiness();
      }
      if (!_disposed) notifyListeners();
    });
  }

  /// Toggles the master real-time translation switch.
  Future<void> setEnabled({required bool enabled}) => updatePreferences(_prefs.copyWith(enabled: enabled));

  /// Toggles caption drag-position edit mode.
  void setPositionEditing({required bool editing}) {
    if (_positionEditing == editing) return;
    _positionEditing = editing && _prefs.enabled;
    notifyListeners();
  }

  /// Saves a normalized caption anchor for [layoutKey].
  Future<void> saveCaptionAnchor(String layoutKey, Offset anchor) {
    final next = Map<String, CaptionAnchor>.of(_prefs.captionAnchors);
    next[layoutKey] = CaptionAnchor(anchorX: anchor.dx, anchorY: anchor.dy).clamped();
    return updatePreferences(_prefs.copyWith(captionAnchors: next));
  }

  /// Reads the saved anchor for [layoutKey], defaulting to centered bottom `(0.5, 1)`.
  Offset captionAnchorFor(String layoutKey) {
    final saved = _prefs.captionAnchors[layoutKey];
    return saved == null ? const Offset(0.5, 1) : Offset(saved.anchorX, saved.anchorY);
  }

  /// Adjusts active subtitle or speech offset by [deltaMs] clamped to `[-3000, +3000]`.
  Future<void> adjustOffsetMs(int deltaMs) => updatePreferences(
    _prefs.inputSource == TranslationInputSource.speechOnly
        ? _prefs.copyWith(speechOffsetMs: (_prefs.speechOffsetMs + deltaMs).clamp(-3000, 3000))
        : _prefs.copyWith(subtitleOffsetMs: (_prefs.subtitleOffsetMs + deltaMs).clamp(-3000, 3000)),
  );

  /// Resets the active time offset domain to `0 ms`.
  Future<void> resetOffset() => updatePreferences(
    _prefs.inputSource == TranslationInputSource.speechOnly
        ? _prefs.copyWith(speechOffsetMs: 0)
        : _prefs.copyWith(subtitleOffsetMs: 0),
  );

  /// Saves cloud provider preset/model and device-local API key / custom endpoint.
  Future<void> saveCloudConfig({
    required CloudProviderSelection selection,
    String? apiKey,
    String? customEndpoint,
    String? speechApiKey,
    String? speechCustomEndpoint,
  }) async {
    final savedEpoch = ++_cloudWriteEpoch;
    _cloud = selection;
    _clearDanmakuTranslationCache();
    await store.meta.set(_cloudMetaKey, jsonEncode(selection.toJson()));
    final secrets = store.translation.secrets;
    if (apiKey != null) await secrets.writeApiKey(selection.textProviderKey, apiKey);
    if (customEndpoint != null) {
      await secrets.writeCustomEndpoint(selection.textProviderKey, customEndpoint);
    }
    if (selection.hasDecoupledSpeechProvider) {
      final key = speechSecretKey(selection, secrets);
      if (speechApiKey != null) await secrets.writeApiKey(key, speechApiKey);
      if (speechCustomEndpoint != null) await secrets.writeCustomEndpoint(key, speechCustomEndpoint);
    }
    await _refreshMaskedSecrets();
    if (_prefs.enabled && _controller != null) {
      await _enqueueLifecycle(() async {
        await _configureActiveProviders();
        if (!_disposed && savedEpoch == _cloudWriteEpoch) {
          _clearDanmakuTranslationCache();
        }
      });
    }
    if (!_disposed) notifyListeners();
  }

  /// Probes unsaved Companion settings.
  Future<ProviderHealthResult> probeCompanionConfig({
    required String host,
    required String token,
    String tlsFingerprint = '',
  }) => probeCompanionCredentials(
    host: host,
    token: token,
    tlsFingerprint: tlsFingerprint,
    resolveHttp: _httpForCompanion,
  );

  /// Returns candidate credentials for probing before saving.
  Future<({String token, String tlsFingerprint})> exchangeCompanionPairingCode({
    required String host,
    required String pairingCode,
    String tlsFingerprint = '',
  }) => helpers.exchangeCompanionPairingCode(
    host: host,
    pairingCode: pairingCode,
    tlsFingerprint: tlsFingerprint,
    resolveHttp: _httpForCompanion,
  );

  /// Saves device-local LAN Companion host, pairing token, and optional TLS fingerprint.
  Future<void> saveCompanionConfig({required String host, required String token, String tlsFingerprint = ''}) async {
    await store.translation.secrets.writeCompanionCredentials(host: host, token: token, tlsFingerprint: tlsFingerprint);
    await _refreshMaskedSecrets();
    if (_prefs.enabled && _controller != null) {
      await _enqueueLifecycle(_configureActiveProviders);
    }
    if (!_disposed) notifyListeners();
  }

  /// Runs a real one-click health & latency probe against the configured provider.
  Future<ProviderHealthResult> testConnection() async {
    if (_disposed) {
      return const ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: '翻译宿主已释放');
    }
    _testingConnection = true;
    _connectionSummary = '正在测速与校验凭据…';
    notifyListeners();
    var acquiredTransientHyMt = false;
    try {
      final ProviderHealthResult res;
      if (_prefs.mode == TranslationMode.localOffline) {
        await offline.refresh();
        if (_disposed) {
          return const ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: '翻译宿主已释放');
        }
        final hy = offline.resolveHyMtConfig(_prefs, activeEffectiveAsrLanguage);
        if (hy != null) {
          acquiredTransientHyMt = true;
          _transientHyMtUses++;
          await _hyMtEngine.ensureLoaded(hy.path, modelId: hy.modelId, threads: hy.threads);
        }
        final useApple = hy == null && await offline.supportsAppleTranslation(_appleText.bridge);
        if (_disposed) {
          return const ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: '翻译宿主已释放');
        }
        final probe = useApple ? _appleText.testConnection : _offlineText.testConnection;
        res = await probe(targetLanguage: _prefs.targetLanguage, sourceLanguage: _prefs.sourceLanguage);
      } else if (_prefs.mode == TranslationMode.companion) {
        final client = await buildCompanionClient(secrets: store.translation.secrets, resolveHttp: _httpForCompanion);
        if (_disposed) {
          return const ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: '翻译宿主已释放');
        }
        res = client == null
            ? const ProviderHealthResult(
                ok: false,
                authenticated: false,
                latencyMs: 0,
                errorKind: TranslationErrorKind.protocol,
                message: '请先填写有效的 Companion 地址',
              )
            : await client.testConnection();
        _companionConnected = res.ok;
      } else {
        final http = _http ??= _injectedHttp ?? IoTranslationHttpClient();
        final translator = await buildCloudTextTranslator(
          cloud: _cloud,
          secrets: store.translation.secrets,
          http: http,
        );
        if (_disposed) {
          return const ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: '翻译宿主已释放');
        }
        res = translator == null
            ? const ProviderHealthResult(
                ok: false,
                authenticated: false,
                latencyMs: 0,
                errorKind: TranslationErrorKind.authentication,
                message: '请先配置 API Key',
              )
            : await translator.testConnection();
        if (res.ok &&
            _cloud.hasDecoupledSpeechProvider &&
            await buildCloudSpeechProvider(cloud: _cloud, secrets: store.translation.secrets, http: http) == null) {
          const message = '请先配置语音服务的 API Key 和有效地址';
          _connectionSummary = '连接失败：$message';
          return ProviderHealthResult(
            ok: false,
            authenticated: false,
            latencyMs: res.latencyMs,
            message: message,
            errorKind: TranslationErrorKind.authentication,
          );
        }
        if (res.ok && translator is OpenAiCompatibleTextTranslator && http is StreamingTranslationHttpClient) {
          final probe = await translator.probeStreamingLatency(targetLanguage: _prefs.targetLanguage);
          if (!probe.ok) {
            _connectionSummary = '连接失败 · 探针未通过：${TranslationSyncIsolation.redactDiagnostic(probe.message)}';
            return ProviderHealthResult(
              ok: false,
              authenticated: res.authenticated,
              latencyMs: res.latencyMs,
              message: probe.message,
              errorKind: TranslationErrorKind.protocol,
            );
          }
          final detail = res.message.isEmpty ? '${res.latencyMs} ms' : res.message;
          _connectionSummary = '连接成功 · $detail · 实测首字 ${probe.ttftMs} ms / 整句 ${probe.totalMs} ms';
          return res;
        }
      }
      final detail = res.message.isEmpty ? (res.errorKind?.name ?? 'unknown') : res.message;
      final okSuffix = res.message.isEmpty ? '' : ' · ${TranslationSyncIsolation.redactDiagnostic(res.message)}';
      _connectionSummary = res.ok
          ? '连接成功 · ${res.latencyMs} ms${res.availableModels.isEmpty ? '' : ' · ${res.availableModels.length} 个模型'}$okSuffix'
          : '连接失败：${TranslationSyncIsolation.redactDiagnostic(detail)}';
      return res;
    } on Object catch (e) {
      final clean = TranslationSyncIsolation.redactDiagnostic(e.toString());
      _connectionSummary = '连接异常：$clean';
      return ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: clean);
    } finally {
      if (acquiredTransientHyMt) {
        _transientHyMtUses = (_transientHyMtUses - 1).clamp(0, 1 << 20);
        final runtimeNeedsHyMt =
            _prefs.enabled &&
            _controller != null &&
            _prefs.mode == TranslationMode.localOffline &&
            !_isBackgrounded &&
            _boundHyMtPath != null;
        if (_transientHyMtUses == 0 && !runtimeNeedsHyMt) {
          unawaited(_hyMtEngine.unload());
        }
      }
      _testingConnection = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Runs a real end-to-end sample translation through the currently active engine.
  Future<({bool ok, String translated, int latencyMs, String engine, String error})> quickTranslate(
    String sampleText,
  ) async {
    if (_disposed) {
      return (ok: false, translated: '', latencyMs: 0, engine: '', error: '翻译宿主已释放');
    }
    final text = sampleText.trim();
    if (text.isEmpty) {
      return (ok: false, translated: '', latencyMs: 0, engine: '', error: '请输入要试译的文本');
    }
    final sw = Stopwatch()..start();
    final timings = _timings;
    var acquiredTransientHyMt = false;
    try {
      TextTranslator? translator;
      if (_prefs.mode == TranslationMode.localOffline) {
        final hy = offline.resolveHyMtConfig(_prefs, activeEffectiveAsrLanguage);
        if (hy != null) {
          acquiredTransientHyMt = true;
          _transientHyMtUses++;
          await _hyMtEngine.ensureLoaded(hy.path, modelId: hy.modelId, threads: hy.threads);
        }
        final useApple = hy == null && await offline.supportsAppleTranslation(_appleText.bridge);
        if (_disposed) {
          return (ok: false, translated: '', latencyMs: sw.elapsedMilliseconds, engine: '', error: '翻译宿主已释放');
        }
        translator = useApple ? _appleText : _offlineText;
      } else if (_prefs.mode == TranslationMode.companion) {
        final client = await buildCompanionClient(secrets: store.translation.secrets, resolveHttp: _httpForCompanion);
        if (_disposed) {
          return (ok: false, translated: '', latencyMs: sw.elapsedMilliseconds, engine: '', error: '翻译宿主已释放');
        }
        translator = client?.asTextTranslator();
      } else {
        final http = _http ??= _injectedHttp ?? IoTranslationHttpClient();
        translator = await buildCloudTextTranslator(cloud: _cloud, secrets: store.translation.secrets, http: http);
      }
      if (translator == null) {
        return (
          ok: false,
          translated: '',
          latencyMs: 0,
          engine: _prefs.mode.name,
          error: _prefs.mode == TranslationMode.companion ? '请先配置局域网 Companion 地址' : '请先配置当前服务商的 API Key',
        );
      }
      String? translatedText;
      String? failureMsg;
      final req = TranslationRequest(
        requestId: 'playground-${DateTime.now().microsecondsSinceEpoch}',
        epoch: const TranslationEpoch(),
        items: [TranslationItem(id: 'playground', text: text)],
        sourceLanguage: _prefs.sourceLanguage,
        targetLanguage: _prefs.targetLanguage,
        context: TranslationContext(
          glossary: GlossaryResolver.resolve(
            entries: _prefs.glossary,
            sourceLanguage: _prefs.sourceLanguage,
            targetLanguage: _prefs.targetLanguage,
            roomKey: activeRoomKey,
            streamerKey: _attachedRoom?.room.nick ?? '',
          ),
          glossaryEntries: GlossaryResolver.resolveEntries(
            entries: _prefs.glossary,
            sourceLanguage: _prefs.sourceLanguage,
            targetLanguage: _prefs.targetLanguage,
            roomKey: activeRoomKey,
            streamerKey: _attachedRoom?.room.nick ?? '',
          ),
          glossaryRevision: _prefs.glossaryRevision,
          builtInSlangEnabled: _prefs.builtInSlangEnabled,
          enabledSlangPacks: _prefs.enabledSlangPacks,
        ),
      );
      await for (final ev in translator.translate(req)) {
        if (ev is TranslationResult && ev.translatedText.trim().isNotEmpty) {
          translatedText = ev.translatedText.trim();
        } else if (ev is TranslationFailure) {
          failureMsg = ev.error.message;
        }
      }
      final fastPath = translator is OnDeviceOfflineTextTranslator && translator.fastPathHits > 0;
      final elapsed = fastPath ? 0 : sw.elapsedMilliseconds;
      if (failureMsg != null) {
        return (
          ok: false,
          translated: '',
          latencyMs: elapsed,
          engine: translator.displayName,
          error: TranslationSyncIsolation.redactDiagnostic(failureMsg),
        );
      }
      if (translatedText == null || translatedText.isEmpty) {
        return (ok: false, translated: '', latencyMs: elapsed, engine: translator.displayName, error: '引擎返回空译文');
      }
      if (!_disposed && identical(timings, _timings)) {
        timings.recordLatencySample(elapsed, fastPath: fastPath);
        _scheduleTelemetryUpdate();
      }
      return (ok: true, translated: translatedText, latencyMs: elapsed, engine: translator.displayName, error: '');
    } on Object catch (e) {
      return (
        ok: false,
        translated: '',
        latencyMs: sw.elapsedMilliseconds,
        engine: _prefs.mode.name,
        error: TranslationSyncIsolation.redactDiagnostic(e.toString()),
      );
    } finally {
      if (acquiredTransientHyMt) {
        _transientHyMtUses = (_transientHyMtUses - 1).clamp(0, 1 << 20);
        final runtimeNeedsHyMt =
            _prefs.enabled &&
            _controller != null &&
            _prefs.mode == TranslationMode.localOffline &&
            !_isBackgrounded &&
            _boundHyMtPath != null;
        if (_transientHyMtUses == 0 && !runtimeNeedsHyMt) {
          unawaited(_hyMtEngine.unload());
        }
      }
    }
  }

  /// Forwards live player pause/resume state into the translation session controller
  /// and coordinates audio readiness on resume so paused hot-installs still convert to relay.
  /// A room switch may already be queued when the playback event arrives.
  Future<void> setPlaybackPaused({required bool paused, TranslationRoomBinding? room}) => _enqueueLifecycle(() async {
    if (room != null && !identical(_attachedRoom, room)) return;
    final ctrl = _controller;
    if (ctrl == null || !_prefs.enabled || _disposed) return;
    await ctrl.onPlaybackPaused(paused: paused);
    if (!paused && !_disposed && _prefs.enabled && identical(ctrl, _controller)) {
      await _coordinateAudioReadiness();
    }
  });

  bool _syncBoundInputIfChanged(TranslationRoomBinding? room) {
    final currentInput = room?.translationMediaInput;
    if (identical(currentInput, _lastBoundInput)) return false;
    _lastBoundInput = currentInput;
    _lastKnownLiveHwDecode = null;
    _roomInputGen++;
    // A new input can have a different PTS origin on the same player.
    _playbackClockBridge.onInputChanged();
    _hwDecPollSeq++;
    _controller?.syncRoomInputGeneration(_roomInputGen);
    return true;
  }

  /// Re-binds the active FLV/HLS audio tap & subtitle source deterministically whenever
  /// `PlaybackSession.inputChanges` commits or clears a media input.
  Future<void> syncRoomInput() => _enqueueLifecycle(() async {
    final room = _attachedRoom;
    if (room == null || !_prefs.enabled || _controller == null || _disposed) return;
    _syncCanonicalRoomKeyIfChanged();
    if (!_syncBoundInputIfChanged(room)) return;
    final currentInput = _lastBoundInput;
    await _configureActiveProviders();
    if (_lastMultiviewState != null && _controller != null && _prefs.enabled && !_disposed) {
      await _applyMultiviewState(_lastMultiviewState!);
    }
    await _coordinateAudioReadiness();
    if (currentInput != null && _prefs.mode == TranslationMode.localOffline) {
      _scheduleFastHwDecRecheck();
    }
  });

  String? _logicalReopenKey(TranslationRoomBinding room, Object? input) {
    if (input is! MediaInput) return null;
    final src = input.source;
    final rawUrl = src is LineSource ? src.line.url : input.uri.toString();
    final parsed = Uri.tryParse(rawUrl);
    final stableUrl = parsed == null ? rawUrl : '${parsed.scheme}://${parsed.host}${parsed.path}';
    return '${room.room.identityKey}|$stableUrl';
  }

  /// Unified audio readiness coordinator invoked on room attach, input commit,
  /// hot model installation, preference change, and foreground resume.
  ///
  /// Strictly enforces AT MOST ONE automatic direct->relay reopen per `(room, logicalSource)`
  /// and ONLY for eligible live HTTP FLV/HLS inputs, preventing infinite reopen loops.
  Future<void> _coordinateAudioReadiness() async {
    final room = _attachedRoom;
    if (room == null || !needsObservableRelay || _disposed) return;
    // Never consume the single direct->relay reopen opportunity while playback is paused;
    // `setPlaybackPaused(paused: false)` re-invokes readiness upon resume.
    if (room.isPlaybackPaused) return;
    if (_prefs.mode == TranslationMode.localOffline &&
        _activeSpeechProvider is! AppleSpeechAnalyzerProvider &&
        offline.resolveInstalledAsrBundle(sourceLanguage: activeEffectiveAsrLanguage) == null) {
      final appleReady =
          (Platform.isIOS || Platform.isMacOS) &&
          await AppleSpeechAnalyzerBridge.isAvailableForLocale(activeEffectiveAsrLanguage);
      if (!appleReady ||
          _disposed ||
          !identical(_attachedRoom, room) ||
          !needsObservableRelay ||
          room.isPlaybackPaused) {
        return;
      }
    }
    final input = room.translationMediaInput;
    if (input == null) return;
    if (input is ObservableMediaInput) {
      if (_audioObservationUnavailable) {
        _audioObservationUnavailable = false;
        if (!_disposed) notifyListeners();
      }
      return;
    }
    final mediaInput = input is MediaInput ? input : null;
    if (!MediaOpener.canUseObservableRelay(mediaInput)) {
      if (!_audioObservationUnavailable) {
        _audioObservationUnavailable = true;
        if (!_disposed) notifyListeners();
      }
      return;
    }
    final reopenKey = _logicalReopenKey(room, input);
    if (reopenKey == null) return;
    if (!_attemptedDirectReopenKeys.add(reopenKey)) {
      // Already attempted once for this logical stream and still direct: never loop.
      if (!_audioObservationUnavailable) {
        _audioObservationUnavailable = true;
        if (!_disposed) notifyListeners();
      }
      return;
    }
    _audioObservationUnavailable = false;
    unawaited(room.reopenForAudioObservation());
  }

  /// Retains the active room for [owner], defaulting to the room controller itself.
  Future<void> attachRoom(TranslationRoomBinding roomController, {Object? owner}) => _enqueueLifecycle(() async {
    if (_disposed) return;
    // Reinsert the binding so the last key is the most recently attached room.
    final owners = _roomOwnersByBinding.remove(roomController) ?? <Object>{};
    _roomOwnersByBinding[roomController] = owners..add(owner ?? roomController);
    if (identical(_attachedRoom, roomController)) return;
    await _bindNewActiveRoom(roomController);
  });

  /// Releases [owner] and restores the most recently attached room that still has an owner.
  Future<void> detachRoom(TranslationRoomBinding roomController, {Object? owner}) => _enqueueLifecycle(() async {
    final owners = _roomOwnersByBinding[roomController];
    owners?.remove(owner ?? roomController);
    if (owners != null && owners.isEmpty) _roomOwnersByBinding.remove(roomController);
    if (!identical(_attachedRoom, roomController)) return;
    if (_roomOwnersByBinding.containsKey(roomController)) return;
    if (_roomOwnersByBinding.isNotEmpty) {
      final survivor = _roomOwnersByBinding.keys.last;
      await _bindNewActiveRoom(survivor);
      return;
    }
    final detachEpoch = ++_roomAttachEpoch;
    _providerConfigEpoch++;
    final hadCaption = _activeCaption != null;
    _attachedRoom = null;
    await _clearRoomBinding();
    if (_disposed || detachEpoch != _roomAttachEpoch) return;
    final ctrl = _controller;
    if (ctrl != null) {
      await ctrl.configureEndpoints(
        textTranslator: _activeTextTranslator,
        speechProvider: _activeSpeechProvider,
        deferReconcile: true,
        textModel: _cloud.textModel,
      );
      if (_disposed || detachEpoch != _roomAttachEpoch) return;
      await ctrl.enterRoom(roomKey: '');
    }
    if (_prefs.mode == TranslationMode.localOffline) {
      _hyMtEngine.resetCache();
      unawaited(offline.bridge.releaseTranslators());
      unawaited(_appleText.bridge.releaseSessions());
    }
    if (!_disposed && (hadCaption || _prefs.enabled)) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    }
  });

  Future<void>? _clearRoomBinding() {
    final sub = _inputSub;
    _inputSub = null;
    _hwDecRetryTimer?.cancel();
    _hwDecRetryTimer = null;
    _pendingChatMeta.clear();
    _clearDanmakuTranslationCache();
    _boundCtrlRoomKey = '';
    _lastAsrDecodeMs = null;
    _lastRtf = null;
    _lastRtfAt = null;
    _lastBoundInput = null;
    _lastKnownLiveHwDecode = null;
    _attemptedDirectReopenKeys.clear();
    _audioObservationUnavailable = false;
    _relayBinding.detach();
    // Stop ticks before awaiting input cancellation and leaving the old timeline.
    _playbackClockBridge.detach();
    unawaited(_cloudVadSource?.close());
    _cloudVadSource = null;
    _activeCaption = null;
    return sub?.cancel();
  }

  Future<void> _bindNewActiveRoom(TranslationRoomBinding roomController) async {
    final attachEpoch = ++_roomAttachEpoch;
    await _clearRoomBinding();
    if (_disposed || attachEpoch != _roomAttachEpoch) return;
    unawaited(_qaTrace.probeFlag());
    _attachedRoom = roomController;
    _lastBoundInput = roomController.translationMediaInput;
    _roomInputGen++;
    _controller?.syncRoomInputGeneration(_roomInputGen);
    _inputSub = roomController.translationMediaInputChanges.listen((_) {
      if (!_disposed && identical(_attachedRoom, roomController)) {
        unawaited(syncRoomInput());
      }
    });
    if (!_prefs.enabled) return;
    if (_controller == null) {
      await _activateRuntime();
    } else {
      await _bindAttachedRoom(attachEpoch);
    }
    if (_lastMultiviewState != null && _controller != null && _prefs.enabled && !_disposed) {
      await _applyMultiviewState(_lastMultiviewState!);
    }
    if (!_disposed && attachEpoch == _roomAttachEpoch && identical(_attachedRoom, roomController)) {
      await _coordinateAudioReadiness();
      if (roomController.translationMediaInput != null &&
          _prefs.mode == TranslationMode.localOffline &&
          _lastKnownLiveHwDecode == null) {
        _scheduleFastHwDecRecheck();
      }
    }
  }

  /// Synchronizes MultiView cell audio/focus state to enforce `activeSpeechLeaseCount <= 1`.
  Future<void> syncMultiview(TranslationMultiviewState mvState) async {
    _lastMultiviewState = mvState;
    if (!_prefs.enabled || _controller == null) return;
    await _applyMultiviewState(mvState);
  }

  Future<void> _applyMultiviewState(TranslationMultiviewState mvState) async {
    final ctrl = _controller;
    if (!_prefs.enabled || ctrl == null || _disposed) return;
    final cells = <String, ({String roomId, int inputGeneration})>{};
    String? soundCellId;
    final audioIdx = mvState.audioIndex;
    for (final (idx, cell) in mvState.cells.indexed) {
      final roomKey = cell.roomKey;
      if (roomKey == null) continue;
      final cid = 'mv-${cell.id}';
      cells[cid] = (roomId: roomKey, inputGeneration: _roomInputGen);
      if (!mvState.mixAudio && !mvState.allMuted && idx == audioIdx) soundCellId = cid;
    }
    await ctrl.updateMultiViewState(
      MultiViewLeaseInput(
        cells: cells,
        focusedCellId: mvState.focusedCellId == null ? null : 'mv-${mvState.focusedCellId}',
        soundCellId: soundCellId,
        mixAudio: mvState.mixAudio,
        allMuted: mvState.allMuted,
      ),
    );
  }

  /// Exits MultiView lease tracking cleanly.
  Future<void> leaveMultiview() async {
    _lastMultiviewState = null;
    await _controller?.exitMultiViewMode();
  }

  // Unified per-presentation pending metadata so overflow/expiry/cancel/error evict immediately
  // without leaving stale 27-second pending locks or orphaned flying-danmaku waiters.
  final _pendingChatMeta =
      <
        String,
        ({
          String cacheKey,
          String targetLanguage,
          String configKey,
          int configEpoch,
          DateTime expiresAt,
          int submittedAtMs,
          String sourceText,
        })
      >{};
  final _inFlightPresIdByKey = <String, ({String presId, DateTime expiresAt})>{};
  final LinkedHashMap<String, ({String text, DateTime insertedAt})> _recentRoomTextTranslations = LinkedHashMap();
  final LinkedHashSet<String> _settledNoTranslationChat = LinkedHashSet<String>();
  final _danmakuWaitersByKey = <String, List<Completer<String?>>>{};
  int _danmakuConfigEpoch = 0;
  String _ctrlDanmakuConfigKey = '';
  static const int _maxRecentTextCache = 512;
  static const int _maxSettledNoTranslationChat = 2048;
  static const Duration _recentTextCacheTtl = Duration(minutes: 20);
  static const Set<String> _terminalNoTranslationReasons = {'untranslated', 'noise', 'sameLanguage', 'skipped'};

  String _danmakuConfigKeyOf(TranslationPreferences prefs) {
    final slangSig = prefs.builtInSlangEnabled ? prefs.enabledSlangPacks.join(',') : 'off';
    // Regular chat & flying danmaku always execute on Tier-1 ML Kit in localOffline mode,
    // so do not bind this key to async Hy-MT3 1.8B load/unload lifecycle transitions.
    final modelSig = prefs.mode == TranslationMode.cloudByok
        ? '${_cloud.textProviderKey}:${_cloud.textModel}:$_cloudWriteEpoch'
        : (prefs.mode == TranslationMode.companion ? _companionHost : 'offline_mlkit');
    return '${prefs.targetLanguage}|${prefs.sourceLanguage}|${prefs.glossaryRevision}|$slangSig|${prefs.mode.name}|$modelSig';
  }

  String _danmakuCacheKey(String cleanedText) => '${_danmakuConfigKeyOf(_prefs)}|$cleanedText';

  String? _readRecentRoomTranslation(String cacheKey) {
    final hit = _recentRoomTextTranslations.remove(cacheKey);
    if (hit == null) return null;
    if (DateTime.now().difference(hit.insertedAt) > _recentTextCacheTtl) return null;
    _recentRoomTextTranslations[cacheKey] = hit;
    return hit.text;
  }

  String? _activeInFlightPresId(String cacheKey, DateTime now) {
    final entry = _inFlightPresIdByKey[cacheKey];
    if (entry == null) return null;
    if (!entry.expiresAt.isAfter(now)) {
      _inFlightPresIdByKey.remove(cacheKey);
      return null;
    }
    return entry.presId;
  }

  void _clearDanmakuTranslationCache() {
    _danmakuConfigEpoch++;
    _pendingChatMeta.clear();
    _inFlightPresIdByKey.clear();
    _recentRoomTextTranslations.clear();
    _settledNoTranslationChat.clear();
    for (final waiters in _danmakuWaitersByKey.values) {
      for (final c in waiters) {
        if (!c.isCompleted) c.complete(null);
      }
    }
    _danmakuWaitersByKey.clear();
  }

  void _handleChatSettledWithoutTranslation(List<String> presentationIds, String reason) {
    if (_disposed || presentationIds.isEmpty) return;
    final now = DateTime.now();
    final affectedKeys = <String>{};
    final isTerminalNoTranslation = _terminalNoTranslationReasons.contains(reason);
    for (final presId in presentationIds) {
      final meta = _pendingChatMeta.remove(presId);
      if (meta == null) continue;
      if (_inFlightPresIdByKey[meta.cacheKey]?.presId == presId) {
        _inFlightPresIdByKey.remove(meta.cacheKey);
      }
      if (isTerminalNoTranslation && meta.configEpoch == _danmakuConfigEpoch) {
        _settledNoTranslationChat
          ..remove(presId)
          ..add(presId);
        while (_settledNoTranslationChat.length > _maxSettledNoTranslationChat) {
          _settledNoTranslationChat.remove(_settledNoTranslationChat.first);
        }
      }
      affectedKeys.add(meta.cacheKey);
      if (_qaTrace.isActive) {
        _qaTrace.record({
          'ev': 'chat_drop',
          'tsMs': now.millisecondsSinceEpoch,
          'presId': presId,
          'reason': reason,
          'source': meta.sourceText,
        });
      }
    }
    for (final cacheKey in affectedKeys) {
      if (!_danmakuWaitersByKey.containsKey(cacheKey)) continue;
      // Only resolve waiters to null if no other live in-flight request exists for this text.
      String? replacementPresId;
      DateTime? replacementExp;
      for (final entry in _pendingChatMeta.entries) {
        if (entry.value.cacheKey == cacheKey && entry.value.expiresAt.isAfter(now)) {
          replacementPresId = entry.key;
          replacementExp = entry.value.expiresAt;
          break;
        }
      }
      if (replacementPresId != null && replacementExp != null) {
        _inFlightPresIdByKey[cacheKey] = (presId: replacementPresId, expiresAt: replacementExp);
        continue;
      }
      final waiters = _danmakuWaitersByKey.remove(cacheKey);
      if (waiters != null) {
        final fallback = _readRecentRoomTranslation(cacheKey);
        for (final c in waiters) {
          if (!c.isCompleted) c.complete(fallback);
        }
      }
    }
  }

  void _recordCompletedMessageTranslation(MessageTranslation item) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    _settledNoTranslationChat.remove(item.presentationId);
    final meta = _pendingChatMeta.remove(item.presentationId);
    if (meta == null) return;
    if (_inFlightPresIdByKey[meta.cacheKey]?.presId == item.presentationId) {
      _inFlightPresIdByKey.remove(meta.cacheKey);
    }
    // Reject late results from superseded language/glossary/mode transitions.
    final matchesCurrentConfig =
        meta.configEpoch == _danmakuConfigEpoch &&
        meta.configKey == _danmakuConfigKeyOf(_prefs) &&
        _ctrlDanmakuConfigKey == meta.configKey &&
        item.targetLanguage == _prefs.targetLanguage &&
        meta.targetLanguage == _prefs.targetLanguage;
    if (matchesCurrentConfig && item.translatedText.isNotEmpty) {
      _recentRoomTextTranslations.remove(meta.cacheKey);
      _recentRoomTextTranslations[meta.cacheKey] = (text: item.translatedText, insertedAt: DateTime.now());
      while (_recentRoomTextTranslations.length > _maxRecentTextCache) {
        _recentRoomTextTranslations.remove(_recentRoomTextTranslations.keys.first);
      }
      if (_qaTrace.isActive) {
        final lat = (nowMs - meta.submittedAtMs).clamp(0, 60000);
        _qaTrace.record({
          'ev': 'chat_done',
          'tsMs': nowMs,
          'presId': item.presentationId,
          'source': meta.sourceText,
          'target': item.translatedText,
          'latencyMs': lat,
          'fastPath': lat <= 2,
        });
      }
    }
    final waiters = _danmakuWaitersByKey.remove(meta.cacheKey);
    if (waiters != null) {
      final result = (matchesCurrentConfig && item.translatedText.isNotEmpty) ? item.translatedText : null;
      for (final c in waiters) {
        if (!c.isCompleted) c.complete(result);
      }
    }
  }

  /// Submits one translation per presentation ID for the chat list and flying danmaku.
  void submitChatMessage(String presentationId, LiveMessage message, {String? roomKey}) {
    final ctrl = _controller;
    if (_disposed || !_prefs.enabled || ctrl == null || !ctrl.snapshot.authorization.effectiveVisibleChat) return;
    if (message.type != LiveMessageType.chat) return;
    _syncCanonicalRoomKeyIfChanged();
    if (_boundCtrlRoomKey.isEmpty) return;
    if (roomKey != null && roomKey != activeRoomKey) return;
    final existing = lookupMessageTranslation(activeRoomKey, presentationId, sourceText: message.message);
    if (existing != null) return;
    if (_settledNoTranslationChat.contains(presentationId)) return;
    final now = DateTime.now();
    if (_pendingChatMeta[presentationId]?.expiresAt.isAfter(now) ?? false) return;
    final text = AsrTextPostProcessor.cleanChatForTranslation(message.message);
    if (text.isEmpty) return;
    final desiredConfigKey = _danmakuConfigKeyOf(_prefs);
    final configSynced = _ctrlDanmakuConfigKey == desiredConfigKey;
    final cacheKey = '$desiredConfigKey|$text';
    final batcher = ctrl.messageBatcher;
    final expiresAt = now.add(batcher.maxPendingWait + batcher.batchTimeout);
    final nowMs = now.millisecondsSinceEpoch;
    if (_pendingChatMeta.length >= ctrl.messageStore.maxEntriesPerRoom) {
      final oldestId = _pendingChatMeta.keys.first;
      final oldestMeta = _pendingChatMeta.remove(oldestId);
      if (oldestMeta != null && _inFlightPresIdByKey[oldestMeta.cacheKey]?.presId == oldestId) {
        _inFlightPresIdByKey.remove(oldestMeta.cacheKey);
      }
    }
    _pendingChatMeta[presentationId] = (
      cacheKey: cacheKey,
      targetLanguage: _prefs.targetLanguage,
      configKey: desiredConfigKey,
      configEpoch: _danmakuConfigEpoch,
      expiresAt: expiresAt,
      submittedAtMs: nowMs,
      sourceText: text,
    );
    if (configSynced && _activeInFlightPresId(cacheKey, now) == null) {
      if (_inFlightPresIdByKey.length >= ctrl.messageStore.maxEntriesPerRoom) {
        _inFlightPresIdByKey.remove(_inFlightPresIdByKey.keys.first);
      }
      _inFlightPresIdByKey[cacheKey] = (presId: presentationId, expiresAt: expiresAt);
    }
    if (_qaTrace.isActive) {
      _qaTrace.record({
        'ev': 'chat_submit',
        'tsMs': nowMs,
        'presId': presentationId,
        'user': message.userName,
        'source': text,
      });
    }
    unawaited(
      ctrl.handleChatMessage(
        TranslatableChatMessage(kind: TranslatableChatKind.text, plainText: text, senderName: message.userName),
        presentationId,
      ),
    );
  }

  /// Uses the chat list's presentation ID and returns immediately while a translation is pending.
  String? translateDanmakuLine(String presentationId, LiveMessage message) {
    if (!_prefs.enabled || _prefs.danmakuDisplayMode == TranslationDisplayMode.sourceOnly) return null;
    final text = AsrTextPostProcessor.cleanChatForTranslation(message.message);
    if (text.isEmpty) return null;
    final desiredConfigKey = _danmakuConfigKeyOf(_prefs);
    if (_ctrlDanmakuConfigKey != desiredConfigKey) return null;
    final cacheKey = _danmakuCacheKey(text);
    final cached = _readRecentRoomTranslation(cacheKey);
    if (cached != null && cached.isNotEmpty) return cached;
    final now = DateTime.now();
    if (_activeInFlightPresId(cacheKey, now) == null) {
      submitChatMessage(presentationId, message);
    }
    return lookupMessageTranslation(activeRoomKey, presentationId)?.translatedText;
  }

  /// Resolves a flying danmaku translation without duplicating in-flight chat translations,
  /// returning immediately on cache/instant hits or awaiting up to [timeout] for ML Kit/cloud.
  Future<String?> resolveDanmakuTranslation(LiveMessage message, {Duration? timeout, String? roomKey}) async {
    final ctrl = _controller;
    if (_disposed ||
        !_prefs.enabled ||
        _prefs.danmakuDisplayMode == TranslationDisplayMode.sourceOnly ||
        ctrl == null ||
        !ctrl.snapshot.authorization.effectiveVisibleChat) {
      return null;
    }
    _syncCanonicalRoomKeyIfChanged();
    if (_boundCtrlRoomKey.isEmpty) return null;
    if (roomKey != null && roomKey != activeRoomKey) return null;
    final effectiveTimeout =
        timeout ??
        (_prefs.mode == TranslationMode.localOffline
            ? const Duration(milliseconds: 850)
            : const Duration(milliseconds: 1600));
    final text = AsrTextPostProcessor.cleanChatForTranslation(message.message);
    if (text.isEmpty) return null;
    final desiredConfigKey = _danmakuConfigKeyOf(_prefs);
    if (_ctrlDanmakuConfigKey != desiredConfigKey) return null;
    final sw = _qaTrace.isActive ? (Stopwatch()..start()) : null;
    void traceResolve(String? result, {required bool timedOut}) {
      if (!_qaTrace.isActive) return;
      sw?.stop();
      _qaTrace.record({
        'ev': 'danmaku_resolve',
        'tsMs': DateTime.now().millisecondsSinceEpoch,
        'user': message.userName,
        'source': text,
        'target': result ?? '',
        'latencyMs': sw?.elapsedMilliseconds ?? 0,
        'timedOut': timedOut,
        'mode': _prefs.danmakuDisplayMode.name,
      });
    }

    final cacheKey = _danmakuCacheKey(text);
    final recent = _readRecentRoomTranslation(cacheKey);
    if (recent != null && recent.isNotEmpty) {
      traceResolve(recent, timedOut: false);
      return recent;
    }
    if (_prefs.mode == TranslationMode.localOffline) {
      final instant = _offlineText.tryTranslateInstantSync(
        text,
        targetLanguage: _prefs.targetLanguage,
        sourceLanguage: _prefs.sourceLanguage,
        glossary: _prefs.glossary,
        roomKey: activeRoomKey,
        streamerKey: _attachedRoom?.room.nick ?? '',
        builtInSlangEnabled: _prefs.builtInSlangEnabled,
        enabledSlangPacks: _prefs.enabledSlangPacks,
      );
      if (instant != null) {
        final out = instant.isNotEmpty ? instant : null;
        traceResolve(out, timedOut: false);
        return out;
      }
    }
    final waiter = Completer<String?>();
    (_danmakuWaitersByKey[cacheKey] ??= []).add(waiter);
    final now = DateTime.now();
    final existingPresId = _activeInFlightPresId(cacheKey, now);
    final presId = existingPresId ?? 'fly-${message.userName.hashCode}-${cacheKey.hashCode}';
    if (existingPresId == null) {
      submitChatMessage(presId, message, roomKey: roomKey);
    }
    final immediate = lookupMessageTranslation(activeRoomKey, presId, sourceText: message.message);
    if (immediate != null && immediate.translatedText.isNotEmpty) {
      _danmakuWaitersByKey[cacheKey]?.remove(waiter);
      if (_danmakuWaitersByKey[cacheKey]?.isEmpty ?? false) _danmakuWaitersByKey.remove(cacheKey);
      traceResolve(immediate.translatedText, timedOut: false);
      return immediate.translatedText;
    }
    if (!_pendingChatMeta.containsKey(presId) && _activeInFlightPresId(cacheKey, now) == null) {
      _danmakuWaitersByKey[cacheKey]?.remove(waiter);
      if (_danmakuWaitersByKey[cacheKey]?.isEmpty ?? false) _danmakuWaitersByKey.remove(cacheKey);
      final cachedFallback = _readRecentRoomTranslation(cacheKey);
      traceResolve(cachedFallback, timedOut: false);
      return cachedFallback;
    }
    var timedOut = false;
    try {
      final resolved = await waiter.future.timeout(
        effectiveTimeout,
        onTimeout: () {
          timedOut = true;
          return _readRecentRoomTranslation(cacheKey);
        },
      );
      traceResolve(resolved, timedOut: timedOut && (resolved == null || resolved.isEmpty));
      return resolved;
    } finally {
      final list = _danmakuWaitersByKey[cacheKey];
      if (list != null) {
        list.remove(waiter);
        if (list.isEmpty) _danmakuWaitersByKey.remove(cacheKey);
      }
    }
  }

  /// Submits a read-only SuperChat for priority sidecar translation (never mutates [superChat]).
  void submitSuperChat(String presentationId, LiveSuperChatMessage superChat, {String? roomKey}) {
    final ctrl = _controller;
    if (!_prefs.enabled || ctrl == null || !_prefs.translateSuperChat) return;
    _syncCanonicalRoomKeyIfChanged();
    if (_boundCtrlRoomKey.isEmpty) return;
    if (roomKey != null && roomKey != activeRoomKey) return;
    final text = AsrTextPostProcessor.cleanChatForTranslation(superChat.message);
    if (text.isEmpty) return;
    unawaited(
      ctrl.handleChatMessage(
        TranslatableChatMessage(kind: TranslatableChatKind.superChat, plainText: text, senderName: superChat.userName),
        presentationId,
      ),
    );
  }

  /// Looks up a read-only sidecar translation for `(roomKey, presentationId)`.
  MessageTranslation? lookupMessageTranslation(String roomKey, String presentationId, {String? sourceText}) {
    if (!_prefs.enabled) return null;
    _syncCanonicalRoomKeyIfChanged();
    final hit = _controller?.messageStore.lookup(roomKey, presentationId);
    if (hit == null || hit.targetLanguage != _prefs.targetLanguage) return null;
    if (sourceText != null && hit.sourceText.isNotEmpty) {
      final cleaned = AsrTextPostProcessor.cleanChatForTranslation(sourceText);
      if (cleaned.isNotEmpty && cleaned != hit.sourceText && !cleaned.startsWith(hit.sourceText)) {
        return null;
      }
    }
    return hit;
  }

  /// Clears stored transcript lines for the current room.
  void clearTranscript() {
    if (activeRoomKey.isEmpty) return;
    _controller?.transcriptStore.clearRoom(activeRoomKey);
    notifyListeners();
  }

  static bool _isRecordingJobActive(RecordingSubtitleJobState j) =>
      j.phase == RecordingSubtitlePhase.running || j.phase == RecordingSubtitlePhase.resuming;

  bool get _hasActiveRecordingExport => _activeRecordingExports > 0 || _recordingJobs.values.any(_isRecordingJobActive);

  void _trimTerminalRecordingJobs() {
    if (_recordingJobs.length <= _maxRetainedRecordingJobs) return;
    final terminalKeys = [
      for (final entry in _recordingJobs.entries)
        if (!_isRecordingJobActive(entry.value)) entry.key,
    ];
    for (final key in terminalKeys) {
      if (_recordingJobs.length <= _maxRetainedRecordingJobs) break;
      _recordingJobs.remove(key);
    }
  }

  Future<void> _releaseRecorderSubscription() async {
    final arbiter = _arbiter;
    if (arbiter != null && _activeRecordingIds.isNotEmpty) {
      _activeRecordingIds.toList(growable: false).forEach(arbiter.registerRecordingFinished);
    }
    _activeRecordingIds.clear();
    final sub = _recorderSub;
    _recorderSub = null;
    if (sub != null) await sub.cancel();
  }

  void _maybeReleaseExportOnlyRecorderSub() {
    if (_controller == null && !_hasActiveRecordingExport && _recorderSub != null) {
      unawaited(_releaseRecorderSubscription());
    }
  }

  /// Exports a completed recording's bilingual `.srt` files atomically via [RecordingSubtitleExporter].
  Future<RecordingSubtitleJobState> exportRecordingSubtitles({
    required String recordingId,
    required Directory directory,
    required String baseName,
    required File mediaFile,
    required Set<SubtitleExportVariant> variants,
    required RecordingAudioPostProcessor postProcessor,
    String targetLanguage = 'zh-CN',
  }) async {
    _arbiter ??= MediaResourceArbiter();
    _ensureRecorderSubscription();
    _recordingExporter ??= RecordingSubtitleExporter(resourceGate: ArbiterSubtitleResourceGate(_arbiter!));
    _activeRecordingExports++;
    try {
      return await _recordingExporter!.export(
        jobId: 'recsub-${DateTime.now().microsecondsSinceEpoch}',
        recordingId: recordingId,
        directory: directory,
        baseName: baseName,
        mediaFile: mediaFile,
        variants: variants,
        targetLanguage: targetLanguage,
        engineId: _cloud.textProviderKey,
        postProcessor: postProcessor,
        onState: (next) {
          _recordingJobs[recordingId] = next;
          _trimTerminalRecordingJobs();
          if (!_disposed) notifyListeners();
        },
      );
    } finally {
      if (_activeRecordingExports > 0) _activeRecordingExports--;
      _maybeReleaseExportOnlyRecorderSub();
    }
  }

  /// Resolves verified hardware video decode state across three distinct live outcomes:
  /// - `true` (confirmed hardware `zeroCopy`/`copy` or audio-only exemption),
  /// - `false` (confirmed software decode / fallback to software),
  /// - `null` (stale async result whose room identity, attach epoch, or media input
  ///   generation changed while reading — caller MUST discard without mutating cache/profile).
  ///
  /// When live stats return `unknown` or time out, this NEVER promotes to verified during
  /// active video playback and NEVER overrides a prior confirmed software-decode state.
  Future<bool?> _resolveHardwareVideoDecodeVerified({
    required bool platformHwAvailable,
    TranslationRoomBinding? expectedRoom,
    Object? expectedInput,
    bool checkExpectedInput = false,
    int? expectedAttachEpoch,
    int? expectedInputGen,
  }) async {
    final room = expectedRoom ?? _attachedRoom;
    final attachEpoch = expectedAttachEpoch ?? _roomAttachEpoch;
    final inputGen = expectedInputGen ?? _roomInputGen;
    final capturedInput = checkExpectedInput ? expectedInput : room?.translationMediaInput;
    final pollSeq = ++_hwDecPollSeq;
    bool isStale() =>
        _disposed ||
        pollSeq != _hwDecPollSeq ||
        !identical(_attachedRoom, room) ||
        attachEpoch != _roomAttachEpoch ||
        inputGen != _roomInputGen ||
        !identical(room?.translationMediaInput, capturedInput);
    if (isStale()) return null;
    if (!platformHwAvailable) return false;
    try {
      final setting = store.settings.get(Settings.videoHardwareDecoder).trim().toLowerCase();
      if (setting == 'no' || setting == 'none' || setting == 'off') return false;
    } on Object {
      // Closed or test settings fallback.
    }
    if (room == null) return _lastKnownLiveHwDecode != false;
    final liveHwActive = await room.readHardwareVideoDecodeActive();
    if (isStale()) return null;
    if (liveHwActive != null) {
      _lastKnownLiveHwDecode = liveHwActive;
      return liveHwActive;
    }
    // Stats returned `unknown` or timed out: preserve prior software-decode veto and refuse
    // to claim verified hardware decode while a live media stream is actively playing.
    if (_lastKnownLiveHwDecode == false) return false;
    if (capturedInput != null) return false;
    return true;
  }

  Future<void> _activateRuntime() async {
    if (_controller != null || _disposed || !_prefs.enabled) return;
    final runtimeEpoch = ++_runtimeEpoch;
    if (observeLifecycle && !_lifecycleBound) {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleBound = true;
      final state = WidgetsBinding.instance.lifecycleState;
      _appLifecycleBackgrounded = state == AppLifecycleState.paused || state == AppLifecycleState.hidden;
      _isBackgrounded = _effectiveBackground;
    }
    _arbiter ??= MediaResourceArbiter();
    _sharedBudgetGuard ??= TranslationBudgetGuard();
    _ensureRecorderSubscription();

    final telemetry = await offline.bridge.getDeviceTelemetry();
    if (_disposed || !_prefs.enabled || _controller != null || runtimeEpoch != _runtimeEpoch) return;
    final activatedPrefs = _prefs;
    final timedOut = telemetry?.telemetryTimedOut ?? false;
    final detectedRam = timedOut
        ? (deviceMemoryBytes ?? 0)
        : (telemetry != null && telemetry.totalRamBytes > 0
              ? telemetry.totalRamBytes
              : (deviceMemoryBytes ?? 8 * 1024 * 1024 * 1024));
    final detectedArm64 = !timedOut && (telemetry?.isArm64 ?? true);
    final capturedRoom = _attachedRoom;
    final capturedInput = capturedRoom?.translationMediaInput;
    final capturedAttachEpoch = _roomAttachEpoch;
    final capturedInputGen = _roomInputGen;
    final detectedHwDec = await _resolveHardwareVideoDecodeVerified(
      platformHwAvailable: !timedOut && (telemetry?.hwDecoderAvailable ?? true),
      expectedRoom: capturedRoom,
      expectedInput: capturedInput,
      checkExpectedInput: true,
      expectedAttachEpoch: capturedAttachEpoch,
      expectedInputGen: capturedInputGen,
    );
    if (_disposed || !_prefs.enabled || _controller != null || runtimeEpoch != _runtimeEpoch) return;
    final hwDecVerified = detectedHwDec ?? false;

    final ctrl = TranslationSessionController(
      initialPreferences: _sessionPreferences(activatedPrefs),
      vadEvaluator: (frame) => _cloudVadSource?.takeDecision(frame) ?? _cloudVadGate?.evaluatePcmIfSupported(frame),
      resourceArbiter: _arbiter,
      budgetGuard: _sharedBudgetGuard,
      deviceProfile: DeviceTranslationProfile(
        buildFlavor: buildFlavor,
        totalRamBytes: detectedRam,
        isArm64: detectedArm64,
        hardwareVideoDecodeVerified: hwDecVerified,
      ),
      lowLatencyStabilizer: true,
      timingStats: _timings,
      onChatTiming: _scheduleTelemetryUpdate,
      onChatSettledWithoutTranslation: _handleChatSettledWithoutTranslation,
      instantResolver: (text, target) => _offlineText.tryTranslateInstantSync(
        text,
        targetLanguage: target,
        sourceLanguage: _prefs.sourceLanguage,
        glossary: _prefs.glossary,
        roomKey: activeRoomKey,
        streamerKey: _attachedRoom?.room.nick ?? '',
        builtInSlangEnabled: _prefs.builtInSlangEnabled,
        enabledSlangPacks: _prefs.enabledSlangPacks,
        allowMlKitCache: _prefs.mode == TranslationMode.localOffline,
      ),
    );
    _controller = ctrl;
    _appliedPrefs = null;
    _stateSub = ctrl.stateStream.listen((snap) {
      _snapshot = snap;
      if (!_disposed) notifyListeners();
    });
    _captionSub = ctrl.captionStream.listen((cap) {
      _activeCaption = cap;
      if (_qaTrace.isActive && cap != null && cap.phase == CaptionPhase.committed) {
        final uttId = cap.identity.utteranceId;
        if (_tracedAsrFinalIds.add(uttId)) {
          if (_tracedAsrFinalIds.length > 2048) _tracedAsrFinalIds.remove(_tracedAsrFinalIds.first);
          _qaTrace.record({
            'ev': 'asr_final',
            'tsMs': DateTime.now().millisecondsSinceEpoch,
            'uttId': uttId,
            'lang': cap.sourceLanguage,
            'text': cap.sourceText,
            'asrDecodeMs': _lastAsrDecodeMs,
          });
        }
        final sig = '$uttId|${cap.translationStatus.name}|${cap.translatedText ?? ''}';
        if (sig != _lastTracedCaptionSig && cap.translationStatus != CaptionTranslationStatus.pending) {
          _lastTracedCaptionSig = sig;
          _qaTrace.record({
            'ev': 'caption_mt',
            'tsMs': DateTime.now().millisecondsSinceEpoch,
            'uttId': uttId,
            'phase': cap.phase.name,
            'status': cap.translationStatus.name,
            'source': cap.sourceText,
            'target': cap.translatedText ?? '',
            'ttftMs': _hyMtEngine.lastTtftMs,
            'totalMs': _hyMtEngine.lastTotalMs ?? lastTranslateLatencyMs,
            'asrDecodeMs': _lastAsrDecodeMs,
          });
        }
      }
      if (!_disposed) notifyListeners();
    });
    _msgSub = ctrl.messageStore.updates.listen((item) {
      _recordCompletedMessageTranslation(item);
      _scheduleTelemetryUpdate();
    });
    _syncGuardrailTimer();
    if (!hwDecVerified &&
        activatedPrefs.mode == TranslationMode.localOffline &&
        capturedRoom?.translationMediaInput != null &&
        _lastKnownLiveHwDecode == null) {
      _scheduleFastHwDecRecheck();
    }
    if (_attachedRoom != null) {
      await _bindAttachedRoom(_roomAttachEpoch, prefsOverride: activatedPrefs);
    } else {
      await _configureActiveProviders(prefsOverride: activatedPrefs);
    }
    if (!_disposed && identical(_controller, ctrl)) {
      _ctrlDanmakuConfigKey = _danmakuConfigKeyOf(activatedPrefs);
    }
    if (_lastMultiviewState != null && !_disposed && identical(_controller, ctrl) && _prefs.enabled) {
      await _applyMultiviewState(_lastMultiviewState!);
    }
    if (!_disposed && identical(_controller, ctrl) && _prefs == activatedPrefs) {
      _appliedPrefs = activatedPrefs;
    } else {
      _appliedPrefs = null;
    }
  }

  void _scheduleFastHwDecRecheck() {
    if (_disposed || _isBackgrounded || !_prefs.enabled || _prefs.mode != TranslationMode.localOffline) return;
    _hwDecRetryTimer?.cancel();
    _hwDecRetryTimer = Timer(const Duration(milliseconds: 1500), () {
      _hwDecRetryTimer = null;
      unawaited(_pollDeviceGuardrails());
    });
  }

  void _syncGuardrailTimer() {
    final shouldPoll =
        !_disposed &&
        _prefs.enabled &&
        (_usesLocalSherpaAsr || _hybridLocalAsrBlockedByGuardrail) &&
        !_isBackgrounded &&
        _controller != null;
    if (!shouldPoll) {
      _guardrailTimer?.cancel();
      _guardrailTimer = null;
      return;
    }
    _guardrailTimer ??= Timer.periodic(const Duration(seconds: 15), (_) => unawaited(_pollDeviceGuardrails()));
  }

  /// Exposed strictly for verification of periodic device guardrail transitions.
  @visibleForTesting
  Future<void> pollDeviceGuardrailsForTest() => _pollDeviceGuardrails();

  Future<void> _pollDeviceGuardrails() async {
    final ctrl = _controller;
    if (_disposed ||
        ctrl == null ||
        !_prefs.enabled ||
        (!_usesLocalSherpaAsr && !_hybridLocalAsrBlockedByGuardrail) ||
        _isBackgrounded) {
      return;
    }
    final capturedRoom = _attachedRoom;
    final capturedInput = capturedRoom?.translationMediaInput;
    final capturedAttachEpoch = _roomAttachEpoch;
    final capturedInputGen = _roomInputGen;
    final pollSeq = ++_guardrailPollSeq;
    final telemetry = await offline.bridge.getDeviceTelemetry();
    if (_disposed ||
        pollSeq != _guardrailPollSeq ||
        telemetry == null ||
        telemetry.telemetryTimedOut ||
        !identical(ctrl, _controller) ||
        !identical(_attachedRoom, capturedRoom) ||
        !identical(capturedRoom?.translationMediaInput, capturedInput) ||
        capturedAttachEpoch != _roomAttachEpoch ||
        capturedInputGen != _roomInputGen) {
      return;
    }
    final hwDecVerified = await _resolveHardwareVideoDecodeVerified(
      platformHwAvailable: telemetry.hwDecoderAvailable,
      expectedRoom: capturedRoom,
      expectedInput: capturedInput,
      checkExpectedInput: true,
      expectedAttachEpoch: capturedAttachEpoch,
      expectedInputGen: capturedInputGen,
    );
    if (hwDecVerified == null ||
        _disposed ||
        pollSeq != _guardrailPollSeq ||
        !identical(ctrl, _controller) ||
        !identical(_attachedRoom, capturedRoom) ||
        !identical(capturedRoom?.translationMediaInput, capturedInput) ||
        capturedAttachEpoch != _roomAttachEpoch ||
        capturedInputGen != _roomInputGen) {
      return;
    }
    final activeAsrMem = ctrl.activeSpeechAudioConsumerCount > 0
        ? offline.estimatedMemoryForActiveModel(_boundAsrModelId)
        : 0;
    final hyMtMem = _hyMtEngine.isReady
        ? offline.estimatedMemoryForActiveModel(_hyMtEngine.loadedModelId ?? OfflineModelCatalog.hyMt3_18bQ4Km.modelId)
        : 0;
    final translatorMem = telemetry.loadedTranslatorPairs * 32 * 1024 * 1024;
    final aiMem = activeAsrMem + hyMtMem + translatorMem;
    final totalRam = telemetry.totalRamBytes > 0 ? telemetry.totalRamBytes : (deviceMemoryBytes ?? 0);
    final targetAiMem = OfflineGuardrailSpec.targetAiMemoryBytesForRam(totalRam);
    final degradeAiMem = OfflineGuardrailSpec.degradeAiMemoryBytesForRam(totalRam);

    if (_prefs.mode == TranslationMode.cloudByok) {
      final hwOk = _prefs.guardrails.isHardwareEligible(
        totalRamBytes: totalRam,
        isArm64: telemetry.isArm64,
        hardwareVideoDecodeVerified: hwDecVerified,
      );
      final rtfFresh =
          _lastRtf != null &&
          _lastRtfAt != null &&
          DateTime.now().difference(_lastRtfAt!) <= const Duration(seconds: 30);
      if (!rtfFresh) {
        _lastRtf = null;
        _lastRtfAt = null;
      }
      final overloaded =
          !hwOk ||
          telemetry.lowMemory ||
          aiMem > degradeAiMem ||
          telemetry.thermalSeverity == ThermalSeverity.critical ||
          (rtfFresh && _lastRtf! > OfflineGuardrailSpec.maxSustainedRtf);
      if (overloaded && !_hybridLocalAsrBlockedByGuardrail) {
        _hybridLocalAsrBlockedByGuardrail = true;
        unawaited(
          _enqueueLifecycle(_configureActiveProviders).whenComplete(SherpaOnnxOfflineSpeechProvider.warmPool.evictAll),
        );
      } else if (!overloaded &&
          _hybridLocalAsrBlockedByGuardrail &&
          telemetry.thermalSeverity != ThermalSeverity.serious &&
          aiMem <= (targetAiMem * 0.85).round()) {
        _hybridLocalAsrBlockedByGuardrail = false;
        unawaited(_enqueueLifecycle(_configureActiveProviders));
      }
      return;
    }

    ctrl.updateDeviceProfile(
      DeviceTranslationProfile(
        buildFlavor: buildFlavor,
        totalRamBytes: telemetry.totalRamBytes > 0 ? telemetry.totalRamBytes : (deviceMemoryBytes ?? 0),
        isArm64: telemetry.isArm64,
        hardwareVideoDecodeVerified: hwDecVerified,
      ),
    );
    await ctrl.reportOfflineTelemetry(
      estimatedAiMemoryBytes: aiMem,
      thermalSeverity: telemetry.thermalSeverity,
      deviceLowMemory: telemetry.lowMemory,
    );
    if (telemetry.lowMemory || aiMem > degradeAiMem || ctrl.snapshot.reason == TranslationStateReason.memoryLimit) {
      unawaited(SherpaOnnxOfflineSpeechProvider.warmPool.evictAll());
    }
    if (ctrl.snapshot.state == TranslationRuntimeState.degraded ||
        ctrl.snapshot.reason == TranslationStateReason.hardwareUnsupported) {
      await ctrl.recheckOfflineGuardrails();
    }
  }

  Future<void> _configureActiveProviders({TranslationPreferences? prefsOverride, bool deferReconcile = false}) async {
    final ctrl = _controller;
    if (ctrl == null || _disposed) return;
    final effectivePrefs = prefsOverride ?? ctrl.preferences;
    final configEpoch = ++_providerConfigEpoch;
    final effectiveAsrLang = _asrLanguageFor(effectivePrefs);
    final http = _http ??= _injectedHttp ?? IoTranslationHttpClient();
    TextTranslator? text;
    SpeechProvider? speech;
    String? nextSpeechKey;
    String? nextAsrKey;

    // Offline mode and text-only cloud presets share the same local speech route.
    final candidates = _useLocalAsr(effectivePrefs.mode)
        ? offline.resolveReadyAsrCandidates(effectiveAsrLang)
        : const <ZipformerBundlePaths>[];
    if (effectivePrefs.mode == TranslationMode.localOffline) {
      text = _offlineText;
      final hy = offline.resolveHyMtConfig(effectivePrefs, effectiveAsrLang, candidates: candidates);
      _boundHyMtPath = hy?.path;
      if (hy == null) {
        if (_transientHyMtUses == 0) unawaited(_hyMtEngine.unload());
        if (await offline.supportsAppleTranslation(_appleText.bridge)) text = _appleText;
        if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;
      } else if (!_isBackgrounded) {
        // Warm HY-MT asynchronously via its serialized lifecycle queue (~1.1s mmap) while ML Kit
        // serves immediately; serialized queueing ensures foreground resume after a pending unload
        // always reloads cleanly instead of being skipped while `isLoading` is still draining.
        unawaited(
          _hyMtEngine.ensureLoaded(hy.path, modelId: hy.modelId, threads: hy.threads).then((ok) {
            if (ok &&
                !_disposed &&
                configEpoch == _providerConfigEpoch &&
                !_isBackgrounded &&
                _prefs.enabled &&
                _prefs.mode == TranslationMode.localOffline &&
                _hyMtEngine.isReady) {
              _lastOfflineWarmUpWarning = null;
              OnDeviceOfflineTextTranslator.clearCache();
              notifyListeners();
            }
          }),
        );
      }
      final targetLang = effectivePrefs.targetLanguage;
      final targetShort = targetLang.trim().toLowerCase().split(RegExp('[-_]')).first;
      final warmPairs = <(String, String)>[];
      if (effectivePrefs.sourceLanguage != 'auto') {
        final srcShort = effectivePrefs.sourceLanguage.trim().toLowerCase().split(RegExp('[-_]')).first;
        if (srcShort != targetShort) warmPairs.add((effectivePrefs.sourceLanguage, targetLang));
      } else {
        final primarySrc = targetShort == 'en'
            ? offline.installedLanguages.firstWhere((l) => l != 'en', orElse: () => 'ja')
            : 'en';
        if (primarySrc != targetShort) warmPairs.add((primarySrc, targetLang));
        if (primarySrc != 'ja' && targetShort != 'ja' && offline.installedLanguages.contains('ja')) {
          warmPairs.add(('ja', targetLang));
        }
      }
      if (warmPairs.isEmpty || defaultTargetPlatform != TargetPlatform.android) {
        _lastOfflineWarmUpWarning = null;
      } else {
        unawaited(
          Future.wait([
            for (final (from, to) in warmPairs)
              offline.bridge.warmUp(from: from, to: to).then((ok) => (from: from, to: to, ok: ok)),
          ]).then((results) {
            if (_disposed || configEpoch != _providerConfigEpoch || _prefs.mode != TranslationMode.localOffline) return;
            final failed = results.where((r) => !r.ok).toList();
            final nextWarn = failed.isEmpty || _hyMtEngine.isReady
                ? null
                : '离线语言包（${failed.map((r) => '${r.from} → ${r.to}').join('、')}）未预热，请确认已下载对应语言包';
            if (_lastOfflineWarmUpWarning != nextWarn) {
              _lastOfflineWarmUpWarning = nextWarn;
              notifyListeners();
            }
          }),
        );
      }
    } else if (effectivePrefs.mode == TranslationMode.companion) {
      _boundHyMtPath = null;
      if (_transientHyMtUses == 0) unawaited(_hyMtEngine.unload());
      _lastOfflineWarmUpWarning = null;
      final client = await buildCompanionClient(secrets: store.translation.secrets, resolveHttp: _httpForCompanion);
      text = client?.asTextTranslator();
      speech = client;
      nextSpeechKey = client == null ? null : 'companion:${client.baseUri}';
    } else if (effectivePrefs.mode == TranslationMode.cloudByok) {
      _boundHyMtPath = null;
      if (_transientHyMtUses == 0) unawaited(_hyMtEngine.unload());
      _lastOfflineWarmUpWarning = null;
      text = await buildCloudTextTranslator(cloud: _cloud, secrets: store.translation.secrets, http: http);
    }

    if (candidates.isNotEmpty) {
      final vadPath = offline.sileroVadPath ?? await offline.ensureBundledSileroVadPath();
      if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;
      nextAsrKey = offline.activeAsrRuntimeKey(selected: candidates.first, effectiveAsrLanguage: effectiveAsrLang);
      nextSpeechKey =
          '${effectivePrefs.mode.name}:$nextAsrKey:'
          '${effectivePrefs.silenceGateLevel.name}:${effectivePrefs.latencyProfile.name}';
      if (_activeSpeechKey == nextSpeechKey && _activeSpeechProvider != null) {
        speech = _activeSpeechProvider;
      } else {
        speech = SherpaOnnxOfflineSpeechProvider(
          bundle: candidates.first,
          fallbackBundles: candidates.skip(1).toList(growable: false),
          sileroVadPath: vadPath,
          punctModelPath: offline.resolveInstalledPunctuationPath(),
          tinyLidModelPath: effectiveAsrLang == 'auto' ? offline.resolveInstalledTinyLidPath() : null,
          bundleFingerprint: offline.bundleFingerprint(candidates.first.modelId),
          modeOverride: effectivePrefs.mode,
          configEpochProvider: () => _providerConfigEpoch,
          onModelReady: (id) => _boundAsrModelId = id,
          latencyProfileProvider: () => _controller?.preferences.latencyProfile ?? effectivePrefs.latencyProfile,
          silenceGateLevelProvider: () => _controller?.preferences.silenceGateLevel ?? effectivePrefs.silenceGateLevel,
          onVadStatus: _onVadStatus,
          onAsrDecodeTiming: _recordAsrDecode,
          onAsrWorkSample: _recordAsrWorkSample,
        );
      }
    } else if (effectivePrefs.mode == TranslationMode.localOffline &&
        (Platform.isIOS || Platform.isMacOS) &&
        await AppleSpeechAnalyzerBridge.isAvailableForLocale(effectiveAsrLang)) {
      if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;
      nextSpeechKey = 'apple-speech:$effectiveAsrLang';
      speech = _activeSpeechKey == nextSpeechKey && _activeSpeechProvider != null
          ? _activeSpeechProvider
          : const AppleSpeechAnalyzerProvider();
    } else if (effectivePrefs.mode == TranslationMode.cloudByok) {
      final cloud = _cloud;
      final writeEpoch = _cloudWriteEpoch;
      speech = await buildCloudSpeechProvider(cloud: cloud, secrets: store.translation.secrets, http: http);
      nextSpeechKey = speech == null
          ? null
          : 'cloud:${cloud.speechPreset.name}:${cloud.speechProviderKey}:${cloud.effectiveSpeechModel}:$writeEpoch';
    }

    if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;
    final wantsDecodedPcm24k =
        speech != null &&
        speech is! SherpaOnnxOfflineSpeechProvider &&
        speech.capabilities.modes.contains(SpeechMode.streamingAsr) &&
        speech.capabilities.formatsForMode(SpeechMode.streamingAsr).contains(AudioFormat.pcm24kMono) &&
        !speech.capabilities.formatsForMode(SpeechMode.streamingAsr).contains(AudioFormat.pcm16kMono);
    final wantsDecodedPcm16k =
        !wantsDecodedPcm24k &&
        speech != null &&
        speech is! SherpaOnnxOfflineSpeechProvider &&
        speech.capabilities.acceptedFormats.contains(AudioFormat.pcm16kMono) &&
        !speech.capabilities.acceptedFormats.any((f) => f.encoding == AudioEncoding.aac);
    final wantsDecodedPcm = wantsDecodedPcm16k || wantsDecodedPcm24k;
    if (speech != null &&
        speech is! SherpaOnnxOfflineSpeechProvider &&
        (effectivePrefs.mode == TranslationMode.cloudByok || wantsDecodedPcm)) {
      if (_cloudVadGate == null) {
        final vadPath = buildFlavor == TranslationBuildFlavor.pureLiveAi
            ? await offline.ensureBundledSileroVadPath()
            : null;
        if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;
        _cloudVadGate = CloudAacVadGate(level: effectivePrefs.silenceGateLevel, sileroVadPath: vadPath);
      }
      final gate = _cloudVadGate!..updateLevel(effectivePrefs.silenceGateLevel);
      _onVadStatus(active: gate.isNeuralVadActive, fallbackReason: gate.vadFallbackNotice);
    } else if (_cloudVadGate != null || !identical(speech, _activeSpeechProvider)) {
      await _resetVad();
    }
    if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;

    final room = _attachedRoom;
    _syncCanonicalRoomKeyIfChanged();
    _syncBoundInputIfChanged(room);
    final AudioSource? audioSource;
    if (speech != null &&
        !_isBackgrounded &&
        effectivePrefs.inputSource != TranslationInputSource.existingSubtitleOnly) {
      final preferRawFlvAac =
          (effectivePrefs.mode == TranslationMode.localOffline ||
              speech is SherpaOnnxOfflineSpeechProvider ||
              wantsDecodedPcm) &&
          (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
      final siteId = room?.room.platform ?? '';
      audioSource = _relayBinding.attach(
        room,
        preferRawFlvAac: preferRawFlvAac,
        onSegmentThroughput: (onLiveSegmentThroughput != null && siteId.isNotEmpty)
            ? ({
                required bytes,
                required elapsedMs,
                downloadStartedAt,
                downloadCompletedAt,
                downloadRouteEpoch,
                sampleKey,
              }) => onLiveSegmentThroughput!(
                site: siteId,
                bytes: bytes,
                elapsedMs: elapsedMs,
                downloadStartedAt: downloadStartedAt,
                downloadCompletedAt: downloadCompletedAt,
                downloadRouteEpoch: downloadRouteEpoch,
                sampleKey: sampleKey,
              )
            : null,
      );
    } else {
      _relayBinding.detach();
      audioSource = null;
    }

    final gate = _cloudVadGate;
    if (!identical(_cloudVadSource?.upstream, audioSource) ||
        !identical(speech, _activeSpeechProvider) ||
        _cloudVadSource?.emitDecodedPcm16k != wantsDecodedPcm16k ||
        _cloudVadSource?.emitDecodedPcm24k != wantsDecodedPcm24k) {
      unawaited(_cloudVadSource?.close());
      _cloudVadSource = gate != null && audioSource != null
          ? CloudVadAudioSource(
              upstream: audioSource,
              gate: gate,
              emitDecodedPcm16k: wantsDecodedPcm16k,
              emitDecodedPcm24k: wantsDecodedPcm24k,
            )
          : null;
    }
    await ctrl.configureEndpoints(
      textTranslator: text,
      speechProvider: speech,
      effectiveAsrLanguage: effectiveAsrLang,
      deferReconcile: deferReconcile,
      subtitleSource: room?.translationSubtitleSource,
      audioSource: _cloudVadSource ?? audioSource,
      textModel: _cloud.textModel,
    );
    if (_disposed || configEpoch != _providerConfigEpoch || !identical(ctrl, _controller)) return;
    // Record active provider handles ONLY after endpoint configuration completes cleanly.
    _activeTextTranslator = text;
    _boundAsrRuntimeKey = nextAsrKey;
    _activeSpeechProvider = speech;
    _activeSpeechKey = nextSpeechKey;
    final syncedDanmakuKey = _danmakuConfigKeyOf(_prefs);
    if (_ctrlDanmakuConfigKey != syncedDanmakuKey) {
      _ctrlDanmakuConfigKey = syncedDanmakuKey;
      _clearDanmakuTranslationCache();
    }
    _syncGuardrailTimer();
  }

  Future<void> _bindAttachedRoom(int attachEpoch, {TranslationPreferences? prefsOverride}) async {
    final room = _attachedRoom;
    final ctrl = _controller;
    if (room == null || ctrl == null) return;
    await _configureActiveProviders(prefsOverride: prefsOverride, deferReconcile: true);
    if (_disposed ||
        attachEpoch != _roomAttachEpoch ||
        !identical(_attachedRoom, room) ||
        !identical(_controller, ctrl)) {
      return;
    }
    final boundKey = room.room.identityKey;
    await ctrl.enterRoom(
      roomKey: boundKey,
      streamerName: room.room.nick,
      roomTitle: room.room.title,
      inputGeneration: _roomInputGen,
    );
    if (!_disposed &&
        attachEpoch == _roomAttachEpoch &&
        identical(_attachedRoom, room) &&
        identical(_controller, ctrl)) {
      // A room entered in the background starts observing ticks on resume.
      if (!_isBackgrounded) {
        _playbackClockBridge.attach(room: room, controller: ctrl);
      }
      _boundCtrlRoomKey = boundKey;
      _syncCanonicalRoomKeyIfChanged();
      await ctrl.onPlaybackPaused(paused: room.isPlaybackPaused);
    }
  }

  void _ensureRecorderSubscription() {
    final rec = recorder;
    if (rec == null || _recorderSub != null) return;
    void syncTasks(List<RecordTask> tasks) {
      final arbiter = _arbiter;
      if (arbiter == null) return;
      final currentActive = {
        for (final t in tasks)
          if (t.status.isActive) t.taskId,
      };
      currentActive.difference(_activeRecordingIds).forEach(arbiter.registerRecordingStarted);
      _activeRecordingIds.difference(currentActive).forEach(arbiter.registerRecordingFinished);
      _activeRecordingIds
        ..clear()
        ..addAll(currentActive);
    }

    syncTasks(rec.tasks);
    _recorderSub = rec.changes.listen(syncTasks);
  }

  Future<void> _teardownLiveRuntime() async {
    _runtimeEpoch++;
    _hwDecPollSeq++;
    _guardrailPollSeq++;
    _ctrlDanmakuConfigKey = '';
    _pendingChatMeta.clear();
    _clearDanmakuTranslationCache();
    _providerConfigEpoch++;
    _guardrailTimer?.cancel();
    _guardrailTimer = null;
    _hwDecRetryTimer?.cancel();
    _hwDecRetryTimer = null;
    _relayBinding.detach();
    _playbackClockBridge.detach();
    _activeTextTranslator = null;
    _activeSpeechProvider = null;
    _activeSpeechKey = null;
    _hybridLocalAsrBlockedByGuardrail = false;
    _boundAsrModelId = null;
    _boundAsrRuntimeKey = null;
    _boundHyMtPath = null;
    _boundCtrlRoomKey = '';
    _lastKnownLiveHwDecode = null;
    _lastOfflineWarmUpWarning = null;
    _attemptedDirectReopenKeys.clear();
    _audioObservationUnavailable = false;
    _activeCaption = null;
    _snapshot = const TranslationRuntimeSnapshot();
    await _resetVad();
    await _stateSub?.cancel();
    await _captionSub?.cancel();
    await _msgSub?.cancel();
    _stateSub = null;
    _captionSub = null;
    _msgSub = null;
    final ctrl = _controller;
    _controller = null;
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    _sinceTelemetryUpdate.stop();
    _timings = TranslationTimingStats();
    _lastAsrDecodeMs = null;
    _lastRtf = null;
    _lastRtfAt = null;
    await ctrl?.dispose();
    unawaited(SherpaOnnxOfflineSpeechProvider.warmPool.evictAll());
    if (_transientHyMtUses == 0) {
      await _hyMtEngine.unload();
    }
    if (ctrl != null && _prefs.mode == TranslationMode.localOffline) {
      unawaited(offline.bridge.releaseTranslators());
      unawaited(_appleText.bridge.releaseSessions());
    }
    if (!_hasActiveRecordingExport) {
      await _releaseRecorderSubscription();
    }
    if (_lifecycleBound) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleBound = false;
    }
    // Always clear stale background flag on teardown so future foreground re-activation starts clean.
    _isBackgrounded = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appLifecycleBackgrounded = state == AppLifecycleState.paused || state == AppLifecycleState.hidden;
    _syncBackgroundState();
  }

  void _onExternalMiniWindowChanged() => _syncBackgroundState();

  void _syncBackgroundState() {
    unawaited(
      _enqueueLifecycle(() async {
        final ctrl = _controller;
        if (_disposed || ctrl == null || !_prefs.enabled) return;
        final bg = _effectiveBackground;
        if (bg == _isBackgrounded) return;
        _isBackgrounded = bg;
        if (bg) {
          _guardrailTimer?.cancel();
          _guardrailTimer = null;
          _relayBinding.detach();
          _playbackClockBridge.detach();
          // Detaching stops ticks but leaves the last position on the controller.
          ctrl.invalidatePlaybackClock();
          await ctrl.onAppBackgrounded(backgrounded: true);
          unawaited(SherpaOnnxOfflineSpeechProvider.warmPool.evictAll());
          if (_prefs.mode == TranslationMode.localOffline) {
            if (_transientHyMtUses == 0) unawaited(_hyMtEngine.unload());
            unawaited(offline.bridge.releaseTranslators());
            unawaited(_appleText.bridge.releaseSessions());
          }
        } else {
          _syncGuardrailTimer();
          await ctrl.onAppBackgrounded(backgrounded: false);
          if (!_disposed && _prefs.enabled && !_isBackgrounded && identical(ctrl, _controller)) {
            // Refresh the origin even if the player kept the same input while hidden.
            final room = _attachedRoom;
            final controller = _controller;
            if (room != null && controller != null) {
              _playbackClockBridge.attach(room: room, controller: controller);
            }
            await _configureActiveProviders();
            await _coordinateAudioReadiness();
          }
        }
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _roomOwnersByBinding.clear();
    for (final listenable in _externalMiniWindowListenables) {
      listenable.removeListener(_onExternalMiniWindowChanged);
    }
    unawaited(_resetVad());
    _lastMultiviewState = null;
    _runtimeEpoch++;
    _roomAttachEpoch++;
    _providerConfigEpoch++;
    _telemetryTimer?.cancel();
    _guardrailTimer?.cancel();
    _hwDecRetryTimer?.cancel();
    _clearDanmakuTranslationCache();
    if (_lifecycleBound) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleBound = false;
    }
    _relayBinding.detach();
    _playbackClockBridge.dispose();
    unawaited(_inputSub?.cancel());
    unawaited(_recorderSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_captionSub?.cancel());
    unawaited(_msgSub?.cancel());
    // A closing local controller or Companion server can still use Hy-MT / ASR workers during disposal.
    final closing = _controller?.dispose() ?? Future<void>.value();
    final companionClosing = companionServer.dispose();
    unawaited(
      Future.wait<void>([closing.catchError((Object _) {}), companionClosing.catchError((Object _) {})])
          .whenComplete(() async {
            try {
              await SherpaOnnxOfflineSpeechProvider.warmPool.evictAll();
            } finally {
              await _hyMtEngine.dispose();
            }
          }),
    );
    unawaited(_qaTrace.close());
    if (_injectedHttp == null && _http is IoTranslationHttpClient) {
      (_http! as IoTranslationHttpClient).close();
    }
    _pinnedCompanionHttp?.close();
    _pinnedCompanionHttp = null;
    super.dispose();
  }
}

/// Application-wide lazy [TranslationHost] provider (strictly zero runtime overhead while OFF).
final Provider<TranslationHost> translationHostProvider = Provider<TranslationHost>((ref) {
  final services = ref.watch(appServicesProvider);
  final proxyHost = ref.watch(proxySubscriptionHostProvider);
  final host = TranslationHost(
    store: services.store,
    recorder: services.recorder,
    modelRootDir: Directory('${services.dataRoot.path}${Platform.pathSeparator}offline_models'),
    modelDownloadProxyResolver: (_) {
      if (proxyHost.routingMode != ProxyRoutingMode.manual || proxyHost.localRelayAlive) {
        return 'PROXY 127.0.0.1:${proxyHost.localRelayPort}; DIRECT';
      }
      return 'DIRECT';
    },
    onLiveSegmentThroughput:
        ({
          required site,
          required bytes,
          required elapsedMs,
          downloadStartedAt,
          downloadCompletedAt,
          downloadRouteEpoch,
          sampleKey,
        }) {
          proxyHost.recordLiveStreamThroughput(
            site: site,
            bytes: bytes,
            elapsedMs: elapsedMs,
            viaProxy: proxyHost.siteUsesProxy(site),
            downloadStartedAt: downloadStartedAt,
            downloadCompletedAt: downloadCompletedAt,
            expectedRouteEpoch: downloadRouteEpoch,
            sampleKey: sampleKey,
          );
        },
  );
  services.mediaOpener.preferObservableRelay = (_) => host.needsObservableRelay;
  services.mediaOpener.routeEpochProvider = () => proxyHost.routeEpoch;
  ref.onDispose(() {
    services.mediaOpener.preferObservableRelay = null;
    services.mediaOpener.routeEpochProvider = null;
    host.dispose();
  });
  return host;
});
