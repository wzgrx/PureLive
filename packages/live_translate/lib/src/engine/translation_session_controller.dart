import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;

import 'package:live_translate/src/contracts/audio_contracts.dart';
import 'package:live_translate/src/contracts/provider_contracts.dart';
import 'package:live_translate/src/contracts/runtime_models.dart';
import 'package:live_translate/src/contracts/subtitle_contracts.dart';
import 'package:live_translate/src/contracts/translation_enums_and_catalog.dart';
import 'package:live_translate/src/contracts/translation_preferences.dart';
import 'package:live_translate/src/contracts/translation_time.dart';
import 'package:live_translate/src/engine/asr_text_post_processor.dart';
import 'package:live_translate/src/engine/glossary_resolver.dart';
import 'package:live_translate/src/engine/hypothesis_stabilizer.dart';
import 'package:live_translate/src/engine/live_caption_sync_scheduler.dart';
import 'package:live_translate/src/engine/media_resource_arbiter.dart';
import 'package:live_translate/src/engine/message_batcher.dart';
import 'package:live_translate/src/engine/message_translation_store.dart';
import 'package:live_translate/src/engine/multiview_lease_resolver.dart';
import 'package:live_translate/src/engine/serial_audio_sender.dart';
import 'package:live_translate/src/engine/silence_hallucination_gate.dart';
import 'package:live_translate/src/engine/slang_glossary_catalog.dart';
import 'package:live_translate/src/engine/subtitle_normalizer.dart';
import 'package:live_translate/src/engine/translation_budget_guard.dart';
import 'package:live_translate/src/engine/translation_timeline.dart';
import 'package:live_translate/src/engine/utterance_translation_cache.dart';
import 'package:live_translate/src/providers/openai_compatible_translator.dart';

part 'session_reconcile.dart';
part 'session_subtitle_pipeline.dart';
part 'session_speech_pipeline.dart';
part 'session_text_dispatch.dart';

final class _InFlightCaptionTranslation {
  new({
    required this.subscription,
    required this.completer,
    required this.cancelToken,
    required this.isFromExistingSubtitle,
  });

  final StreamSubscription<TranslationEvent> subscription;
  final Completer<void> completer;
  final TranslationCancelToken cancelToken;
  final bool isFromExistingSubtitle;

  void cancelSynchronously() {
    cancelToken.cancel();
    unawaited(subscription.cancel().catchError((Object _) {}));
    if (!completer.isCompleted) completer.complete();
  }
}

final class _PendingOfflineMtJob {
  const new({
    required this.identity,
    required this.sourceText,
    required this.stablePrefix,
    required this.isFromExistingSubtitle,
    required this.dispatchGen,
    required this.textEpoch,
    required this.displaySeq,
    this.unstableTail = '',
    this.previewText,
    this.isPreview = false,
    this.detectedSourceLanguage = '',
  });

  final CaptionIdentity identity;
  final String sourceText;
  final String stablePrefix;
  final String unstableTail;
  final String? previewText;
  final bool isPreview;
  final bool isFromExistingSubtitle;
  final int dispatchGen;
  final int textEpoch;
  final int displaySeq;
  final String detectedSourceLanguage;
}

/// Session timing shared with one-off translations even when speech is inactive.
final class TranslationTimingStats {
  /// Latest completed translation in milliseconds.
  int? get lastTranslateLatencyMs => _last;
  int? _last;

  /// Exponentially weighted mean with a 20% weight on the latest sample.
  int? get avgTranslateLatencyMs => _average?.round();
  double? _average;

  /// Translations served without provider inference.
  int get fastPathHitCount => _hits;
  int _hits = 0;

  /// Successful instant translations, provider batches and caption requests.
  int get totalTranslatedCount => _total;
  int _total = 0;

  /// Adds one completed translation, including genuine zero-duration samples.
  void recordLatencySample(int latencyMs, {required bool fastPath}) {
    final value = latencyMs < 0 ? 0 : latencyMs;
    _last = value;
    final previous = _average;
    _average = previous == null ? value.toDouble() : previous + 0.2 * (value - previous);
    _total++;
    if (fastPath) _hits++;
  }
}

/// Master pure-Dart real-time translation orchestrator.
///
/// Enforces:
/// - Default OFF == strictly zero overhead and synchronous cancellation on disable.
/// - Multi-dimensional epoch isolation across rooms, sources, seeks, audio tracks, and providers.
/// - MultiView single speech lease (`<= 1`) with 300ms handoff debounce.
/// - Recording preemption (`playback > recording > translation`).
/// - Shared cloud budget guard with atomic pre-dispatch reservations & settlement.
/// - PureLive AI offline guardrails (shared `<= 2` threads, never auto-switches to paid cloud).
final class TranslationSessionController {
  /// Creates a translation session controller.
  new({
    TranslationPreferences initialPreferences = const TranslationPreferences(),
    bool? initialIsLandscapeViewport,
    this._deviceProfile = const DeviceTranslationProfile(),
    MediaResourceArbiter? resourceArbiter,
    SubtitleRenderArbiter? renderArbiter,
    CaptionTranscriptStore? transcriptStore,
    MessageTranslationStore? messageStore,
    OfflineExecutionBudget? offlineExecutionBudget,
    TranslationBudgetGuard? budgetGuard,
    Duration leaseDebounce = const Duration(milliseconds: 300),
    int Function()? monotonicClockUs,
    DateTime Function()? calendarClock,
    bool lowLatencyStabilizer = false,
    String? Function(String sourceText, String targetLanguage)? instantResolver,
    TranslationTimingStats? timingStats,
    void Function()? onChatTiming,
    void Function(List<String> presentationIds, String reason)? onChatSettledWithoutTranslation,
    this._vadEvaluator,
  }) : _prefs = initialPreferences,
       _isLandscapeViewport = initialIsLandscapeViewport,
       resourceArbiter = resourceArbiter ?? MediaResourceArbiter(),
       renderArbiter = renderArbiter ?? SubtitleRenderArbiter(),
       transcriptStore = transcriptStore ?? CaptionTranscriptStore(),
       messageStore = messageStore ?? MessageTranslationStore(),
       offlineExecutionBudget = offlineExecutionBudget ?? OfflineExecutionBudget(),
       _timingStats = timingStats ?? TranslationTimingStats(),
       _lowLatencyStabilizer = lowLatencyStabilizer,
       _stabilizer = _createStabilizer(initialPreferences.latencyProfile, lowLatencyStabilizer),
       utteranceCache = UtteranceTranslationCache(clock: calendarClock),
       _monotonicClockUs = monotonicClockUs ?? TranslationClock.nowUs {
    this.budgetGuard = budgetGuard ?? TranslationBudgetGuard(calendarClock: calendarClock);
    _captionSyncScheduler = LiveCaptionSyncScheduler(
      timeline: timeline,
      nowMonotonic: _nowMonotonic,
      onRelease: _commitDisplayedCaption,
      speechOffsetMs: () => _prefs.speechOffsetMs,
    );
    _messageBatcher = MessageBatcher(
      store: this.messageStore,
      clock: calendarClock,
      batchWindowResolver: _batchWindow,
      shouldDeferRegularChat: () => hasActiveSpeechTranslationWork,
      instantResolver: (text, target) =>
          _prefs.mode == TranslationMode.localOffline ? instantResolver?.call(text, target) : null,
      onTranslationTiming: (ms, {required fastPath}) {
        recordLatencySample(ms, fastPath: fastPath);
        onChatTiming?.call();
      },
      onItemsSettledWithoutTranslation: onChatSettledWithoutTranslation,
    );
    _leaseResolver = MultiViewLeaseResolver(acquireDebounce: leaseDebounce, onLeaseChanged: _handleLeaseChanged);
    _silenceGate = SilenceHallucinationGate(level: _prefs.silenceGateLevel);
    this.resourceArbiter.addAvailabilityListener(_onArbiterAvailable);
    this.offlineExecutionBudget.addAvailabilityListener(_onOfflineBudgetAvailable);
    _snapshot = _computeSnapshot();
  }

  /// Global media resource arbiter (`playback > recording > translation`).
  final MediaResourceArbiter resourceArbiter;

  /// Single-owner visual subtitle render arbiter.
  final SubtitleRenderArbiter renderArbiter;

  /// Bounded per-room committed caption transcript store.
  final CaptionTranscriptStore transcriptStore;

  /// Bounded read-only chat/SuperChat sidecar translation store.
  final MessageTranslationStore messageStore;

  /// Shared offline execution thread budget (`<= 2` threads).
  final OfflineExecutionBudget offlineExecutionBudget;
  final int Function() _monotonicClockUs;
  final bool? Function(TimedAudioFrame frame)? _vadEvaluator;

  /// Four-domain microsecond timeline mapper and epoch fence.
  final TranslationTimeline timeline = TranslationTimeline();

  /// Embedded/VOD/YouTube roll-up subtitle deduplicator.
  final SubtitleNormalizer subtitleNormalizer = SubtitleNormalizer();

  /// `LocalAgreement-n` and native-final speech stabilizer.
  HypothesisStabilizer get stabilizer => _stabilizer;
  HypothesisStabilizer _stabilizer;
  final bool _lowLatencyStabilizer;

  static HypothesisStabilizer _createStabilizer(TranslationLatencyProfile profile, bool lowLatency) =>
      HypothesisStabilizer(
        minPreviewGrowthChars: lowLatency ? 2 : 4,
        minPreviewIntervalUs: switch (profile) {
          TranslationLatencyProfile.ultraLow => 160000,
          TranslationLatencyProfile.balanced => 350000,
          TranslationLatencyProfile.accurate => 700000,
        },
      );

  Timer? _previewTimer;
  ({String id, String text, int timeUs})? _lastSpeculation;
  int _latestPreviewSeq = 0;

  /// Bounded TTL LRU utterance cache for 0 ms repeated livestream caption hits.
  final UtteranceTranslationCache utteranceCache;

  /// Rolling TTFT, end-to-end latency, and zero-latency fast-path metrics tracker.
  final TranslationLatencyTracker _latencyTracker = TranslationLatencyTracker();

  final Map<String, ({String sourceText, String translatedText, String contextSig})> _previewTranslations = {};

  /// Shared cloud session & daily budget guard.
  late final TranslationBudgetGuard budgetGuard;
  late final MessageBatcher _messageBatcher;
  late final MultiViewLeaseResolver _leaseResolver;
  late final SilenceHallucinationGate _silenceGate;

  final StreamController<TranslationRuntimeSnapshot> _stateController =
      StreamController<TranslationRuntimeSnapshot>.broadcast();
  final StreamController<LiveCaptionEntry?> _captionController = StreamController<LiveCaptionEntry?>.broadcast();

  TranslationPreferences _prefs;
  bool? _isLandscapeViewport;
  Map<String, String>? _resolvedGlossary;
  List<GlossaryEntry>? _resolvedGlossaryEntries;
  DeviceTranslationProfile _deviceProfile;
  TranslationRuntimeSnapshot _snapshot = const TranslationRuntimeSnapshot();
  late final LiveCaptionSyncScheduler _captionSyncScheduler;
  LiveCaptionEntry? _latestLogicalCaption;
  LiveCaptionEntry? _currentCaption;
  Timer? _captionHoldTimer;

  /// Whether the player has supplied a valid playback position.
  bool get hasLivePlaybackClock => timeline.hasPlaybackClock;

  /// Live speech revisions waiting for presentation.
  int get pendingScheduledCaptionCount => _captionSyncScheduler.pendingCount;

  LiveCaptionEntry? get _activeCaption => _currentCaption;

  // All caption publications, including subtitle cues and seek restores, go through this setter.
  set _activeCaption(LiveCaptionEntry? entry) {
    _cancelCaptionHold();
    _currentCaption = entry;
    if (entry != null && _prefs.captionHoldSeconds > 0) {
      // Committed captions use exact user hold time; in-progress previews also auto-clear
      // if the speaker goes silent without emitting an endpoint so captions never freeze.
      final holdSeconds = entry.phase == CaptionPhase.committed
          ? _prefs.captionHoldSeconds
          : math.max<int>(_prefs.captionHoldSeconds, 6);
      _captionHoldTimer = Timer(Duration(seconds: holdSeconds), () {
        if (!_disposed && identical(_activeCaption, entry)) {
          if (identical(_latestLogicalCaption, entry)) _latestLogicalCaption = null;
          _commitDisplayedCaption(null);
        }
      });
    }
  }

  void _cancelCaptionHold() {
    _captionHoldTimer?.cancel();
    _captionHoldTimer = null;
  }

  String _roomKey = '';
  String _roomTitle = '';
  String _streamerName = '';
  String _category = '';
  String _playerId = 'primary';
  int _roomInputGeneration = 0;

  TextTranslator? _textTranslator;
  SpeechProvider? _speechProvider;
  String? _effectiveAsrLanguage;
  AudioSource? _audioSource;
  SubtitleTrackSource? _subtitleSource;
  String _activeTextModel = '';

  // Cancelled in `_teardownSubtitlePipeline` and `dispose`.
  // ignore: cancel_subscriptions
  StreamSubscription<SubtitleCueEvent>? _subtitleSub;
  // Cancelled in `_teardownSubtitlePipeline` and `dispose`.
  // ignore: cancel_subscriptions
  StreamSubscription<List<SubtitleTrackInfo>>? _subtitleTrackSub;
  int _subtitleStartupGen = 0;
  bool _hasUsableTextSubtitleTrack = false;
  String? _selectedSubtitleTrackId;
  bool _startingSubtitle = false;

  // Cancelled in `_teardownSpeechPipeline` and `dispose`.
  // ignore: cancel_subscriptions
  StreamSubscription<AudioEvent>? _audioSub;
  // Cancelled in `_teardownSpeechPipeline` and `dispose`.
  // ignore: cancel_subscriptions
  StreamSubscription<SpeechEvent>? _speechSub;
  SpeechSession? _runningSpeechSession;
  SpeechSession? get _speechSession => _runningSpeechSession;

  set _speechSession(SpeechSession? session) {
    if (session == null) {
      _captionSyncScheduler.discardPartials();
      if (_latestLogicalCaption?.phase != CaptionPhase.committed) _latestLogicalCaption = null;
    }
    if (session == null && _runningSpeechSession != null && _activeCaption?.isFromExistingSubtitle == false) {
      if (_disposed) {
        _cancelCaptionHold();
      } else if (_activeCaption?.phase != CaptionPhase.committed) {
        // Never leave a partial/draft speech token (e.g. "I") frozen on screen
        // when the speech session tears down on pause or reconnect.
        _commitDisplayedCaption(null);
      }
      // Keep the hold timer alive for committed speech captions so they expire
      // cleanly after `captionHoldSeconds` rather than sticking permanently.
    }
    _runningSpeechSession = session;
  }

  SerialAudioSender? _audioSender;
  MediaResourcePermit? _speechPermit;
  OfflineThreadPermit? _offlineAsrPermit;
  AudioFormat? _negotiatedAudioFormat;
  SpeechMode? _activeSpeechMode;
  TranslationMode? _activeSpeechBillingMode;
  double _activeSpeechCentsPerMinute = 0.6;
  double _activeSpeechReservedCents = 0;
  TranslationCancelToken? _pendingSpeechOpenCancelToken;
  TranslationCancelToken? _activeSpeechCancelToken;
  int _speechStartupGen = 0;
  int _speechSessionGen = 0;
  bool _openingSpeech = false;
  int _activeSpeechUnbilledAudioUs = 0;
  int? _gracefulFinishingStartupGen;
  Completer<void>? _gracefulIdleCompleter;
  final Map<String, String> _pendingDirectSpeechSource = {};
  final LinkedHashMap<String, ({int lastRev, bool committed, int displaySeq})> _directTranslationState =
      LinkedHashMap();
  final Set<String> _evictedDirectTranslationIds = {};
  int _evictedDirectTranslationMaxSeq = 0;
  bool _offlineAsrWaitingForBudget = false;
  bool _evidenceConsumeScheduled = false;
  MediaTimeUs? _pendingConsumeEndUs;
  int _consecutiveUnsupportedAudioGaps = 0;
  String _unsupportedAudioReason = '';

  int _dispatchGeneration = 0;
  int _textProviderEpoch = 0;
  int _subtitleSourceEpoch = 0;
  final Map<String, int> _subtitleOwnershipAcquireGenByPlayer = {};
  int _nextSubtitleAcquireGen = 0;
  int _roomTransitionGen = 0;
  int _multiViewTransitionGen = 0;
  int _endpointTransitionGen = 0;
  final Set<_InFlightCaptionTranslation> _inFlightCaptionTranslations = {};
  final Queue<_PendingOfflineMtJob> _pendingOfflineMtQueue = Queue();
  _PendingOfflineMtJob? _pendingOfflinePreviewJob;
  static const int _maxPendingOfflineMtJobs = 8;
  final Set<OfflineThreadPermit> _ownedOfflinePermits = {};
  bool _offlineDrainScheduled = false;
  int _inFlightNativePreviewCount = 0;
  String? _latestSpeechUtteranceId;
  TranslationEpoch? _latestSpeechEpoch;
  bool _latestSpeechCommitted = false;

  bool _reconciling = false;
  bool _reconcilePending = false;

  bool _backgrounded = false;
  bool _screenLocked = false;
  bool _playbackPaused = false;
  bool _standaloneOrCastWithoutSyncAudio = false;
  bool _multiViewMode = false;
  bool _previewDisabledByGuardrail = false;
  bool _localMtDisabledByGuardrail = false;
  bool _localAsrDisabledByGuardrail = false;
  double _currentRtf = 0;
  MonotonicTimeUs? _lastRtfSampleAtUs;
  MonotonicTimeUs? _rtfOverloadSinceUs;
  final Queue<({int timeUs, int inferUs, int audioUs})> _rtfWindow = Queue();
  static const int _rtfWindowSpanUs = 10 * 1000000;
  int _estimatedAiMemoryBytes = 0;
  bool _deviceLowMemory = false;
  ThermalSeverity _thermalSeverity = ThermalSeverity.nominal;
  int _consecutiveTranslationFailures = 0;
  int _requestSeq = 0;
  int _latestDisplaySeq = 0;
  int _activeOverlayDisplaySeq = 0;
  int _activeCommittedDisplaySeq = 0;
  final Set<String> _activeStreamingCommittedIds = {};
  bool _disposed = false;

  final List<CommittedSentence> _contextWindow = [];

  /// Broadcast stream of runtime state snapshots.
  Stream<TranslationRuntimeSnapshot> get stateStream => _stateController.stream;

  /// Broadcast stream of active overlay caption entries (`null` clears overlay).
  Stream<LiveCaptionEntry?> get captionStream => _captionController.stream;

  /// Latest runtime snapshot.
  TranslationRuntimeSnapshot get snapshot => _snapshot;

  /// Synchronizes the controller's room input generation with host input transitions
  /// so MultiView leases always match the live input epoch.
  void syncRoomInputGeneration(int generation) {
    if (generation > 0) _roomInputGeneration = generation;
  }

  /// Updates the live device capability profile (RAM, ABI, hardware video decoder status).
  // ignore: use_setters_to_change_properties
  void updateDeviceProfile(DeviceTranslationProfile profile) {
    _deviceProfile = profile;
  }

  /// Current active user preferences.
  TranslationPreferences get preferences => _prefs;

  /// Current viewport orientation, or null while the host has not reported it.
  bool? get isLandscapeViewport => _isLandscapeViewport;

  /// Updates caption demand without changing the saved display preferences.
  Future<void> setViewportOrientation({required bool? isLandscape}) async {
    if (_disposed || _isLandscapeViewport == isLandscape) return;
    _isLandscapeViewport = isLandscape;
    if (_prefs.enabled) {
      await _requestReconcile();
    } else {
      _emitSnapshot(_computeSnapshot());
    }
  }

  /// Currently displayed live caption entry, if any.
  LiveCaptionEntry? get activeCaption => _activeCaption;

  /// Rolling latency and zero-latency cache/fast-path telemetry snapshot.
  TranslationLatencyMetrics get latencyMetrics => _latencyTracker.snapshot();

  final TranslationTimingStats _timingStats;

  /// Latest successful chat, caption or quick translation latency.
  int? get lastTranslateLatencyMs => _timingStats.lastTranslateLatencyMs;

  /// Exponentially weighted translation latency in milliseconds.
  int? get avgTranslateLatencyMs => _timingStats.avgTranslateLatencyMs;

  /// Count of successful instant hits.
  int get fastPathHitCount => _timingStats.fastPathHitCount;

  /// Total completed translation samples, including instant hits.
  int get totalTranslatedCount => _timingStats.totalTranslatedCount;

  /// Records one completed translation without inferring cache hits from elapsed time.
  void recordLatencySample(int latencyMs, {required bool fastPath}) {
    if (!_disposed) _timingStats.recordLatencySample(latencyMs, fastPath: fastPath);
  }

  /// Chat and SuperChat micro-batcher.
  MessageBatcher get messageBatcher => _messageBatcher;

  /// Whether live speech translation is queued or in flight, excluding existing subtitle cues.
  bool get hasActiveSpeechTranslationWork =>
      !_disposed &&
      _prefs.enabled &&
      !_isSuspended() &&
      (_inFlightNativePreviewCount > 0 ||
          _pendingOfflinePreviewJob != null ||
          _pendingOfflineMtQueue.any((j) => !j.isFromExistingSubtitle) ||
          _inFlightCaptionTranslations.any((h) => !h.isFromExistingSubtitle));

  /// MultiView single speech lease resolver.
  MultiViewLeaseResolver get leaseResolver => _leaseResolver;

  /// Maximum shared offline execution threads (`<= 2`).
  int get sharedOfflineThreadBudget => offlineExecutionBudget.maxSharedThreads;

  /// Currently negotiated audio capture format, if speech pipeline is open.
  AudioFormat? get negotiatedAudioFormat => _negotiatedAudioFormat;

  /// Currently negotiated speech mode, if speech pipeline is open.
  SpeechMode? get activeSpeechMode => _activeSpeechMode;

  /// Active speech audio consumer count (`0` or `1`).
  int get activeSpeechAudioConsumerCount => _audioSub == null ? 0 : 1;

  /// Active speech lease count (strictly `<= 1`).
  int get activeSpeechLeaseCount => _multiViewMode
      ? _leaseResolver.activeSpeechLeaseCount
      : resourceArbiter.activePermitsOf(MediaResourceKind.liveSpeechTranslation);

  MonotonicTimeUs _nowMonotonic() => MonotonicTimeUs(_monotonicClockUs());

  TextTranslator? get _compatibleTextTranslator {
    final t = _textTranslator;
    if (t == null || t.mode != _prefs.mode) return null;
    if (t.mode == TranslationMode.localOffline && _deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi) {
      return null;
    }
    return t;
  }

  SpeechProvider? get _compatibleSpeechProvider {
    final s = _speechProvider;
    if (s == null || s.mode != _prefs.mode) return null;
    if (s.mode == TranslationMode.localOffline && _deviceProfile.buildFlavor != TranslationBuildFlavor.pureLiveAi) {
      return null;
    }
    return s;
  }

  TranslationDisplayMode get _requestedSpeechDisplayMode => switch (_isLandscapeViewport) {
    true => _prefs.effectiveLandscapeCaptionDisplayMode,
    false => _prefs.displayMode,
    null => _prefs.needsPortraitCaptionTranslation ? _prefs.displayMode : _prefs.effectiveLandscapeCaptionDisplayMode,
  };

  ({SpeechMode mode, AudioFormat format})? _negotiateSpeechPlan({
    required AudioSource source,
    required SpeechProvider provider,
  }) {
    final modes = provider.capabilities.modes;
    if (modes.isEmpty) return null;

    final display = _requestedSpeechDisplayMode;
    final canTranslateDirectly =
        display != TranslationDisplayMode.sourceOnly && modes.contains(SpeechMode.directTranslation);
    final wantsDirect =
        canTranslateDirectly && (display == TranslationDisplayMode.targetOnly || _compatibleTextTranslator == null);

    final orderedModes = <SpeechMode>[
      if (wantsDirect) SpeechMode.directTranslation,
      if (modes.contains(SpeechMode.streamingAsr)) SpeechMode.streamingAsr,
      if (modes.contains(SpeechMode.chunkedAsr)) SpeechMode.chunkedAsr,
      if (canTranslateDirectly && !wantsDirect) SpeechMode.directTranslation,
    ];

    final srcFormats = source.capabilities.supportedFormats;
    for (final mode in orderedModes) {
      final modeFormats = provider.capabilities.formatsForMode(mode);
      for (final pf in modeFormats) {
        if (srcFormats.contains(pf)) return (mode: mode, format: pf);
      }
    }
    return null;
  }

  /// Releases all pipelines, timers, permits, and stream controllers owned by this controller.
  Future<void> dispose() async {
    _disposed = true;
    _captionSyncScheduler.dispose();
    _latestLogicalCaption = null;
    _cancelCaptionHold();
    _dispatchGeneration++;
    _speechStartupGen++;
    _subtitleStartupGen++;
    resourceArbiter.removeAvailabilityListener(_onArbiterAvailable);
    offlineExecutionBudget.removeAvailabilityListener(_onOfflineBudgetAvailable);
    _leaseResolver.dispose();
    _cancelInFlightCaptionTranslations();
    _messageBatcher.dispose();
    await _teardownActivePipelines(releaseRenderOwnership: true);
    for (final p in _ownedOfflinePermits.toList(growable: false)) {
      p.release();
    }
    _ownedOfflinePermits.clear();
    _previewTranslations.clear();
    utteranceCache.clear();
    await _stateController.close();
    await _captionController.close();
    await messageStore.dispose();
  }
}
