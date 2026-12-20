import 'dart:async';

import 'playback_pcm.dart';
import 'recording_pcm.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:astra_adapters/astra_adapters.dart'
    show
        RecordingAudioPostProcessor,
        RecordingSubtitleCue,
        RecordingSubtitleExporter,
        SubtitleResourceGate,
        SubtitleResourcePermit;
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_media/android_decoder.dart' show AndroidDecoder;
import 'package:astra_media/android_playback_audio.dart';
import 'package:astra_media/astra_media.dart' show MpvDecoder;
import 'package:astra_presentation/astra_presentation.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;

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
final class ClientTranslationHost implements TranslationHost {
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
    this.installOfflineModel,
    this.recordingAudioExtractor,
    this.recordingPostProcessor,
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
  final OfflineModelInstallerCallback? installOfflineModel;
  final RecordingAudioExtractor? recordingAudioExtractor;
  final RecordingAudioPostProcessor? recordingPostProcessor;

  final TranslationHttpClient? _injectedHttp;
  final int? _deviceRamGbOverride;
  final bool? _hardwareAdmittedOverride;
  final bool? _isArm64Override;
  final bool? _hardwareDecodeOverride;

  // Separated lazy runtimes (P1-7):
  // 1) Pure HTTP + Registry (zero recorder subscriptions!)
  TranslationHttpClient? _http;
  TranslationProviderRegistry? _registry;

  // 2) Arbiter + Recorder subscription (acquired ONLY while live ON or non-terminal recording jobs exist)
  MediaResourceArbiter? _arbiter;
  StreamSubscription<void>? _recorderSub;

  // 3) Live translation runtime (torn down when OFF)
  TranslationSessionController? _controller;
  StreamSubscription<TranslationRuntimeSnapshot>? _stateSub;
  StreamSubscription<LiveCaptionEntry?>? _captionSub;
  bool _liveRuntimeInitialized = false;
  HardwareAdmissionProbe? _controllerHardwareProfile;

  // 4) Recording subtitle post-processing runtime (independent of live session)
  SubtitleResourceGate? _subtitleResourceGate;
  RecordingSubtitleExporter? _recordingSubtitleExporter;
  bool _recordingRuntimeInitialized = false;
  // P1-4: Single shared budget guard injected into BOTH live controller & recording post-process!
  final TranslationBudgetGuard _sharedBudgetGuard = TranslationBudgetGuard();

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
  String _companionPairingCode = _generateRandomPairingCode();
  DateTime _pairingCodeExpiresAt = DateTime.now().add(
    const Duration(minutes: 10),
  );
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
  bool _backgrounded = false;
  bool _screenLocked = false;
  bool get _suspendPlayer => _playerPaused || (_replayClock?.seeking ?? false);

  void _bindReplay(ReplayProgress? clock, SubtitleTrackSource? subtitles) {
    _videoSubtitles = subtitles;
    unawaited(_replayChanges?.cancel());
    _replayChanges = null;
    _replayClock = clock;
    if (clock == null) return;
    var intent = clock.intent;
    var moving = clock.seeking;
    var speed = clock.speed;
    _replayChanges = clock.changes.listen((_) {
      final controller = _controller;
      if (_disposed || !_prefs.enabled || controller == null ||
          clock.closed || !identical(clock, _replayClock)) return;
      if (clock.seeking) {
        if (!moving) unawaited(controller.onPlaybackPaused(true));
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
        unawaited(controller.onSeek(MediaTimeUs(clock.position * 1000)).then<void>((_) async {
          if (resume && !_disposed && identical(clock, _replayClock) &&
              identical(controller, _controller) && !clock.seeking &&
              !clock.closed && clock.intent == seekIntent) {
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
  final Map<String, ({String roomKey, Decoder? decoder, int gen})>
  _cellInputGens = {};
  int _nextInputGen = 1;
  int? _activeMultiViewLeaseSlot;
  TranslationLease? _activeMultiViewLease;
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  _boundCaptionLease;
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  _activeCaptionBinding;
  int _multiViewSyncGen = 0;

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
  double _tempCacheBytes = 0;

  bool get isRuntimeInitialized =>
      _liveRuntimeInitialized || _recordingRuntimeInitialized;

  bool get isLiveRuntimeInitialized => _liveRuntimeInitialized;

  bool get hasActiveRecorderSubscription => _recorderSub != null;

  RecordingSubtitleExporter get recordingSubtitleExporter {
    _ensureRecordingRuntimeInitialized();
    return _recordingSubtitleExporter!;
  }

  static String _generateRandomPairingCode() {
    final rnd = math.Random.secure();
    final a = (100 + rnd.nextInt(900)).toString();
    final b = (100 + rnd.nextInt(900)).toString();
    return '$a $b';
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

  static bool _detectArm64Sync() {
    final v = Platform.version.toLowerCase();
    return v.contains('arm64') || v.contains('aarch64');
  }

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
    if (_hardwareProbe != null) return Future.value(_hardwareProbe!);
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
      final m = await decoder.metrics();
      final hw = m?.hardware?.trim().toLowerCase() ?? '';
      const rejected = {
        '',
        'no',
        'none',
        'unavailable',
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
    if (_liveRuntimeInitialized) {
      // P1-11: If verified hardware profile upgraded (e.g., decoder hwdec verified),
      // recreate controller so offline admission sees the real profile!
      if (!_sameHardwareProfile(_controllerHardwareProfile, probed)) {
        final oldStateSub = _stateSub;
        final oldCaptionSub = _captionSub;
        final oldCtrl = _controller;
        _stateSub = null;
        _captionSub = null;
        _controller = null;
        unawaited(oldStateSub?.cancel());
        unawaited(oldCaptionSub?.cancel());
        if (oldCtrl != null) unawaited(oldCtrl.dispose());
        _liveRuntimeInitialized = false;
      } else {
        return;
      }
    }
    _liveRuntimeInitialized = true;
    _controllerHardwareProfile = probed;
    _controller = TranslationSessionController(
      initialPreferences: _prefs,
      deviceProfile: DeviceTranslationProfile(
        buildFlavor: flavor,
        totalRamBytes: probed.ramBytes,
        isArm64: probed.isArm64,
        hardwareVideoDecodeVerified: probed.hardwareVideoDecodeVerified,
      ),
      resourceArbiter: _arbiter,
      budgetGuard: _sharedBudgetGuard,
    );
    // Hardware admission may replace the controller while the app is hidden.
    // Apply suspension before any audio endpoint can be connected.
    if (_screenLocked) unawaited(_controller!.onScreenLocked(true));
    if (_backgrounded) unawaited(_controller!.onAppBackgrounded(true));
    if (_isDlnaOrStandalone) {
      unawaited(_controller!.onSpecialPlaybackMode(noSyncAudio: true));
    }
    _stateSub = _controller!.stateStream.listen((_) => _emit());
    _captionSub = _controller!.captionStream.listen((entry) {
      if (entry == null) {
        _activeCaptionBinding = null;
      } else {
        // P1-6: Stamp with the producing input's immutable lease identity captured at bind time!
        _activeCaptionBinding = _boundCaptionLease;
      }
      _emit();
    });
    unawaited(_refreshOfflineModelDiskState());
  }

  Future<void> _teardownLiveRuntimeWhenDisabled() async {
    if (!_liveRuntimeInitialized) return;
    _liveRuntimeInitialized = false;
    _controllerHardwareProfile = null;
    final stateSub = _stateSub;
    final captionSub = _captionSub;
    final ctrl = _controller;
    final audio = _managedAudioSource;
    _stateSub = null;
    _captionSub = null;
    _controller = null;
    _managedAudioSource = null;
    _boundRoomKey = null;
    _boundDecoder = null;
    _boundCaptionLease = null;
    _activeMultiViewLeaseSlot = null;
    _activeMultiViewLease = null;
    _activeCaptionBinding = null;

    await stateSub?.cancel();
    await captionSub?.cancel();
    if (ctrl != null) {
      try {
        await ctrl.updatePreferences(_prefs);
      } catch (_) {}
      try {
        await ctrl.dispose();
      } catch (_) {}
    }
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

  /// P0-2: Unified serialized transaction boundary for ALL cloud config reads & writes!
  Future<T> _runConfigTxn<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _configOp = _configOp.then(
      (_) async {
        try {
          completer.complete(await action());
        } catch (err, st) {
          completer.completeError(err, st);
        }
      },
      onError: (_, _) async {
        try {
          completer.complete(await action());
        } catch (err, st) {
          completer.completeError(err, st);
        }
      },
    );
    return completer.future;
  }

  bool _tryReserveRecordingCloudBudget(double estimatedCents) =>
      _sharedBudgetGuard.tryReserve(
        sessionBudgetCents: 0,
        dailyBudgetCents: _prefs.dailyBudgetCents,
        estimatedCents: estimatedCents,
      );

  void _settleRecordingCloudBudget({
    required double costCents,
    required bool isServerConfirmed,
    double reservedCents = 0.0,
  }) {
    _sharedBudgetGuard.settleUsage(
      costCents: costCents,
      isServerConfirmed: isServerConfirmed,
      reservedCents: reservedCents,
    );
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

      final comp = await secrets.readCompanionCredentials();
      if (comp != null && comp.host.isNotEmpty) {
        _companionEndpoint = comp.host;
        _companionConnectedHost = Uri.tryParse(comp.host)?.host ?? comp.host;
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
          httpClient: _http!,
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
    return _managedAudioSource = PlaybackPcm.forInput(
      relay: input.relay,
      localFile: input.localFile,
      position: () => decoder.translationPosition,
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
  }) => _enqueueBind(() async {
    if (_disposed || !_prefs.enabled) return;
    final gen = expectedGen ?? ++_bindingGen;
    final effectiveDecoder = decoder ?? _attachedDecoder;
    final effectiveRoom = room ?? _attachedRoom;

    await _probeVerifiedDecoderHardwareEvidence(effectiveDecoder);
    final probe = await _ensureHardwareProbed();
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
    _ensureLiveRuntimeInitialized(probed: probe);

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

    await _controller!.configureEndpoints(
      playbackPaused: _suspendPlayer,
      playbackRate: _replayClock?.speed ?? 1.0,
      textTranslator: resolved.text,
      speechProvider: resolved.speech,
      audioSource: audioSource,
      subtitleSource: subSource,
      playerId: effectiveRoom?.id.key ?? _attachedRoomKey ?? 'player',
    );
    if (gen != _bindingGen || _disposed || !_prefs.enabled) return;

    // P1-5 & P1-6: Commit bound room/decoder & immutable producing lease ONLY AFTER configureEndpoints succeeds!
    _boundRoomKey = effectiveRoom?.id.key;
    _boundDecoder = effectiveDecoder;
    final activeLease = lease ?? _activeMultiViewLease;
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
    _emit();
  });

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
  TranslationPreferences get preferences => _prefs;

  @override
  TranslationRuntimeSnapshot get snapshot =>
      _controller?.snapshot ?? const TranslationRuntimeSnapshot();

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
          hardwareAdmitted);

  @override
  TranslationCapabilities get recordingCapabilities {
    final snap = _cloudConfig;
    final textAllowed =
        _prefs.mode != TranslationMode.localOffline ||
        (flavor == TranslationBuildFlavor.pureLiveAi && hardwareAdmitted);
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
  LiveCaptionEntry? get activeCaption => _controller?.activeCaption;

  @override
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  get activeCaptionBinding => _activeCaptionBinding;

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
  String get companionPairingCode {
    if (DateTime.now().isAfter(_pairingCodeExpiresAt)) {
      _companionPairingCode = _generateRandomPairingCode();
      _pairingCodeExpiresAt = DateTime.now().add(const Duration(minutes: 10));
    }
    return _companionPairingCode;
  }

  Directory _offlineModelRoot() {
    final base = dataDirectory ?? Directory.systemTemp;
    return Directory(
      '${base.path}${Platform.pathSeparator}purelive_offline_models',
    );
  }

  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-f]{64}$');

  Future<({bool valid, double totalBytes})> _verifyModelDirOnDisk(
    Directory dir, {
    String? expectedSha256,
  }) async {
    final manifestFile = File(
      '${dir.path}${Platform.pathSeparator}manifest.json',
    );
    if (!await manifestFile.exists()) {
      return (valid: false, totalBytes: 0.0);
    }
    try {
      final decoded = jsonDecode(await manifestFile.readAsString());
      if (decoded is! Map<String, Object?>) {
        return (valid: false, totalBytes: 0.0);
      }
      final files = decoded['files'];
      if (files is! List || files.isEmpty) {
        return (valid: false, totalBytes: 0.0);
      }
      final authExpected = expectedSha256?.trim().toLowerCase() ?? '';
      if (authExpected.isNotEmpty &&
          !_sha256HexPattern.hasMatch(authExpected)) {
        return (valid: false, totalBytes: 0.0);
      }
      var matchedAuthoritativeSha = authExpected.isEmpty;
      int totalBytes = 0;
      for (final entry in files) {
        if (entry is! Map<String, Object?>) {
          return (valid: false, totalBytes: 0.0);
        }
        final name = entry['name'];
        final entrySha = entry['sha256'];
        if (name is! String ||
            name.isEmpty ||
            name.contains('..') ||
            entrySha is! String ||
            !_sha256HexPattern.hasMatch(entrySha.trim().toLowerCase())) {
          return (valid: false, totalBytes: 0.0);
        }
        final normalizedEntrySha = entrySha.trim().toLowerCase();
        final weightFile = File('${dir.path}${Platform.pathSeparator}$name');
        if (!await weightFile.exists()) {
          return (valid: false, totalBytes: 0.0);
        }
        final bytes = await weightFile.readAsBytes();
        if (bytes.isEmpty) {
          return (valid: false, totalBytes: 0.0);
        }
        final actualSha = sha256.convert(bytes).toString().toLowerCase();
        if (actualSha != normalizedEntrySha) {
          return (valid: false, totalBytes: 0.0);
        }
        if (authExpected.isNotEmpty && actualSha == authExpected) {
          matchedAuthoritativeSha = true;
        }
        totalBytes += bytes.length;
      }
      if (!matchedAuthoritativeSha) {
        return (valid: false, totalBytes: 0.0);
      }
      return (valid: totalBytes > 0, totalBytes: totalBytes.toDouble());
    } catch (_) {
      return (valid: false, totalBytes: 0.0);
    }
  }

  Future<void> _refreshOfflineModelDiskState() async {
    if (_disposed || flavor != TranslationBuildFlavor.pureLiveAi) return;
    final root = _offlineModelRoot();
    if (!await root.exists()) {
      _modelDiskBytes.clear();
      _tempCacheBytes = 0;
      _emit();
      return;
    }
    double cacheBytes = 0;
    for (final m in _prefs.offlineCatalog) {
      final dir = Directory(
        '${root.path}${Platform.pathSeparator}${m.modelId}',
      );
      if (await dir.exists()) {
        await for (final entity in dir.list(recursive: true)) {
          if (entity is File &&
              (entity.path.endsWith('.partial') ||
                  entity.path.endsWith('.tmp'))) {
            cacheBytes += await entity.length();
          }
        }
        final check = await _verifyModelDirOnDisk(
          dir,
          expectedSha256: m.sha256,
        );
        if (check.valid) {
          _modelDiskBytes[m.modelId] = check.totalBytes;
          _modelPhases[m.modelId] = OfflineModelPhase.ready;
        } else {
          _modelDiskBytes.remove(m.modelId);
          if (_modelPhases[m.modelId] == OfflineModelPhase.ready) {
            _modelPhases.remove(m.modelId);
          }
        }
      } else {
        _modelDiskBytes.remove(m.modelId);
        if (_modelPhases[m.modelId] == OfflineModelPhase.ready) {
          _modelPhases.remove(m.modelId);
        }
      }
    }
    _tempCacheBytes = cacheBytes;
    _emit();
  }

  @override
  List<OfflineModelItem> get offlineModels => [
    for (final m in _prefs.offlineCatalog)
      OfflineModelItem(
        id: m.modelId,
        title: m.displayName,
        subtitle: m.source,
        diskSizeMb: m.downloadBytes / (1024 * 1024),
        ramEstimateMb: m.estimatedMemoryBytes / (1024 * 1024),
        metadataNote:
            '${m.isMeasuredLocally ? '本机实测' : '清单参考'}${m.referenceRtf != null ? ' RTF ${m.referenceRtf!.toStringAsFixed(2)}' : ''} · ${m.license}',
        phase: _modelPhases[m.modelId] ?? OfflineModelPhase.notInstalled,
        inActiveUse:
            _prefs.enabled &&
            _prefs.mode == TranslationMode.localOffline &&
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
    double mb = diskCommittedMb + (_tempCacheBytes / (1024 * 1024));
    for (final m in _prefs.offlineCatalog) {
      final p = _modelPhases[m.modelId];
      if (p == OfflineModelPhase.downloading ||
          p == OfflineModelPhase.paused ||
          p == OfflineModelPhase.verifying) {
        mb += m.downloadBytes / (1024 * 1024);
      }
    }
    return mb;
  }

  @override
  double get estimatedRuntimeRamMb {
    double sum = 0;
    for (final m in _prefs.offlineCatalog) {
      if (_modelPhases[m.modelId] == OfflineModelPhase.ready) {
        sum += m.estimatedMemoryBytes / (1024 * 1024);
      }
    }
    return sum;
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
    final endpointAffected =
        sanitized.mode != _prefs.mode ||
        sanitized.inputSource != _prefs.inputSource ||
        sanitized.targetLanguage != _prefs.targetLanguage ||
        sanitized.enabled != _prefs.enabled;
    _prefs = sanitized;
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
    _prefs.saveToLibrary(store);
    if (_liveRuntimeInitialized) {
      unawaited(_controller!.updatePreferences(_prefs));
    }
    _emit();
  }

  @override
  Future<void> setSessionEnabled(bool enabled) async {
    if (_disposed) return;
    final next = _sanitizePrefsForFlavor(
      _prefs.copyWith(enabled: enabled),
      flavor,
    );
    _prefs = next;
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
    if (_attachedRoom != null) {
      await _controller!.enterRoom(
        clearPlaybackInputs: true,
        roomKey: _attachedRoom!.id.key,
        roomTitle: _attachedRoom!.title,
        streamerName: _attachedRoom!.name,
        category: _attachedRoom!.id.source,
      );
      if (gen != _bindingGen || _disposed || !_prefs.enabled) return;
    }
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
    _bindReplay(replay, subtitles);
    _attachedRoomKey = room.id.key;
    _attachedRoom = room;
    _attachedDecoder = decoder;
    if (!_prefs.enabled) return;
    final gen = ++_bindingGen;
    unawaited(() async {
      await _probeVerifiedDecoderHardwareEvidence(decoder);
      final probe = await _ensureHardwareProbed();
      if (gen != _bindingGen ||
          _disposed ||
          !_prefs.enabled ||
          _attachedRoomKey != room.id.key) {
        return;
      }
      _ensureLiveRuntimeInitialized(probed: probe);
      await _controller!.enterRoom(
        clearPlaybackInputs: true,
        roomKey: room.id.key,
        roomTitle: room.title,
        streamerName: room.name,
        category: room.id.source,
      );
      if (gen != _bindingGen ||
          _disposed ||
          !_prefs.enabled ||
          _attachedRoomKey != room.id.key) {
        return;
      }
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
    _boundRoomKey = null;
    _boundDecoder = null;
    _boundCaptionLease = null;
    _activeCaptionBinding = null;
    final gen = ++_bindingGen;
    if (!_liveRuntimeInitialized) return;
    unawaited(() async {
      await _controller!.enterRoom(clearPlaybackInputs: true,roomKey: '');
      if (_disposed || !_liveRuntimeInitialized) return;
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
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    unawaited(_controller!.onPlaybackPaused(_suspendPlayer));
  }

  @override
  void notifyAppBackgrounded(bool backgrounded) {
    if (_backgrounded == backgrounded) return;
    _backgrounded = backgrounded;
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    unawaited(_controller!.onAppBackgrounded(backgrounded));
  }

  @override
  void notifyScreenLocked(bool locked) {
    if (_screenLocked == locked) return;
    _screenLocked = locked;
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return;
    unawaited(_controller!.onScreenLocked(locked));
  }

  @override
  void notifyUnsupportedPlayback(bool unsupported, {String reason = ''}) {
    final wasUnsupported = _isDlnaOrStandalone;
    _isDlnaOrStandalone = unsupported;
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
  bool enqueueChatMessage(
    Room room,
    ChatEvent event, {
    required bool isSuperChat,
    String? presentationId,
  }) {
    if (_disposed || !_prefs.enabled || !_liveRuntimeInitialized) return false;
    if (_attachedRoomKey != null && _attachedRoomKey != room.id.key) {
      return false;
    }
    final auth = _controller!.snapshot.authorization;
    if (isSuperChat && !auth.effectiveSuperChat) return false;
    if (!isSuperChat && !auth.effectiveVisibleChat) return false;
    final msgId =
        presentationId ??
        '${event.senderId}:${event.kind.name}:${event.text.hashCode}';
    unawaited(
      _controller!.handleChatEvent(event, msgId).then((_) {
        if (!_disposed) {
          _chatRevisionNotifier.value++;
          _emit();
        }
      }),
    );
    return true;
  }

  @override
  void clearTranscript(String roomKey) {
    if (!_liveRuntimeInitialized) return;
    _controller!.transcriptStore.clearRoom(roomKey);
    _emit();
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
  String? exportTranscriptSrt(String roomKey) {
    if (!_liveRuntimeInitialized) return null;
    final entries = _controller!.transcriptStore.entriesFor(roomKey);
    if (entries.isEmpty) return null;
    final cues = [
      for (final e in entries)
        SrtCue(
          startUs: RecordTimeUs(e.identity.mediaStartUs.us),
          endUs: RecordTimeUs(
            e.identity.mediaEndUs?.us ?? (e.identity.mediaStartUs.us + 3500000),
          ),
          sourceText: e.sourceText,
          translatedText: e.translatedText ?? '',
        ),
    ];
    final formatted = BilingualSrtExporter.formatSrt(
      cues,
      SubtitleExportVariant.bilingual,
      targetOnTop: _prefs.targetOnTop,
    );
    return formatted.content;
  }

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
      if (_activeMultiViewLeaseSlot != null || _activeMultiViewLease != null) {
        _activeMultiViewLeaseSlot = null;
        _activeMultiViewLease = null;
        _boundCaptionLease = null;
        _activeCaptionBinding = null;
        _emit();
      }
      return;
    }

    final cells = <String, ({String roomId, int inputGeneration})>{};
    final cellRooms = <String, Room>{};
    final cellDecoders = <String, Decoder?>{};
    final activeCellKeys = <String>{};
    for (int i = 0; i < visibleRooms.length; i++) {
      final r = visibleRooms[i];
      final d = i < visibleDecoders.length ? visibleDecoders[i] : null;
      final cellId = 'slot-$i';
      if (r != null) {
        activeCellKeys.add(cellId);
        final prev = _cellInputGens[cellId];
        final sameInput =
            prev != null &&
            prev.roomKey == r.id.key &&
            identical(prev.decoder, d);
        final gen = sameInput ? prev.gen : _nextInputGen++;
        _cellInputGens[cellId] = (roomKey: r.id.key, decoder: d, gen: gen);
        cells[cellId] = (roomId: r.id.key, inputGeneration: gen);
        cellRooms[cellId] = r;
        cellDecoders[cellId] = d;
      } else {
        _cellInputGens.remove(cellId);
      }
    }
    _cellInputGens.removeWhere((k, _) => !activeCellKeys.contains(k));

    final prevLease = _activeMultiViewLease;
    if (prevLease != null) {
      final curCell = cells[prevLease.cellId];
      if (curCell == null ||
          curCell.roomId != prevLease.roomId ||
          curCell.inputGeneration != prevLease.inputGeneration) {
        _activeMultiViewLease = null;
        _activeMultiViewLeaseSlot = null;
        _boundCaptionLease = null;
        _activeCaptionBinding = null;
        _emit();
      }
    }

    final syncGen = ++_multiViewSyncGen;
    unawaited(() async {
      // P1-11: Await shared hardware probe before creating live controller in MultiView!
      final probe = await _ensureHardwareProbed();
      if (_disposed || syncGen != _multiViewSyncGen || !_prefs.enabled) return;
      _ensureLiveRuntimeInitialized(probed: probe);

      await _controller!.updateMultiViewState(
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
      );
      if (_disposed ||
          syncGen != _multiViewSyncGen ||
          !_prefs.enabled ||
          !_liveRuntimeInitialized) {
        return;
      }
      final lease = _controller!.leaseResolver.activeLease;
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
          _bindReplay(null, null);
          _playerPaused = false;
          _attachedRoomKey = leasedRoom.id.key;
          _attachedRoom = leasedRoom;
          _attachedDecoder = leasedDecoder;
          final bindGen = ++_bindingGen;
          await _controller!.enterRoom(
            clearPlaybackInputs: true,
            roomKey: leasedRoom.id.key,
            roomTitle: leasedRoom.title,
            streamerName: leasedRoom.name,
            category: leasedRoom.id.source,
          );
          if (syncGen == _multiViewSyncGen &&
              bindGen == _bindingGen &&
              !_disposed &&
              _prefs.enabled) {
            await _rebuildProvidersAndBind(
              decoder: leasedDecoder,
              room: leasedRoom,
              lease: lease,
              expectedGen: bindGen,
            );
          }
        }
      } else if (_boundRoomKey != null || _attachedRoomKey != null) {
        _bindReplay(null, null);
        _playerPaused = false;
        _attachedRoomKey = null;
        _attachedRoom = null;
        _attachedDecoder = null;
        _boundRoomKey = null;
        _boundDecoder = null;
        _boundCaptionLease = null;
        _activeCaptionBinding = null;
        ++_bindingGen;
        await _controller!.configureEndpoints(
          audioSource: null,
          subtitleSource: null,
        );
      }
      _emit();
    }());
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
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

  @override
  Future<List<CompanionHostView>> scanCompanionHosts() async {
    // P1-7: Pure HTTP probe — zero recorder subscription!
    _ensureHttpAndRegistry();
    final candidates = <String, Uri>{};
    void addUri(Uri? u) {
      if (u == null || !const {'http', 'https'}.contains(u.scheme)) return;
      final normalized = u.replace(
        path: u.path.endsWith('/') && u.path.length > 1
            ? u.path.substring(0, u.path.length - 1)
            : u.path,
      );
      candidates[normalized.toString()] = normalized;
    }

    if (_companionEndpoint.isNotEmpty) {
      addUri(Uri.tryParse(_companionEndpoint));
    }
    if (discoverCompanionUris != null) {
      try {
        for (final uri in await discoverCompanionUris!()) {
          addUri(uri);
        }
      } catch (_) {}
    }
    addUri(Uri.parse('http://127.0.0.1:18765'));

    final found = <CompanionHostView>[];
    for (final uri in candidates.values) {
      try {
        final client = CompanionTranslationClient(
          baseUri: uri,
          httpClient: _http!,
        );
        final health = await client.fetchHealth();
        if (health.ok) {
          found.add(
            CompanionHostView(
              id: uri.toString(),
              name: uri.host,
              endpoint: uri.toString(),
              acceleratorSummary: health.accelerator.toUpperCase(),
              latencyMs: health.latencyMs,
              connected: _companionEndpoint == uri.toString(),
            ),
          );
        }
      } catch (_) {}
    }
    _companionHosts = found;
    _emit();
    return found;
  }

  @override
  Future<String> handshakeCompanion(String endpoint, String pairingCode) async {
    // P1-7: Pure HTTP probe — zero recorder subscription while OFF!
    _ensureHttpAndRegistry();
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null || !const {'http', 'https'}.contains(uri.scheme)) {
      return '请输入合法的 HTTP/HTTPS 局域网翻译主机地址';
    }
    final cleanCode = pairingCode.trim();
    if (cleanCode.length < 4) {
      return '请输入有效的一次性配对码';
    }
    final client = CompanionTranslationClient(
      baseUri: uri,
      pairingToken: cleanCode,
      httpClient: _http!,
    );
    final result = await client.testConnection();
    if (!result.ok) {
      return '握手失败：${result.message}';
    }
    final existing = await secrets.readCompanionCredentials();
    await secrets.writeCompanionCredentials(
      host: uri.toString(),
      token: cleanCode,
      tlsFingerprint: existing?.host == uri.toString()
          ? (existing?.tlsFingerprint ?? '')
          : '',
    );
    _companionEndpoint = uri.toString();
    _companionConnectedHost = uri.host;
    _companionPairingCode = _generateRandomPairingCode();
    _pairingCodeExpiresAt = DateTime.now().add(const Duration(minutes: 10));
    if (_prefs.enabled && _prefs.mode == TranslationMode.companion) {
      await _rebuildProvidersAndBind(
        decoder: _attachedDecoder,
        room: _attachedRoom,
      );
    }
    _emit();
    return '握手通过 · 延迟 ${result.latencyMs} ms · ${result.availableModels.length} 个远端模型';
  }

  @override
  Future<({bool ok, String message})> connectCompanionHost(
    CompanionHostView host,
  ) async {
    // P1-7: Pure HTTP probe — zero recorder subscription while OFF!
    _ensureHttpAndRegistry();
    final uri = Uri.tryParse(host.endpoint.trim());
    if (uri == null) {
      return (ok: false, message: '局域网主机地址无效');
    }
    final existing = await secrets.readCompanionCredentials();
    if (existing == null ||
        existing.host != uri.toString() ||
        existing.token.trim().isEmpty) {
      return (ok: false, message: '主机 ${host.name} 尚未完成配对，请输入一次性配对码进行安全握手');
    }
    final client = CompanionTranslationClient(
      baseUri: uri,
      pairingToken: existing.token,
      tlsFingerprint: existing.tlsFingerprint,
      httpClient: _http!,
    );
    final result = await client.testConnection();
    if (!result.ok) {
      return (ok: false, message: '连接失败：${result.message}');
    }
    _companionEndpoint = uri.toString();
    _companionConnectedHost = host.name;
    if (_prefs.enabled && _prefs.mode == TranslationMode.companion) {
      await _rebuildProvidersAndBind(
        decoder: _attachedDecoder,
        room: _attachedRoom,
      );
    }
    _emit();
    return (
      ok: true,
      message: '已连接局域网主机 ${host.name} · 延迟 ${result.latencyMs} ms',
    );
  }

  @override
  Future<void> performOfflineModelAction(OfflineModelItem item) async {
    // P1-5: Ensure real device RAM / decoder hwdec probe has resolved before admission check!
    await _ensureHardwareProbed();
    if (_disposed ||
        !hardwareAdmitted ||
        flavor != TranslationBuildFlavor.pureLiveAi) {
      return;
    }
    final catalogEntry = _prefs.offlineCatalog
        .where((m) => m.modelId == item.id)
        .firstOrNull;
    final expectedSha = catalogEntry?.sha256;
    final root = _offlineModelRoot();
    final modelDir = Directory(
      '${root.path}${Platform.pathSeparator}${item.id}',
    );
    if (item.phase == OfflineModelPhase.downloading) {
      _modelPhases[item.id] = OfflineModelPhase.paused;
      _emit();
      return;
    }
    final existing = await _verifyModelDirOnDisk(
      modelDir,
      expectedSha256: expectedSha,
    );
    if (existing.valid) {
      _modelDiskBytes[item.id] = existing.totalBytes;
      _modelPhases[item.id] = OfflineModelPhase.ready;
      _emit();
      return;
    }
    if (installOfflineModel == null) {
      _modelPhases[item.id] = OfflineModelPhase.failed;
      _emit();
      return;
    }
    _modelPhases[item.id] = OfflineModelPhase.downloading;
    _emit();
    try {
      await modelDir.create(recursive: true);
      final downloaded = await installOfflineModel!(item, modelDir);
      if (!downloaded) {
        _modelPhases[item.id] = OfflineModelPhase.failed;
        _emit();
        return;
      }
      _modelPhases[item.id] = OfflineModelPhase.verifying;
      _emit();
      final verified = await _verifyModelDirOnDisk(
        modelDir,
        expectedSha256: expectedSha,
      );
      if (verified.valid) {
        _modelDiskBytes[item.id] = verified.totalBytes;
        _modelPhases[item.id] = OfflineModelPhase.ready;
      } else {
        _modelDiskBytes.remove(item.id);
        _modelPhases[item.id] = OfflineModelPhase.failed;
      }
    } catch (_) {
      _modelPhases[item.id] = OfflineModelPhase.failed;
    }
    _emit();
  }

  @override
  Future<void> deleteOfflineModel(OfflineModelItem item) async {
    if (item.inActiveUse) return;
    final root = _offlineModelRoot();
    final modelDir = Directory(
      '${root.path}${Platform.pathSeparator}${item.id}',
    );
    if (await modelDir.exists()) {
      try {
        await modelDir.delete(recursive: true);
      } catch (_) {}
    }
    _modelPhases.remove(item.id);
    _modelDiskBytes.remove(item.id);
    _emit();
  }

  @override
  Future<void> clearOfflineCache() async {
    final root = _offlineModelRoot();
    if (await root.exists()) {
      await for (final entity in root.list(recursive: true)) {
        if (entity is File &&
            (entity.path.endsWith('.partial') ||
                entity.path.endsWith('.tmp'))) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    }
    _tempCacheBytes = 0;
    await _refreshOfflineModelDiskState();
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
  ) async {
    final file = File(
      '${dir.path}${Platform.pathSeparator}$baseName.timeline.json',
    );
    if (!await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Json) return null;
      if (decoded['finalized'] != true ||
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
        version: decoded['version'] as int? ?? 1,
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
      final submitCloudConfig = _cloudConfig;
      final submitCompanionEndpoint = _companionEndpoint.trim();
      _AtomicCloudBundle? frozenCloudBundle;
      ({String host, String token, String tlsFingerprint})?
      frozenCompanionCreds;
      if (submitMode == TranslationMode.cloudByok) {
        frozenCloudBundle = await _runConfigTxn(
          () => _readAtomicCloudBundleForConfigLocked(submitCloudConfig),
        );
      } else if (submitMode == TranslationMode.companion) {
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
    RecordingTimelineSnapshot? timelineSnapshot;
    File? captionLogFile;
    if (spec.options.preferFastLogReuse) {
      timelineSnapshot = await _loadRecordingTimeline(
        spec.directory,
        spec.baseName,
      );
      final candidateLog = File(
        '${spec.directory.path}${Platform.pathSeparator}${spec.baseName}.captions.jsonl',
      );
      if (timelineSnapshot != null && await candidateLog.exists()) {
        captionLogFile = candidateLog;
      }
    }

    try {
      final result = await _recordingSubtitleExporter!.export(
        jobId: spec.jobId,
        recordingId: recordingId,
        directory: spec.directory,
        baseName: spec.baseName,
        mediaFile: spec.mediaFile,
        variants: variants,
        sourceLanguage: 'auto',
        targetLanguage: spec.options.targetLanguage,
        targetOnTop: _prefs.targetOnTop,
        timelineSnapshot: timelineSnapshot,
        captionLogFile: captionLogFile,
        onState: (next) {
          if (!_isAuthoritativeRunningJob(spec)) return;
          _recordingJobs[recordingId] = next;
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
              void cancelNow() => cancelled = true;
              registerCancel(cancelNow);
              _recordingCancelHooks[spec.jobId] = cancelNow;
              if (recordingPostProcessor != null) {
                return recordingPostProcessor!(
                  mediaFile: mediaFile,
                  resumeFrom: resumeFrom,
                  isInterrupted: () =>
                      cancelled ||
                      isInterrupted() ||
                      !_isAuthoritativeRunningJob(spec),
                  registerCancel: (cb) {
                    void combined() {
                      cancelled = true;
                      cb();
                    }

                    registerCancel(combined);
                    _recordingCancelHooks[spec.jobId] = combined;
                  },
                  onCheckpoint: onCheckpoint,
                );
              }
              return _defaultRecordingPostProcess(
                spec: spec,
                mediaFile: mediaFile,
                resumeFrom: resumeFrom,
                isInterrupted: () =>
                    cancelled ||
                    isInterrupted() ||
                    !_isAuthoritativeRunningJob(spec),
                registerCancel: (cb) {
                  void combined() {
                    cancelled = true;
                    cb();
                  }

                  registerCancel(combined);
                  _recordingCancelHooks[spec.jobId] = combined;
                },
                onCheckpoint: onCheckpoint,
              );
            },
      );
      if (_isAuthoritativeRunningJob(spec)) {
        _recordingJobs[recordingId] = result;
        if (result.phase == RecordingSubtitlePhase.preempted &&
            !_recordingQueue.contains(recordingId)) {
          _recordingQueue.insert(0, recordingId);
        }
        _updateRecordingJobsActiveFlag();
        _emit();
      }
    } finally {
      _recordingCancelHooks.remove(spec.jobId);
      if (_runningRecordingJobId == spec.jobId) {
        _runningRecordingId = null;
        _runningRecordingJobId = null;
      }
      _updateRecordingJobsActiveFlag();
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
          httpClient: _http!,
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
    if (!_supportsRecordingSrtFor(spec.mode, spec.cloudConfig)) {
      throw StateError('当前引擎组合不支持录播音轨转写');
    }
    final isCloudMode = spec.mode == TranslationMode.cloudByok;
    if (isCloudMode && !_tryReserveRecordingCloudBudget(0.0)) {
      throw StateError('已达到每日云端翻译预算上限，已中止录播转写');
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
    final session = await speechProvider.open(
      SpeechRequest(
        epoch: epoch,
        mode: plan.mode,
        format: plan.format,
        sourceLanguage: 'auto',
        targetLanguage: spec.options.targetLanguage,
        model: spec.cloudConfig.speechModel,
      ),
    );

    final speechCentsPerMin = speechProvider is CostEstimatingSpeechProvider
        ? speechProvider.estimatedCentsPerMinute
        : 0.6;
    var speechReservedCents = 0.0;

    Process? ffmpegProc;
    RecordingPcmReader? recordingReader;
    bool cancelled = false;
    void cancelAll() {
      unawaited(recordingReader?.close());
      try {
        ffmpegProc?.kill(ProcessSignal.sigkill);
      } catch (_) {}
      if (!cancelled) {
        cancelled = true;
        session.cancel().ignore();
      }
    }

    registerCancel(cancelAll);
    if (isInterrupted()) {
      cancelAll();
      return cues;
    }

    final needsTranslation =
        spec.options.exportBilingual || spec.options.exportTargetOnly;
    Object? pipelineError;
    Future<void> cueChain = Future<void>.value();
    var cueIndex = cues.length;
    var cursorUs = startOffsetUs;

    Future<void> handleFinalEvent(SpeechFinal f) async {
      if (isInterrupted() || pipelineError != null) return;
      final sourceText = f.text.trim();
      if (sourceText.isEmpty) return;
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
          if (!_tryReserveRecordingCloudBudget(estCents)) {
            throw StateError('已达到每日云端翻译预算上限，已中止录播翻译');
          }
          textReservedCents = estCents;
        }
        final req = TranslationRequest(
          requestId: '${spec.jobId}-cue-${cueIndex++}',
          epoch: epoch,
          items: [TranslationItem(id: 'cue-$cueIndex', text: sourceText)],
          targetLanguage: spec.options.targetLanguage,
        );
        var gotTranslationResult = false;
        try {
          await for (final ev in textTranslator.translate(req)) {
            if (ev is TranslationResult) {
              translatedText = ev.translatedText.trim();
              gotTranslationResult = true;
            } else if (ev is TranslationUsage) {
              if (isCloudMode && !textSettled) {
                textSettled = true;
                _settleRecordingCloudBudget(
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
            _settleRecordingCloudBudget(
              costCents: gotTranslationResult ? textReservedCents : 0.0,
              isServerConfirmed: false,
              reservedCents: textReservedCents,
            );
          }
        }
      }
      if (isInterrupted()) return;
      final startUs = f.startUs?.us ?? startOffsetUs;
      final endUs = math.max(
        startUs + 1000,
        f.endUs?.us ?? (startUs + 3000000),
      );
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
          completedCues: [for (final c in cues) c.toJson()],
        ),
        progress,
        completedCues: List.unmodifiable(cues),
      );
    }

    final eventCompleter = Completer<void>();
    final eventSub = session.events.listen(
      (event) {
        if (event is SpeechFinal) {
          cueChain = cueChain.then(
            (_) => handleFinalEvent(event),
            onError: (Object err, StackTrace _) {
              pipelineError ??= err;
              cancelAll();
            },
          );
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
            _settleRecordingCloudBudget(
              costCents: billed,
              isServerConfirmed: event.isServerConfirmed,
              reservedCents: release,
            );
          }
        } else if (event is SpeechFailure) {
          pipelineError ??= StateError(event.error.message);
          if (!eventCompleter.isCompleted) eventCompleter.complete();
        }
      },
      onError: (Object err) {
        pipelineError ??= err;
        if (!eventCompleter.isCompleted) eventCompleter.complete();
      },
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
          final all = buffer.takeBytes();
          final frameBytes = Uint8List.sublistView(all, 0, chunkBytes);
          if (all.length > chunkBytes) {
            buffer.add(Uint8List.sublistView(all, chunkBytes));
          }
          const durationUs = 100000;
          if (isCloudMode) {
            final frameEst = durationUs / 60e6 * speechCentsPerMin;
            if (!_tryReserveRecordingCloudBudget(frameEst)) {
              pipelineError ??= StateError('已达到每日云端翻译预算上限，已中止录播转写');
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
          if (!_tryReserveRecordingCloudBudget(frameEst)) {
            pipelineError ??= StateError('已达到每日云端翻译预算上限，已中止录播转写');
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
          const Duration(seconds: 15),
          onTimeout: () {
            timedOut = true;
          },
        );
      }
      await cueChain;
      finished = !isInterrupted() && pipelineError == null && !timedOut;
    } finally {
      if (!finished) cancelAll();
      await recordingReader?.close();
      if (isCloudMode && speechReservedCents > 0) {
        _settleRecordingCloudBudget(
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
    if (cur == null) return;
    _recordingQueue.remove(recordingId);
    _recordingJobs[recordingId] = cur.copyWith(
      phase: RecordingSubtitlePhase.paused,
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
    if (cur == null || prevSpec == null) return;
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
    if (cur == null) return;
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
    if (cur == null || prevSpec == null) return;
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
    if (!await file.exists()) return false;
    if (exportSubtitleFile != null) {
      return exportSubtitleFile!(file);
    }
    return true;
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
    if (!await dir.exists()) return false;
    if (openSubtitleFolder != null) {
      return openSubtitleFolder!(dir);
    }
    return true;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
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
    _submittingRecordingIds.clear();
    unawaited(_stateSub?.cancel());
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
    _activeNotifier.dispose();
    _recordingJobsActiveNotifier.dispose();
    _chatRevisionNotifier.dispose();
    unawaited(_changes.close());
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
  final TranslationMode mode;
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
Future<int> probeDeviceRamBytes() async {
  if (Platform.isAndroid || Platform.isLinux) {
    try {
      final text = await File('/proc/meminfo').readAsString();
      final totalKb = int.tryParse(
        RegExp(
              r'^MemTotal:\s+(\d+)\s+kB',
              multiLine: true,
            ).firstMatch(text)?.group(1) ??
            '',
      );
      if (totalKb != null && totalKb > 0) {
        return totalKb * 1024;
      }
    } catch (_) {}
  }
  return 0;
}

/// Production offline model installer for the PureLive AI edition (P1-6 / P1-12).
/// Streams weights from a configured HTTPS model mirror/manifest into `.partial`
/// files, enforces authoritative SHA-256 verification (NEVER self-hashes an
/// unverified body!), rejects HTML/text error responses and size mismatches,
/// writes `manifest.json`, and atomically commits.
Future<bool> installOfflineModelFromManifest(
  OfflineModelItem item,
  Directory targetDir, {
  Library? settings,
  OfflineModelManifest? manifest,
  String? expectedSha256,
  int? expectedBytes,
  bool allowInsecureLoopbackForTest = false,
}) async {
  final rawUrl = item.subtitle.trim();
  final uri = Uri.tryParse(rawUrl);
  final isAllowedLoopbackHttp =
      allowInsecureLoopbackForTest &&
      uri != null &&
      uri.scheme == 'http' &&
      (uri.host == '127.0.0.1' || uri.host == 'localhost');
  if (uri == null || (uri.scheme != 'https' && !isAllowedLoopbackHttp)) {
    return false;
  }

  // P1-6: Require an authoritative 64-hex expected SHA-256 from catalog/caller!
  final resolvedManifest =
      manifest ??
      (settings != null
          ? TranslationPreferences.fromLibrary(settings).offlineCatalog
                .where((m) => m.modelId == item.id)
                .firstOrNull
          : null);
  final authSha = (expectedSha256 ?? resolvedManifest?.sha256 ?? '')
      .trim()
      .toLowerCase();
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(authSha)) {
    return false;
  }
  final authBytes = expectedBytes ?? resolvedManifest?.downloadBytes ?? 0;

  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  final partialWeight = File(
    '${targetDir.path}${Platform.pathSeparator}${item.id}.onnx.partial',
  );
  final finalWeight = File(
    '${targetDir.path}${Platform.pathSeparator}${item.id}.onnx',
  );
  final partialManifest = File(
    '${targetDir.path}${Platform.pathSeparator}manifest.json.partial',
  );
  final finalManifest = File(
    '${targetDir.path}${Platform.pathSeparator}manifest.json',
  );
  final backupWeight = File('${finalWeight.path}.bak');
  var backedUpWeight = false;
  var committedWeight = false;
  try {
    final request = await client.getUrl(uri);
    final response = await request.close().timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      await response.drain<void>();
      return false;
    }
    // P1-6: Reject HTML / text / XML / JSON error pages masquerading as HTTP 200!
    final mime = (response.headers.contentType?.mimeType ?? '').toLowerCase();
    const rejectedMimes = {
      'text/html',
      'application/xhtml+xml',
      'text/plain',
      'application/xml',
      'text/xml',
      'application/json',
    };
    if (rejectedMimes.contains(mime)) {
      await response.drain<void>();
      return false;
    }
    final sizeTolerance = authBytes > 0
        ? math.max(65536, (authBytes * 0.25).round())
        : 0;
    if (authBytes > 0 &&
        response.contentLength >= 0 &&
        (response.contentLength - authBytes).abs() > sizeTolerance) {
      await response.drain<void>();
      return false;
    }
    await targetDir.create(recursive: true);
    final sink = partialWeight.openWrite();
    final bytesBuilder = BytesBuilder(copy: false);
    final maxAllowedBytes = authBytes > 0
        ? math.max(authBytes + sizeTolerance, authBytes * 2)
        : 0;
    try {
      await for (final chunk in response) {
        sink.add(chunk);
        bytesBuilder.add(chunk);
        if (maxAllowedBytes > 0 && bytesBuilder.length > maxAllowedBytes) {
          throw StateError('downloaded model exceeds expected size limit');
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    final bytes = bytesBuilder.takeBytes();
    if (bytes.isEmpty ||
        (authBytes > 0 && (bytes.length - authBytes).abs() > sizeTolerance)) {
      if (await partialWeight.exists()) await partialWeight.delete();
      return false;
    }
    // P1-6: Strictly compare downloaded SHA-256 against authoritative expected SHA-256!
    final actualSha = sha256.convert(bytes).toString().toLowerCase();
    if (actualSha != authSha) {
      if (await partialWeight.exists()) await partialWeight.delete();
      return false;
    }
    final manifestJson = jsonEncode({
      'modelId': item.id,
      'files': [
        {'name': '${item.id}.onnx', 'sha256': authSha},
      ],
    });
    await partialManifest.writeAsString(manifestJson, flush: true);
    // P1-6: Preserve any pre-existing healthy `finalWeight` in `.bak` across dual-rename
    // so a failed manifest commit restores the previous installation cleanly!
    if (await finalWeight.exists()) {
      if (await backupWeight.exists()) await backupWeight.delete();
      await finalWeight.rename(backupWeight.path);
      backedUpWeight = true;
    }
    await partialWeight.rename(finalWeight.path);
    committedWeight = true;
    await partialManifest.rename(finalManifest.path);
    if (backedUpWeight && await backupWeight.exists()) {
      try {
        await backupWeight.delete();
      } catch (_) {}
    }
    return true;
  } catch (_) {
    try {
      if (committedWeight && await finalWeight.exists()) {
        await finalWeight.delete();
      }
      if (backedUpWeight && await backupWeight.exists()) {
        await backupWeight.rename(finalWeight.path);
      }
      if (await partialWeight.exists()) await partialWeight.delete();
      if (await partialManifest.exists()) await partialManifest.delete();
    } catch (_) {}
    return false;
  } finally {
    client.close(force: true);
  }
}
