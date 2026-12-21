import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:astra_adapters/recordings.dart' show matchesRecordedText;
import 'package:astra_adapters/astra_adapters.dart'
    show
        RecordingAudioPostProcessor,
        RecordingSubtitleCue,
        RecordingSubtitleExporter,
        SubtitleResourceGate,
        SubtitleResourcePermit;
import 'package:astra_application/astra_application.dart';
import 'package:astra_speech/astra_speech.dart' as local_ai;
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/android_decoder.dart' show AndroidDecoder;
import 'package:astra_media/android_playback_audio.dart';
import 'package:astra_media/astra_media.dart' show MpvDecoder;
import 'package:astra_presentation/astra_presentation.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

import 'package:astra_adapters/local_exchange.dart' show LocalDirectory, LocalService;

import 'local_discovery.dart';
import 'offline_device.dart';
import 'offline_thermal.dart';
import 'offline_model_catalog.dart';
import 'playback_pcm.dart';
import 'recording_pcm.dart';

part 'offline_model_transfer.dart';
part 'offline_model_bundle.dart';
part 'offline_speech.dart';
part 'offline_text.dart';

/// Callback used to export/share a generated `.srt` file path (never the source video).
typedef ExportSubtitleFileCallback = Future<bool> Function(File subtitleFile);

/// Callback used to reveal/open the directory containing generated `.srt` files.
typedef OpenSubtitleFolderCallback = Future<bool> Function(Directory directory);

/// Optional LAN discovery probe returning candidate Companion endpoint URIs.
typedef CompanionDiscoveryCallback = Future<List<Uri>> Function();

/// Optional offline model installer callback invoked for user-triggered downloads.
typedef OfflineModelInstallerCallback = Future<bool> Function(
  OfflineModelItem item,
  Directory targetDir,
);

/// Optional FFmpeg PCM extraction command override for recording post-processing.
typedef RecordingAudioExtractor = Future<Process> Function(
  File mediaFile,
  Duration? startOffset,
);

/// Immutable snapshot of non-secret cloud provider configuration (P0-1 / P0-2).
final class _CloudConfigSnapshot {
  const _CloudConfigSnapshot({
    required this.revision,
    required this.textProviderId,
    required this.speechProviderId,
    required this.textModel,
    required this.speechModel,
    required this.speechSharesTextCredentials,
  });

  final int revision;
  final String textProviderId;
  final String speechProviderId;
  final String textModel;
  final String speechModel;
  final bool speechSharesTextCredentials;
}

/// Complete, transactionally consistent cloud configuration + sealed credentials bundle (P0-2).
final class _AtomicCloudBundle {
  const _AtomicCloudBundle({
    required this.config,
    required this.textApiKey,
    required this.textEndpoint,
    required this.speechApiKey,
    required this.speechEndpoint,
  });

  final _CloudConfigSnapshot config;
  final String textApiKey;
  final String? textEndpoint;
  final String speechApiKey;
  final String? speechEndpoint;
}

/// Honest hardware admission probe result (P1-11 / P1-16).
final class HardwareAdmissionProbe {
  const HardwareAdmissionProbe({
    required this.ramBytes,
    required this.isArm64,
    required this.hardwareVideoDecodeVerified,
  });

  final int ramBytes;
  final bool isArm64;
  final bool hardwareVideoDecodeVerified;

  int get ramGbFloor => ramBytes <= 0 ? 0 : ramBytes ~/ (1024 * 1024 * 1024);

  bool get admitted =>
      isArm64 &&
      hardwareVideoDecodeVerified &&
      ramBytes >= 6 * 1024 * 1024 * 1024;
}

/// Client-level assembly implementing [TranslationHost] with:
/// - **P0-1 Explicit Opt-In Credential Sharing (`false` default)**: Text and speech
///   `(providerId, apiKey, endpoint, model)` are strictly isolated unless the user
///   explicitly opts into sharing (`savedShares == true`).
/// - **P0-2 Unified Read/Write Transaction Boundary**: All cloud configuration reads
///   and writes execute through a single serialized `_configOp` transaction queue with
///   rollback on intermediate write failure and strict stale-result rejection.
/// - **P1-1/2/3/4 Verified Recording SRT Pipeline**: Checks FFmpeg exit code, propagates
///   speech errors/timeouts, checkpoints incrementally during recognition, requires explicit
///   `finalized == true && hasValidRemuxMapping == true` for fast-mode timelines, and guards
///   all mutations by immutable `jobId` + authoritative phase.
/// - **P1-5/6 MultiView Provenance & Binding Separation**: Separates pending vs committed
///   room/decoder bindings and stamps every caption with its producing lease's immutable identity.
/// - **P1-7/8 Strict OFF Zero Subscriptions & Reactive Pref Updates**: Separates HTTP/Registry
///   from `_recorderSub` so OFF-state connection tests never retain recorder subscriptions, and
///   always emits preference updates while OFF.
/// - **P1-10/11/12 Cast Recovery, Shared Hardware Probe & Offline Model Installer**: Rebinds
///   audio on DLNA exit, shares a single hardware probe future before controller creation, verifies
///   real decoder hwdec metrics, and supports production offline model installation + SHA-256 check.
final class ClientTranslationHost implements TranslationHost, TranslationFailureRecovery, LiveTranslationCursor, ChatTranslationViewport, CompanionScanControl, OfflineModelInventory, OfflineThermalStatus, OfflineLanguageAccess, TranslationUsageAccess {
  ClientTranslationHost({
    required this.store,
    required this.secrets,
    required this.recorder,
    this.flavor = TranslationBuildFlavor.standard,
    this.dataDirectory,
    this.recordingDirectory,
    this.resolveRecordingFile,
    this.exportSubtitleFile,
    this.openSubtitleFolder,
    this.discoverCompanionUris,
    this.directory,
    this.installOfflineModel,
    this.recordingAudioExtractor,
    this.recordingPostProcessor,
    this.thermalEvents = deviceThermalEvents,
    int? deviceRamGbOverride,
    bool? hardwareAdmittedOverride,
    bool? isArm64Override,
    bool? hardwareDecodeOverride,
    TranslationHttpClient? httpClient,
  }) : _injectedHttp = httpClient,
       _deviceRamGbOverride = deviceRamGbOverride,
       _hardwareAdmittedOverride = hardwareAdmittedOverride,
       _isArm64Override = isArm64Override,
       _hardwareDecodeOverride = hardwareDecodeOverride {
    _prefs = _sanitizePrefsForFlavor(
      TranslationPreferences.fromLibrary(store),
      flavor,
    );
    _restoreNonSecretCloudSelection();
    _activeNotifier.value = _prefs.enabled;
    // P1-6 / P1-7 / P1-11: When default-OFF, perform ZERO runtime allocation or I/O!
    // When restored enabled, await shared hardware probe before creating controller!
    if (_prefs.enabled) {
      final gen = ++_bindingGen;
      unawaited(() async {
        final probe = await _ensureHardwareProbed();
        if (_disposed || !_prefs.enabled || gen != _bindingGen) return;
        _ensureLiveRuntimeInitialized(probed: probe);
        await _refreshLocalSecretLabels();
      }());
    }
  }

  static const String _providerKeyOpenAi = 'openai-compatible';
  static const String _providerKeyDeepL = 'deepl';
  static const String _providerKeyNone = 'none';

  static const String _prefTextProvider = 'translationCloudTextProvider';
  static const String _prefSpeechProvider = 'translationCloudSpeechProvider';
  static const String _prefTextModel = 'translationCloudTextModel';
  static const String _prefSpeechModel = 'translationCloudSpeechModel';
  static const String _prefSpeechSharesText =
      'translationCloudSpeechSharesText';

  final Library store;
  final TranslationSecretStore secrets;
  final Recorder recorder;
  @override
  final TranslationBuildFlavor flavor;
  final Directory? dataDirectory;
  final Directory? recordingDirectory;
  final File? Function(CapturedFile file)? resolveRecordingFile;
  final ExportSubtitleFileCallback? exportSubtitleFile;
  final OpenSubtitleFolderCallback? openSubtitleFolder;
  final CompanionDiscoveryCallback? discoverCompanionUris;
  final LocalDirectory? directory;
  final _nearbyCompanion = NearbyLookup();
  int _companionScanId = 0;
  TranslationCancelToken? _loopbackProbe;
  TranslationCancelToken? _connectionProbe;
  final OfflineModelInstallerCallback? installOfflineModel;
  final RecordingAudioExtractor? recordingAudioExtractor;
  final RecordingAudioPostProcessor? recordingPostProcessor;
  final Stream<ThermalSeverity> Function() thermalEvents;

  final TranslationHttpClient? _injectedHttp;
  final int? _deviceRamGbOverride;
  final bool? _hardwareAdmittedOverride;
  final bool? _isArm64Override;
  final bool? _hardwareDecodeOverride;

  // Separated lazy runtimes (P1-7):
  // 1) Pure HTTP + Registry (zero recorder subscriptions!)
  TranslationHttpClient? _http;
  final _companionTransports = <String, IoTranslationHttpClient>{};

  TranslationHttpClient _companionTransport(String fingerprint) {
    if (_disposed) throw StateError('翻译会话已关闭');
    if (_injectedHttp != null || fingerprint.isEmpty) return _http!;
    return _companionTransports.putIfAbsent(
      fingerprint, () => IoTranslationHttpClient(expectedTlsFingerprint: fingerprint),
    );
  }
  TranslationProviderRegistry? _registry;

  // 2) Arbiter + Recorder subscription (acquired ONLY while live ON or non-terminal recording jobs exist)
  MediaResourceArbiter? _arbiter;
  StreamSubscription<void>? _recorderSub;

  // 3) Live translation runtime (torn down when OFF)
  TranslationSessionController? _controller;
  StreamSubscription<TranslationRuntimeSnapshot>? _stateSub;
  StreamSubscription<MessageTranslation>? _chatSub;
  StreamSubscription<LiveCaptionEntry?>? _captionSub;
  bool _liveRuntimeInitialized = false;
  HardwareAdmissionProbe? _controllerHardwareProfile;

  // 4) Recording subtitle post-processing runtime (independent of live session)
  SubtitleResourceGate? _subtitleResourceGate;
  RecordingSubtitleExporter? _recordingSubtitleExporter;
  bool _recordingRuntimeInitialized = false;
  // P1-4: Single shared budget guard injected into BOTH live controller & recording post-process!
  late final TranslationBudgetGuard _sharedBudgetGuard = TranslationBudgetGuard(
    ledger: store is TranslationDailyLedger ? store as TranslationDailyLedger : null,
  );

  @override
  void refreshTranslationUsage() {
    if (!_disposed) _sharedBudgetGuard.refreshLedger();
  }

  bool _disposed = false;
  bool _recordingRegistered = false;
  bool _explicitRecordingActive = false;
  bool _secretsLoaded = false;

  // P1-11: Single shared in-flight hardware probe future + real verified hwdec flag.
  HardwareAdmissionProbe? _hardwareProbe;
  Future<HardwareAdmissionProbe>? _hardwareProbeFuture;
  bool _verifiedDecoderHardwareDecode = false;

  final StreamController<void> _changes = StreamController<void>.broadcast();
  final ValueNotifier<bool> _activeNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _recordingJobsActiveNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<int> _chatRevisionNotifier = ValueNotifier<int>(0);

  late TranslationPreferences _prefs;
  // P0-1: Strict default `speechSharesTextCredentials: false`!
  _CloudConfigSnapshot _cloudConfig = const _CloudConfigSnapshot(
    revision: 0,
    textProviderId: _providerKeyOpenAi,
    speechProviderId: _providerKeyOpenAi,
    textModel: 'gpt-4o-mini',
    speechModel: 'whisper-1',
    speechSharesTextCredentials: false,
  );
  // P0-2: Unified serialized read/write transaction boundary for cloud config & credentials.
  Future<void> _configOp = Future<void>.value();
  Future<void> _bindOp = Future<void>.value();

  String _maskedTextApiKey = '未配置';
  String _maskedSpeechApiKey = '未配置';
  String _connectionSummary = '尚未测试连接';
  String? _cachedTextEndpoint;
  String? _companionConnectedHost;
  String _companionEndpoint = '';
  List<CompanionHostView> _companionHosts = const [];

  // P1-5 / P1-9: Separate desired/attached vs successfully bound identities!
  int _bindingGen = 0;
  String? _attachedRoomKey;
  Room? _attachedRoom;
  Decoder? _attachedDecoder;
  SubtitleTrackSource? _videoSubtitles;
  StreamSubscription<void>? _replayChanges;
  ReplayProgress? _replayClock;
  bool _playerPaused = false;
  MediaTimeUs? _delayedPosition;

  @override
  void notifyLiveCursor(LiveBuffer source, Duration? position, {
    required bool live, required bool jump,
  }) {
    if (_disposed || !_prefs.enabled || !identical(source, _attachedDecoder) ||
        _replayClock != null || _activeMultiViewLease != null) return;
    // A rolling window's Unix time is not the player's relative PCM clock.
    // For mpv use the actual position if the platform has no media sample.
    final actual = source is AndroidDecoder
        ? Duration.zero // Media3 supplies the relative clock on its next PCM anchor.
        : position ?? (source is MpvDecoder ? source.translationPosition : Duration.zero);
    final media = MediaTimeUs(math.max(0, actual.inMicroseconds));
    _delayedPosition = live ? null : media;
    final controller = _controller;
    if (controller == null || !_liveRuntimeInitialized ||
        !identical(source, _boundDecoder) || _boundRoomKey != _attachedRoomKey) return;
    if (jump || controller.timeline.isLiveEdge != live) {
      unawaited(controller.onSeek(media, isLiveEdge: live));
    } else if (!live) {
      controller.followHistory(media);
    }
  }
  bool _backgrounded = false;
  bool _screenLocked = false;
  int _replayBinding = 0;
  bool get _suspendPlayer => _playerPaused ||
      (_replayClock != null && _replayClock!.presentationMs == null);

  PlaybackPcm? get _archiveTap {
    final source = _managedAudioSource;
    return source is PlaybackPcm ? source : null;
  }

  void _bindReplay(ReplayProgress? clock, SubtitleTrackSource? subtitles) {
    _archiveTap?.cancelArchiveSeek();
    final binding = ++_replayBinding;
    _videoSubtitles = subtitles;
    _delayedPosition = null;
    unawaited(_replayChanges?.cancel());
    _replayChanges = null;
    _replayClock = clock;
    if (clock == null) return;
    var intent = clock.intent;
    var moving = clock.presentationMs == null;
    var prepared = clock.intent;
    var speed = clock.speed;
    _replayChanges = clock.changes.listen((_) {
      final controller = _controller;
      if (_disposed || !_prefs.enabled || controller == null ||
          binding != _replayBinding || clock.closed || !identical(clock, _replayClock)) return;
      // Native seek completion only updates the slider. Wait for a real
      // frame before resuming subtitle translation or billable speech.
      final sample = clock.presentationMs;
      if (sample == null) {
        if (clock.seeking && prepared != clock.intent && !_playerPaused &&
            !_backgrounded && !_screenLocked && !_isDlnaOrStandalone &&
            identical(_attachedDecoder, _boundDecoder)) {
          prepared = clock.intent;
          _archiveTap?.prepareArchiveSeek(Duration(milliseconds: clock.target));
        }
        if (!moving) unawaited(controller.onReplayPending());
        moving = true;
        return;
      }
      if (moving || intent != clock.intent) {
        // Consecutive seeks collapse into one epoch at the accepted position.
        // A rejected seek resumes at the unchanged player clock.
        intent = clock.intent;
        final resume = moving;
        moving = false;
        final seekIntent = intent;
        unawaited(controller.onSeek(MediaTimeUs(sample * 1000)).then<void>((_) async {
          if (resume && !_disposed && _prefs.enabled && binding == _replayBinding &&
              identical(clock, _replayClock) && identical(controller, _controller) &&
              clock.presentationMs != null && clock.intent == seekIntent) {
            await controller.onPlaybackPaused(_playerPaused);
          }
        }));
      }
      if (speed != clock.speed) {
        speed = clock.speed;
        unawaited(controller.onPlaybackRateChanged(speed));
      }
    });
  }
  String? _boundRoomKey;
  Decoder? _boundDecoder;
  AudioSource? _managedAudioSource;
  bool _isDlnaOrStandalone = false;

  // P1-5 / P1-6: Per-cell persistent (roomKey, decoder) generations & immutable producing lease!
  final Map<String, ({Room room, Decoder? decoder, int gen})>
  _cellInputGens = {};
  int _nextInputGen = 1;
  int? _activeMultiViewLeaseSlot;
  TranslationLease? _activeMultiViewLease;
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  _boundCaptionLease;
  // Entry is shared by all requests for the same input. Changing an engine
  // may supersede provider setup, but must never skip entering the room.
  Future<void>? _roomEntry;

  void _retireInput() {
    _bindingMultiView = null;
    _roomEntry = null;
    _boundCaptionLease = null;
    _boundRoomKey = null;
    _boundDecoder = null;
  }

  Future<void> _enterAttachedRoom() async {
    final room = _attachedRoom;
    final controller = _controller;
    if (controller == null || room == null || !_prefs.enabled || _disposed) return;
    final entry = _roomEntry ??= controller.enterRoom(
      clearPlaybackInputs: true,
      roomKey: room.id.key,
      inputGeneration: _activeMultiViewLease?.inputGeneration,
      roomTitle: room.title,
      streamerName: room.name,
      category: room.id.source,
    );
    try {
      await entry;
    } catch (_) {
      if (identical(entry, _roomEntry)) _roomEntry = null;
      rethrow;
    }
  }

  int _multiViewSyncGen = 0;
  ({TranslationLease lease, int generation})? _bindingMultiView;

  // P1-1 / P1-2 / P1-3 / P1-4: Real recording subtitle jobs with immutable jobId guards.
  final Map<String, RecordingSubtitleJobState> _recordingJobs = {};
  final Map<String, _RecordingJobSpec> _recordingJobSpecs = {};
  final Set<String> _submittingRecordingIds = {};
  final List<String> _recordingQueue = [];
  final Map<String, void Function()> _recordingCancelHooks = {};
  String? _runningRecordingId;
  String? _runningRecordingJobId;

  // P1-12 / P1-16: Real manifest + SHA-256 verified offline model state.
  final Map<String, OfflineModelPhase> _modelPhases = {};
  final Map<String, double> _modelDiskBytes = {};

  bool get isRuntimeInitialized =>
      _liveRuntimeInitialized || _recordingRuntimeInitialized;

  bool get isLiveRuntimeInitialized => _liveRuntimeInitialized;

  bool get hasActiveRecorderSubscription => _recorderSub != null;

  RecordingSubtitleExporter get recordingSubtitleExporter {
    _ensureRecordingRuntimeInitialized();
    return _recordingSubtitleExporter!;
  }

  static TranslationPreferences _sanitizePrefsForFlavor(
    TranslationPreferences raw,
    TranslationBuildFlavor flavor,
  ) {
    if (flavor == TranslationBuildFlavor.standard &&
        raw.mode == TranslationMode.localOffline) {
      return raw.copyWith(mode: TranslationMode.cloudByok, enabled: false);
    }
    return raw;
  }

  static bool _isTerminalRecordingPhase(RecordingSubtitlePhase phase) =>
      phase == RecordingSubtitlePhase.completed ||
      phase == RecordingSubtitlePhase.partialCompleted ||
      phase == RecordingSubtitlePhase.failed ||
      phase == RecordingSubtitlePhase.cancelled;

  void _updateRecordingJobsActiveFlag() {
    final anyNonTerminal = _recordingJobs.values.any(
      (job) => !_isTerminalRecordingPhase(job.phase),
    );
    _recordingJobsActiveNotifier.value = anyNonTerminal;
    if (!anyNonTerminal && !_liveRuntimeInitialized) {
      _releaseIdleRecorderSubscription();
    }
  }

  void _restoreNonSecretCloudSelection() {
    final savedTextProvider = store.preference(_prefTextProvider);
    final textProvider =
        (savedTextProvider is String && savedTextProvider.isNotEmpty)
        ? savedTextProvider
        : _providerKeyOpenAi;
    final savedSpeechProvider = store.preference(_prefSpeechProvider);
    final rawSpeechProvider =
        (savedSpeechProvider is String && savedSpeechProvider.isNotEmpty)
        ? savedSpeechProvider
        : (textProvider == _providerKeyDeepL ? _providerKeyNone : textProvider);
    final speechProvider = rawSpeechProvider == _providerKeyDeepL
        ? _providerKeyNone
        : rawSpeechProvider;
    final savedTextModel = store.preference(_prefTextModel);
    final textModel = (savedTextModel is String && savedTextModel.isNotEmpty)
        ? savedTextModel
        : (textProvider == _providerKeyDeepL ? 'deepl-api' : 'gpt-4o-mini');
    final savedSpeechModel = store.preference(_prefSpeechModel);
    final speechModel = savedSpeechModel is String
        ? savedSpeechModel
        : (speechProvider == _providerKeyNone ? '' : 'whisper-1');
    final savedShares = store.preference(_prefSpeechSharesText);
    final canShare =
        speechProvider != _providerKeyNone &&
        speechProvider == textProvider &&
        textProvider != _providerKeyDeepL;
    // P0-1: Require strict explicit `savedShares == true` (default is false!).
    final shares = canShare && savedShares == true;

    _cloudConfig = _CloudConfigSnapshot(
      revision: _cloudConfig.revision + 1,
      textProviderId: textProvider,
      speechProviderId: speechProvider,
      textModel: textModel,
      speechModel: speechModel,
      speechSharesTextCredentials: shares,
    );
  }

  void _persistNonSecretCloudSelection(_CloudConfigSnapshot snap) {
    store.setPreference(_prefTextProvider, snap.textProviderId);
    store.setPreference(_prefSpeechProvider, snap.speechProviderId);
    store.setPreference(_prefTextModel, snap.textModel);
    store.setPreference(_prefSpeechModel, snap.speechModel);
    store.setPreference(
      _prefSpeechSharesText,
      snap.speechSharesTextCredentials,
    );
  }

  static bool _detectArm64Sync() => offlineArm64Process;

  HardwareAdmissionProbe _effectiveHardwareProbe() {
    if (_hardwareProbe != null) return _hardwareProbe!;
    if (_deviceRamGbOverride != null) {
      final ramBytes = math.max(0, _deviceRamGbOverride) * 1024 * 1024 * 1024;
      final isArm64 = _isArm64Override ?? _detectArm64Sync();
      final hwDec = _hardwareDecodeOverride ?? _verifiedDecoderHardwareDecode;
      return HardwareAdmissionProbe(
        ramBytes: ramBytes,
        isArm64: isArm64,
        hardwareVideoDecodeVerified: hwDec,
      );
    }
    return const HardwareAdmissionProbe(
      ramBytes: 0,
      isArm64: false,
      hardwareVideoDecodeVerified: false,
    );
  }

  /// P1-11: Shares ONE single in-flight hardware probe future across all concurrent callers.
  Future<HardwareAdmissionProbe> _ensureHardwareProbed() {
    if (_hardwareProbe != null && _hardwareProbe!.ramBytes > 0) {
      return Future.value(_hardwareProbe!);
    }
    if (_deviceRamGbOverride != null) {
      final resolved = _effectiveHardwareProbe();
      _hardwareProbe = resolved;
      return Future.value(resolved);
    }
    final existing = _hardwareProbeFuture;
    if (existing != null) return existing;
    final future = () async {
      final ramBytes = await probeDeviceRamBytes();
      final isArm64 = _isArm64Override ?? _detectArm64Sync();
      final hwDec = _hardwareDecodeOverride ?? _verifiedDecoderHardwareDecode;
      final probe = HardwareAdmissionProbe(
        ramBytes: ramBytes,
        isArm64: isArm64,
        hardwareVideoDecodeVerified: hwDec,
      );
      _hardwareProbe = probe;
      _hardwareProbeFuture = null;
      _emit();
      return probe;
    }();
    _hardwareProbeFuture = future;
    return future;
  }

  /// P1-5 / P1-11: Queries real runtime decoder metrics (compatible with both
  /// `MpvDecoder` and `AndroidDecoder` via `MediaMetrics`) instead of trusting
  /// the user's `requestedHardware` preference!
  Future<void> _probeVerifiedDecoderHardwareEvidence(Decoder? decoder) async {
    if (_disposed || _verifiedDecoderHardwareDecode) return;
    if (decoder is! MediaMetrics) return;
    try {
      final m = await decoder.metrics().timeout(const Duration(seconds: 2));
      final attached = _cellInputGens.isEmpty
          ? identical(_attachedDecoder, decoder)
          : _cellInputGens.values.any((cell) => identical(cell.decoder, decoder));
      if (_disposed || !attached) return;
      final hw = m?.hardware?.trim().toLowerCase() ?? '';
      const rejected = {
        '',
        'no',
        'none',
        'unavailable',
        'unknown',
        'auto',
        'auto-safe',
        'auto-copy',
        'disabled',
        'software',
        'sw',
        'false',
        '0',
      };
      if (!rejected.contains(hw)) {
        _verifiedDecoderHardwareDecode = true;
        final prev = _hardwareProbe;
        if (prev != null && !prev.hardwareVideoDecodeVerified) {
          _hardwareProbe = HardwareAdmissionProbe(
            ramBytes: prev.ramBytes,
            isArm64: prev.isArm64,
            hardwareVideoDecodeVerified: true,
          );
          _emit();
        }
      }
    } catch (_) {
      // Conservative: unavailable metrics never grant hardware admission.
    }
  }

  int? _retryingHardware;
  void _retryDecoderEvidence(MediaMetrics decoder, int generation) {
    if (_retryingHardware == generation) return;
    _retryingHardware = generation;
    bool current() => !_disposed && _prefs.enabled &&
        _prefs.mode == TranslationMode.localOffline && _bindingGen == generation &&
        identical(decoder, _attachedDecoder);
    unawaited(() async {
      try {
        for (final ms in [500, 1500, 3500]) {
          await Future<void>.delayed(Duration(milliseconds: ms));
          if (!current()) return;
          await _probeVerifiedDecoderHardwareEvidence(decoder);
          if (!current()) return;
          if (hardwareAdmitted) {
            await _rebuildProvidersAndBind(expectedGen: generation);
            return;
          }
        }
      } finally {
        if (_retryingHardware == generation) _retryingHardware = null;
      }
    }());
  }

  /// P1-7: Pure HTTP + Registry lazy init (ZERO recorder subscription!).
  void _ensureHttpAndRegistry() {
    if (_disposed) return;
    _http ??= _injectedHttp ?? IoTranslationHttpClient();
    _registry ??= TranslationProviderRegistry(buildFlavor: flavor);
  }

  /// P1-7: Arbiter + Recorder subscription acquired ONLY for live translation or non-terminal recording jobs!
  void _ensureArbiterAndRecorderSub() {
    if (_disposed) return;
    _ensureHttpAndRegistry();
    _arbiter ??= MediaResourceArbiter();
    if (_recorderSub == null) {
      _recorderSub = recorder.changes.listen((_) => _syncRecordingPreemption());
      _syncRecordingPreemption();
    }
  }

  void _releaseIdleRecorderSubscription() {
    if (_liveRuntimeInitialized ||
        _recordingJobs.values.any((j) => !_isTerminalRecordingPhase(j.phase))) {
      return;
    }
    unawaited(_recorderSub?.cancel());
    _recorderSub = null;
    if (_recordingRegistered && _arbiter != null) {
      _arbiter!.registerRecordingFinished('client-recorder');
      _recordingRegistered = false;
    }
  }

  void _ensureRecordingRuntimeInitialized() {
    if (_disposed) return;
    _ensureArbiterAndRecorderSub();
    if (_recordingRuntimeInitialized) return;
    _recordingRuntimeInitialized = true;
    _subtitleResourceGate ??= _ArbiterSubtitleResourceGate(_arbiter!);
    _recordingSubtitleExporter ??= RecordingSubtitleExporter(
      resourceGate: _subtitleResourceGate,
    );
  }

  bool _sameHardwareProfile(
    HardwareAdmissionProbe? a,
    HardwareAdmissionProbe b,
  ) =>
      a != null &&
      a.ramBytes == b.ramBytes &&
      a.isArm64 == b.isArm64 &&
      a.hardwareVideoDecodeVerified == b.hardwareVideoDecodeVerified;

  void _ensureLiveRuntimeInitialized({required HardwareAdmissionProbe probed}) {
    if (_disposed) return;
    _ensureArbiterAndRecorderSub();
    if (_liveRuntimeInitialized && _sameHardwareProfile(_controllerHardwareProfile, probed)) {
      return;
    }
    final profile = DeviceTranslationProfile(
      buildFlavor: flavor,
      totalRamBytes: probed.ramBytes,
      isArm64: probed.isArm64,
      hardwareVideoDecodeVerified: probed.hardwareVideoDecodeVerified,
    );
    _controllerHardwareProfile = probed;
    if (_liveRuntimeInitialized) {
      _controller!.updateHardwareProfile(profile);
      return;
    }
    _liveRuntimeInitialized = true;
    _controller = TranslationSessionController(
      transcriptStore: CaptionTranscriptStore(onChanged: _emit),
      initialPreferences: _prefs,
      deviceProfile: profile,
      resourceArbiter: _arbiter,
      budgetGuard: _sharedBudgetGuard,
    );
    // Apply suspension before any audio endpoint can be connected.
    if (_screenLocked) unawaited(_controller!.onScreenLocked(true));
    if (_backgrounded) unawaited(_controller!.onAppBackgrounded(true));
    if (_isDlnaOrStandalone) {
      unawaited(_controller!.onSpecialPlaybackMode(noSyncAudio: true));
    }
    _stateSub = _controller!.stateStream.listen((_) => _emit());
    _chatSub = _controller!.messageStore.updates.listen((note) {
      // Legacy listeners also need the actual result, not the enqueue receipt.
      if (!_disposed && note.roomKey == _boundRoomKey) {
        _chatRevisionNotifier.value++;
      }
    });
    // Notifications are asynchronous. Never stamp an older notification
    // with the lease of a newer input. Read the bound identity at render time.
    _captionSub = _controller!.captionStream.listen((_) => _emit());
    if (_prefs.mode == TranslationMode.localOffline) unawaited(inspectOfflineModels());
  }

  Future<void> _teardownLiveRuntimeWhenDisabled() async {
    if (!_liveRuntimeInitialized) return;
    _archiveTap?.cancelArchiveSeek();
    _liveRuntimeInitialized = false;
    _controllerHardwareProfile = null;
    final stateSub = _stateSub;
    unawaited(_chatSub?.cancel());
    _chatSub = null;
    final captionSub = _captionSub;
    final ctrl = _controller;
    final audio = _managedAudioSource;
    _stateSub = null;
    _captionSub = null;
    _controller = null;
    _managedAudioSource = null;
    _retireInput();
    _activeMultiViewLeaseSlot = null;
    _activeMultiViewLease = null;

    // Dispose immediately. After awaiting subscriber cancellation, _prefs
    // could already belong to a fresh, enabled controller.
    final shutdown = ctrl?.dispose();
    await stateSub?.cancel();
    await captionSub?.cancel();
    try {
      await shutdown;
    } catch (_) {}
    if (audio != null) {
      try {
        await audio.close();
      } catch (_) {}
    }
    _releaseIdleRecorderSubscription();
    _emit();
  }

  void _emit() {
    if (!_disposed && !_changes.isClosed) _changes.add(null);
  }

  String _speechSecretProviderKey(String speechProviderId) =>
      'speech_$speechProviderId';

  /// Return each result to its caller, but keep the FIFO tail usable after
  /// a rejected write. The storage owner can await this tail before closing
  /// SQLite, even if a provider was reading a multi-field snapshot.
  Future<T> _runConfigTxn<T>(Future<T> Function() action) {
    final result = _configOp.then<T>((_) => action());
    _configOp = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  TranslationBudgetGuard get sharedBudgetGuard => _sharedBudgetGuard;

  double get recordingDailyCostCents => _sharedBudgetGuard.dailyCostCents;

  /// Must be called ONLY inside [_runConfigTxn].
  Future<_AtomicCloudBundle> _readAtomicCloudBundleLocked() =>
      _readAtomicCloudBundleForConfigLocked(_cloudConfig);

  /// Must be called ONLY inside [_runConfigTxn].
  Future<_AtomicCloudBundle> _readAtomicCloudBundleForConfigLocked(
    _CloudConfigSnapshot snap,
  ) async {
    final textKey = (await secrets.readApiKey(snap.textProviderId)) ?? '';
    final textEndpoint = await secrets.readCustomEndpoint(snap.textProviderId);
    String speechKey = '';
    String? speechEndpoint;
    if (snap.speechProviderId != _providerKeyNone &&
        snap.speechProviderId != _providerKeyDeepL) {
      if (snap.speechSharesTextCredentials &&
          snap.speechProviderId == snap.textProviderId) {
        speechKey = textKey;
        speechEndpoint = textEndpoint;
      } else {
        speechKey =
            (await secrets.readApiKey(
              _speechSecretProviderKey(snap.speechProviderId),
            )) ??
            '';
        speechEndpoint = await secrets.readCustomEndpoint(
          _speechSecretProviderKey(snap.speechProviderId),
        );
      }
    }
    return _AtomicCloudBundle(
      config: snap,
      textApiKey: textKey.trim(),
      textEndpoint: textEndpoint?.trim(),
      speechApiKey: speechKey.trim(),
      speechEndpoint: speechEndpoint?.trim(),
    );
  }

  Future<void> _refreshLocalSecretLabels() async {
    if (_disposed) return;
    _secretsLoaded = true;
    try {
      final bundle = await _runConfigTxn(_readAtomicCloudBundleLocked);
      if (bundle.config.revision != _cloudConfig.revision || _disposed) return;

      _maskedTextApiKey = bundle.textApiKey.isEmpty
          ? '未配置'
          : secrets.maskSecret(bundle.textApiKey);
      _cachedTextEndpoint = bundle.textEndpoint;
      _maskedSpeechApiKey = bundle.config.speechProviderId == _providerKeyNone
          ? '语音已禁用'
          : (bundle.speechApiKey.isEmpty
                ? '未配置'
                : secrets.maskSecret(bundle.speechApiKey));

      final comp = await _runConfigTxn(() => secrets.readCompanionCredentials());
      if (_disposed) return;
      if (comp == null || comp.host.isEmpty || comp.token.trim().isEmpty) {
        _companionEndpoint = '';
        _companionConnectedHost = null;
        _companionHosts = _companionHosts.where((entry) => !entry.configured).toList();
      } else {
        if (_companionEndpoint != comp.host) _companionConnectedHost = null;
        _companionEndpoint = comp.host;
      }
      _emit();
    } catch (_) {}
  }

  /// P0-2: Atomically resolves live text & speech providers under [_runConfigTxn].
  Future<({TextTranslator? text, SpeechProvider? speech, int configRevision})>
  _resolveProvidersAtomically(TranslationMode mode) =>
      _resolveProvidersForSnapshot(
        mode: mode,
        cloudConfig: null,
        companionEndpoint: _companionEndpoint,
        checkLiveRevision: true,
      );

  /// P0-1: Resolves providers for either the live config (`cloudConfig == null`)
  /// or an immutable recording-job snapshot captured at submission time!
  Future<({TextTranslator? text, SpeechProvider? speech, int configRevision})>
  _resolveProvidersForSnapshot({
    required TranslationMode mode,
    required _CloudConfigSnapshot? cloudConfig,
    required String companionEndpoint,
    required bool checkLiveRevision,
  }) async {
    _ensureHttpAndRegistry();
    TextTranslator? text;
    SpeechProvider? speech;

    if (mode == TranslationMode.cloudByok) {
      final bundle = await _runConfigTxn(
        () => cloudConfig == null
            ? _readAtomicCloudBundleLocked()
            : _readAtomicCloudBundleForConfigLocked(cloudConfig),
      );
      final snap = bundle.config;
      if (_disposed ||
          (checkLiveRevision && snap.revision != _cloudConfig.revision)) {
        return (text: null, speech: null, configRevision: snap.revision);
      }
      final textBaseUri =
          bundle.textEndpoint != null && bundle.textEndpoint!.isNotEmpty
          ? Uri.tryParse(bundle.textEndpoint!)
          : null;

      if (snap.textProviderId == _providerKeyDeepL) {
        final deepl = DeepLTextTranslator(
          apiKey: bundle.textApiKey,
          customBaseUri: textBaseUri,
          httpClient: _http!,
        );
        if (checkLiveRevision) _registry!.registerTextTranslator(deepl);
        text = deepl;
      } else {
        final openai = OpenAiCompatibleTextTranslator(
          id: snap.textProviderId,
          displayName: 'OpenAI 兼容',
          baseUri: textBaseUri ?? Uri.parse('https://api.openai.com/v1'),
          model: snap.textModel,
          apiKey: bundle.textApiKey,
          httpClient: _http!,
        );
        if (checkLiveRevision) _registry!.registerTextTranslator(openai);
        text = openai;
      }

      if (snap.speechProviderId != _providerKeyNone &&
          snap.speechProviderId != _providerKeyDeepL &&
          bundle.speechApiKey.isNotEmpty) {
        final speechBaseUri =
            bundle.speechEndpoint != null && bundle.speechEndpoint!.isNotEmpty
            ? Uri.tryParse(bundle.speechEndpoint!)
            : null;
        final speechProvider = OpenAiCompatibleSpeechProvider(
          id: 'speech_${snap.speechProviderId}',
          baseUri: speechBaseUri ?? Uri.parse('https://api.openai.com/v1'),
          model: snap.speechModel.isEmpty ? 'whisper-1' : snap.speechModel,
          apiKey: bundle.speechApiKey,
          httpClient: _http!,
        );
        if (checkLiveRevision)
          _registry!.registerSpeechProvider(speechProvider);
        speech = speechProvider;
      }
      return (text: text, speech: speech, configRevision: snap.revision);
    } else if (mode == TranslationMode.companion) {
      final compCreds = await secrets.readCompanionCredentials();
      if (_disposed) {
        return (
          text: null,
          speech: null,
          configRevision: cloudConfig?.revision ?? _cloudConfig.revision,
        );
      }
      final preferredHost = companionEndpoint.isNotEmpty
          ? companionEndpoint
          : (compCreds?.host ?? '');
      final uri = Uri.tryParse(
        preferredHost.isNotEmpty ? preferredHost : 'http://127.0.0.1:18765',
      );
      final matchesPairedHost =
          compCreds != null &&
          compCreds.token.isNotEmpty &&
          (companionEndpoint.isEmpty ||
              compCreds.host == companionEndpoint ||
              compCreds.host == uri?.toString());
      if (uri != null && matchesPairedHost) {
        final client = CompanionTranslationClient(
          baseUri: uri,
          pairingToken: compCreds.token,
          tlsFingerprint: compCreds.tlsFingerprint,
          httpClient: _companionTransport(compCreds.tlsFingerprint),
        );
        final compSpeech = client.asSpeechProvider();
        final compText = client.asTextTranslator();
        if (checkLiveRevision) {
          _registry!.registerSpeechProvider(compSpeech);
          _registry!.registerTextTranslator(compText);
        }
        text = compText;
        speech = compSpeech;
      }
    } else if (mode == TranslationMode.localOffline &&
        flavor == TranslationBuildFlavor.pureLiveAi) {
      await _watchTemperature();
      _stopIdleThermalMonitor();
      await _prepareLocalSpeech();
      text = _registry!.resolveTextTranslator(
        mode: TranslationMode.localOffline,
      );
      speech = _registry!.resolveSpeechProvider(
        mode: TranslationMode.localOffline,
      );
    }

    return (
      text: text,
      speech: speech,
      configRevision: cloudConfig?.revision ?? _cloudConfig.revision,
    );
  }

  Future<AudioSource?> _resolveAudioSourceForDecoder(
    Decoder? decoder,
    Room? room,
  ) async {
    if (_disposed) return null;
    final prevManaged = _managedAudioSource;
    _managedAudioSource = null;
    if (prevManaged != null && !identical(prevManaged, decoder)) {
      try {
        await prevManaged.close();
      } catch (_) {}
    }

    if (_disposed || !_prefs.enabled || _isDlnaOrStandalone) return null;
    if (decoder is AudioSource) return decoder as AudioSource;
    if (decoder is AndroidDecoder) {
      return _managedAudioSource = AndroidPlaybackAudio(() async {
        await decoder.rendered;
        if (_disposed || !_prefs.enabled || _isDlnaOrStandalone ||
            !identical(_attachedDecoder, decoder)) return null;
        return decoder.outputId;
      });
    }
    if (decoder is! MpvDecoder || decoder.standalone) return null;
    final input = await decoder.translationInput().timeout(
      const Duration(seconds: 12),
      onTimeout: () => null,
    );
    if (input == null ||
        _disposed ||
        !_prefs.enabled ||
        _isDlnaOrStandalone ||
        !identical(_attachedDecoder, decoder))
      return null;
    final clock = _replayClock;
    final binding = _replayBinding;
    return _managedAudioSource = PlaybackPcm.forInput(
      relay: input.relay,
      localFile: input.localFile,
      position: () {
        if (_disposed || binding != _replayBinding || !identical(_attachedDecoder, decoder)) {
          return null;
        }
        if (clock != null && (input.relay is ArchivePlaylist || input.localFile != null)) {
          final visibleMs = clock.presentationMs;
          return visibleMs == null ? null : Duration(milliseconds: visibleMs);
        }
        return decoder.translationPosition;
      },
      playbackRate: () => clock?.speed ?? 1.0,
    );
  }

  Future<void> _enqueueBind(Future<void> Function() task) {
    _bindOp = _bindOp.then((_) => task(), onError: (_, _) => task());
    return _bindOp;
  }

  Future<void> _rebuildProvidersAndBind({
    Decoder? decoder,
    Room? room,
    TranslationLease? lease,
    int? expectedGen,
  }) {
    // Capture before waiting in the queue. An older retry must not claim a
    // new generation after the user has already selected another decoder.
    final gen = expectedGen ?? _bindingGen;
    final input = decoder ?? _attachedDecoder;
    final target = room ?? _attachedRoom;
    final owner = lease ?? _activeMultiViewLease;
    return _enqueueBind(() => _bindInput(gen, input, target, owner));
  }

  Future<void> _bindInput(int gen, Decoder? effectiveDecoder, Room? effectiveRoom,
      TranslationLease? activeLease) async {
    if (_disposed || !_prefs.enabled || gen != _bindingGen ||
        !identical(effectiveDecoder, _attachedDecoder) ||
        effectiveRoom?.id.key != _attachedRoomKey ||
        activeLease?.leaseGeneration != _activeMultiViewLease?.leaseGeneration) return;
    await _probeVerifiedDecoderHardwareEvidence(effectiveDecoder);
    final probe = await _ensureHardwareProbed();
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
    _ensureLiveRuntimeInitialized(probed: probe);
    await _enterAttachedRoom();
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;

    if (_prefs.mode == TranslationMode.localOffline &&
        effectiveDecoder is MediaMetrics && !probe.hardwareVideoDecodeVerified) {
      _retryDecoderEvidence(effectiveDecoder, gen);
    }
    final resolved = await _resolveProvidersAtomically(_prefs.mode);
    if (gen != _bindingGen ||
        resolved.configRevision != _cloudConfig.revision ||
        _disposed ||
        !_prefs.enabled ||
        !_liveRuntimeInitialized) {
      return;
    }

    final SubtitleTrackSource? subSource = _videoSubtitles ??
        (effectiveDecoder is SubtitleTrackSource
            ? effectiveDecoder as SubtitleTrackSource
            : null);
    final audioSource = await _resolveAudioSourceForDecoder(
      effectiveDecoder,
      effectiveRoom,
    );
    if (gen != _bindingGen ||
        resolved.configRevision != _cloudConfig.revision ||
        _disposed ||
        !_prefs.enabled ||
        !_liveRuntimeInitialized) {
      return;
    }

    final replayAtBind = _replayClock?.presentationMs;
    final delayedAtBind = replayAtBind == null
        ? _delayedPosition
        : MediaTimeUs(replayAtBind * 1000);
    await _controller!.configureEndpoints(
      playbackPaused: _suspendPlayer,
      initialHistoryPosition: delayedAtBind,
      playbackRate: _replayClock?.speed ?? 1.0,
      textTranslator: resolved.text,
      textModel: switch (_prefs.mode) {
        TranslationMode.cloudByok => _cloudConfig.textModel,
        TranslationMode.localOffline => _offlineTextKey,
        TranslationMode.companion => '',
      },
      speechProvider: resolved.speech,
      audioSource: audioSource,
      subtitleSource: subSource,
      playerId: effectiveRoom?.id.key ?? _attachedRoomKey ?? 'player',
    );
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;

    // P1-5 & P1-6: Commit bound room/decoder & immutable producing lease ONLY AFTER configureEndpoints succeeds!
    _boundRoomKey = effectiveRoom?.id.key;
    _boundDecoder = effectiveDecoder;
    _boundCaptionLease = activeLease != null
        ? (
            roomKey: activeLease.roomId,
            leaseGeneration: activeLease.leaseGeneration,
            inputGeneration: activeLease.inputGeneration,
          )
        : (
            roomKey: effectiveRoom?.id.key ?? _attachedRoomKey ?? '',
            leaseGeneration: null,
            inputGeneration: null,
          );
    // The player can cross the live edge during asynchronous provider setup.
    if (activeLease == null && _replayClock == null &&
        identical(_attachedDecoder, effectiveDecoder) && effectiveDecoder is LiveBuffer) {
      final current = _delayedPosition;
      if ((current == null) != (delayedAtBind == null)) {
        await _controller!.onSeek(
          current ?? const MediaTimeUs(0),
          isLiveEdge: current == null,
        );
      } else if (current != null) {
        _controller!.followHistory(current);
      }
    }
    if (!_disposed && gen == _bindingGen) _emit();
  }

  void _syncRecordingPreemption() {
    if (_disposed) return;
    _applyRecordingActiveState();
  }

  void _applyRecordingActiveState() {
    if (_disposed) return;
    final active =
        _explicitRecordingActive || recorder.tasks.any((t) => t.running);
    if (active) {
      if (!_liveRuntimeInitialized &&
          !_recordingRuntimeInitialized &&
          !_explicitRecordingActive) {
        return;
      }
      _ensureArbiterAndRecorderSub();
      if (!_recordingRegistered) {
        _recordingRegistered = true;
        _arbiter!.registerRecordingStarted('client-recorder');
      }
    } else {
      if (_recordingRegistered) {
        _recordingRegistered = false;
        _arbiter?.registerRecordingFinished('client-recorder');
        _drainRecordingQueue();
      }
      _releaseIdleRecorderSubscription();
    }
  }

  @override
  Stream<void> get changes => _changes.stream;

  @override
  ValueListenable<bool> get activeListenable => _activeNotifier;

  @override
  ValueListenable<bool> get recordingJobsActiveListenable =>
      _recordingJobsActiveNotifier;

  @override
  ValueListenable<int> get chatTranslationRevision => _chatRevisionNotifier;

  @override
  bool get hardwareAdmitted {
    if (_hardwareAdmittedOverride != null) return _hardwareAdmittedOverride;
    return _effectiveHardwareProbe().admitted;
  }

  @override
  int get deviceRamGb => _effectiveHardwareProbe().ramGbFloor;

  @override
  String? get offlineAdmissionNote {
    if (hardwareAdmitted) return null;
    if (_hardwareProbe == null && _deviceRamGbOverride == null) {
      return '正在检查设备内存和架构';
    }
    final probe = _effectiveHardwareProbe();
    if (!probe.isArm64) return '本机离线推理需要 ARM64 客户端';
    if (probe.ramBytes <= 0) return '尚未取得设备物理内存信息';
    if (probe.ramGbFloor < 6) return '设备可识别内存低于 6 GB';
    if (!probe.hardwareVideoDecodeVerified) return '请在启用硬解的直播间播放后再检查';
    return '本机尚未通过离线推理检查';
  }

  @override
  TranslationPreferences get preferences => _prefs;

  @override
  TranslationRuntimeSnapshot get snapshot {
    final state = _controller?.snapshot ?? const TranslationRuntimeSnapshot();
    final daily = _sharedBudgetGuard.visibleDailyCostCents;
    final reported = _sharedBudgetGuard.serverUsageAvailable;
    final error = _sharedBudgetGuard.storageError;
    if (state.dailyCostCents == daily && state.serverUsageAvailable == reported &&
        state.budgetStorageError == error) return state;
    return state.copyWith(dailyCostCents: daily, serverUsageAvailable: reported,
        budgetStorageError: error);
  }

  bool _supportsRecordingSrtFor(
    TranslationMode mode,
    _CloudConfigSnapshot snap,
  ) =>
      (mode == TranslationMode.cloudByok &&
          snap.speechProviderId != _providerKeyNone &&
          snap.speechProviderId != _providerKeyDeepL) ||
      mode == TranslationMode.companion ||
      (mode == TranslationMode.localOffline &&
          flavor == TranslationBuildFlavor.pureLiveAi &&
          hardwareAdmitted &&
          _registry?.resolveSpeechProvider(mode: mode) != null);

  @override
  TranslationCapabilities get recordingCapabilities {
    final snap = _cloudConfig;
    final textAllowed =
        _prefs.mode != TranslationMode.localOffline ||
        (flavor == TranslationBuildFlavor.pureLiveAi && hardwareAdmitted &&
            _registry?.resolveTextTranslator(mode: _prefs.mode) != null);
    final speechAllowed = _supportsRecordingSrtFor(_prefs.mode, snap);
    return TranslationCapabilities(
      supportsCaptionOverlay: true,
      supportsTextTranslation: textAllowed,
      supportsSpeech: speechAllowed,
      supportsSourceText: speechAllowed,
      supportsTranslatedText: textAllowed && speechAllowed,
      supportsExistingSubtitles: true,
      supportsRecordingSrt: speechAllowed,
      supportsGlossary: textAllowed,
      supportsContextWindow: _prefs.mode == TranslationMode.cloudByok,
    );
  }

  @override
  LiveCaptionEntry? get activeCaption {
    final bound = _boundCaptionLease;
    final lease = _activeMultiViewLease;
    final controller = _controller;
    if (_disposed || !_prefs.enabled || controller == null || bound == null ||
        bound.roomKey != _attachedRoomKey || !identical(_attachedDecoder, _boundDecoder) ||
        bound.leaseGeneration != lease?.leaseGeneration ||
        bound.inputGeneration != lease?.inputGeneration) return null;
    final entry = controller.activeCaption;
    return entry != null && controller.timeline.epoch.sharesPlaybackClock(entry.identity.epoch)
        ? entry : null;
  }

  @override
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  get activeCaptionBinding => activeCaption == null ? null : _boundCaptionLease;

  @override
  int? get activeMultiViewLeaseSlot => _activeMultiViewLeaseSlot;

  @override
  TranslationLease? get activeMultiViewLease => _activeMultiViewLease;

  @override
  String get cloudTextProviderId => _cloudConfig.textProviderId;

  @override
  String get cloudSpeechProviderId => _cloudConfig.speechProviderId;

  @override
  String get cloudTextModel => _cloudConfig.textModel;

  @override
  String get cloudSpeechModel => _cloudConfig.speechModel;

  @override
  bool get cloudSpeechSharesTextCredentials =>
      _cloudConfig.speechSharesTextCredentials;

  @override
  String get cloudProviderSummary {
    final snap = _cloudConfig;
    final speechPart = snap.speechProviderId == _providerKeyNone
        ? '语音已禁用'
        : '${snap.speechProviderId}/${snap.speechModel}';
    return '${snap.textProviderId} · ${snap.textModel} · $speechPart'
        '${_cachedTextEndpoint?.isNotEmpty == true ? ' · 自定义端点' : ''}';
  }

  @override
  String get maskedApiKey {
    if (!_secretsLoaded) {
      unawaited(_refreshLocalSecretLabels());
    }
    final snap = _cloudConfig;
    if (snap.speechProviderId == _providerKeyNone ||
        (snap.speechSharesTextCredentials &&
            snap.speechProviderId == snap.textProviderId)) {
      return _maskedTextApiKey == '未配置' ? '未配置（请点击设置）' : _maskedTextApiKey;
    }
    return '文本 $_maskedTextApiKey · 语音 $_maskedSpeechApiKey';
  }

  @override
  String get connectionSummary => _connectionSummary;

  @override
  List<CompanionHostView> get companionHosts => _companionHosts;

  @override
  String? get companionConnectedHost => _companionConnectedHost;

  @override
  String get companionEndpoint => _companionEndpoint;

  @override
  String get companionPairingCode => ''; // Only a pairing issuer can supply this.

  Directory _offlineModelRoot() {
    final base = dataDirectory ?? Directory.systemTemp;
    return Directory(
      '${base.path}${Platform.pathSeparator}purelive_offline_models',
    );
  }

  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

  OfflineThermalMonitor? _thermalMonitor;
  int _thermalProbes = 0;

  @override
  String get thermalStatus {
    final monitor = _thermalMonitor;
    if (monitor == null || !monitor.listening) return '启用本机推理时检查系统温控';
    if (!monitor.sampled) {
      return monitor.hot ? '暂无新读数，保留上次温控保护' : '系统暂未报告温控等级';
    }
    return switch (monitor.latest) {
      ThermalSeverity.nominal => '系统温控正常',
      ThermalSeverity.fair => '设备温度上升',
      ThermalSeverity.serious => '设备温度偏高，直播仅保留句末识别',
      ThermalSeverity.critical => '设备过热，本机推理已暂停',
      null => '系统暂未报告温控等级',
    };
  }

  Future<void> _watchTemperature() async {
    if (_disposed || flavor != TranslationBuildFlavor.pureLiveAi) return;
    final monitor = _thermalMonitor ??= OfflineThermalMonitor(_onTemperature, events: thermalEvents);
    await monitor.start();
    if (_disposed) return;
    // Reapply the last level to a replacement controller, even if no OS
    // notification arrived while switching providers.
    final level = monitor.latest;
    final ctrl = _controller;
    if (level != null && ctrl != null && _prefs.enabled &&
        _prefs.mode == TranslationMode.localOffline &&
        ctrl.snapshot.thermalSeverity != level) {
      await ctrl.reportOfflineTelemetry(thermalSeverity: level);
    }
  }

  void _stopIdleThermalMonitor() {
    if (_thermalProbes > 0 ||
        (_prefs.enabled && _prefs.mode == TranslationMode.localOffline) ||
        _recordingJobSpecs[_runningRecordingId]?.mode == TranslationMode.localOffline) return;
    _thermalMonitor?.stop();
  }

  Future<T> _withThermalProbe<T>(Future<T> Function() run) async {
    _thermalProbes++;
    try {
      await _watchTemperature();
      if (_disposed) throw _stopped;
      return await run();
    } on TranslationError catch (error) {
      if (error.kind == TranslationErrorKind.cancelled && _thermalMonitor?.hot == true) {
        throw const TranslationError(TranslationErrorKind.overloaded,
            '设备温度偏高，已中止试加载，请在降温后重试');
      }
      rethrow;
    } finally {
      _thermalProbes--;
      _stopIdleThermalMonitor();
    }
  }

  void _onTemperature(ThermalSeverity severity) {
    if (_disposed) return;
    if (_prefs.enabled && _prefs.mode == TranslationMode.localOffline) {
      unawaited(_controller?.reportOfflineTelemetry(thermalSeverity: severity));
    }
    if (severity == ThermalSeverity.critical || severity == ThermalSeverity.serious) {
      _pauseHotRecording();
      unawaited(_localText?.stop());
      _localSpeech?.restrictForHeat(critical: severity == ThermalSeverity.critical);
    }
    _emit();
  }

  void _pauseHotRecording() {
    final id = _runningRecordingId;
    final spec = _recordingJobSpecs[id];
    final job = _recordingJobs[id];
    // Only pause the actual local inference step. Re-exporting a saved
    // transcript, the live recorder and jobs using other providers continue.
    if (id == null || job == null || spec == null ||
        spec.mode != TranslationMode.localOffline ||
        job.jobId != _runningRecordingJobId || job.jobId != spec.jobId ||
        !_recordingCancelHooks.containsKey(job.jobId) ||
        (job.phase != RecordingSubtitlePhase.running &&
            job.phase != RecordingSubtitlePhase.resuming)) return;
    _pauseRecording(id, job, '设备温度偏高，已暂停本机转写。降温后可继续。');
  }

  static const _speechModels = ['silero-vad-v5', 'streaming-zipformer-int8'];
  final _modelFailures = <String, String>{};
  OfflineSpeechProvider? _localSpeech;
  bool _scannedModels = false;

  bool get _canStartSpeech =>
      !_disposed && flavor == TranslationBuildFlavor.pureLiveAi &&
      hardwareAdmitted && local_ai.speechWorker != null &&
      _speechModels.every((id) => _releases.containsKey(id) &&
          _modelPhases[id] == OfflineModelPhase.ready && !_modelChanges.contains(id));

  Future<Map<String, String>?> _verifiedSpeechFiles() async {
    if (!_canStartSpeech || !await _plainDirectory(_offlineModelRoot())) return null;
    final paths = <String, String>{};
    for (final id in _speechModels) {
      final bundle = OfflineModelBundle(_modelDir(id), _releases[id]!);
      final verified = await bundle.verifiedPaths();
      if (!_canStartSpeech) return null;
      if (verified == null) {
        _modelPhases[id] = OfflineModelPhase.failed;
        _modelFailures[id] = '模型内容已变化，请重新下载校验。';
        _modelDiskBytes.remove(id);
        _syncLocalSpeech(refreshLive: true);
        _emit();
        return null;
      }
      paths.addAll(verified);
    }
    return paths;
  }

  OfflineSpeechProvider _speechEngine() => _localSpeech ??= OfflineSpeechProvider(
    worker: local_ai.speechWorker!,
    allowPreview: () => _thermalMonitor?.hot != true &&
        !snapshot.previewDisabledByGuardrail,
    allowStart: ({required bool live}) => !_disposed &&
        (live ? _thermalMonitor?.critical : _thermalMonitor?.hot) != true,
    languages: _releases[_speechModels.last]?.model.supportedSourceLanguages ?? const [],
    paths: _verifiedSpeechFiles,
    onActivity: _emit,
    telemetry: (bytes, rtf) {
      if (!_disposed && _liveRuntimeInitialized) {
        unawaited(_controller?.reportOfflineTelemetry(
          estimatedAiMemoryBytes: bytes, rtf: rtf,
        ));
      }
    },
  );

  OfflineTextProvider? _localText;

  @override
  OfflineLanguageMatrix get offlineLanguages => OfflineLanguageMatrix(
    textModels: _readyTextModels().values,
    speech: _canStartSpeech
        ? _releases[_speechModels.last]!.model.supportedSourceLanguages
        : const [],
  );

  Map<String, OfflineModelManifest> _readyTextModels() => {
    if (!_disposed && flavor == TranslationBuildFlavor.pureLiveAi &&
        hardwareAdmitted && local_ai.textWorker != null)
      for (final release in _releases.values)
        if (release.model.kind == OfflineModelKind.textTranslation &&
            _modelPhases[release.model.modelId] == OfflineModelPhase.ready &&
            !_modelChanges.contains(release.model.modelId))
          release.model.modelId: release.model,
  };

  Future<Map<String, String>?> _verifiedTextFiles(String id) async {
    if (!_readyTextModels().containsKey(id) ||
        !await _plainDirectory(_offlineModelRoot())) return null;
    final paths = await OfflineModelBundle(_modelDir(id), _releases[id]!).verifiedPaths();
    if (!_readyTextModels().containsKey(id)) return null;
    if (paths == null) {
      _modelPhases[id] = OfflineModelPhase.failed;
      _modelFailures[id] = '模型内容已变化，请重新下载校验。';
      _modelDiskBytes.remove(id);
      _syncLocalSpeech(refreshLive: true);
      _emit();
    }
    return paths;
  }

  OfflineTextProvider _textEngine() => _localText ??= OfflineTextProvider(
    worker: local_ai.textWorker!,
    models: _readyTextModels,
    paths: _verifiedTextFiles,
    onActivity: _emit,
    allowStart: () => !_disposed && hardwareAdmitted && _thermalMonitor?.hot != true,
  );

  void _syncLocalText() {
    if (_readyTextModels().isNotEmpty) {
      _registry ??= TranslationProviderRegistry(buildFlavor: flavor);
      _registry!.registerOfflineBackend(text: _textEngine());
    } else if (_localText case final engine?) {
      _registry?.unregister(engine.id, mode: TranslationMode.localOffline);
      if (!engine.busy) unawaited(engine.stop());
    }
  }

  bool _hasWorker(String id) => _speechModels.contains(id)
      ? local_ai.speechWorker != null : local_ai.textWorker != null;

  String _offlineTextKey = '';

  void _syncLocalSpeech({bool refreshLive = false}) {
    if (_disposed || flavor != TranslationBuildFlavor.pureLiveAi) return;
    final previous = _registry?.resolveSpeechProvider(mode: TranslationMode.localOffline);
    final oldKey = _offlineTextKey;
    _offlineTextKey = (_readyTextModels().keys.toList()..sort()).join('|');
    _syncLocalText();
    if (_canStartSpeech) {
      _registry ??= TranslationProviderRegistry(buildFlavor: flavor);
      _registry!.registerOfflineBackend(speech: _speechEngine());
    } else if (_localSpeech case final engine?) {
      _registry?.unregister(engine.id, mode: TranslationMode.localOffline);
    }
    // The provider object is shared across all pairs. A second install or
    // removal can change eligibility without replacing that object.
    if (refreshLive && _prefs.enabled && _prefs.mode == TranslationMode.localOffline &&
        _liveRuntimeInitialized && (oldKey != _offlineTextKey ||
            previous != _registry?.resolveSpeechProvider(mode: TranslationMode.localOffline))) {
      unawaited(_rebuildProvidersAndBind(expectedGen: _bindingGen));
    }
  }

  Future<void> _prepareLocalSpeech() async {
    if (!_scannedModels) await inspectOfflineModels();
    _syncLocalSpeech();
  }

  void _afterModelChange(String id) {
    _modelChanges.remove(id);
    _changedModel(id);
    if (_disposed) return;
    _syncLocalSpeech(refreshLive: true);
    _emit();
  }

  late final _releases = OfflineModelRelease.forBuild(flavor);

  Iterable<OfflineModelManifest> get _catalog sync* {
    for (final model in OfflineModelCatalog.pureLiveAiModels) {
      yield _releases[model.modelId]?.model ?? model;
    }
  }

  bool get _offlineRecordingActive => _recordingJobSpecs.entries.any((entry) {
    final job = _recordingJobs[entry.key];
    return entry.value.mode == TranslationMode.localOffline &&
        job != null && !_isTerminalRecordingPhase(job.phase);
  });

  final _installQueue = OfflineInstallQueue();
  final _transfers = <String, OfflineModelTransfer>{};
  final _partialSizes = <String, int>{};
  final _modelChanges = <String>{};
  bool _clearingModels = false;
  int _scanGeneration = 0;
  final _modelEpochs = <String, int>{};
  Future<void>? _modelInventory;

  @override
  Future<void> inspectOfflineModels() {
    if (_disposed || flavor != TranslationBuildFlavor.pureLiveAi) {
      return Future.value();
    }
    return _modelInventory ??= _inspectModels().whenComplete(() {
      _modelInventory = null;
    });
  }

  Future<void> _inspectModels() async {
    try {
      await _probeVerifiedDecoderHardwareEvidence(_attachedDecoder);
      if (_disposed) return;
      await _ensureHardwareProbed();
      if (!_disposed) await _refreshOfflineModelDiskState();
    } on FileSystemException {
      if (!_disposed) _emit();
    }
  }

  void _changedModel(String id) {
    _modelEpochs[id] = (_modelEpochs[id] ?? 0) + 1;
  }

  bool _published(OfflineModelManifest m) {
    final url = Uri.tryParse(m.source);
    return _modelName.hasMatch(m.modelId) && m.downloadBytes > 0 &&
        m.downloadBytes <= _maxWeightSize &&
        _sha256HexPattern.hasMatch(m.sha256.toLowerCase()) &&
        url != null && url.scheme == 'https' && url.host.isNotEmpty &&
        url.userInfo.isEmpty && !url.hasFragment;
  }

  Directory _modelDir(String id) => Directory.fromUri(
      _offlineModelRoot().uri.resolve('$id/'));

  Future<int> _verifiedSize(Directory dir, OfflineModelManifest model) async {
    if (!_published(model) || !await _plainDirectory(dir)) return 0;
    final release = _releases[model.modelId];
    if (release != null) {
      final paths = await OfflineModelBundle(dir, release).verifiedPaths();
      return paths == null ? 0 : model.downloadBytes;
    }
    final manifest = File.fromUri(dir.uri.resolve('manifest.json'));
    final name = model.modelId + '.onnx';
    final file = File.fromUri(dir.uri.resolve(name));
    for (final current in [manifest, file]) {
      if (await FileSystemEntity.type(current.path, followLinks: false) !=
          FileSystemEntityType.file) return 0;
    }
    if (await manifest.length() > 16384 || await file.length() != model.downloadBytes) {
      return 0;
    }
    final Object? data;
    try {
      data = jsonDecode(await manifest.readAsString());
    } on FormatException {
      return 0;
    }
    final digest = model.sha256.toLowerCase();
    if (data case {'modelId': final String id,
        'files': [{'name': final String path, 'sha256': final String hash}]}) {
      if (id == model.modelId && name == path && hash == digest &&
          await _modelDigest(file) == digest) return model.downloadBytes;
    }
    return 0;
  }

  Future<int> _resumableBytes(OfflineModelManifest model) async {
    final id = model.modelId;
    final dir = _modelDir(id);
    if (!await _plainDirectory(_offlineModelRoot()) || !await _plainDirectory(dir)) return 0;
    if (_releases[id] case final OfflineModelRelease release) {
      return OfflineModelBundle(dir, release).partialBytes();
    }
    final partial = File.fromUri(dir.uri.resolve('$id.onnx.partial'));
    if (await FileSystemEntity.type(partial.path, followLinks: false) !=
        FileSystemEntityType.file) return 0;
    final size = await partial.length();
    return size <= model.downloadBytes ? size : 0;
  }

  Future<void> _refreshOfflineModelDiskState() async {
    if (_disposed || flavor != TranslationBuildFlavor.pureLiveAi) return;
    final generation = ++_scanGeneration;
    final epochs = Map.of(_modelEpochs);
    bool changed(String id) => _modelChanges.contains(id) ||
        epochs[id] != _modelEpochs[id];
    final root = _offlineModelRoot();
    final installed = <String, double>{};
    final partials = <String, int>{};
    if (await _plainDirectory(root)) {
      for (final model in _catalog) {
        if (_disposed || generation != _scanGeneration) return;
        final id = model.modelId;
        if (!_published(model) || changed(id)) continue;
        final dir = _modelDir(id);
        try {
          if (!await _plainDirectory(dir)) continue;
          final bytes = await _verifiedSize(dir, model);
          if (bytes > 0) installed[id] = bytes.toDouble();
          final n = await _resumableBytes(model);
          if (n > 0) partials[id] = n;
        } on FileSystemException {
          // A concurrent removal or unmounted volume invalidates only this model.
        }
      }
    }
    if (_disposed || generation != _scanGeneration) return;
    for (final model in _catalog) {
      final id = model.modelId;
      if (changed(id)) continue;
      _modelDiskBytes.remove(id);
      _partialSizes.remove(id);
      if (installed[id] case final double bytes) {
        _modelDiskBytes[id] = bytes;
        _modelPhases[id] = OfflineModelPhase.ready;
      } else if (partials[id] case final int bytes) {
        _partialSizes[id] = bytes;
        // A failed trial can leave 100% of the weights on disk. Preserve
        // its explanation and Retry action when the settings page reopens.
        if (_modelPhases[id] != OfflineModelPhase.failed) {
          _modelPhases[id] = OfflineModelPhase.paused;
        }
      } else if (_modelPhases[id] != OfflineModelPhase.failed) {
        _modelPhases.remove(id);
      }
    }
    final previouslyScanned = _scannedModels;
    _scannedModels = true;
    _syncLocalSpeech(refreshLive: previouslyScanned);
    _emit();
  }

  @override
  List<OfflineModelItem> get offlineModels => [
    for (final m in _catalog)
      OfflineModelItem(
        id: m.modelId,
        title: m.kind == OfflineModelKind.textTranslation
            ? m.displayName.replaceFirst('MarianMT / Bergamot', 'MarianMT')
            : m.displayName,
        subtitle: m.kind == OfflineModelKind.vad ? '语音活动检测' : _releases.containsKey(m.modelId)
            ? (m.supportedTargetLanguages.isEmpty
                ? '识别语言 · ${m.supportedSourceLanguages.join(' / ')}'
                : '${m.supportedSourceLanguages.join(' / ')} → ${m.supportedTargetLanguages.join(' / ')}')
            : m.source,
        diskSizeMb: m.downloadBytes / (1024 * 1024),
        ramEstimateMb: m.estimatedMemoryBytes / (1024 * 1024),
        metadataNote: _releases.containsKey(m.modelId)
            ? '${_releases[m.modelId]!.files.length} 个文件 · v${m.version} · ${m.license}'
            : '${m.isMeasuredLocally ? '本机实测' : '清单参考'}${m.referenceRtf != null ? ' RTF ${m.referenceRtf!.toStringAsFixed(2)}' : ''} · ${m.license}',
        phase: _modelPhases[m.modelId] ?? OfflineModelPhase.notInstalled,
        downloadAvailable: _published(m) && _hasWorker(m.modelId),
        errorReason: !_published(m) ? '此版本尚未附带模型下载地址与校验清单。'
            : !_hasWorker(m.modelId)
                ? (_speechModels.contains(m.modelId)
                    ? '此客户端未包含离线语音运行库。' : '此客户端未包含本机翻译运行库。')
                : _modelFailures[m.modelId] ?? (_modelPhases[m.modelId] == OfflineModelPhase.failed
                    ? '下载或校验失败，请检查连接和剩余空间。' : null),
        downloadedMb: (_partialSizes[m.modelId] ?? 0) / (1024 * 1024),
        progress: m.downloadBytes <= 0 ? 0.0 :
            ((_partialSizes[m.modelId] ?? 0) / m.downloadBytes).clamp(0.0, 1.0),
        inActiveUse:
            (_offlineRecordingActive ||
                (!_speechModels.contains(m.modelId) && _localText?.busy == true) ||
                (_speechModels.contains(m.modelId) && _localSpeech?.busy == true)) &&
            _modelPhases[m.modelId] == OfflineModelPhase.ready,
      ),
  ];

  @override
  double get diskCommittedMb {
    double bytes = 0;
    for (final entry in _modelDiskBytes.entries) {
      if (_modelPhases[entry.key] == OfflineModelPhase.ready) {
        bytes += entry.value;
      }
    }
    return bytes / (1024 * 1024);
  }

  @override
  double get diskReservedTotalMb {
    double mb = diskCommittedMb;
    for (final m in _catalog) {
      final p = _modelPhases[m.modelId];
      if (p == OfflineModelPhase.downloading ||
          p == OfflineModelPhase.paused ||
          p == OfflineModelPhase.waitingForResource ||
          p == OfflineModelPhase.verifying || p == OfflineModelPhase.loadingTest) {
        mb += m.downloadBytes / (1024 * 1024);
      } else if (p == OfflineModelPhase.failed) {
        mb += (_partialSizes[m.modelId] ?? 0) / (1024 * 1024);
      }
    }
    return mb;
  }

  @override
  double get estimatedRuntimeRamMb {
    // Speech models coexist. Only one Marian pair is resident at a time.
    var speech = 0, largestPair = 0;
    for (final m in _catalog) {
      if (_modelPhases[m.modelId] != OfflineModelPhase.ready) continue;
      if (m.kind == OfflineModelKind.textTranslation) {
        largestPair = math.max(largestPair, m.estimatedMemoryBytes);
      } else {
        speech += m.estimatedMemoryBytes;
      }
    }
    return (speech + largestPair) / (1024 * 1024);
  }

  @override
  List<LiveCaptionEntry> transcriptFor(String roomKey) =>
      _controller?.transcriptStore.entriesFor(roomKey) ?? const [];

  @override
  bool isTranscriptTruncated(String roomKey) =>
      _controller?.transcriptStore.wasEvicted(roomKey) ?? false;

  @override
  MessageTranslation? messageTranslation(
    String roomKey,
    String presentationId,
  ) => _controller?.messageStore.lookup(roomKey, presentationId);

  @override
  RecordingSubtitleJobState? recordingSubtitleJob(String recordingId) =>
      _recordingJobs[recordingId];

  @override
  bool supportsFastLogReuseFor(CapturedFile file) {
    if (file.incomplete) return false;
    final (dir, baseName, _) = _resolveRecordingFile(file);
    final timelineFile = File(
      '${dir.path}${Platform.pathSeparator}$baseName.timeline.json',
    );
    final captionLogFile = File(
      '${dir.path}${Platform.pathSeparator}$baseName.captions.jsonl',
    );
    return timelineFile.existsSync() && captionLogFile.existsSync();
  }

  @override
  void updatePreferences(TranslationPreferences next) {
    if (_disposed) return;
    final sanitized = _sanitizePrefsForFlavor(next, flavor);
    if (sanitized.mode == TranslationMode.cloudByok && sanitized.enabled &&
        (!_prefs.enabled || _prefs.mode != sanitized.mode ||
         _prefs.dailyBudgetCents != sanitized.dailyBudgetCents ||
         _prefs.sessionBudgetCents != sanitized.sessionBudgetCents ||
         _sharedBudgetGuard.storageError)) {
      refreshTranslationUsage();
    }
    final endpointAffected =
        sanitized.mode != _prefs.mode ||
        sanitized.inputSource != _prefs.inputSource ||
        sanitized.sourceLanguage != _prefs.sourceLanguage ||
        sanitized.targetLanguage != _prefs.targetLanguage ||
        sanitized.enabled != _prefs.enabled;
    _prefs = sanitized;
    _stopIdleThermalMonitor();
    _prefs.saveToLibrary(store);
    _activeNotifier.value = _prefs.enabled;

    if (!_prefs.enabled) {
      ++_bindingGen;
      // P1-8: Always emit preference changes even when already OFF (uninitialized teardown)!
      _emit();
      unawaited(_teardownLiveRuntimeWhenDisabled());
      return;
    }

    if (!endpointAffected) {
      if (_liveRuntimeInitialized) {
        unawaited(_controller!.updatePreferences(_prefs));
      }
      _emit();
      return;
    }

    final gen = ++_bindingGen;
    unawaited(() async {
      final probe = await _ensureHardwareProbed();
      if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
      _ensureLiveRuntimeInitialized(probed: probe);
      await _controller!.updatePreferences(_prefs);
      if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
      await _rebuildProvidersAndBind(
        decoder: _attachedDecoder,
        room: _attachedRoom,
        expectedGen: gen,
      );
      _emit();
    }());
  }

  @override
  void updateAppearancePreferences(TranslationPreferences next) {
    if (_disposed) return;
    final sanitized = _sanitizePrefsForFlavor(next, flavor);
    _prefs = sanitized;
    _stopIdleThermalMonitor();
    _prefs.saveToLibrary(store);
    if (_liveRuntimeInitialized) {
      unawaited(_controller!.updatePreferences(_prefs));
    }
    _emit();
  }

  @override
  bool canRetryTranslation(String roomKey, TranslationRuntimeSnapshot expected) =>
      !_disposed && _prefs.enabled && _prefs.mode == expected.activeMode &&
      _attachedRoomKey == roomKey && _boundRoomKey == roomKey &&
      identical(_attachedDecoder, _boundDecoder) &&
      _activeMultiViewLease == expected.activeLease &&
      _controller?.canRetryTranslation(roomKey, expected) == true;

  @override
  Future<void> retryTranslation(String roomKey, TranslationRuntimeSnapshot expected) async {
    if (!canRetryTranslation(roomKey, expected)) return;
    await _controller!.retryTranslation(roomKey, expected);
  }

  @override
  Future<void> setSessionEnabled(bool enabled) async {
    if (_disposed) return;
    final next = _sanitizePrefsForFlavor(
      _prefs.copyWith(enabled: enabled),
      flavor,
    );
    _prefs = next;
    if (_prefs.enabled && _prefs.mode == TranslationMode.cloudByok) {
      refreshTranslationUsage();
    }
    _stopIdleThermalMonitor();
    _prefs.saveToLibrary(store);
    _activeNotifier.value = _prefs.enabled;

    if (!_prefs.enabled) {
      ++_bindingGen;
      // P1-8: Always emit changes before/after teardown.
      _emit();
      await _teardownLiveRuntimeWhenDisabled();
      return;
    }

    final gen = ++_bindingGen;
    await _probeVerifiedDecoderHardwareEvidence(_attachedDecoder);
    final probe = await _ensureHardwareProbed();
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
    _ensureLiveRuntimeInitialized(probed: probe);
    await _controller!.updatePreferences(_prefs);
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
    await _rebuildProvidersAndBind(
      decoder: _attachedDecoder,
      room: _attachedRoom,
      expectedGen: gen,
    );
    _emit();
  }

  @override
  void attachRoom(Room room, {Decoder? decoder, SubtitleTrackSource? subtitles,
      ReplayProgress? replay}) {
    if (_disposed) return;
    ++_multiViewSyncGen;
    _cellInputGens.clear();
    _activeMultiViewLease = null;
    _activeMultiViewLeaseSlot = null;
    _retireInput();
    _controller?.leaveMultiView();
    _bindReplay(replay, subtitles);
    _attachedRoomKey = room.id.key;
    _attachedRoom = room;
    _attachedDecoder = decoder;
    if (!_prefs.enabled) return;
    final gen = ++_bindingGen;
    unawaited(() async {
      // Retire any live producer before probing the replacement decoder.
      await _enterAttachedRoom();
      if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
      await _rebuildProvidersAndBind(
        decoder: decoder,
        room: room,
        expectedGen: gen,
      );
    }());
  }

  @override
  void detachRoom(String roomKey) {
    if (_disposed) return;
    if (_attachedRoomKey != roomKey) return;
    _bindReplay(null, null);
    _playerPaused = false;
    _attachedRoomKey = null;
    _attachedRoom = null;
    _attachedDecoder = null;
    _retireInput();
    final gen = ++_bindingGen;
    if (!_liveRuntimeInitialized) return;
    unawaited(() async {
      await _controller!.enterRoom(clearPlaybackInputs: true,roomKey: '');
      if (_disposed || !_liveRuntimeInitialized || gen != _bindingGen) return;
      _controller!.transcriptStore.clearRoom(roomKey);
      _controller!.messageStore.clearRoom(roomKey);
      if (gen == _bindingGen) {
        final audio = _managedAudioSource;
        _managedAudioSource = null;
        if (audio != null) {
          try {
            await audio.close();
          } catch (_) {}
        }
      }
      _emit();
    }());
  }

  @override
  void notifyPlaybackPaused(bool paused) {
    if (_playerPaused == paused) return;
    _playerPaused = paused;
    if (paused) _archiveTap?.cancelArchiveSeek();
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    unawaited(_controller!.onPlaybackPaused(_suspendPlayer));
  }

  @override
  void notifyAppBackgrounded(bool backgrounded) {
    if (_backgrounded == backgrounded) return;
    _backgrounded = backgrounded;
    if (backgrounded) _archiveTap?.cancelArchiveSeek();
    if (backgrounded) {
      cancelCompanionScan();
      cancelCompanionConnection();
    }
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    if (!backgrounded && _prefs.mode == TranslationMode.cloudByok) {
      refreshTranslationUsage();
    }
    unawaited(_controller!.onAppBackgrounded(backgrounded));
  }

  @override
  void notifyScreenLocked(bool locked) {
    if (_screenLocked == locked) return;
    _screenLocked = locked;
    if (locked) _archiveTap?.cancelArchiveSeek();
    if (locked) {
      cancelCompanionScan();
      cancelCompanionConnection();
    }
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    unawaited(_controller!.onScreenLocked(locked));
  }

  @override
  void notifyUnsupportedPlayback(bool unsupported, {String reason = ''}) {
    final wasUnsupported = _isDlnaOrStandalone;
    _isDlnaOrStandalone = unsupported;
    if (unsupported) _archiveTap?.cancelArchiveSeek();
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    unawaited(() async {
      await _controller!.onSpecialPlaybackMode(noSyncAudio: unsupported);
      // P1-10: When transitioning out of DLNA/unsupported mode, rebuild live audio endpoint!
      if (wasUnsupported &&
          !unsupported &&
          !_disposed &&
          _prefs.enabled &&
          _liveRuntimeInitialized) {
        await _rebuildProvidersAndBind(
          decoder: _attachedDecoder,
          room: _attachedRoom,
        );
      }
    }());
  }

  @override
  void notifyRecordingActive(bool active) {
    if (_disposed) return;
    _explicitRecordingActive = active;
    if (!_liveRuntimeInitialized && !_recordingRuntimeInitialized && !active) {
      return;
    }
    _applyRecordingActiveState();
    _emit();
  }

  @override
  ({MessageTranslationStore store, int generation})? chatBindingFor(String roomKey) {
    final controller = _controller;
    if (_disposed || !_prefs.enabled || controller == null ||
        roomKey != _attachedRoomKey || roomKey != _boundRoomKey) return null;
    final generation = controller.chatGenerationFor(roomKey);
    return generation == null ? null : (store: controller.messageStore, generation: generation);
  }

  @override
  void retainVisibleChat(String roomKey, Set<String> ids) {
    if (!_disposed && roomKey == _attachedRoomKey) {
      _controller?.messageBatcher.cancelInvisible(ids, roomKey: roomKey);
    }
  }

  @override
  bool enqueueChatMessage(
    Room room,
    ChatEvent event, {
    required bool isSuperChat,
    String? presentationId,
  }) {
    if (chatBindingFor(room.id.key) == null) return false;
    final auth = _controller!.snapshot.authorization;
    if (isSuperChat && !auth.effectiveSuperChat) return false;
    if (!isSuperChat && !auth.effectiveVisibleChat) return false;
    final msgId =
        presentationId ??
        '${event.senderId}:${event.kind.name}:${event.text.hashCode}';
    unawaited(_controller!.handleChatEvent(event, msgId));
    return true;
  }

  @override
  void clearTranscript(String roomKey) {
    if (!_liveRuntimeInitialized) return;
    _controller!.clearTranscript(roomKey);
  }

  @override
  String exportTranscriptTxt(String roomKey) {
    if (!_liveRuntimeInitialized) return '';
    final entries = _controller!.transcriptStore.entriesFor(roomKey);
    final buf = StringBuffer();
    for (final e in entries) {
      final sec = (e.identity.mediaStartUs.us / 1000000).floor().clamp(
        0,
        359999,
      );
      final h = (sec ~/ 3600).toString().padLeft(2, '0');
      final m = ((sec % 3600) ~/ 60).toString().padLeft(2, '0');
      final s = (sec % 60).toString().padLeft(2, '0');
      buf.writeln('[$h:$m:$s]');
      if (e.translatedText != null && e.translatedText!.isNotEmpty) {
        buf.writeln(e.translatedText);
      }
      if (e.sourceText.isNotEmpty) buf.writeln(e.sourceText);
      buf.writeln();
    }
    return buf.toString();
  }

  @override
  String? exportTranscriptSrt(String roomKey) => _liveRuntimeInitialized
      ? _controller!.transcriptStore.exportSrt(roomKey, targetOnTop: _prefs.targetOnTop)
      : null;

  @override
  void updateMultiViewLease({
    required int? soundSlot,
    required List<Room?> visibleRooms,
    List<Decoder?> visibleDecoders = const [],
    required bool mixAudio,
    int? pinnedMixSlot,
    int? explicitMutedSlot,
  }) {
    if (_disposed) return;
    if (!_prefs.enabled) {
      ++_multiViewSyncGen;
      if (_cellInputGens.isNotEmpty) {
        _attachedRoomKey = null;
        _attachedRoom = null;
        _attachedDecoder = null;
      }
      _cellInputGens.clear();
      if (_activeMultiViewLeaseSlot != null || _activeMultiViewLease != null) {
        _activeMultiViewLeaseSlot = null;
        _activeMultiViewLease = null;
        _retireInput();
        _emit();
      }
      return;
    }

    final cells = <String, ({String roomId, int inputGeneration})>{};
    final cellRooms = <String, Room>{};
    final cellDecoders = <String, Decoder?>{};
    final activeCellKeys = <String>{};
    // A live channel may replace its programme without replacing the
    // decoder. Compare by channel across moves, by cell for lease ownership.
    final previousRooms = {
      for (final cell in _cellInputGens.values) cell.room.id.key: cell.room,
    };
    final changedProgrammes = <String>{};
    for (int i = 0; i < visibleRooms.length; i++) {
      final r = visibleRooms[i];
      final d = i < visibleDecoders.length ? visibleDecoders[i] : null;
      final cellId = 'slot-$i';
      if (r != null) {
        activeCellKeys.add(cellId);
        final prev = _cellInputGens[cellId];
        final previous = previousRooms[r.id.key];
        final replaced = previous != null && !identical(previous, r) &&
            Mixer.changedProgramme(previous, r);
        if (replaced) changedProgrammes.add(r.id.key);
        final sameInput =
            prev != null &&
            prev.room.id == r.id &&
            !replaced &&
            identical(prev.decoder, d);
        final gen = sameInput ? prev.gen : _nextInputGen++;
        _cellInputGens[cellId] = (room: r, decoder: d, gen: gen);
        cells[cellId] = (roomId: r.id.key, inputGeneration: gen);
        cellRooms[cellId] = r;
        cellDecoders[cellId] = d;
      } else {
        _cellInputGens.remove(cellId);
      }
    }
    _cellInputGens.removeWhere((k, _) => !activeCellKeys.contains(k));

    final syncGen = ++_multiViewSyncGen;
    Future<void> applyLease(TranslationLease? lease) async {
      if (_disposed ||
          syncGen != _multiViewSyncGen ||
          !_prefs.enabled ||
          !_liveRuntimeInitialized) {
        return;
      }
      if (!identical(_controller!.leaseResolver.activeLease, lease)) return;
      _activeMultiViewLease = lease;
      _activeMultiViewLeaseSlot =
          lease != null && lease.cellId.startsWith('slot-')
          ? int.tryParse(lease.cellId.substring(5))
          : null;

      // P1-5: Compare against successfully BOUND identity (_boundRoomKey / _boundDecoder)
      // instead of pre-publishing before awaits!
      if (lease != null) {
        final leasedRoom = cellRooms[lease.cellId];
        final leasedDecoder = cellDecoders[lease.cellId];
        final needsRebind =
            leasedRoom != null &&
            (_boundRoomKey != leasedRoom.id.key ||
                !identical(_boundDecoder, leasedDecoder) ||
                _boundCaptionLease?.leaseGeneration != lease.leaseGeneration ||
                _boundCaptionLease?.inputGeneration != lease.inputGeneration);
        if (needsRebind) {
          // A focus move or volume tick must not restart a pending bind.
          // Only the lease identity and input generation own this operation.
          final pending = _bindingMultiView;
          if (pending != null && identical(pending.lease, lease) &&
              pending.generation == _bindingGen) return;
          _bindReplay(null, null);
          _playerPaused = false;
          _attachedRoomKey = leasedRoom.id.key;
          _attachedRoom = leasedRoom;
          _attachedDecoder = leasedDecoder;
          final bindGen = ++_bindingGen;
          _retireInput();
          _bindingMultiView = (lease: lease, generation: bindGen);
          try {
            await _enterAttachedRoom();
            if (bindGen == _bindingGen && !_disposed && _prefs.enabled &&
                identical(_activeMultiViewLease, lease) &&
                identical(_controller?.leaseResolver.activeLease, lease)) {
              await _rebuildProvidersAndBind(
                decoder: leasedDecoder,
                room: leasedRoom,
                lease: lease,
                expectedGen: bindGen,
              );
            }
          } finally {
            if (_bindingMultiView?.generation == bindGen) _bindingMultiView = null;
          }
        }
      } else if (_boundRoomKey != null || _attachedRoomKey != null) {
        _bindReplay(null, null);
        _playerPaused = false;
        _attachedRoomKey = null;
        _attachedRoom = null;
        _attachedDecoder = null;
        _retireInput();
        ++_bindingGen;
        final audio = _managedAudioSource;
        _managedAudioSource = null;
        try {
          await _controller!.enterRoom(roomKey: '', clearPlaybackInputs: true);
        } finally {
          if (audio != null) {
            try {
              await audio.close();
            } catch (_) {}
          }
        }
      }
      _emit();
    }

    unawaited(() async {
      // Revoke/replace an existing owner before the first await. Decoder
      // metrics can take seconds. _bindInput probes the granted decoder
      // after the handoff, so only a cold runtime needs the early probe.
      if (!_liveRuntimeInitialized) {
        if (visibleRooms.isEmpty) return;
        final candidate = soundSlot == null || soundSlot < 0
            ? explicitMutedSlot : (mixAudio ? pinnedMixSlot : soundSlot);
        if (candidate != null) {
          await _probeVerifiedDecoderHardwareEvidence(cellDecoders['slot-$candidate']);
        }
        final probe = await _ensureHardwareProbed();
        if (_disposed || syncGen != _multiViewSyncGen || !_prefs.enabled) return;
        _ensureLiveRuntimeInitialized(probed: probe);
      }

      final ctrl = _controller!;
      if (visibleRooms.isEmpty) {
        ctrl.leaveMultiView();
        await applyLease(null);
        return;
      }
      for (final key in changedProgrammes) {
        ctrl.clearTranscript(key);
        ctrl.messageStore.clearRoom(key);
      }
      final handoff = ctrl.updateMultiViewState(
        MultiViewLeaseInput(
          cells: cells,
          soundCellId: soundSlot == null ? null : 'slot-$soundSlot',
          mixAudio: mixAudio,
          pinnedMixCellId: pinnedMixSlot == null ? null : 'slot-$pinnedMixSlot',
          allMuted: soundSlot == null || soundSlot < 0,
          explicitMutedCellId: explicitMutedSlot == null
              ? null
              : 'slot-$explicitMutedSlot',
        ),
        onDeferredGrant: (granted) => unawaited(applyLease(granted)),
      );
      // The resolver revokes synchronously. Invalidate the UI and any
      // pending provider bind in this same turn, including mute-only changes.
      if (_activeMultiViewLease != null &&
          !identical(_activeMultiViewLease, ctrl.leaseResolver.activeLease)) {
        _activeMultiViewLease = null;
        _activeMultiViewLeaseSlot = null;
        ++_bindingGen;
        _retireInput();
        _emit();
      }
      final lease = await handoff;
      if (identical(ctrl, _controller)) await applyLease(lease);
    }());
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
    if (_prefs.mode == TranslationMode.localOffline) {
      await _prepareLocalSpeech();
      if (_canStartSpeech || _readyTextModels().isNotEmpty) {
        return _withThermalProbe(() async {
          final asr = _canStartSpeech ? await _speechEngine().testConnection() : null;
          if (asr != null && !asr.ok) return asr;
          if (_readyTextModels().isEmpty && asr != null) {
            return ProviderHealthResult(ok: true, authenticated: true,
                latencyMs: asr.latencyMs, supportsNativeFinal: true,
                message: '语音识别试加载通过，翻译还需安装对应语种的 MarianMT');
          }
          final mt = await _textEngine().testConnection();
          if (!mt.ok) return mt;
          return ProviderHealthResult(ok: true, authenticated: true,
              latencyMs: (asr?.latencyMs ?? 0) + mt.latencyMs,
              supportsNativeFinal: asr != null, availableModels: mt.availableModels,
              message: asr == null
                  ? '文本翻译试加载通过，语音识别还需 Silero VAD 和 Zipformer'
                  : '语音识别和文本翻译均已通过试加载');
        });
      }
      return ProviderHealthResult(
        ok: false, authenticated: false, latencyMs: 0,
        errorKind: TranslationErrorKind.modelUnavailable,
        message: offlineAdmissionNote ?? '请安装 MarianMT 翻译模型或 Silero VAD 与 Zipformer 识别模型',
      );
    }
    // P1-7: Pure HTTP probe — NEVER creates a persistent recorder subscription while OFF!
    _ensureHttpAndRegistry();
    // P0-2: Read immutable config + credentials inside unified transaction boundary!
    final bundle = await _runConfigTxn(_readAtomicCloudBundleLocked);
    final snap = bundle.config;
    if (snap.revision != _cloudConfig.revision || _disposed) {
      return const ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: '配置已变更，已放弃过期测速',
      );
    }
    final baseUri =
        bundle.textEndpoint != null && bundle.textEndpoint!.isNotEmpty
        ? Uri.tryParse(bundle.textEndpoint!)
        : null;
    final TextTranslator probe = snap.textProviderId == _providerKeyDeepL
        ? DeepLTextTranslator(
            apiKey: bundle.textApiKey,
            customBaseUri: baseUri,
            httpClient: _http!,
          )
        : OpenAiCompatibleTextTranslator(
            id: snap.textProviderId,
            displayName: 'OpenAI 兼容',
            baseUri: baseUri ?? Uri.parse('https://api.openai.com/v1'),
            model: snap.textModel,
            apiKey: bundle.textApiKey,
            httpClient: _http!,
          );
    final res = await probe.testConnection();
    // P0-2: Reject stale result before returning if config mutated mid-probe!
    if (snap.revision != _cloudConfig.revision || _disposed) {
      return const ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: '配置已变更，已放弃过期测速结果',
      );
    }
    _connectionSummary = res.ok
        ? '鉴权通过 · 延迟 ${res.latencyMs} ms${res.supportsNativeFinal ? ' · 支持原生 final' : ''}'
        : '连接异常 · ${res.message}';
    _emit();
    return res;
  }

  @override
  Future<void> saveCloudConfig({
    required String providerId,
    required String textModel,
    String? speechProviderId,
    required String speechModel,
    bool? speechSharesTextCredentials,
    String? apiKey,
    String? customEndpoint,
    String? speechApiKey,
    String? speechEndpoint,
  }) => _runConfigTxn(() async {
    if (_disposed) return;
    // P0-2: Invalidate active bindings BEFORE mutating credentials or config!
    final bindGen = ++_bindingGen;

    final resolvedSpeech =
        speechProviderId ??
        (providerId == _providerKeyDeepL ? _providerKeyNone : providerId);
    final normalizedSpeech = resolvedSpeech == _providerKeyDeepL
        ? _providerKeyNone
        : resolvedSpeech;
    final canShare =
        normalizedSpeech != _providerKeyNone &&
        normalizedSpeech == providerId &&
        providerId != _providerKeyDeepL;
    final shares = canShare
        ? (speechSharesTextCredentials ??
              (_cloudConfig.textProviderId == providerId &&
                  _cloudConfig.speechProviderId == normalizedSpeech &&
                  _cloudConfig.speechSharesTextCredentials))
        : false;

    // Capture previous credentials for rollback if any intermediate write fails!
    final prevTextKey = await secrets.readApiKey(providerId);
    final prevTextEndpoint = await secrets.readCustomEndpoint(providerId);
    final speechKeySlot = normalizedSpeech != _providerKeyNone
        ? _speechSecretProviderKey(normalizedSpeech)
        : null;
    final prevSpeechKey = speechKeySlot != null
        ? await secrets.readApiKey(speechKeySlot)
        : null;
    final prevSpeechEndpoint = speechKeySlot != null
        ? await secrets.readCustomEndpoint(speechKeySlot)
        : null;

    // P1-1: Backup BOTH secrets AND non-secret persisted preferences so any
    // failure in either secret store or preference store rolls back atomically!
    final prevPrefTextProvider = store.preference(_prefTextProvider);
    final prevPrefSpeechProvider = store.preference(_prefSpeechProvider);
    final prevPrefTextModel = store.preference(_prefTextModel);
    final prevPrefSpeechModel = store.preference(_prefSpeechModel);
    final prevPrefSpeechShares = store.preference(_prefSpeechSharesText);

    final nextSnap = _CloudConfigSnapshot(
      revision: _cloudConfig.revision + 1,
      textProviderId: providerId,
      speechProviderId: normalizedSpeech,
      textModel: textModel,
      speechModel: speechModel,
      speechSharesTextCredentials: shares,
    );

    var wroteTextKey = false;
    var wroteTextEndpoint = false;
    var wroteSpeechKey = false;
    var wroteSpeechEndpoint = false;
    var wrotePrefs = false;
    try {
      if (apiKey != null && apiKey.trim().isNotEmpty) {
        await secrets.writeApiKey(providerId, apiKey.trim());
        wroteTextKey = true;
      }
      if (customEndpoint != null && customEndpoint.trim().isNotEmpty) {
        await secrets.writeCustomEndpoint(providerId, customEndpoint.trim());
        wroteTextEndpoint = true;
      }
      if (speechKeySlot != null && !shares) {
        if (speechApiKey != null && speechApiKey.trim().isNotEmpty) {
          await secrets.writeApiKey(speechKeySlot, speechApiKey.trim());
          wroteSpeechKey = true;
        }
        if (speechEndpoint != null && speechEndpoint.trim().isNotEmpty) {
          await secrets.writeCustomEndpoint(
            speechKeySlot,
            speechEndpoint.trim(),
          );
          wroteSpeechEndpoint = true;
        }
      }
      wrotePrefs = true;
      _persistNonSecretCloudSelection(nextSnap);
    } catch (_) {
      // Roll back partial secret writes AND non-secret preferences!
      if (wrotePrefs) {
        try {
          store.setPreference(_prefTextProvider, prevPrefTextProvider);
          store.setPreference(_prefSpeechProvider, prevPrefSpeechProvider);
          store.setPreference(_prefTextModel, prevPrefTextModel);
          store.setPreference(_prefSpeechModel, prevPrefSpeechModel);
          store.setPreference(_prefSpeechSharesText, prevPrefSpeechShares);
        } catch (_) {}
      }
      try {
        if (wroteTextKey) {
          if (prevTextKey != null) {
            await secrets.writeApiKey(providerId, prevTextKey);
          } else {
            await secrets.deleteApiKey(providerId);
          }
        }
        if (wroteTextEndpoint) {
          if (prevTextEndpoint != null) {
            await secrets.writeCustomEndpoint(providerId, prevTextEndpoint);
          } else {
            await secrets.deleteCustomEndpoint(providerId);
          }
        }
        if (wroteSpeechKey && speechKeySlot != null) {
          if (prevSpeechKey != null) {
            await secrets.writeApiKey(speechKeySlot, prevSpeechKey);
          } else {
            await secrets.deleteApiKey(speechKeySlot);
          }
        }
        if (wroteSpeechEndpoint && speechKeySlot != null) {
          if (prevSpeechEndpoint != null) {
            await secrets.writeCustomEndpoint(
              speechKeySlot,
              prevSpeechEndpoint,
            );
          } else {
            await secrets.deleteCustomEndpoint(speechKeySlot);
          }
        }
      } catch (_) {}
      rethrow;
    }

    if (_disposed) return;

    // Publish new in-memory snapshot ONLY after BOTH secret & preference persistence succeeded!
    _cloudConfig = nextSnap;

    // Refresh masked labels directly inside the same transaction!
    final refreshed = await _readAtomicCloudBundleLocked();
    _secretsLoaded = true;
    _maskedTextApiKey = refreshed.textApiKey.isEmpty
        ? '未配置'
        : secrets.maskSecret(refreshed.textApiKey);
    _cachedTextEndpoint = refreshed.textEndpoint;
    _maskedSpeechApiKey = nextSnap.speechProviderId == _providerKeyNone
        ? '语音已禁用'
        : (refreshed.speechApiKey.isEmpty
              ? '未配置'
              : secrets.maskSecret(refreshed.speechApiKey));
    _emit();

    if (_prefs.enabled && !_disposed && bindGen == _bindingGen) {
      unawaited(
        _rebuildProvidersAndBind(
          decoder: _attachedDecoder,
          room: _attachedRoom,
          expectedGen: bindGen,
        ),
      );
    }
  });

  bool _validCompanionEndpoint(Uri uri) {
    if (uri.host.isEmpty || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment ||
        uri.port < 1 || uri.port > 65535) {
      return false;
    }
    final local = uri.host == 'localhost' || InternetAddress.tryParse(uri.host)?.isLoopback == true;
    return uri.scheme == 'https' || (local && uri.scheme == 'http');
  }

  void _markCompanionConfigured(Uri uri, int latencyMs) {
    cancelCompanionScan();
    final endpoint = uri.toString();
    _companionEndpoint = endpoint;
    _companionConnectedHost = uri.host;
    _companionHosts = [
      CompanionHostView(
        id: endpoint, name: uri.authority, endpoint: endpoint,
        acceleratorSummary: '已验证', latencyMs: latencyMs, connected: true, configured: true,
      ),
      for (final entry in _companionHosts)
        if (entry.endpoint != endpoint)
          CompanionHostView(
            id: entry.id, name: entry.name, endpoint: entry.endpoint,
            acceleratorSummary: '待验证', latencyMs: -1,
          ),
    ];
  }

  @override
  void cancelCompanionScan() {
    ++_companionScanId;
    _nearbyCompanion.cancel();
    _loopbackProbe?.cancel();
    _loopbackProbe = null;
  }

  Future<CompanionHealthStatus?> _checkLocalService(Uri endpoint) async {
    final token = _loopbackProbe = TranslationCancelToken();
    try {
      final client = CompanionTranslationClient(baseUri: endpoint, httpClient: _http!);
      return await client.fetchHealth(cancelToken: token)
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      return null;
    } finally {
      token.cancel();
      if (identical(_loopbackProbe, token)) _loopbackProbe = null;
    }
  }

  @override
  Future<List<CompanionHostView>> scanCompanionHosts() async {
    if (_disposed || _backgrounded || _screenLocked) return const [];
    cancelCompanionScan();
    final ticket = _companionScanId;
    bool current() => !_disposed && ticket == _companionScanId;
    _ensureHttpAndRegistry();
    final saved = await secrets.readCompanionCredentials();
    if (!current()) return const [];

    final candidates = <String, CompanionHostView>{};
    void add(Uri? uri, {String? name, bool configured = false, CompanionHealthStatus? local}) {
      if (uri == null || !_validCompanionEndpoint(uri)) return;
      final endpoint = uri.toString();
      if (candidates.length >= 48 || candidates.containsKey(endpoint)) return;
      final summary = configured ? '已配置 · 待检查'
          : local == null ? '待验证' : '本机服务 · 待配对';
      candidates[endpoint] = CompanionHostView(
        id: endpoint,
        name: name ?? uri.authority,
        endpoint: endpoint,
        acceleratorSummary: name == null ? summary : '${uri.authority} · $summary',
        latencyMs: local?.latencyMs ?? -1,
        configured: configured,
      );
    }

    if (saved != null && saved.token.trim().isNotEmpty) {
      add(Uri.tryParse(saved.host), configured: true);
    }
    // Only the local process at our fixed loopback endpoint receives a
    // health request. Never send credentials to discovery results.
    final loopback = Uri.parse('http://127.0.0.1:18765');
    final health = candidates.containsKey(loopback.toString())
        ? Future<CompanionHealthStatus?>.value()
        : _checkLocalService(loopback);
    final directory = this.directory;
    if (directory != null) {
      final found = await _nearbyCompanion.find(directory, LocalService.companion);
      if (!current()) return const [];
      for (final candidate in found) {
        if (candidate.origin.scheme == 'https') add(candidate.origin, name: candidate.name);
      }
    } else if (discoverCompanionUris != null) {
      try {
        final found = await discoverCompanionUris!().timeout(const Duration(seconds: 3));
        if (!current()) return const [];
        for (final uri in found) {
          if (uri.scheme == 'https') add(uri);
        }
      } catch (_) {
        // Manual pairing and the user's saved host remain available.
      }
    }
    final local = await health;
    if (!current()) return const [];
    if (local != null && local.ok) add(loopback, local: local);
    _companionConnectedHost = null;
    _companionHosts = List.unmodifiable(candidates.values);
    _emit();
    return _companionHosts;
  }

  @override
  void cancelCompanionConnection() {
    _connectionProbe?.cancel();
    _connectionProbe = null;
  }

  @override
  Future<String> handshakeCompanion(String endpoint, String pairingCode) async {
    final code = pairingCode.trim();
    if (!RegExp(r'^(?:[0-9]{6}|qr1_[A-Za-z0-9_-]{32}|token:[!-~]{4,512})$').hasMatch(code)) {
      return '请填写主机显示的 6 位配对码。旧版主机长期凭据需加 token: 前缀。';
    }
    return (await _verifyCompanion(endpoint, code: code)).message;
  }

  @override
  Future<({bool ok, String message})> connectCompanionHost(CompanionHostView host) =>
      _verifyCompanion(host.endpoint);

  Future<({bool ok, String message})> _verifyCompanion(
    String endpoint, {String? code}
  ) async {
    const cancelled = (ok: false, message: '连接已取消');
    if (_disposed || _backgrounded || _screenLocked) return cancelled;
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null || !_validCompanionEndpoint(uri)) {
      return (ok: false, message: '请输入 HTTPS 主机地址，仅本机回环地址支持 HTTP');
    }
    cancelCompanionScan();
    cancelCompanionConnection();
    final probe = _connectionProbe = TranslationCancelToken();
    bool current() => !_disposed && identical(_connectionProbe, probe);
    final address = uri.toString();
    try {
      final existing = await _runConfigTxn(() => secrets.readCompanionCredentials());
      if (!current()) return cancelled;
      final sameHost = existing?.host == address;
      // Never save a PIN/QR grant or send it as an Authorization header.
      // Legacy hosts require explicit opt-in instead of an automatic fallback.
      _ensureHttpAndRegistry();
      final fingerprint = sameHost ? existing!.tlsFingerprint : '';
      final String credential;
      if (code == null) {
        credential = sameHost ? existing!.token : '';
      } else if (code.startsWith('token:')) {
        credential = code.substring(6);
      } else {
        try {
          credential = await CompanionTranslationClient(
            baseUri: uri, tlsFingerprint: fingerprint,
            httpClient: _companionTransport(fingerprint),
          ).exchangePairingCode(code, cancelToken: probe);
        } on TranslationError catch (error) {
          if (!current()) return cancelled;
          return (ok: false, message: error.message);
        }
      }
      if (!current()) return cancelled;
      if (credential.trim().isEmpty) {
        return (ok: false, message: '尚未配对，请输入主机提供的配对码');
      }
      final client = CompanionTranslationClient(
        baseUri: uri,
        pairingToken: credential,
        tlsFingerprint: fingerprint,
        httpClient: _companionTransport(fingerprint),
      );
      final result = await client.checkConnection(cancelToken: probe);
      if (!current()) return cancelled;
      if (!result.ok) {
        if (sameHost) {
          _companionConnectedHost = null;
          _companionHosts = [
            for (final entry in _companionHosts)
              if (entry.endpoint == address)
                CompanionHostView(
                  id: entry.id, name: uri.authority, endpoint: address,
                  acceleratorSummary: '已保存 · 检查失败', latencyMs: -1, configured: true,
                )
              else
                entry,
          ];
          _emit();
        }
        return (ok: false, message: '连接失败：${result.message}');
      }
      // Serialize the commit with preference reads. A cancelled probe waiting
      // in the queue must never replace a newer host's credentials.
      final saved = await _runConfigTxn(() async {
        if (!current()) return false;
        if (code != null) {
          await secrets.writeCompanionCredentials(
            host: address, token: credential, tlsFingerprint: fingerprint,
          );
        }
        if (_disposed) return false;
        _markCompanionConfigured(uri, result.latencyMs);
        _emit();
        return true;
      });
      if (!saved) return cancelled;
      if (_prefs.enabled && _prefs.mode == TranslationMode.companion) {
        await _rebuildProvidersAndBind(
          decoder: _attachedDecoder,
          room: _attachedRoom,
        );
      }
      return (
        ok: true,
        message: '已验证 ${uri.authority} · 延迟 ${result.latencyMs} ms · ${result.availableModels.length} 个远端模型',
      );
    } finally {
      if (current()) _connectionProbe = null;
    }
  }

  @override
  Future<void> performOfflineModelAction(OfflineModelItem item) async {
    final id = item.id;
    if (_disposed || flavor != TranslationBuildFlavor.pureLiveAi) return;
    final model = _catalog.where((m) => m.modelId == id).firstOrNull;
    if (model == null || !_published(model) ||
        !_hasWorker(id)) return;

    final phase = _modelPhases[id] ?? OfflineModelPhase.notInstalled;
    if (item.phase != phase) return;
    final active = _transfers[id];
    if (active != null) {
      if (phase == OfflineModelPhase.downloading ||
          phase == OfflineModelPhase.waitingForResource) {
        _installQueue.cancel(active);
      }
      return;
    }
    if (phase != OfflineModelPhase.paused && phase != OfflineModelPhase.failed &&
        phase != OfflineModelPhase.notInstalled) return;
    if (_clearingModels || !_modelChanges.add(id)) return;
    _changedModel(id);
    void update(int bytes, OfflineModelPhase phase) {
      if (_disposed) return;
      _partialSizes[id] = bytes;
      _modelPhases[id] = phase;
      _emit();
    }
    final transfer = OfflineModelTransfer(
      onProgress: (n) => update(n, OfflineModelPhase.downloading),
      onVerify: (n) => update(n, OfflineModelPhase.verifying),
    );
    _transfers[id] = transfer;
    _modelFailures.remove(id);
    update(_partialSizes[id] ?? 0, OfflineModelPhase.waitingForResource);
    try {
      if (!await _installQueue.acquire(transfer) || _disposed || transfer.paused) return;
      await _ensureHardwareProbed();
      if (_disposed || transfer.paused) return;
      if (!hardwareAdmitted) {
        _modelFailures[id] = offlineAdmissionNote ?? '设备暂不支持本机推理';
        return;
      }
      final root = _offlineModelRoot();
      await root.create(recursive: true);
      if (!await _plainDirectory(root)) throw const FormatException('Invalid model root');
      final dir = _modelDir(id);
      await dir.create(recursive: true);
      if (!await _plainDirectory(dir)) throw const FormatException('Invalid model directory');
      final existing = await _verifiedSize(dir, model);
      if (_disposed) return;
      if (existing > 0) {
        _partialSizes.remove(id);
        _modelDiskBytes[id] = existing.toDouble();
        _modelPhases[id] = OfflineModelPhase.ready;
        return;
      }
      _modelDiskBytes.remove(id);
      final resumable = await _resumableBytes(model);
      final free = await modelVolumeFreeBytes(dir);
      if (_disposed || transfer.paused) return;
      if (free == null || free < 0) {
        _modelFailures[id] = '未能检查可用空间，请稍后重试';
        return;
      }
      if (free < modelStagingBytes(model.downloadBytes, resumable)) {
        _modelFailures[id] = '可用空间不足，请清理后重试';
        return;
      }
      update(resumable, OfflineModelPhase.downloading);
      final installer = installOfflineModel;
      final release = _releases[id];
      final ok = installer != null
          ? await installer(item, dir)
          : release != null
              ? await OfflineModelBundle(dir, release).install(transfer,
                  trial: (files) async {
                    if (_disposed || transfer.paused) throw _stopped;
                    update(model.downloadBytes, OfflineModelPhase.loadingTest);
                    await _withThermalProbe(() async {
                      if (transfer.paused) throw _stopped;
                      if (_speechModels.contains(id)) {
                        await _speechEngine().trial(files);
                      } else {
                        await _textEngine().trial(files);
                      }
                    });
                  },
                )
              : await installOfflineModelFromManifest(item, dir,
                  manifest: model, transfer: transfer);
      if (_disposed) return;
      // The built-in transfer checked the file before its atomic rename.
      // External installers must pass a separate disk check.
      if (!ok || (installer != null && await _verifiedSize(dir, model) == 0)) {
        if (_modelPhases[id] == OfflineModelPhase.verifying) {
          _modelFailures[id] = '校验失败，请重新下载';
        }
        return;
      }
      _partialSizes.remove(id);
      _modelDiskBytes[id] = model.downloadBytes.toDouble();
      _modelPhases[id] = OfflineModelPhase.ready;
    } catch (error) {
      if (error is TranslationError) {
        _modelFailures[id] = error.message;
      } else if (_modelPhases[id] == OfflineModelPhase.loadingTest) {
        _modelFailures[id] = '加载自检失败，请重试';
      }
    } finally {
      try {
        if (!_disposed && _modelPhases[id] != OfflineModelPhase.ready) {
          // The network callback is throttled. A rejected file may already
          // have been removed, or a paused stream may have flushed more.
          var bytes = _partialSizes[id] ?? 0;
          try {
            bytes = await _resumableBytes(model);
          } on FileSystemException {
            _modelFailures[id] = '未能读取模型文件，请重试';
          }
          if (bytes > 0) {
            _partialSizes[id] = bytes;
          } else {
            _partialSizes.remove(id);
          }
          _modelPhases[id] = !transfer.paused || _modelFailures.containsKey(id)
              ? OfflineModelPhase.failed
              : bytes > 0 ? OfflineModelPhase.paused : OfflineModelPhase.notInstalled;
        }
      } finally {
        _installQueue.release(transfer);
        _transfers.remove(id);
        _afterModelChange(id);
      }
    }
  }

  @override
  Future<void> deleteOfflineModel(OfflineModelItem item) async {
    final id = item.id;
    if (_disposed || _clearingModels || flavor != TranslationBuildFlavor.pureLiveAi ||
        !_modelName.hasMatch(id) || item.phase != OfflineModelPhase.ready ||
        !offlineModels.any((m) => m.id == id && !m.inActiveUse && m.phase == item.phase) ||
        !_modelChanges.add(id)) return;
    _changedModel(id);
    try {
      if (!_speechModels.contains(id)) await _localText?.stop();
      if (_disposed || !await _plainDirectory(_offlineModelRoot())) return;
      final dir = _modelDir(id);
      if (await _plainDirectory(dir)) {
        if (_disposed || offlineModels.any((m) => m.id == id && m.inActiveUse)) return;
        await dir.delete(recursive: true);
      }
      _partialSizes.remove(id);
      _modelPhases.remove(id);
      _modelDiskBytes.remove(id);
      _modelFailures.remove(id);
    } on FileSystemException {
      _modelFailures[id] = '删除失败，请检查文件是否正在使用';
    } finally {
      _afterModelChange(id);
    }
  }

  @override
  Future<void> clearOfflineCache() async {
    if (_disposed || _clearingModels || flavor != TranslationBuildFlavor.pureLiveAi) return;
    _clearingModels = true;
    final protected = _modelChanges.toSet();
    var incomplete = false;
    try {
      // The first inventory may still be hashing installed weights. Reuse it
      // and read only staging sizes below instead of hashing all models again.
      await _modelInventory;
      if (_disposed) return;
      final root = _offlineModelRoot();
      final type = await FileSystemEntity.type(root.path, followLinks: false);
      if (type != FileSystemEntityType.directory && type != FileSystemEntityType.notFound) {
        throw const OfflineCacheCleanupIncomplete();
      }
      for (final model in _catalog) {
        final id = model.modelId;
        if (_disposed) return;
        if (!_modelName.hasMatch(id) || protected.contains(id)) continue;
        final dir = _modelDir(id);
        try {
          if (await _plainDirectory(dir)) {
            await OfflineModelBundle.clearPartials(dir);
            for (final name in ['$id.onnx.partial', 'manifest.json.partial']) {
              final file = File.fromUri(dir.uri.resolve(name));
              if (await FileSystemEntity.type(file.path, followLinks: false) ==
                  FileSystemEntityType.file) await file.delete();
            }
          }
        } on FileSystemException {
          incomplete = true;
        }
        try {
          final remaining = await _resumableBytes(model);
          _changedModel(id);
          if (remaining > 0) {
            _partialSizes[id] = remaining;
            incomplete = true;
          } else {
            _partialSizes.remove(id);
            if (_modelPhases[id] == OfflineModelPhase.paused ||
                _modelPhases[id] == OfflineModelPhase.failed) {
              _modelPhases.remove(id);
              _modelFailures.remove(id);
            }
          }
        } on FileSystemException {
          incomplete = true;
        }
      }
      if (incomplete) throw const OfflineCacheCleanupIncomplete();
    } on FileSystemException {
      throw const OfflineCacheCleanupIncomplete();
    } finally {
      _clearingModels = false;
      _emit();
    }
  }

  (Directory dir, String baseName, File mediaFile) _resolveRecordingFile(
    CapturedFile file,
  ) {
    final fallbackDir =
        recordingDirectory ??
        (dataDirectory != null
            ? Directory(
                '${dataDirectory!.path}${Platform.pathSeparator}recordings',
              )
            : Directory.systemTemp);
    File mediaFile = File(
      '${fallbackDir.path}${Platform.pathSeparator}${file.id}',
    );
    try {
      final resolved = resolveRecordingFile?.call(file);
      if (resolved != null) {
        mediaFile = resolved;
      }
    } catch (_) {}
    final dir = mediaFile.parent;
    final rawName = mediaFile.uri.pathSegments.isEmpty
        ? file.id
        : mediaFile.uri.pathSegments.last;
    final dot = rawName.lastIndexOf('.');
    final baseName = dot > 0 ? rawName.substring(0, dot) : rawName;
    return (dir, baseName, mediaFile);
  }

  Set<SubtitleExportVariant> _variantsFromOptions(
    RecordingSubtitleExportOptions options,
  ) => {
    if (options.exportBilingual) SubtitleExportVariant.bilingual,
    if (options.exportTargetOnly) SubtitleExportVariant.targetOnly,
    if (options.exportOriginalOnly) SubtitleExportVariant.sourceOnly,
  };

  /// P1-3: Require explicit `finalized == true`, `hasValidRemuxMapping == true`,
  /// and non-empty `attemptId`; never promote incomplete metadata to valid!
  Future<RecordingTimelineSnapshot?> _loadRecordingTimeline(
    Directory dir,
    String baseName,
    File mediaFile,
    File log,
  ) async {
    final file = File(
      '${dir.path}${Platform.pathSeparator}$baseName.timeline.json',
    );
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file ||
          await file.length() > 4 * 1024 * 1024 ||
          await FileSystemEntity.type(log.path, followLinks: false) != FileSystemEntityType.file) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Json) return null;
      if (decoded['format'] == 'astra-flv-text-1' &&
          !await matchesRecordedText(mediaFile, log, decoded)) return null;
      if (decoded['finalized'] != true || decoded['version'] != 1 ||
          decoded['hasValidRemuxMapping'] != true) {
        return null;
      }
      final recId = decoded['recordingId'];
      final attemptId = decoded['attemptId'];
      final segmentsRaw = decoded['segments'];
      final finalDurationUs = decoded['finalDurationUs'];
      if (recId is! String ||
          recId.isEmpty ||
          attemptId is! String ||
          attemptId.isEmpty ||
          segmentsRaw is! List ||
          segmentsRaw.isEmpty ||
          finalDurationUs is! int ||
          finalDurationUs <= 0) {
        return null;
      }
      final segments = <RecordingSegmentSlice>[];
      for (final s in segmentsRaw) {
        if (s is! Json) return null;
        final idx = s['segmentIndex'];
        final start = s['startUs'];
        final dur = s['durationUs'];
        final included = s['included'];
        if (idx is! int || start is! int || dur is! int || included is! bool) {
          return null;
        }
        segments.add(
          RecordingSegmentSlice(
            segmentIndex: idx,
            startUs: RecordTimeUs(start),
            durationUs: dur,
            included: included,
          ),
        );
      }
      return RecordingTimelineSnapshot.finalized(
        recordingId: recId,
        attemptId: attemptId,
        segments: segments,
        hasValidRemuxMapping: true,
        finalDurationUs: finalDurationUs,
        sourceLanguage: decoded['sourceLanguage'] as String? ?? 'auto',
        targetLanguage: decoded['targetLanguage'] as String? ?? '',
        version: 1,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> startRecordingSubtitleJob(
    CapturedFile file,
    RecordingSubtitleExportOptions options,
  ) async {
    if (_disposed) return;

    final existing = _recordingJobs[file.id];
    if (existing != null && !_isTerminalRecordingPhase(existing.phase)) {
      return;
    }
    // P0-1: Claim synchronous per-recording submission lock BEFORE any await so
    // concurrent submissions for the same file.id cannot overwrite frozen snapshots!
    if (!_submittingRecordingIds.add(file.id)) {
      return;
    }
    try {
      final variants = _variantsFromOptions(options);
      if (variants.isEmpty) {
        _recordingJobSpecs.remove(file.id);
        _recordingJobs[file.id] = RecordingSubtitleJobState(
          jobId: 'srt-${file.id}-${DateTime.now().microsecondsSinceEpoch}',
          recordingId: file.id,
          phase: RecordingSubtitlePhase.failed,
          errorMessage: '未选择任何字幕输出格式',
        );
        _updateRecordingJobsActiveFlag();
        _emit();
        return;
      }

      final (dir, baseName, mediaFile) = _resolveRecordingFile(file);
      // P0-1: Freeze immutable mode AND resolved credential snapshot at submission time
      // (never re-read mutable secrets or Companion credentials when queued/retried jobs run!).
      final submitMode = _prefs.mode;
      // Freeze only local terms for this recording, never those of a different
      // live room that happens to own the player when the queue drains.
      final streamer = _attachedRoom?.id.key == file.roomKey ? _attachedRoom?.name : null;
      final localTerms = submitMode == TranslationMode.localOffline &&
              !options.logOnly && (options.exportBilingual || options.exportTargetOnly)
          ? List<GlossaryEntry>.unmodifiable(_prefs.glossary.where((g) =>
              g.targetLanguage.toLowerCase() == options.targetLanguage.toLowerCase() &&
              (switch (g.scope) {
                GlossaryScope.global => true,
                GlossaryScope.room => g.roomKey == file.roomKey,
                GlossaryScope.streamer => streamer != null && g.streamerKey == streamer,
              })))
          : const <GlossaryEntry>[];
      final targetOnTop = _prefs.targetOnTop;
      final submitCloudConfig = _cloudConfig;
      final submitCompanionEndpoint = _companionEndpoint.trim();
      _AtomicCloudBundle? frozenCloudBundle;
      ({String host, String token, String tlsFingerprint})?
      frozenCompanionCreds;
      if (!options.logOnly && submitMode == TranslationMode.cloudByok) {
        frozenCloudBundle = await _runConfigTxn(
          () => _readAtomicCloudBundleForConfigLocked(submitCloudConfig),
        );
      } else if (!options.logOnly && submitMode == TranslationMode.companion) {
        final rawComp = await secrets.readCompanionCredentials();
        if (rawComp != null &&
            rawComp.host.trim().isNotEmpty &&
            rawComp.token.trim().isNotEmpty &&
            (submitCompanionEndpoint.isEmpty ||
                rawComp.host.trim() == submitCompanionEndpoint)) {
          frozenCompanionCreds = (
            host: rawComp.host.trim(),
            token: rawComp.token.trim(),
            tlsFingerprint: rawComp.tlsFingerprint,
          );
        }
      }
      if (_disposed) return;
      final latestExisting = _recordingJobs[file.id];
      if (latestExisting != null &&
          !_isTerminalRecordingPhase(latestExisting.phase)) {
        return;
      }

      final jobId = 'srt-${file.id}-${DateTime.now().microsecondsSinceEpoch}';
      _recordingJobSpecs[file.id] = _RecordingJobSpec(
        jobId: jobId,
        file: file,
        options: options,
        directory: dir,
        baseName: baseName,
        mediaFile: mediaFile,
        mode: submitMode,
        localTerms: localTerms,
        targetOnTop: targetOnTop,
        budget: _sharedBudgetGuard.recordingJob(limitCents: options.jobBudgetCents),
        cloudConfig: submitCloudConfig,
        frozenCloudBundle: frozenCloudBundle,
        frozenCompanionCreds: frozenCompanionCreds,
      );
      _recordingJobs[file.id] = RecordingSubtitleJobState(
        jobId: jobId,
        recordingId: file.id,
        phase: RecordingSubtitlePhase.queued,
      );
      if (!_recordingQueue.contains(file.id)) {
        _recordingQueue.add(file.id);
      }
      _ensureRecordingRuntimeInitialized();
      _syncRecordingPreemption();
      _updateRecordingJobsActiveFlag();
      _emit();
      _drainRecordingQueue();
    } finally {
      _submittingRecordingIds.remove(file.id);
    }
  }

  void _drainRecordingQueue() {
    if (_disposed || !_recordingRuntimeInitialized) return;
    if (_runningRecordingId != null) return;
    if (_arbiter!.hasActiveRecording) return;

    while (_recordingQueue.isNotEmpty) {
      final nextId = _recordingQueue.removeAt(0);
      final spec = _recordingJobSpecs[nextId];
      final current = _recordingJobs[nextId];
      if (spec == null || current == null) continue;
      if (current.jobId != spec.jobId) continue;
      if (current.phase == RecordingSubtitlePhase.cancelled ||
          current.phase == RecordingSubtitlePhase.paused ||
          current.phase == RecordingSubtitlePhase.completed) {
        continue;
      }
      _runningRecordingId = nextId;
      _runningRecordingJobId = spec.jobId;
      unawaited(_executeRecordingJob(spec));
      return;
    }
  }

  // The exporter owns the full, durable transcript. Cards only need a clock
  // and count, including while paused or waiting for an automatic retry.
  RecordingSubtitleJobState _recordingSummary(RecordingSubtitleJobState state) {
    final cp = state.checkpoint;
    if (cp == null || cp.completedCues.isEmpty) return state;
    return state.copyWith(checkpoint: RecordingSubtitleCheckpoint(
      recordingId: cp.recordingId,
      completedUpToUs: cp.completedUpToUs,
      completedCueCount: cp.completedCueCount,
      lastSegmentIndex: cp.lastSegmentIndex,
      engineId: cp.engineId,
      sourceLanguage: cp.sourceLanguage,
      targetLanguage: cp.targetLanguage,
      mediaRevision: cp.mediaRevision,
      configFingerprint: cp.configFingerprint,
      savedAtMs: cp.savedAtMs,
    ));
  }

  bool _isAuthoritativeRunningJob(_RecordingJobSpec spec) {
    if (_disposed) return false;
    final current = _recordingJobs[spec.file.id];
    if (current == null || current.jobId != spec.jobId) return false;
    if (current.phase == RecordingSubtitlePhase.cancelled ||
        current.phase == RecordingSubtitlePhase.paused) {
      return false;
    }
    return true;
  }

  Future<void> _executeRecordingJob(_RecordingJobSpec spec) async {
    final recordingId = spec.file.id;
    final variants = _variantsFromOptions(spec.options);
    try {
      if (!_isAuthoritativeRunningJob(spec)) return;
      final media = await spec.mediaFile.stat();
      if (!_isAuthoritativeRunningJob(spec)) return;
      if (media.type != FileSystemEntityType.file ||
          (spec.file.modified != null &&
              (spec.file.modified!.millisecondsSinceEpoch != media.modified.millisecondsSinceEpoch ||
               spec.file.size != media.size))) {
        throw StateError('录播成片已移动或更新，请重新选择文件');
      }
      RecordingTimelineSnapshot? timelineSnapshot;
      File? captionLogFile;
      if (spec.options.preferFastLogReuse || spec.options.logOnly) {
        final candidateLog = File(
          '${spec.directory.path}${Platform.pathSeparator}${spec.baseName}.captions.jsonl',
        );
        timelineSnapshot = await _loadRecordingTimeline(
          spec.directory, spec.baseName, spec.mediaFile, candidateLog,
        );
        if (timelineSnapshot != null && await candidateLog.exists()) {
          captionLogFile = candidateLog;
        }
      }

      if (!_isAuthoritativeRunningJob(spec)) return;
      final result = await _recordingSubtitleExporter!.export(
        isCancelled: () => !_isAuthoritativeRunningJob(spec),
        preferFastLogReuse: spec.options.preferFastLogReuse,
        logOnly: spec.options.logOnly,
        engineId: spec.engineId,
        jobId: spec.jobId,
        recordingId: recordingId,
        directory: spec.directory,
        baseName: spec.baseName,
        mediaFile: spec.mediaFile,
        variants: variants,
        sourceLanguage: spec.options.sourceLanguage,
        targetLanguage: spec.options.targetLanguage,
        targetOnTop: spec.targetOnTop,
        timelineSnapshot: timelineSnapshot,
        captionLogFile: captionLogFile,
        onState: (next) {
          if (!_isAuthoritativeRunningJob(spec)) return;
          _recordingJobs[recordingId] = _recordingSummary(next);
          _updateRecordingJobsActiveFlag();
          _emit();
        },
        postProcessor:
            ({
              required File mediaFile,
              required RecordingSubtitleCheckpoint? resumeFrom,
              required bool Function() isInterrupted,
              required void Function(void Function() cancelSession)
              registerCancel,
              required Future<void> Function(
                RecordingSubtitleCheckpoint checkpoint,
                double progress, {
                List<RecordingSubtitleCue> completedCues,
              })
              onCheckpoint,
            }) async {
              var cancelled = false;
              bool stopped() =>
                  cancelled || isInterrupted() || !_isAuthoritativeRunningJob(spec);
              void register(void Function() cancel) {
                void combined() {
                  cancelled = true;
                  cancel();
                }
                _recordingCancelHooks[spec.jobId] = combined;
                registerCancel(combined);
              }
              // Keep the hook only for inference. A later export/rename must
              // not be paused as if it still owned a model.
              register(() {});
              try {
                if (spec.mode == TranslationMode.localOffline) {
                  await _watchTemperature();
                  if (_thermalMonitor?.hot == true) _pauseHotRecording();
                }
                if (stopped()) return const <RecordingSubtitleCue>[];
                final process = recordingPostProcessor;
                if (process != null) {
                  return await process(
                    mediaFile: mediaFile,
                    resumeFrom: resumeFrom,
                    isInterrupted: stopped,
                    registerCancel: register,
                    onCheckpoint: onCheckpoint,
                  );
                }
                return await _defaultRecordingPostProcess(
                  spec: spec,
                  mediaFile: mediaFile,
                  resumeFrom: resumeFrom,
                  isInterrupted: stopped,
                  registerCancel: register,
                  onCheckpoint: onCheckpoint,
                );
              } finally {
                _recordingCancelHooks.remove(spec.jobId);
              }
            },
      );
      if (_isAuthoritativeRunningJob(spec)) {
        _recordingJobs[recordingId] = _recordingSummary(result);
        if (result.phase == RecordingSubtitlePhase.completed) {
          _recordingJobSpecs.remove(recordingId);
        }
        if ((result.phase == RecordingSubtitlePhase.preempted ||
                result.phase == RecordingSubtitlePhase.queued) &&
            !_recordingQueue.contains(recordingId)) {
          _recordingQueue.insert(0, recordingId);
        }
        _updateRecordingJobsActiveFlag();
        _emit();
      }
    } catch (error) {
      if (_isAuthoritativeRunningJob(spec)) {
        _recordingJobs[recordingId] = _recordingJobs[recordingId]!.copyWith(
          phase: RecordingSubtitlePhase.failed,
          errorMessage: error.toString(),
        );
        _emit();
      }
    } finally {
      _recordingCancelHooks.remove(spec.jobId);
      if (_runningRecordingJobId == spec.jobId) {
        _runningRecordingId = null;
        _runningRecordingJobId = null;
      }
      _stopIdleThermalMonitor();
      if (!_disposed) _updateRecordingJobsActiveFlag();
      if (!_disposed && !_arbiter!.hasActiveRecording) {
        _drainRecordingQueue();
      }
    }
  }

  /// P0-1: Builds providers strictly from the immutable credential bundle frozen
  /// inside [_RecordingJobSpec] at submission time (ZERO mutable secret reads!).
  ({TextTranslator? text, SpeechProvider? speech})
  _buildProvidersFromFrozenSpec(_RecordingJobSpec spec) {
    _ensureHttpAndRegistry();
    TextTranslator? text;
    SpeechProvider? speech;

    if (spec.mode == TranslationMode.cloudByok) {
      final bundle = spec.frozenCloudBundle;
      if (bundle == null) return (text: null, speech: null);
      final snap = bundle.config;
      final textBaseUri =
          bundle.textEndpoint != null && bundle.textEndpoint!.isNotEmpty
          ? Uri.tryParse(bundle.textEndpoint!)
          : null;
      if (snap.textProviderId == _providerKeyDeepL) {
        text = DeepLTextTranslator(
          apiKey: bundle.textApiKey,
          customBaseUri: textBaseUri,
          httpClient: _http!,
        );
      } else {
        text = OpenAiCompatibleTextTranslator(
          id: snap.textProviderId,
          displayName: 'OpenAI 兼容',
          baseUri: textBaseUri ?? Uri.parse('https://api.openai.com/v1'),
          model: snap.textModel,
          apiKey: bundle.textApiKey,
          httpClient: _http!,
        );
      }
      if (snap.speechProviderId != _providerKeyNone &&
          snap.speechProviderId != _providerKeyDeepL &&
          bundle.speechApiKey.isNotEmpty) {
        final speechBaseUri =
            bundle.speechEndpoint != null && bundle.speechEndpoint!.isNotEmpty
            ? Uri.tryParse(bundle.speechEndpoint!)
            : null;
        speech = OpenAiCompatibleSpeechProvider(
          id: 'speech_${snap.speechProviderId}',
          baseUri: speechBaseUri ?? Uri.parse('https://api.openai.com/v1'),
          model: snap.speechModel.isEmpty ? 'whisper-1' : snap.speechModel,
          apiKey: bundle.speechApiKey,
          httpClient: _http!,
        );
      }
    } else if (spec.mode == TranslationMode.companion) {
      final creds = spec.frozenCompanionCreds;
      if (creds == null || creds.host.isEmpty || creds.token.isEmpty) {
        return (text: null, speech: null);
      }
      final uri = Uri.tryParse(creds.host);
      if (uri != null) {
        final client = CompanionTranslationClient(
          baseUri: uri,
          pairingToken: creds.token,
          tlsFingerprint: creds.tlsFingerprint,
          httpClient: _companionTransport(creds.tlsFingerprint),
        );
        text = client.asTextTranslator();
        speech = client.asSpeechProvider();
      }
    } else if (spec.mode == TranslationMode.localOffline &&
        flavor == TranslationBuildFlavor.pureLiveAi) {
      text = _registry!.resolveTextTranslator(
        mode: TranslationMode.localOffline,
      );
      speech = _registry!.resolveSpeechProvider(
        mode: TranslationMode.localOffline,
      );
    }
    return (text: text, speech: speech);
  }

  /// P1-1 & P1-2: Real production recording post-processing pipeline with:
  /// - Strict FFmpeg exit-code checking and speech error/timeout failure propagation (P1-1)
  /// - Incremental translation + validated media-time checkpoint persistence during recognition (P1-2)
  Future<List<RecordingSubtitleCue>> _defaultRecordingPostProcess({
    required _RecordingJobSpec spec,
    required File mediaFile,
    required RecordingSubtitleCheckpoint? resumeFrom,
    required bool Function() isInterrupted,
    required void Function(void Function() cancelSession) registerCancel,
    required Future<void> Function(
      RecordingSubtitleCheckpoint checkpoint,
      double progress, {
      List<RecordingSubtitleCue> completedCues,
    })
    onCheckpoint,
  }) async {
    // P0-1: Evaluate capabilities & build providers strictly from the immutable
    // credential snapshot frozen at submission time (never mutable secrets/prefs!).
    if (spec.mode == TranslationMode.localOffline) {
      await _prepareLocalSpeech();
      if (isInterrupted() || _disposed) return const [];
    }
    if (!_supportsRecordingSrtFor(spec.mode, spec.cloudConfig)) {
      throw StateError('当前引擎组合不支持录播音轨转写');
    }
    final isCloudMode = spec.mode == TranslationMode.cloudByok;
    bool reserve(double estimate) =>
        spec.budget.tryReserve(estimate, dailyBudgetCents: _prefs.dailyBudgetCents);
    StateError budgetStop(String stage) => StateError(_sharedBudgetGuard.storageError
        ? '本机用量记录不可用，录播收费请求已暂停，请检查本机存储后重试'
        : '已达到任务或每日预算上限，已中止录播' + stage);
    if (isCloudMode) refreshTranslationUsage();
    if (isCloudMode && !reserve(0.0)) {
      throw budgetStop('转写');
    }
    final resolved = _buildProvidersFromFrozenSpec(spec);
    final speechProvider = resolved.speech;
    final textTranslator = resolved.text;
    if (speechProvider == null) {
      throw StateError('请先配置支持语音识别的服务商或局域网翻译主机');
    }
    if (isInterrupted()) return const [];

    final cues = <RecordingSubtitleCue>[];
    if (resumeFrom != null && resumeFrom.completedCues.isNotEmpty) {
      for (final raw in resumeFrom.completedCues) {
        final parsed = RecordingSubtitleCue.fromJson(raw);
        if (parsed != null) cues.add(parsed);
      }
    }
    final startOffsetUs = resumeFrom?.completedUpToUs.us ?? 0;

    final epoch = const TranslationEpoch().nextSession();
    final caps = speechProvider.capabilities;
    final plans = [
      for (final mode in const [SpeechMode.chunkedAsr, SpeechMode.streamingAsr])
        if (caps.modes.contains(mode))
          for (final format in caps.formatsForMode(mode))
            if (format == AudioFormat.pcm16kMono || format == AudioFormat.pcm24kMono)
              (mode: mode, format: format),
    ];
    if (plans.isEmpty) throw StateError('当前服务不支持录播转写所需的 PCM 音频格式');
    final plan = plans.first;
    final needsTranslation =
        spec.options.exportBilingual || spec.options.exportTargetOnly;
    if (spec.mode == TranslationMode.localOffline) {
      final languages = offlineLanguages;
      if (!languages.canRecognize(spec.options.sourceLanguage)) {
        throw StateError('已安装的语音模型不支持所选原声语言');
      }
      if (needsTranslation && !languages.canTranslate(
          spec.options.sourceLanguage, spec.options.targetLanguage, fromSpeech: true)) {
        throw StateError('没有可用于这组语言的识别和翻译模型，请调整语言或仅导出原文');
      }
    }
    if (needsTranslation && textTranslator == null) {
      throw StateError('所选格式需要翻译引擎，请配置后重试或仅导出原文');
    }
    final token = TranslationCancelToken();
    registerCancel(token.cancel);
    if (isInterrupted()) return cues;
    final session = await speechProvider.open(
      SpeechRequest(
        epoch: epoch,
        mode: plan.mode,
        format: plan.format,
        sourceLanguage: spec.options.sourceLanguage,
        cancelToken: token,
        targetLanguage: spec.options.targetLanguage,
        model: spec.mode == TranslationMode.cloudByok ? spec.cloudConfig.speechModel : '',
        recording: true,
      ),
    );

    final speechCentsPerMin = speechProvider is CostEstimatingSpeechProvider
        ? speechProvider.estimatedCentsPerMinute
        : 0.6;
    var speechReservedCents = 0.0;

    Process? ffmpegProc;
    RecordingPcmReader? recordingReader;
    final eventCompleter = Completer<void>();
    var cancelled = false;
    void cancelAll() {
      if (!eventCompleter.isCompleted) eventCompleter.complete();
      unawaited(recordingReader?.close());
      try {
        ffmpegProc?.kill(ProcessSignal.sigkill);
      } catch (_) {}
      if (!cancelled) {
        cancelled = true;
        token.cancel();
        session.cancel().ignore();
      }
    }

    registerCancel(cancelAll);
    if (isInterrupted()) {
      cancelAll();
      return cues;
    }

    Object? pipelineError;
    Future<void> cueChain = Future<void>.value();
    var cueIndex = cues.length;
    var cursorUs = startOffsetUs;

    Future<void> handleFinalEvent(SpeechFinal f) async {
      if (isInterrupted() || pipelineError != null) return;
      final sourceText = f.text.trim();
      if (sourceText.isEmpty) return;
      final startUs = f.startUs?.us;
      final endUs = f.endUs?.us;
      if (startUs == null || endUs == null || startUs < startOffsetUs ||
          endUs - startUs < 1000 || (cues.isNotEmpty && startUs < cues.last.startUs.us)) {
        throw StateError('转写服务未提供有效的录播时间轴，请选择支持分段时间戳的引擎');
      }
      String translatedText = '';
      if (needsTranslation && textTranslator != null) {
        // P1-4: Enforce shared cloud budget guard before dispatching recording text MT!
        double textReservedCents = 0.0;
        var textSettled = false;
        if (isCloudMode) {
          final estCents = textTranslator is CostEstimatingTextTranslator
              ? textTranslator.estimateRequestCostCents(
                  inputChars: sourceText.length,
                  itemCount: 1,
                )
              : math.max(0.001, sourceText.length / 1000.0 * 0.15);
          if (!reserve(estCents)) {
            throw budgetStop('翻译');
          }
          textReservedCents = estCents;
        }
        final language = spec.mode == TranslationMode.localOffline
            ? OfflineLanguageMatrix.sourceFor(spec.options.sourceLanguage,
                sourceText, detected: f.detectedLanguage)
            : spec.options.sourceLanguage == 'auto' &&
                    spec.mode == TranslationMode.companion && f.detectedLanguage.isNotEmpty
                ? f.detectedLanguage : spec.options.sourceLanguage;
        final req = TranslationRequest(
          requestId: '${spec.jobId}-cue-${cueIndex++}',
          sourceLanguage: language,
          context: spec.localTerms.isEmpty
              ? const TranslationContext()
              : TranslationContext(glossary: spec.termsFor(language)),
          cancelToken: token,
          epoch: epoch,
          items: [TranslationItem(id: 'cue-$cueIndex', text: sourceText)],
          targetLanguage: spec.options.targetLanguage,
        );
        var gotTranslationResult = false;
        try {
          await for (final ev in textTranslator.translate(req)) {
            if (isInterrupted() || token.isCancelled) return;
            if (ev is TranslationResult && ev.requestId == req.requestId &&
                ev.itemId == req.items.single.id) {
              translatedText = ev.translatedText.trim();
              gotTranslationResult = true;
            } else if (ev is TranslationUsage) {
              if (isCloudMode && !textSettled) {
                textSettled = true;
                spec.budget.settleUsage(
                  costCents: ev.estimatedCostCents > 0
                      ? ev.estimatedCostCents
                      : textReservedCents,
                  isServerConfirmed: ev.isServerConfirmed,
                  reservedCents: textReservedCents,
                );
              }
            } else if (ev is TranslationFailure) {
              throw StateError(ev.error.message);
            }
          }
        } finally {
          if (isCloudMode && !textSettled && textReservedCents > 0) {
            spec.budget.settleUsage(
              costCents: gotTranslationResult ? textReservedCents : 0.0,
              isServerConfirmed: false,
              reservedCents: textReservedCents,
            );
          }
        }
      }
      if (isInterrupted() || token.isCancelled) return;
      if (needsTranslation && translatedText.isEmpty) {
        throw StateError('录播译文为空，已保留上次有效进度');
      }
      cues.add(
        RecordingSubtitleCue(
          startUs: RecordTimeUs(startUs),
          endUs: RecordTimeUs(endUs),
          sourceText: sourceText,
          translatedText: translatedText,
        ),
      );
      // P1-2: Persist checkpoint incrementally during recognition so preemption never loses completed cues!
      final progress = cursorUs > 0
          ? (endUs / math.max(cursorUs, endUs)).clamp(0.05, 0.90)
          : 0.5;
      await onCheckpoint(
        RecordingSubtitleCheckpoint(
          recordingId: spec.file.id,
          completedUpToUs: RecordTimeUs(endUs),
          completedCueCount: cues.length,
          targetLanguage: spec.options.targetLanguage,
        ),
        progress,
        completedCues: cues,
      );
    }

    var pendingCues = 0;
    void failPipeline(Object error) {
      pipelineError ??= error;
      cancelAll();
    }

    final eventSub = session.events.listen(
      (event) {
        if (event is SpeechFinal) {
          if (cancelled || isInterrupted()) return;
          ++pendingCues;
          cueChain = cueChain.then((_) async {
            try {
              await handleFinalEvent(event);
            } catch (error) {
              failPipeline(error);
            } finally {
              --pendingCues;
            }
          });
        } else if (event is SpeechUsage) {
          if (isCloudMode) {
            final billed = event.estimatedCostCents > 0
                ? event.estimatedCostCents
                : (event.billedAudioSeconds > 0
                      ? event.billedAudioSeconds / 60.0 * speechCentsPerMin
                      : event.audioSeconds / 60.0 * speechCentsPerMin);
            final release = math.min(speechReservedCents, billed);
            speechReservedCents = (speechReservedCents - release).clamp(
              0.0,
              double.infinity,
            );
            spec.budget.settleUsage(
              costCents: billed,
              isServerConfirmed: event.isServerConfirmed,
              reservedCents: release,
            );
          }
        } else if (event is SpeechFailure) {
          failPipeline(StateError(event.error.message));
        }
      },
      onError: failPipeline,
      onDone: () {
        if (!eventCompleter.isCompleted) eventCompleter.complete();
      },
    );

    var finished = false;
    var timedOut = false;
    try {
      final startOffset = startOffsetUs > 0
          ? Duration(microseconds: startOffsetUs)
          : null;
      final Stream<List<int>> decoded;
      if (recordingAudioExtractor == null && (Platform.isAndroid || Platform.isIOS)) {
        final reader = RecordingPcmReader();
        recordingReader = reader;
        decoded = reader.read(mediaFile, startOffsetUs, rate: plan.format.sampleRate);
      } else {
        final process = recordingAudioExtractor != null
            ? await recordingAudioExtractor!(mediaFile, startOffset)
            : await Process.start('ffmpeg', [
                '-hide_banner',
                '-loglevel',
                'error',
                '-nostdin',
                '-protocol_whitelist',
                'file,pipe',
                if (startOffset != null) ...[
                  '-ss',
                  (startOffset.inMicroseconds / 1000000.0).toStringAsFixed(3),
                ],
                '-i',
                mediaFile.path,
                '-vn',
                '-ac',
                '1',
                '-ar',
                plan.format.sampleRate.toString(),
                '-f',
                's16le',
                'pipe:1',
              ]);

        ffmpegProc = process;
        unawaited(process.stderr.drain<void>().catchError((Object _) {}));
        decoded = process.stdout;
      }
      if (isInterrupted()) {
        cancelAll();
        return cues;
      }

      var frameSeq = 0;
      final bytesPerSecond = plan.format.bytesPerSecond;
      final chunkBytes = bytesPerSecond ~/ 10; // 100ms chunks
      final buffer = BytesBuilder(copy: false);

      await for (final data in decoded) {
        if (isInterrupted() || pipelineError != null) {
          cancelAll();
          break;
        }
        buffer.add(data);
        while (buffer.length >= chunkBytes && !isInterrupted() && pipelineError == null) {
          // The file decoder can outpace translation by orders of magnitude.
          // Hold off feeding ASR until queued translations reach their checkpoint.
          if (pendingCues >= 4) {
            await cueChain;
            if (isInterrupted() || pipelineError != null) break;
          }
          final all = buffer.takeBytes();
          final frameBytes = Uint8List.sublistView(all, 0, chunkBytes);
          if (all.length > chunkBytes) {
            buffer.add(Uint8List.sublistView(all, chunkBytes));
          }
          const durationUs = 100000;
          if (isCloudMode) {
            final frameEst = durationUs / 60e6 * speechCentsPerMin;
            if (!reserve(frameEst)) {
              pipelineError ??= budgetStop('转写');
              cancelAll();
              break;
            }
            speechReservedCents += frameEst;
          }
          await session.send(
            TimedAudioFrame(
              epoch: epoch,
              sequence: ++frameSeq,
              format: plan.format,
              data: frameBytes,
              mediaStartUs: MediaTimeUs(cursorUs),
              durationUs: durationUs,
            ),
          );
          cursorUs += durationUs;
        }
        if (pipelineError != null) break;
      }
      final leftover = buffer.takeBytes();
      if (!isInterrupted() && pipelineError == null && leftover.length >= 2) {
        final alignedLen = leftover.length - (leftover.length % 2);
        final durationUs = math.max(
          1000,
          (alignedLen * 1000000) ~/ bytesPerSecond,
        );
        if (isCloudMode) {
          final frameEst = durationUs / 60e6 * speechCentsPerMin;
          if (!reserve(frameEst)) {
            pipelineError ??= budgetStop('转写');
            cancelAll();
          } else {
            speechReservedCents += frameEst;
          }
        }
        if (pipelineError == null) {
          await session.send(
            TimedAudioFrame(
              epoch: epoch,
              sequence: ++frameSeq,
              format: plan.format,
              data: Uint8List.sublistView(leftover, 0, alignedLen),
              mediaStartUs: MediaTimeUs(cursorUs),
              durationUs: durationUs,
            ),
          );
          cursorUs += durationUs;
        }
      }

      if (!isInterrupted() && pipelineError == null) {
        // A native read error is thrown by the stream. For an external decoder
        // stdout EOF alone does not establish successful completion.
        final exitCode = await ffmpegProc?.exitCode;
        if (exitCode != null && exitCode != 0) {
          throw StateError('FFmpeg 音轨解码失败 (exitCode=$exitCode)');
        }
        if (frameSeq == 0) throw StateError('录制文件中没有可转写的音频');
        await session.finishInput();
        await eventCompleter.future.timeout(
          Duration(seconds: spec.mode == TranslationMode.companion ? 90 : 15),
          onTimeout: () {
            timedOut = true;
          },
        );
      }
      await cueChain;
      finished = !isInterrupted() && pipelineError == null && !timedOut;
    } finally {
      if (!finished) cancelAll();
      await cueChain;
      await recordingReader?.close();
      if (isCloudMode && speechReservedCents > 0) {
        spec.budget.settleUsage(
          costCents: speechReservedCents,
          isServerConfirmed: false,
          reservedCents: speechReservedCents,
        );
        speechReservedCents = 0.0;
      }
      await eventSub.cancel();
      try {
        ffmpegProc?.kill(ProcessSignal.sigkill);
      } catch (_) {}
    }

    if (isInterrupted()) return cues;
    // P1-1: Propagate speech stream errors and timeouts as job failure (never silent success!).
    if (pipelineError != null) {
      throw pipelineError!;
    }
    if (timedOut) {
      throw TimeoutException('语音识别等待最终结果超时');
    }
    return cues;
  }

  @override
  Future<void> pauseRecordingSubtitleJob(String recordingId) async {
    final cur = _recordingJobs[recordingId];
    if (_disposed || cur == null || cur.phase != RecordingSubtitlePhase.running) return;
    _pauseRecording(recordingId, cur, '');
  }

  void _pauseRecording(String recordingId, RecordingSubtitleJobState cur, String reason) {
    _recordingQueue.remove(recordingId);
    _recordingJobs[recordingId] = cur.copyWith(
      phase: RecordingSubtitlePhase.paused,
      errorMessage: reason,
    );
    _recordingCancelHooks.remove(cur.jobId)?.call();
    _updateRecordingJobsActiveFlag();
    _emit();
  }

  @override
  Future<void> resumeRecordingSubtitleJob(String recordingId) async {
    if (_disposed) return;
    final cur = _recordingJobs[recordingId];
    final prevSpec = _recordingJobSpecs[recordingId];
    if (cur == null || prevSpec == null ||
        cur.phase != RecordingSubtitlePhase.paused) return;
    final newJobId =
        'srt-$recordingId-${DateTime.now().microsecondsSinceEpoch}';
    // P1-3: Transition target job to non-terminal state BEFORE syncing recording preemption
    // so `_syncRecordingPreemption()` never treats the queue as idle and drops `_recorderSub`!
    _recordingJobSpecs[recordingId] = prevSpec.withJobId(newJobId);
    _recordingJobs[recordingId] = RecordingSubtitleJobState(
      jobId: newJobId,
      recordingId: recordingId,
      phase: RecordingSubtitlePhase.resuming,
      progress: cur.progress,
      processedUs: cur.processedUs,
      totalUs: cur.totalUs,
      checkpoint: cur.checkpoint,
      fileResults: cur.fileResults,
    );
    if (!_recordingQueue.contains(recordingId)) {
      _recordingQueue.add(recordingId);
    }
    _ensureRecordingRuntimeInitialized();
    _syncRecordingPreemption();
    _updateRecordingJobsActiveFlag();
    _emit();
    _drainRecordingQueue();
  }

  @override
  Future<void> cancelRecordingSubtitleJob(String recordingId) async {
    final cur = _recordingJobs[recordingId];
    if (_disposed || cur == null || _isTerminalRecordingPhase(cur.phase)) return;
    _recordingQueue.remove(recordingId);
    _recordingJobs[recordingId] = cur.copyWith(
      phase: RecordingSubtitlePhase.cancelled,
    );
    _recordingCancelHooks.remove(cur.jobId)?.call();
    _updateRecordingJobsActiveFlag();
    _emit();
  }

  @override
  Future<void> retryRecordingSubtitleJob(String recordingId) async {
    if (_disposed) return;
    final cur = _recordingJobs[recordingId];
    final prevSpec = _recordingJobSpecs[recordingId];
    if (cur == null || prevSpec == null ||
        !_isTerminalRecordingPhase(cur.phase) || cur.phase == RecordingSubtitlePhase.completed) return;
    final newJobId =
        'srt-$recordingId-${DateTime.now().microsecondsSinceEpoch}';
    // P1-3: Transition target job to non-terminal state BEFORE syncing recording preemption
    // so `_syncRecordingPreemption()` never treats the queue as idle and drops `_recorderSub`!
    _recordingJobSpecs[recordingId] = prevSpec.withJobId(newJobId);
    _recordingJobs[recordingId] = RecordingSubtitleJobState(
      jobId: newJobId,
      recordingId: recordingId,
      phase: RecordingSubtitlePhase.queued,
      checkpoint: cur.checkpoint,
    );
    if (!_recordingQueue.contains(recordingId)) {
      _recordingQueue.add(recordingId);
    }
    _ensureRecordingRuntimeInitialized();
    _syncRecordingPreemption();
    _updateRecordingJobsActiveFlag();
    _emit();
    _drainRecordingQueue();
  }

  @override
  Future<bool> shareRecordingSubtitles(RecordingSubtitleJobState job) async {
    final succeeded = job.fileResults
        .where((f) => f.succeeded && f.outputPath.isNotEmpty)
        .toList();
    if (succeeded.isEmpty) return false;
    final file = File(succeeded.first.outputPath);
    try {
      if (!await file.exists() || exportSubtitleFile == null) return false;
      return await exportSubtitleFile!(file);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> openRecordingSubtitleFolder(
    RecordingSubtitleJobState job,
  ) async {
    final succeeded = job.fileResults
        .where((f) => f.succeeded && f.outputPath.isNotEmpty)
        .toList();
    if (succeeded.isEmpty) return false;
    final dir = File(succeeded.first.outputPath).parent;
    try {
      if (!await dir.exists() || openSubtitleFolder == null) return false;
      return await openSubtitleFolder!(dir);
    } catch (_) {
      return false;
    }
  }

  /// Cancel observers synchronously. Callers that also own the database
  /// must await the outstanding configuration transactions before closing it.
  @override
  Future<void> dispose() {
    if (_disposed) return _configOp;
    _disposed = true;
    _thermalMonitor?.stop();
    unawaited(_localText?.stop());
    unawaited(_localSpeech?.stop());
    cancelCompanionScan();
    cancelCompanionConnection();
    ++_scanGeneration;
    for (final transfer in _transfers.values) {
      _installQueue.cancel(transfer);
    }
    _bindReplay(null, null);
    ++_bindingGen;
    ++_multiViewSyncGen;
    for (final cancel in _recordingCancelHooks.values.toList()) {
      try {
        cancel();
      } catch (_) {}
    }
    _recordingCancelHooks.clear();
    _recordingQueue.clear();
    _recordingJobSpecs.clear();
    _recordingJobs.clear();
    _submittingRecordingIds.clear();
    unawaited(_stateSub?.cancel());
    unawaited(_chatSub?.cancel());
    unawaited(_captionSub?.cancel());
    unawaited(_recorderSub?.cancel());
    if (_recordingRegistered && _arbiter != null) {
      _arbiter!.registerRecordingFinished('client-recorder');
      _recordingRegistered = false;
    }
    final audio = _managedAudioSource;
    _managedAudioSource = null;
    if (audio != null) {
      unawaited(audio.close());
    }
    if (_controller != null) {
      unawaited(_controller!.dispose());
    }
    if (_http case IoTranslationHttpClient client when _injectedHttp == null) {
      client.close(force: true);
    }
    for (final client in _companionTransports.values) {
      client.close(force: true);
    }
    _companionTransports.clear();
    _activeNotifier.dispose();
    _recordingJobsActiveNotifier.dispose();
    _chatRevisionNotifier.dispose();
    unawaited(_changes.close());
    return _configOp;
  }
}

final class _RecordingJobSpec {
  const _RecordingJobSpec({
    required this.jobId,
    required this.file,
    required this.options,
    required this.directory,
    required this.baseName,
    required this.mediaFile,
    required this.targetOnTop,
    required this.localTerms,
    required this.budget,
    required this.mode,
    required this.cloudConfig,
    this.frozenCloudBundle,
    this.frozenCompanionCreds,
  });

  final String jobId;
  final CapturedFile file;
  final RecordingSubtitleExportOptions options;
  final Directory directory;
  final String baseName;
  final File mediaFile;
  final bool targetOnTop;
  final List<GlossaryEntry> localTerms;
  final RecordingTranslationBudget budget;
  Map<String, String> termsFor(String source) => GlossaryResolver.resolve(
    entries: localTerms,
    sourceLanguage: source,
    targetLanguage: options.targetLanguage,
    roomKey: file.roomKey,
    streamerKey: localTerms.where((g) => g.scope == GlossaryScope.streamer)
        .firstOrNull?.streamerKey ?? '',
  );
  final TranslationMode mode;

  // A restart may resume work with the same provider configuration. Never
  // embed credentials, URLs or a transient revision number in a sidecar.
  String get engineId {
    if (options.logOnly) return 'local-recording-text-v1';
    final settings = switch (mode) {
      TranslationMode.cloudByok => [
        cloudConfig.speechProviderId, cloudConfig.speechModel, frozenCloudBundle?.speechEndpoint,
        if (options.exportBilingual || options.exportTargetOnly) ...[
          cloudConfig.textProviderId, cloudConfig.textModel, frozenCloudBundle?.textEndpoint,
        ],
      ],
      TranslationMode.companion => [frozenCompanionCreds?.host, frozenCompanionCreds?.tlsFingerprint],
      TranslationMode.localOffline => [
        'local-v1',
        if (options.exportBilingual || options.exportTargetOnly) ...[
          'marian-pair-v2',
          for (final term in localTerms) term.toJson(),
        ],
        for (final release in OfflineModelRelease.forBuild(
          TranslationBuildFlavor.pureLiveAi,
        ).values) release.model.sha256,
      ],
    };
    return '${mode.name}-${sha256.convert(utf8.encode(jsonEncode(settings)))}';
  }
  final _CloudConfigSnapshot cloudConfig;
  final _AtomicCloudBundle? frozenCloudBundle;
  final ({String host, String token, String tlsFingerprint})?
  frozenCompanionCreds;

  _RecordingJobSpec withJobId(String nextJobId) => _RecordingJobSpec(
    jobId: nextJobId,
    file: file,
    options: options,
    directory: directory,
    baseName: baseName,
    mediaFile: mediaFile,
    targetOnTop: targetOnTop,
    localTerms: localTerms,
    budget: budget,
    mode: mode,
    cloudConfig: cloudConfig,
    frozenCloudBundle: frozenCloudBundle,
    frozenCompanionCreds: frozenCompanionCreds,
  );
}

final class _ArbiterSubtitleResourcePermit implements SubtitleResourcePermit {
  _ArbiterSubtitleResourcePermit(this._arbiter, this._permit);

  final MediaResourceArbiter _arbiter;
  final MediaResourcePermit _permit;

  @override
  bool get isActive => _permit.isActive;

  @override
  void release() => _arbiter.release(_permit);
}

final class _ArbiterSubtitleResourceGate implements SubtitleResourceGate {
  const _ArbiterSubtitleResourceGate(this._arbiter);

  final MediaResourceArbiter _arbiter;

  @override
  bool get hasActiveRecording => _arbiter.hasActiveRecording;

  @override
  SubtitleResourcePermit? acquirePostProcess({
    required String jobId,
    required void Function(String reason) onPreempt,
  }) {
    final permit = _arbiter.acquire(
      kind: MediaResourceKind.recordingSubtitlePostProcess,
      ownerId: jobId,
      onPreempt: onPreempt,
    );
    if (permit == null) return null;
    return _ArbiterSubtitleResourcePermit(_arbiter, permit);
  }
}

/// Probes raw device RAM in bytes without rounding upward or inventing a default 8GB (P1-11).
/// Returns `0` if RAM cannot be verified on this platform (conservative admission).
Future<int> probeDeviceRamBytes() => physicalMemoryBytes();
