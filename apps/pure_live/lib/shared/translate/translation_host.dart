import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_proxy/live_proxy.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/platform/offline_sherpa_speech.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/shared/proxy/proxy_subscription_host.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';
import 'package:pure_live/shared/translate/translation_room_binding.dart';

export 'package:pure_live/shared/translate/translation_room_binding.dart';

/// Application-wide Riverpod host orchestrating live translation, MultiView single-lease,
/// chat/SC read-only sidecar translation, background/lock circuit breaker, and recording
/// `.srt` post-processing.
///
/// Strictly lazy: while [preferences] has `enabled == false`, zero session controllers,
/// zero audio taps, zero subtitle listeners, and zero recorder subscriptions exist.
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
    this.observeLifecycle = true,
  }) : _injectedHttp = httpClient {
    offline = TranslationOfflineController(
      modelRootDir: modelRootDir ?? Directory('${Directory.systemTemp.path}${Platform.pathSeparator}purelive_models'),
      bridge: offlineBridge,
      proxyResolver: modelDownloadProxyResolver,
      onChanged: () {
        if (_disposed) return;
        if (_prefs.enabled &&
            _prefs.mode == TranslationMode.localOffline &&
            _controller != null &&
            !_asrHotAttached &&
            offline.hasInstalledAsrBundle) {
          _asrHotAttached = true;
          unawaited(_configureActiveProviders());
        }
        notifyListeners();
      },
    );
    ready = _hydrateInitialState();
    unawaited(ready);
  }

  /// Coordinator for on-device ML Kit offline language packs and downloadable open-source model packs.
  late final TranslationOfflineController offline;

  /// Completes once initial persisted preferences and masked secrets have hydrated.
  late final Future<void> ready;

  static const String _cloudMetaKey = 'translation.cloud.v1';

  /// Persistent app store (`store.translation` + device-local `store.translation.secrets`).
  final LiveStore store;

  /// Optional live recorder watched for `playback > recording > translation` arbitration.
  final Recorder? recorder;

  /// Distribution flavor (`standard` ships 0 ONNX; `pureLiveAi` admits local offline).
  final TranslationBuildFlavor buildFlavor;

  /// Whether to register a [WidgetsBindingObserver] for background circuit-breaking.
  final bool observeLifecycle;

  final TranslationHttpClient? _injectedHttp;

  TranslationPreferences _prefs = const TranslationPreferences();
  CloudProviderSelection _cloud = const CloudProviderSelection();
  TranslationRuntimeSnapshot _snapshot = const TranslationRuntimeSnapshot();
  LiveCaptionEntry? _activeCaption;
  bool _positionEditing = false;
  bool _asrHotAttached = false;
  bool _testingConnection = false;
  String _connectionSummary = '尚未测试连接';
  String _maskedApiKey = '未配置';
  String _companionHost = '';
  bool _companionConnected = false;
  bool _lifecycleBound = false;
  bool _disposed = false;
  int _prefsWriteEpoch = 0;
  int _cloudWriteEpoch = 0;

  TranslationTimingStats _timings = TranslationTimingStats();
  int? _lastAsrDecodeMs;
  Timer? _telemetryTimer;
  final Stopwatch _sinceTelemetryUpdate = Stopwatch();
  late final _offlineText = OnDeviceOfflineTextTranslator(bridge: offline.bridge);

  // Lazy runtime components (all null when OFF).
  TranslationHttpClient? _http;
  MediaResourceArbiter? _arbiter;
  TranslationBudgetGuard? _sharedBudgetGuard;
  TranslationSessionController? _controller;
  StreamSubscription<TranslationRuntimeSnapshot>? _stateSub;
  StreamSubscription<LiveCaptionEntry?>? _captionSub;
  StreamSubscription<MessageTranslation>? _msgSub;
  StreamSubscription<List<RecordTask>>? _recorderSub;
  final Set<String> _activeRecordingIds = {};

  // Room & relay attachment state.
  TranslationRoomBinding? _attachedRoom;
  Object? _lastBoundInput;
  final RelayAudioTapBinding _relayBinding = RelayAudioTapBinding();
  int _roomInputGen = 0;

  // Recording subtitle export queue.
  RecordingSubtitleExporter? _recordingExporter;
  final Map<String, RecordingSubtitleJobState> _recordingJobs = {};

  /// Current portable translation preferences (default OFF).
  TranslationPreferences get preferences => _prefs;

  /// Non-secret cloud provider preset and model selection.
  CloudProviderSelection get cloudSelection => _cloud;

  /// Current runtime snapshot.
  TranslationRuntimeSnapshot get snapshot => _snapshot;

  /// Current active on-screen caption (null when OFF or cleared).
  LiveCaptionEntry? get activeCaption => _prefs.enabled ? _activeCaption : null;

  /// Whether caption position drag-edit mode is active.
  bool get positionEditing => _positionEditing;

  /// Whether a `testConnection()` probe is running.
  bool get testingConnection => _testingConnection;

  /// Latest human-readable connection test result.
  String get connectionSummary => _connectionSummary;

  /// UI-safe masked preview of the configured text provider API key.
  String get maskedApiKey => _maskedApiKey;

  /// Configured LAN Companion host URL (device-local).
  String get companionHost => _companionHost;

  /// Whether the LAN Companion host passed its latest health probe.
  bool get companionConnected => _companionConnected;

  /// Whether the live session controller is currently allocated (strictly false while OFF).
  bool get isRuntimeActive => _controller != null;

  /// Rolling live translation latency (TTFT, total ms) and 0 ms cache/fast-path metrics.
  TranslationLatencyMetrics get latencyMetrics => _controller?.latencyMetrics ?? const TranslationLatencyMetrics();

  /// Most recent successful translation, including quick translations while idle.
  int? get lastTranslateLatencyMs => _timings.lastTranslateLatencyMs;

  /// Exponentially weighted translation latency in milliseconds.
  int? get avgTranslateLatencyMs => _timings.avgTranslateLatencyMs;

  /// Time spent decoding the latest offline speech chunk.
  int? get lastAsrDecodeMs => _lastAsrDecodeMs;

  /// Number of translations served synchronously.
  int get fastPathHitCount => _timings.fastPathHitCount;

  /// Total completed translation samples.
  int get totalTranslatedCount => _timings.totalTranslatedCount;

  /// Percentage of completed translations that bypassed inference.
  int get fastPathHitRatePercent =>
      totalTranslatedCount == 0 ? 0 : (100 * fastPathHitCount / totalTranslatedCount).round().clamp(0, 100);

  /// Compact translation latency, preserving a real zero-millisecond hit.
  String get activeLatencyBadgeText => lastTranslateLatencyMs == null ? '待机' : '${lastTranslateLatencyMs}ms';

  // Deliver the first update on the next event turn, then coalesce bursts. Caption
  // and lifecycle notifications remain immediate and never wait for this timer.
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
    if (_disposed || !_prefs.enabled || _prefs.mode != TranslationMode.localOffline) return;
    _lastAsrDecodeMs = decodeMs;
    if (_prefs.showLatencyHud) _scheduleTelemetryUpdate();
  }

  /// Committed transcript entries for the current room.
  List<LiveCaptionEntry> get transcriptEntries {
    final ctrl = _controller;
    final room = _attachedRoom;
    if (ctrl == null || room == null) return const [];
    return ctrl.transcriptStore.entriesFor(room.room.identityKey);
  }

  /// Active room key, if attached.
  String get activeRoomKey => _attachedRoom?.room.identityKey ?? '';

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
      // Store may already be closed during fast widget/unit test teardown.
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
    await _refreshMaskedSecrets();
    unawaited(offline.refresh());
    if (_prefs.enabled && !_disposed) await _activateRuntime();
    if (!_disposed) notifyListeners();
  }

  Future<void> _refreshMaskedSecrets() async {
    final key = await store.translation.secrets.readApiKey(_cloud.textProviderKey);
    _maskedApiKey = (key == null || key.isEmpty) ? '未配置' : store.translation.secrets.maskSecret(key);
    final comp = await store.translation.secrets.readCompanionCredentials();
    _companionHost = comp?.host ?? '';
  }

  /// Updates portable preferences, lazily activating or completely tearing down runtime.
  /// Estimated cloud spend for today (in cents).
  int get estimatedDailyCostCents => _sharedBudgetGuard?.dailyCostCents.round() ?? 0;

  /// Estimated cloud spend for the current live session (in cents).
  int get estimatedSessionCostCents => _sharedBudgetGuard?.sessionCostCents.round() ?? 0;

  /// Persists [next] preferences and refreshes active translation providers.
  Future<void> updatePreferences(TranslationPreferences next) async {
    if (next.glossaryRevision != _prefs.glossaryRevision) {
      OnDeviceOfflineTextTranslator.clearCache();
    }
    final writeEpoch = ++_prefsWriteEpoch;
    final sanitized = buildFlavor == TranslationBuildFlavor.standard && next.mode == TranslationMode.localOffline
        ? next.copyWith(mode: TranslationMode.cloudByok)
        : next;
    _prefs = sanitized;
    await store.translation.save(sanitized);
    if (_disposed || writeEpoch != _prefsWriteEpoch) return;
    if (!sanitized.enabled) {
      _positionEditing = false;
      await _teardownLiveRuntime();
    } else {
      final ctrl = _controller;
      if (ctrl == null) {
        await _activateRuntime();
      } else {
        final prev = ctrl.preferences;
        final timingChanged =
            prev.latencyProfile != sanitized.latencyProfile || prev.showLatencyHud != sanitized.showLatencyHud;
        if (prev.mode != sanitized.mode || prev.latencyProfile != sanitized.latencyProfile) _lastAsrDecodeMs = null;
        await ctrl.updatePreferences(sanitized);
        if (_disposed || writeEpoch != _prefsWriteEpoch) return;
        // The controller already reopens offline ASR for a profile change.
        if (!timingChanged ||
            prev.mode != sanitized.mode ||
            prev.sourceLanguage != sanitized.sourceLanguage ||
            prev.targetLanguage != sanitized.targetLanguage) {
          await _configureActiveProviders();
        }
      }
    }
    if (!_disposed) notifyListeners();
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
  }) async {
    _cloudWriteEpoch++;
    _cloud = selection;
    await store.meta.set(_cloudMetaKey, jsonEncode(selection.toJson()));
    if (apiKey != null) await store.translation.secrets.writeApiKey(selection.textProviderKey, apiKey);
    if (customEndpoint != null) {
      await store.translation.secrets.writeCustomEndpoint(selection.textProviderKey, customEndpoint);
    }
    await _refreshMaskedSecrets();
    if (_prefs.enabled && _controller != null) await _configureActiveProviders();
    if (!_disposed) notifyListeners();
  }

  /// Saves device-local LAN Companion host, pairing token, and optional TLS fingerprint.
  Future<void> saveCompanionConfig({required String host, required String token, String tlsFingerprint = ''}) async {
    await store.translation.secrets.writeCompanionCredentials(host: host, token: token, tlsFingerprint: tlsFingerprint);
    await _refreshMaskedSecrets();
    if (_prefs.enabled && _controller != null) await _configureActiveProviders();
    if (!_disposed) notifyListeners();
  }

  /// Runs a real one-click health & latency probe against the configured provider.
  Future<ProviderHealthResult> testConnection() async {
    _testingConnection = true;
    _connectionSummary = '正在测速与校验凭据…';
    notifyListeners();
    try {
      final http = _http ??= _injectedHttp ?? IoTranslationHttpClient();
      final ProviderHealthResult res;
      if (_prefs.mode == TranslationMode.localOffline) {
        await offline.refresh();
        final offlineTx = OnDeviceOfflineTextTranslator(bridge: offline.bridge);
        res = await offlineTx.testConnection();
      } else if (_prefs.mode == TranslationMode.companion) {
        final client = await buildCompanionClient(secrets: store.translation.secrets, http: http);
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
        final translator = await buildCloudTextTranslator(
          cloud: _cloud,
          secrets: store.translation.secrets,
          http: http,
        );
        res = translator == null
            ? const ProviderHealthResult(
                ok: false,
                authenticated: false,
                latencyMs: 0,
                errorKind: TranslationErrorKind.authentication,
                message: '请先配置 API Key',
              )
            : await translator.testConnection();
        if (res.ok && translator is OpenAiCompatibleTextTranslator && http is StreamingTranslationHttpClient) {
          final probe = await translator.probeStreamingLatency(targetLanguage: _prefs.targetLanguage);
          final detail = res.message.isEmpty ? '${res.latencyMs} ms' : res.message;
          _connectionSummary = probe.ok
              ? '连接成功 · $detail · 实测首字 ${probe.ttftMs} ms / 整句 ${probe.totalMs} ms'
              : '连接成功 · $detail · 探针：${TranslationSyncIsolation.redactDiagnostic(probe.message)}';
          return res;
        }
      }
      final detail = res.message.isEmpty ? (res.errorKind?.name ?? 'unknown') : res.message;
      _connectionSummary = res.ok
          ? '连接成功 · ${res.latencyMs} ms${res.availableModels.isEmpty ? '' : ' · ${res.availableModels.length} 个模型'}'
          : '连接失败：${TranslationSyncIsolation.redactDiagnostic(detail)}';
      return res;
    } on Object catch (e) {
      final clean = TranslationSyncIsolation.redactDiagnostic(e.toString());
      _connectionSummary = '连接异常：$clean';
      return ProviderHealthResult(ok: false, authenticated: false, latencyMs: 0, message: clean);
    } finally {
      _testingConnection = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Runs a real end-to-end sample translation through the currently active engine
  /// (Offline ML Kit, Cloud OpenCode Go / DeepSeek / OpenAI / DeepL, or LAN Companion).
  Future<({bool ok, String translated, int latencyMs, String engine, String error})> quickTranslate(
    String sampleText,
  ) async {
    final text = sampleText.trim();
    if (text.isEmpty) {
      return (ok: false, translated: '', latencyMs: 0, engine: '', error: '请输入要试译的文本');
    }
    final sw = Stopwatch()..start();
    final timings = _timings;
    try {
      final http = _http ??= _injectedHttp ?? IoTranslationHttpClient();
      TextTranslator? translator;
      if (_prefs.mode == TranslationMode.localOffline) {
        translator = OnDeviceOfflineTextTranslator(bridge: offline.bridge);
      } else if (_prefs.mode == TranslationMode.companion) {
        final client = await buildCompanionClient(secrets: store.translation.secrets, http: http);
        translator = client?.asTextTranslator();
      } else {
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
        ),
      );
      await for (final ev in translator.translate(req)) {
        if (ev is TranslationResult && ev.translatedText.trim().isNotEmpty) {
          translatedText = ev.translatedText.trim();
        } else if (ev is TranslationFailure) {
          failureMsg = ev.error.message;
        }
      }
      // This probe owns its translator, so concurrent chat hits cannot affect its classification.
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
    }
  }

  /// Re-binds the active FLV/HLS audio tap & subtitle source once the room player's
  /// stream input arrives after initial `attachRoom`.
  Future<void> syncRoomInput() async {
    final room = _attachedRoom;
    if (room == null || !_prefs.enabled || _controller == null || _disposed) return;
    final currentInput = room.translationMediaInput;
    if (identical(currentInput, _lastBoundInput)) return;
    _lastBoundInput = currentInput;
    await _configureActiveProviders();
  }

  /// Attaches the active live room controller; zero side effects while translation is OFF.
  Future<void> attachRoom(TranslationRoomBinding roomController) async {
    if (identical(_attachedRoom, roomController)) return;
    _attachedRoom = roomController;
    _lastBoundInput = roomController.translationMediaInput;
    _roomInputGen++;
    if (!_prefs.enabled) return;
    if (_controller == null) {
      await _activateRuntime();
    } else {
      await _bindAttachedRoom();
    }
  }

  /// Detaches [roomController] when leaving the room, clearing old captions and relay taps.
  Future<void> detachRoom(TranslationRoomBinding roomController) async {
    if (!identical(_attachedRoom, roomController)) return;
    _attachedRoom = null;
    _lastAsrDecodeMs = null;
    _lastBoundInput = null;
    _relayBinding.detach();
    final hadCaption = _activeCaption != null;
    _activeCaption = null;
    if (_controller != null) await _controller!.enterRoom(roomKey: '');
    if (!_disposed && (hadCaption || _prefs.enabled)) {
      scheduleMicrotask(() {
        if (!_disposed) notifyListeners();
      });
    }
  }

  /// Synchronizes MultiView cell audio/focus state to enforce `activeSpeechLeaseCount <= 1`.
  Future<void> syncMultiview(TranslationMultiviewState mvState) async {
    if (!_prefs.enabled || _controller == null) return;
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
    await _controller!.updateMultiViewState(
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
    await _controller?.exitMultiViewMode();
  }

  /// Submits a read-only chat message for sidecar translation (never mutates [message]).
  void submitChatMessage(String presentationId, LiveMessage message) {
    final ctrl = _controller;
    if (!_prefs.enabled || ctrl == null || !_prefs.translateVisibleChat) return;
    if (message.type != LiveMessageType.chat || message.message.trim().isEmpty) return;
    unawaited(
      ctrl.handleChatMessage(
        TranslatableChatMessage(
          kind: TranslatableChatKind.text,
          plainText: message.message,
          senderName: message.userName,
        ),
        presentationId,
      ),
    );
  }

  /// Submits a read-only SuperChat for priority sidecar translation (never mutates [superChat]).
  void submitSuperChat(String presentationId, LiveSuperChatMessage superChat) {
    final ctrl = _controller;
    if (!_prefs.enabled || ctrl == null || !_prefs.translateSuperChat) return;
    if (superChat.message.trim().isEmpty) return;
    unawaited(
      ctrl.handleChatMessage(
        TranslatableChatMessage(
          kind: TranslatableChatKind.superChat,
          plainText: superChat.message,
          senderName: superChat.userName,
        ),
        presentationId,
      ),
    );
  }

  /// Looks up a read-only sidecar translation for `(roomKey, presentationId)`.
  MessageTranslation? lookupMessageTranslation(String roomKey, String presentationId) =>
      _prefs.enabled ? _controller?.messageStore.lookup(roomKey, presentationId) : null;

  /// Clears stored transcript lines for the current room.
  void clearTranscript() {
    if (activeRoomKey.isEmpty) return;
    _controller?.transcriptStore.clearRoom(activeRoomKey);
    notifyListeners();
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
  }) {
    _arbiter ??= MediaResourceArbiter();
    _ensureRecorderSubscription();
    _recordingExporter ??= RecordingSubtitleExporter(resourceGate: ArbiterSubtitleResourceGate(_arbiter!));
    return _recordingExporter!.export(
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
        if (!_disposed) notifyListeners();
      },
    );
  }

  Future<void> _activateRuntime() async {
    if (_controller != null || _disposed) return;
    if (observeLifecycle && !_lifecycleBound) {
      WidgetsBinding.instance.addObserver(this);
      _lifecycleBound = true;
    }
    _arbiter ??= MediaResourceArbiter();
    _sharedBudgetGuard ??= TranslationBudgetGuard();
    _ensureRecorderSubscription();

    final ctrl = TranslationSessionController(
      initialPreferences: _prefs,
      resourceArbiter: _arbiter,
      budgetGuard: _sharedBudgetGuard,
      deviceProfile: DeviceTranslationProfile(buildFlavor: buildFlavor),
      lowLatencyStabilizer: true,
      timingStats: _timings,
      // A streaming batch can finish well after the first sidecar result was delivered.
      onChatTiming: _scheduleTelemetryUpdate,
      instantResolver: (text, target) => _offlineText.tryTranslateInstantSync(
        text,
        targetLanguage: target,
        sourceLanguage: _prefs.sourceLanguage,
        glossary: _prefs.glossary,
        roomKey: activeRoomKey,
        streamerKey: _attachedRoom?.room.nick ?? '',
      ),
    );
    _controller = ctrl;
    _stateSub = ctrl.stateStream.listen((snap) {
      _snapshot = snap;
      if (!_disposed) notifyListeners();
    });
    _captionSub = ctrl.captionStream.listen((cap) {
      _activeCaption = cap;
      if (!_disposed) notifyListeners();
    });
    _msgSub = ctrl.messageStore.updates.listen((_) => _scheduleTelemetryUpdate());
    if (_attachedRoom != null) {
      await _bindAttachedRoom();
    } else {
      await _configureActiveProviders();
    }
  }

  Future<void> _configureActiveProviders() async {
    final ctrl = _controller;
    if (ctrl == null || _disposed) return;
    final http = _http ??= _injectedHttp ?? IoTranslationHttpClient();
    TextTranslator? text;
    SpeechProvider? speech;
    if (_prefs.mode == TranslationMode.localOffline) {
      text = _offlineText;
      final targetLang = _prefs.targetLanguage;
      final srcLang = _prefs.sourceLanguage == 'auto' ? 'en' : _prefs.sourceLanguage;
      unawaited(offline.bridge.warmUp(from: srcLang, to: targetLang));
      if (srcLang != 'ja' && offline.installedLanguages.contains('ja')) {
        unawaited(offline.bridge.warmUp(from: 'ja', to: targetLang));
      }
      final asrBundle = offline.resolveInstalledAsrBundle();
      _asrHotAttached = asrBundle != null;
      if (asrBundle != null) {
        speech = SherpaOnnxOfflineSpeechProvider(
          bundle: asrBundle,
          latencyProfileProvider: () => _prefs.latencyProfile,
          onAsrDecodeTiming: _recordAsrDecode,
        );
      }
    } else if (_prefs.mode == TranslationMode.companion) {
      final client = await buildCompanionClient(secrets: store.translation.secrets, http: http);
      text = client?.asTextTranslator();
      speech = client;
    } else if (_prefs.mode == TranslationMode.cloudByok) {
      text = await buildCloudTextTranslator(cloud: _cloud, secrets: store.translation.secrets, http: http);
      speech = await buildCloudSpeechProvider(cloud: _cloud, secrets: store.translation.secrets, http: http);
    }
    _lastBoundInput = _attachedRoom?.translationMediaInput;
    await ctrl.configureEndpoints(
      textTranslator: text,
      speechProvider: speech,
      subtitleSource: _attachedRoom?.translationSubtitleSource,
      audioSource: _relayBinding.attach(_attachedRoom),
      textModel: _cloud.textModel,
    );
  }

  Future<void> _bindAttachedRoom() async {
    final room = _attachedRoom;
    final ctrl = _controller;
    if (room == null || ctrl == null) return;
    await _configureActiveProviders();
    await ctrl.enterRoom(
      roomKey: room.room.identityKey,
      streamerName: room.room.nick,
      roomTitle: room.room.title,
      inputGeneration: _roomInputGen,
    );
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
    _relayBinding.detach();
    _activeCaption = null;
    _snapshot = const TranslationRuntimeSnapshot();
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
    await ctrl?.dispose();
    if (_recordingJobs.values.every((j) => j.phase == RecordingSubtitlePhase.completed)) {
      await _recorderSub?.cancel();
      _recorderSub = null;
      _activeRecordingIds.clear();
    }
    if (_lifecycleBound) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleBound = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ctrl = _controller;
    if (ctrl == null || !_prefs.enabled) return;
    final bg =
        state == AppLifecycleState.paused || state == AppLifecycleState.hidden || state == AppLifecycleState.inactive;
    unawaited(ctrl.onAppBackgrounded(backgrounded: bg));
  }

  @override
  void dispose() {
    _disposed = true;
    _telemetryTimer?.cancel();
    if (_lifecycleBound) {
      WidgetsBinding.instance.removeObserver(this);
      _lifecycleBound = false;
    }
    _relayBinding.detach();
    unawaited(_recorderSub?.cancel());
    unawaited(_stateSub?.cancel());
    unawaited(_captionSub?.cancel());
    unawaited(_msgSub?.cancel());
    unawaited(_controller?.dispose());
    if (_injectedHttp == null && _http is IoTranslationHttpClient) {
      (_http! as IoTranslationHttpClient).close();
    }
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
  );
  ref.onDispose(host.dispose);
  return host;
});
