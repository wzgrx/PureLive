part of '../astra_presentation.dart';

abstract interface class TranslationFailureRecovery {
  bool canRetryTranslation(String roomKey, TranslationRuntimeSnapshot expected);
  Future<void> retryTranslation(String roomKey, TranslationRuntimeSnapshot expected);
}

/// Optional cursor sink for a host bound to the current live decoder.
abstract interface class LiveTranslationCursor {
  void notifyLiveCursor(LiveBuffer source, Duration? position, {
    required bool live, required bool jump,
  });
}

/// Optional for hosts with live chat translation. The binding becomes usable
/// only after the translator and the room agree on the same session.
abstract interface class ChatTranslationViewport {
  ({MessageTranslationStore store, int generation})? chatBindingFor(String roomKey);
  void retainVisibleChat(String roomKey, Set<String> ids);
}

/// A pairing page may leave while platform discovery is still pending.
abstract interface class CompanionScanControl {
  void cancelCompanionScan();
  void cancelCompanionConnection();
}

/// OS pressure is local to this device and deliberately absent from backups.
abstract interface class OfflineThermalStatus {
  String get thermalStatus;
}

/// Ready bundles and in-flight installs are excluded from cache maintenance.
final class OfflineCacheCleanupIncomplete implements Exception {
  const OfflineCacheCleanupIncomplete();
}

/// Opening AI settings does not acquire an audio or recording lease.
abstract interface class OfflineModelInventory {
  String? get offlineAdmissionNote;
  Future<void> inspectOfflineModels();
}

/// Host-provided translation runtime bridge injected via [Services.translation].
/// Presentation widgets never import providers, adapters, or media backends directly.
abstract interface class TranslationHost {
  Stream<void> get changes;
  ValueListenable<bool> get activeListenable;
  ValueListenable<bool> get recordingJobsActiveListenable;
  ValueListenable<int> get chatTranslationRevision;
  TranslationBuildFlavor get flavor;
  bool get hardwareAdmitted;
  int get deviceRamGb;
  TranslationPreferences get preferences;
  TranslationRuntimeSnapshot get snapshot;
  TranslationCapabilities get recordingCapabilities;
  LiveCaptionEntry? get activeCaption;
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  get activeCaptionBinding;
  List<LiveCaptionEntry> transcriptFor(String roomKey);
  bool isTranscriptTruncated(String roomKey);
  MessageTranslation? messageTranslation(String roomKey, String presentationId);
  List<OfflineModelItem> get offlineModels;
  double get diskCommittedMb;
  double get diskReservedTotalMb;
  double get estimatedRuntimeRamMb;
  String get cloudTextProviderId;
  String get cloudSpeechProviderId;
  String get cloudTextModel;
  String get cloudSpeechModel;
  bool get cloudSpeechSharesTextCredentials;
  String get cloudProviderSummary;
  String get maskedApiKey;
  String get connectionSummary;
  List<CompanionHostView> get companionHosts;
  String? get companionConnectedHost;
  String get companionEndpoint;
  String get companionPairingCode;
  RecordingSubtitleJobState? recordingSubtitleJob(String recordingId);
  bool supportsFastLogReuseFor(CapturedFile file);

  void updatePreferences(TranslationPreferences next);
  void updateAppearancePreferences(TranslationPreferences next);
  Future<void> setSessionEnabled(bool enabled);
  void attachRoom(Room room, {Decoder? decoder, SubtitleTrackSource? subtitles,
      ReplayProgress? replay});
  void detachRoom(String roomKey);
  void notifyPlaybackPaused(bool paused);
  void notifyAppBackgrounded(bool backgrounded);
  void notifyScreenLocked(bool locked);
  void notifyUnsupportedPlayback(bool unsupported, {String reason = ''});
  void notifyRecordingActive(bool active);
  bool enqueueChatMessage(
    Room room,
    ChatEvent event, {
    required bool isSuperChat,
    String? presentationId,
  });
  void clearTranscript(String roomKey);
  String exportTranscriptTxt(String roomKey);
  String? exportTranscriptSrt(String roomKey);

  void updateMultiViewLease({
    required int? soundSlot,
    required List<Room?> visibleRooms,
    List<Decoder?> visibleDecoders = const [],
    required bool mixAudio,
    int? pinnedMixSlot,
    int? explicitMutedSlot,
  });
  int? get activeMultiViewLeaseSlot;
  TranslationLease? get activeMultiViewLease;

  Future<ProviderHealthResult> testConnection();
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
  });
  Future<List<CompanionHostView>> scanCompanionHosts();
  Future<String> handshakeCompanion(String endpoint, String pairingCode);
  Future<({bool ok, String message})> connectCompanionHost(
    CompanionHostView host,
  );
  Future<void> performOfflineModelAction(OfflineModelItem item);
  Future<void> deleteOfflineModel(OfflineModelItem item);
  Future<void> clearOfflineCache();

  Future<void> startRecordingSubtitleJob(
    CapturedFile file,
    RecordingSubtitleExportOptions options,
  );
  Future<void> pauseRecordingSubtitleJob(String recordingId);
  Future<void> resumeRecordingSubtitleJob(String recordingId);
  Future<void> cancelRecordingSubtitleJob(String recordingId);
  Future<void> retryRecordingSubtitleJob(String recordingId);
  Future<bool> shareRecordingSubtitles(RecordingSubtitleJobState job);
  Future<bool> openRecordingSubtitleFolder(RecordingSubtitleJobState job);
  void dispose();
}

String _basename(String path) {
  final parts = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? path : parts.last;
}

bool _isSpeechOffsetDomain(TranslationHost host) {
  final p = host.preferences;
  switch (p.inputSource) {
    case TranslationInputSource.existingSubtitleOnly:
      return false;
    case TranslationInputSource.speechOnly:
      return true;
    case TranslationInputSource.autoPreferExisting:
      final cap = host.activeCaption;
      if (cap != null) return !cap.isFromExistingSubtitle;
      return host.snapshot.renderOwner !=
          SubtitleRenderOwner.translationOverlay;
  }
}

/// Safe default preference-backed [TranslationHost] used when no external host
/// is provided (e.g., widget tests). Strictly honors default-OFF zero overhead,
/// bounded 2,000-line / 8 MiB per-room transcripts, read-only chat sidecar map,
/// SubtitleRenderOwner takeover/rollback, and MultiView <= 1 speech lease.
class DefaultTranslationHost implements TranslationHost {
  DefaultTranslationHost(
    this.store, {
    this.flavor = TranslationBuildFlavor.standard,
    this.deviceRamGb = 8,
    bool? hardwareAdmitted,
  }) : hardwareAdmitted = hardwareAdmitted ?? (deviceRamGb >= 6),
       _prefs = _sanitizeInitialPrefs(
         TranslationPreferences.fromLibrary(store),
         flavor,
       ) {
    _activeNotifier.value = _prefs.enabled;
  }

  static TranslationPreferences _sanitizeInitialPrefs(
    TranslationPreferences raw,
    TranslationBuildFlavor flavor,
  ) {
    if (flavor == TranslationBuildFlavor.standard &&
        raw.mode == TranslationMode.localOffline) {
      // P0-2 / P2-2: Never silently convert an enabled PureLive AI offline
      // session into a paid cloud session on Standard. Force disabled.
      return raw.copyWith(mode: TranslationMode.cloudByok, enabled: false);
    }
    return raw;
  }

  static const int maxTranscriptEntries = 2000;
  static const int maxTranscriptBytes = 8 * 1024 * 1024;
  static const Duration multiViewAcquireDebounce = Duration(milliseconds: 300);

  final Library store;
  @override
  final TranslationBuildFlavor flavor;
  @override
  final bool hardwareAdmitted;
  @override
  final int deviceRamGb;

  final StreamController<void> _changes = StreamController<void>.broadcast();
  final ValueNotifier<bool> _activeNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _recordingJobsActiveNotifier = ValueNotifier<bool>(
    false,
  );
  final ValueNotifier<int> _chatRevisionNotifier = ValueNotifier<int>(0);
  TranslationPreferences _prefs;
  TranslationRuntimeSnapshot _snapshot = const TranslationRuntimeSnapshot();
  LiveCaptionEntry? _activeCaption;
  Set<String> _wallRooms = const {};
  final _transcripts = CaptionTranscriptStore(
    maxEntries: maxTranscriptEntries,
    maxEstimatedBytes: maxTranscriptBytes,
  );
  final Map<String, Map<String, MessageTranslation>> _sidecarMessages = {};
  final Map<String, RecordingSubtitleJobState> _recordingJobs = {};

  String? _attachedRoomKey;
  SubtitleTrackSource? _ownedSubtitleSource;
  SubtitleRenderLease? _renderLease;
  StreamSubscription<SubtitleCueEvent>? _cueSub;
  int _subtitleAttachGen = 0;
  Future<void> _subtitleOp = Future<void>.value();

  int? _activeMultiViewLeaseSlot;
  String? _activeMultiViewRoomKey;
  Decoder? _activeMultiViewDecoder;
  int? _pendingMultiViewSlot;
  String? _pendingMultiViewRoomKey;
  Decoder? _pendingMultiViewDecoder;
  int _multiViewLeaseGeneration = 0;
  Timer? _multiViewDebounce;
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  _activeCaptionBinding;

  String _cloudTextProviderId = 'openai-compatible';
  String _cloudSpeechProviderId = 'openai-compatible';
  String _cloudTextModel = 'gpt-4o-mini';
  String _cloudSpeechModel = 'whisper-1';
  bool _cloudSpeechSharesTextCredentials = false;
  String _localTextApiKey = '';
  String _localTextCustomEndpoint = '';
  String _localSpeechApiKey = '';
  String _localSpeechCustomEndpoint = '';
  String _connectionSummary = '尚未测试连接';
  List<CompanionHostView> _companionHosts = const [];
  final Map<String, OfflineModelPhase> _modelPhases = {};
  bool _disposed = false;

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
  TranslationPreferences get preferences => _prefs;

  @override
  TranslationRuntimeSnapshot get snapshot => _snapshot;

  @override
  TranslationCapabilities get recordingCapabilities {
    final textAllowed =
        _prefs.mode != TranslationMode.localOffline ||
        (flavor == TranslationBuildFlavor.pureLiveAi && hardwareAdmitted);
    final speechAllowed =
        (_prefs.mode == TranslationMode.cloudByok &&
            _cloudSpeechProviderId != 'none' &&
            _cloudSpeechProviderId != 'deepl') ||
        _prefs.mode == TranslationMode.companion ||
        (_prefs.mode == TranslationMode.localOffline &&
            flavor == TranslationBuildFlavor.pureLiveAi &&
            hardwareAdmitted);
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
  LiveCaptionEntry? get activeCaption => _activeCaption;

  @override
  ({String roomKey, int? leaseGeneration, int? inputGeneration})?
  get activeCaptionBinding => _activeCaptionBinding;

  @override
  int? get activeMultiViewLeaseSlot => _activeMultiViewLeaseSlot;

  @override
  TranslationLease? get activeMultiViewLease => _snapshot.activeLease;

  @override
  String get cloudTextProviderId => _cloudTextProviderId;

  @override
  String get cloudSpeechProviderId => _cloudSpeechProviderId;

  @override
  String get cloudTextModel => _cloudTextModel;

  @override
  String get cloudSpeechModel => _cloudSpeechModel;

  @override
  bool get cloudSpeechSharesTextCredentials =>
      _cloudSpeechSharesTextCredentials;

  @override
  bool supportsFastLogReuseFor(CapturedFile file) => false;

  @override
  String get cloudProviderSummary {
    final speechPart = _cloudSpeechProviderId == 'none'
        ? '语音已禁用'
        : '$_cloudSpeechProviderId/$_cloudSpeechModel'
              '${!_cloudSpeechSharesTextCredentials && _localSpeechCustomEndpoint.isNotEmpty ? ' · 自定义语音端点' : ''}';
    return '$_cloudTextProviderId · $_cloudTextModel · $speechPart'
        '${_localTextCustomEndpoint.isEmpty ? '' : ' · 自定义端点'}';
  }

  @override
  String get maskedApiKey {
    String mask(String raw) {
      if (raw.isEmpty) return '未配置';
      if (raw.length <= 8) return '••••';
      return '${raw.substring(0, 3)}••••${raw.substring(raw.length - 4)}';
    }

    if (_localTextApiKey.isEmpty && _localSpeechApiKey.isEmpty) {
      return '未配置（请点击设置）';
    }
    if (_cloudSpeechProviderId == 'none' ||
        (_cloudSpeechSharesTextCredentials &&
            _cloudSpeechProviderId == _cloudTextProviderId)) {
      return mask(_localTextApiKey);
    }
    return '文本 ${mask(_localTextApiKey)} · 语音 ${mask(_localSpeechApiKey)}';
  }

  @override
  String get connectionSummary => _connectionSummary;

  @override
  List<CompanionHostView> get companionHosts => _companionHosts;

  @override
  String? get companionConnectedHost => null;

  @override
  String get companionEndpoint => '';

  @override
  String get companionPairingCode => '';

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
    double sum = 0;
    for (final m in _prefs.offlineCatalog) {
      if (_modelPhases[m.modelId] == OfflineModelPhase.ready) {
        sum += m.installedBytes / (1024 * 1024);
      }
    }
    return sum;
  }

  @override
  double get diskReservedTotalMb {
    double sum = diskCommittedMb;
    for (final m in _prefs.offlineCatalog) {
      final p = _modelPhases[m.modelId];
      if (p == OfflineModelPhase.downloading ||
          p == OfflineModelPhase.paused ||
          p == OfflineModelPhase.verifying) {
        sum += m.downloadBytes / (1024 * 1024);
      }
    }
    return sum;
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
      _transcripts.entriesFor(roomKey);

  @override
  bool isTranscriptTruncated(String roomKey) =>
      _transcripts.wasEvicted(roomKey);

  @override
  MessageTranslation? messageTranslation(
    String roomKey,
    String presentationId,
  ) => _sidecarMessages[roomKey]?[presentationId];

  @override
  RecordingSubtitleJobState? recordingSubtitleJob(String recordingId) =>
      _recordingJobs[recordingId];

  void emitChange() {
    if (!_changes.isClosed) _changes.add(null);
  }

  TranslationCapabilities _computeCapabilities(TranslationPreferences prefs) {
    if (!prefs.enabled) return TranslationCapabilities.disabled;
    final speechAllowed =
        prefs.inputSource != TranslationInputSource.existingSubtitleOnly &&
        (prefs.mode != TranslationMode.localOffline ||
            (flavor == TranslationBuildFlavor.pureLiveAi && hardwareAdmitted));
    final textAllowed =
        prefs.mode != TranslationMode.localOffline ||
        (flavor == TranslationBuildFlavor.pureLiveAi && hardwareAdmitted);
    return TranslationCapabilities(
      supportsCaptionOverlay: true,
      supportsTextTranslation: textAllowed,
      supportsSpeech: speechAllowed,
      supportsSourceText: true,
      supportsTranslatedText: textAllowed,
      supportsExistingSubtitles: true,
      supportsRecordingSrt: textAllowed,
      supportsGlossary: textAllowed,
      supportsContextWindow: prefs.mode == TranslationMode.cloudByok,
    );
  }

  void _recomputeSnapshot({
    TranslationRuntimeState? overrideState,
    TranslationStateReason? overrideReason,
    String? message,
  }) {
    final caps = _computeCapabilities(_prefs);
    final auth = TranslationAuthorization.evaluate(
      sessionEnabled: _prefs.enabled,
      captionEnabled: _prefs.enabled,
      scPreference: _prefs.translateSuperChat,
      chatPreference: _prefs.translateVisibleChat,
      speechRequired:
          _prefs.inputSource != TranslationInputSource.existingSubtitleOnly,
      capabilities: caps,
      leaseGranted: true,
      resourceGranted: overrideReason != TranslationStateReason.recordPreempted,
      budgetGranted: overrideReason != TranslationStateReason.budgetExhausted,
    );
    final state =
        overrideState ??
        (_prefs.enabled
            ? TranslationRuntimeState.active
            : TranslationRuntimeState.off);
    final reason =
        overrideReason ??
        (_prefs.enabled
            ? TranslationStateReason.none
            : TranslationStateReason.userDisabled);
    _snapshot = _snapshot.copyWith(
      state: state,
      reason: reason,
      activeMode: _prefs.mode,
      activeInputSource: _prefs.inputSource,
      activeDisplayMode: caps.resolveDisplayMode(_prefs.displayMode),
      capabilities: caps,
      authorization: auth,
      renderOwner: _renderLease?.owner ?? SubtitleRenderOwner.none,
      message: message ?? _snapshot.message,
    );
    emitChange();
  }

  @override
  void updatePreferences(TranslationPreferences next) {
    final normalized =
        flavor == TranslationBuildFlavor.standard &&
            next.mode == TranslationMode.localOffline
        ? next.copyWith(mode: TranslationMode.cloudByok, enabled: false)
        : next;
    _prefs = normalized;
    _prefs.saveToLibrary(store);
    _activeNotifier.value = _prefs.enabled;
    if (!_prefs.enabled) {
      _activeCaption = null;
      _transcripts.clearAll();
      _revokeMultiViewLease();
      unawaited(_releaseSubtitleRenderOwnership());
    }
    _recomputeSnapshot();
  }

  @override
  void updateAppearancePreferences(TranslationPreferences next) {
    _prefs = next;
    _prefs.saveToLibrary(store);
    _recomputeSnapshot();
  }

  @override
  Future<void> setSessionEnabled(bool enabled) async {
    updatePreferences(_prefs.copyWith(enabled: enabled));
    if (enabled && _ownedSubtitleSource != null) {
      await _acquireSubtitleRenderOwnership(
        _ownedSubtitleSource!,
        ++_subtitleAttachGen,
      );
    } else if (!enabled) {
      ++_subtitleAttachGen;
      await _releaseSubtitleRenderOwnership();
    }
  }

  Future<void> _enqueueSubtitleOp(Future<void> Function() op) {
    _subtitleOp = _subtitleOp.then((_) => op(), onError: (_, _) => op());
    return _subtitleOp;
  }

  Future<void> _acquireSubtitleRenderOwnership(
    SubtitleTrackSource source,
    int gen,
  ) => _enqueueSubtitleOp(() async {
    if (_disposed || !_prefs.enabled || gen != _subtitleAttachGen) return;
    try {
      final tracks = await source.listSubtitleTracks();
      if (_disposed || gen != _subtitleAttachGen || !_prefs.enabled) return;
      final selected =
          tracks.where((t) => t.isSelected).firstOrNull ?? tracks.firstOrNull;
      if (selected == null) return;
      // P1-10: Capture actual prior visibility instead of hardcoding `true`,
      // and NEVER force visibility true on failed/stale acquisition without a lease!
      final priorVisible = selected.isSelected;
      final ok = await source.setNativeSubtitleVisible(false);
      if (!ok) return;
      final lease = SubtitleRenderLease(
        playerId: _attachedRoomKey ?? 'player',
        trackId: selected.id,
        owner: SubtitleRenderOwner.translationOverlay,
        previousTrackId: selected.id,
        previousNativeVisible: priorVisible,
      );
      if (_disposed || gen != _subtitleAttachGen || !_prefs.enabled) {
        try {
          await source.setNativeSubtitleVisible(lease.previousNativeVisible);
          await source.selectSubtitleTrack(lease.previousTrackId);
        } catch (_) {}
        return;
      }
      _renderLease = lease;
      unawaited(_cueSub?.cancel());
      _cueSub = source.subtitleCues.listen(
        (cue) {
          if (_disposed ||
              gen != _subtitleAttachGen ||
              !_prefs.enabled ||
              cue.text.trim().isEmpty) {
            return;
          }
          pushCaption(
            LiveCaptionEntry(
              identity: CaptionIdentity(
                epoch: _snapshot.epoch,
                utteranceId: 'sub-${cue.startUs.us}',
                mediaStartUs: cue.startUs,
                mediaEndUs: cue.endUs,
                hasMediaTiming: cue.hasMediaTiming && cue.endUs != null,
              ),
              phase: cue.isFinal ? CaptionPhase.committed : CaptionPhase.draft,
              translationStatus: CaptionTranslationStatus.empty,
              sourceText: cue.text.trim(),
              isFromExistingSubtitle: true,
            ),
          );
        },
        onError: (_) {
          if (gen == _subtitleAttachGen) {
            unawaited(_releaseSubtitleRenderOwnership());
            _recomputeSnapshot();
          }
        },
        onDone: () {
          if (gen == _subtitleAttachGen) {
            unawaited(_releaseSubtitleRenderOwnership());
            _recomputeSnapshot();
          }
        },
      );
      _recomputeSnapshot();
    } catch (_) {
      if (gen == _subtitleAttachGen) {
        await _releaseSubtitleRenderOwnershipInternal();
      }
    }
  });

  Future<void> _restoreSubtitleLease(
    SubtitleTrackSource? src,
    SubtitleRenderLease? lease,
  ) async {
    if (src != null && lease != null) {
      try {
        await src.selectSubtitleTrack(lease.previousTrackId);
        await src.setNativeSubtitleVisible(lease.previousNativeVisible);
      } catch (_) {}
    }
  }

  Future<void> _releaseSubtitleRenderOwnership() {
    // P1-9: Capture (source, lease) BEFORE clearing fields so queued restore never reads null!
    unawaited(_cueSub?.cancel());
    _cueSub = null;
    final src = _ownedSubtitleSource;
    final lease = _renderLease;
    _renderLease = null;
    return _enqueueSubtitleOp(() => _restoreSubtitleLease(src, lease));
  }

  Future<void> _releaseSubtitleRenderOwnershipInternal() async {
    unawaited(_cueSub?.cancel());
    _cueSub = null;
    final src = _ownedSubtitleSource;
    final lease = _renderLease;
    _renderLease = null;
    await _restoreSubtitleLease(src, lease);
  }

  void pushCaption(LiveCaptionEntry entry) {
    if (!_prefs.enabled) return;
    _activeCaption = entry;
    final lease = _snapshot.activeLease;
    _activeCaptionBinding = (
      roomKey: lease?.roomId ?? _attachedRoomKey ?? '',
      leaseGeneration: lease?.leaseGeneration,
      inputGeneration: lease?.inputGeneration,
    );
    final roomKey = lease?.roomId ?? _attachedRoomKey;
    if (roomKey != null && entry.phase == CaptionPhase.committed) {
      _transcripts.upsertCommitted(roomKey, entry);
    }
    emitChange();
  }

  void putSidecarMessage(MessageTranslation translation) {
    if (!_prefs.enabled) return;
    final roomMap = _sidecarMessages.putIfAbsent(
      translation.roomKey,
      () => <String, MessageTranslation>{},
    );
    roomMap[translation.presentationId] = translation;
    if (roomMap.length > 2000) {
      roomMap.remove(roomMap.keys.first);
    }
    _chatRevisionNotifier.value++;
    emitChange();
  }

  @override
  void attachRoom(Room room, {Decoder? decoder, SubtitleTrackSource? subtitles,
      ReplayProgress? replay}) {
    final key = room.id.key;
    // P1-9: Detach previous room FIRST, then allocate the replacement generation!
    if (_attachedRoomKey != null && _attachedRoomKey != key) {
      detachRoom(_attachedRoomKey!);
    }
    final gen = ++_subtitleAttachGen;
    final prevSrc = _ownedSubtitleSource;
    final prevLease = _renderLease;
    _renderLease = null;
    unawaited(_cueSub?.cancel());
    _cueSub = null;
    _attachedRoomKey = key;
    _activeCaption = null;
    _activeCaptionBinding = null;
    _snapshot = _snapshot.copyWith(epoch: _snapshot.epoch.nextSession());
    unawaited(
      _enqueueSubtitleOp(() async {
        await _restoreSubtitleLease(prevSrc, prevLease);
        if (_disposed || gen != _subtitleAttachGen) return;
        if (subtitles != null) {
          _ownedSubtitleSource = subtitles;
        } else if (decoder case final SubtitleTrackSource subSource) {
          _ownedSubtitleSource = subSource;
        } else {
          _ownedSubtitleSource = null;
        }
      }).then((_) {
        if (_disposed || gen != _subtitleAttachGen) return;
        if (_prefs.enabled && _ownedSubtitleSource != null) {
          unawaited(
            _acquireSubtitleRenderOwnership(_ownedSubtitleSource!, gen),
          );
        }
      }),
    );
    _recomputeSnapshot();
  }

  @override
  void detachRoom(String roomKey) {
    if (_attachedRoomKey == roomKey) {
      ++_subtitleAttachGen;
      _attachedRoomKey = null;
      _activeCaption = null;
      _activeCaptionBinding = null;
      // P1-9: Capture source & lease synchronously before clearing `_ownedSubtitleSource`.
      unawaited(_cueSub?.cancel());
      _cueSub = null;
      final src = _ownedSubtitleSource;
      final lease = _renderLease;
      _ownedSubtitleSource = null;
      _renderLease = null;
      unawaited(_enqueueSubtitleOp(() => _restoreSubtitleLease(src, lease)));
    }
    _transcripts.clearRoom(roomKey);
    _sidecarMessages.remove(roomKey);
    _snapshot = _snapshot.copyWith(epoch: _snapshot.epoch.nextSession());
    emitChange();
  }

  @override
  void notifyPlaybackPaused(bool paused) {
    if (!_prefs.enabled) return;
    _recomputeSnapshot(
      overrideState: paused
          ? TranslationRuntimeState.suspended
          : TranslationRuntimeState.active,
      overrideReason: paused
          ? TranslationStateReason.userPaused
          : TranslationStateReason.none,
    );
  }

  @override
  void notifyAppBackgrounded(bool backgrounded) {
    if (!_prefs.enabled) return;
    _recomputeSnapshot(
      overrideState: backgrounded
          ? TranslationRuntimeState.suspended
          : TranslationRuntimeState.active,
      overrideReason: backgrounded
          ? TranslationStateReason.backgrounded
          : TranslationStateReason.none,
    );
  }

  @override
  void notifyScreenLocked(bool locked) {
    if (!_prefs.enabled) return;
    if (locked) {
      _recomputeSnapshot(
        overrideState: TranslationRuntimeState.suspended,
        overrideReason: TranslationStateReason.screenLocked,
      );
    } else {
      _recomputeSnapshot();
    }
  }

  @override
  void notifyUnsupportedPlayback(bool unsupported, {String reason = ''}) {
    if (!_prefs.enabled) return;
    if (unsupported) {
      _recomputeSnapshot(
        overrideState: TranslationRuntimeState.suspended,
        overrideReason: TranslationStateReason.standaloneOrCastNoAudio,
        message: reason.isEmpty ? '当前播放模式无法获取同步音频，实时翻译已暂停。已生成的字幕仍可查看。' : reason,
      );
    } else {
      _recomputeSnapshot();
    }
  }

  @override
  void notifyRecordingActive(bool active) {
    if (active) {
      // Preempt any running recording subtitle job immediately (R8).
      for (final entry in _recordingJobs.entries.toList()) {
        if (entry.value.phase == RecordingSubtitlePhase.running) {
          _recordingJobs[entry.key] = entry.value.copyWith(
            phase: RecordingSubtitlePhase.preempted,
            checkpoint: RecordingSubtitleCheckpoint(
              recordingId: entry.key,
              completedUpToUs: entry.value.processedUs,
              completedCueCount: entry.value.checkpoint?.completedCueCount ?? 0,
            ),
          );
        }
      }
    }
    if (_prefs.enabled) {
      _recomputeSnapshot(
        overrideState: active
            ? TranslationRuntimeState.degraded
            : TranslationRuntimeState.active,
        overrideReason: active
            ? TranslationStateReason.recordPreempted
            : TranslationStateReason.none,
      );
    } else {
      emitChange();
    }
  }

  @override
  bool enqueueChatMessage(
    Room room,
    ChatEvent event, {
    required bool isSuperChat,
    String? presentationId,
  }) {
    // Strictly gated by R2 global authorization formula: OFF == 0 requests.
    if (!_prefs.enabled) return false;
    final auth = _snapshot.authorization;
    if (isSuperChat && !auth.effectiveSuperChat) return false;
    if (!isSuperChat && !auth.effectiveVisibleChat) return false;
    return true;
  }

  @override
  void clearTranscript(String roomKey) {
    _transcripts.clearRoom(roomKey);
    emitChange();
  }

  @override
  String exportTranscriptTxt(String roomKey) {
    final entries = transcriptFor(roomKey);
    final buf = StringBuffer();
    for (final e in entries) {
      buf.writeln('[${_formatClockUs(e.identity.mediaStartUs.us)}]');
      if (e.translatedText != null && e.translatedText!.isNotEmpty) {
        buf.writeln(e.translatedText);
      }
      if (e.sourceText.isNotEmpty) buf.writeln(e.sourceText);
      buf.writeln();
    }
    return buf.toString();
  }

  @override
  String? exportTranscriptSrt(String roomKey) =>
      _transcripts.exportSrt(roomKey, targetOnTop: _prefs.targetOnTop);

  @override
  void updateMultiViewLease({
    required int? soundSlot,
    required List<Room?> visibleRooms,
    List<Decoder?> visibleDecoders = const [],
    required bool mixAudio,
    int? pinnedMixSlot,
    int? explicitMutedSlot,
  }) {
    final visible = {for (final room in visibleRooms.nonNulls) room.id.key};
    for (final key in _wallRooms.difference(visible)) {
      _transcripts.clearRoom(key);
      _sidecarMessages.remove(key);
    }
    _wallRooms = visible;
    if (!_prefs.enabled) {
      _revokeMultiViewLease();
      return;
    }
    int? desired;
    MultiViewLeaseMode mode = MultiViewLeaseMode.audioFollower;
    if (soundSlot == null || soundSlot < 0) {
      desired = explicitMutedSlot;
      mode = MultiViewLeaseMode.mutedExplicit;
    } else if (mixAudio) {
      desired = pinnedMixSlot;
      mode = MultiViewLeaseMode.mixPinned;
    } else {
      desired = soundSlot;
      mode = MultiViewLeaseMode.audioFollower;
    }
    if (desired != null &&
        (desired < 0 ||
            desired >= visibleRooms.length ||
            visibleRooms[desired] == null)) {
      desired = null;
    }
    final desiredRoomKey = desired == null
        ? null
        : visibleRooms[desired]?.id.key;
    final desiredDecoder = desired != null && desired < visibleDecoders.length
        ? visibleDecoders[desired]
        : null;
    // P1-6: Compare slot + roomId + decoder identity (not just slot number!).
    if (desired == _activeMultiViewLeaseSlot &&
        desiredRoomKey == _activeMultiViewRoomKey &&
        identical(desiredDecoder, _activeMultiViewDecoder) &&
        _pendingMultiViewSlot == null &&
        _multiViewDebounce == null) {
      return;
    }
    if (desired != null &&
        desired == _pendingMultiViewSlot &&
        desiredRoomKey == _pendingMultiViewRoomKey &&
        identical(desiredDecoder, _pendingMultiViewDecoder)) {
      return;
    }
    // Immediate revocation of old lease (0 concurrent speech leases) and
    // cancellation of any pending debounce timer (P1-18).
    _revokeMultiViewLease();
    if (desired == null) return;
    final targetSlot = desired;
    final targetRoom = visibleRooms[targetSlot]!;
    _pendingMultiViewSlot = targetSlot;
    _pendingMultiViewRoomKey = targetRoom.id.key;
    _pendingMultiViewDecoder = desiredDecoder;
    final gen = ++_multiViewLeaseGeneration;
    _multiViewDebounce = Timer(multiViewAcquireDebounce, () {
      _multiViewDebounce = null;
      if (gen != _multiViewLeaseGeneration || !_prefs.enabled) {
        _pendingMultiViewSlot = null;
        _pendingMultiViewRoomKey = null;
        _pendingMultiViewDecoder = null;
        return;
      }
      _pendingMultiViewSlot = null;
      _pendingMultiViewRoomKey = null;
      _pendingMultiViewDecoder = null;
      _activeMultiViewLeaseSlot = targetSlot;
      _activeMultiViewRoomKey = targetRoom.id.key;
      _activeMultiViewDecoder = desiredDecoder;
      _snapshot = _snapshot.copyWith(
        activeLease: TranslationLease(
          cellId: 'slot-$targetSlot',
          roomId: targetRoom.id.key,
          inputGeneration: gen,
          leaseGeneration: gen,
          mode: mode,
        ),
      );
      emitChange();
    });
  }

  void _revokeMultiViewLease() {
    ++_multiViewLeaseGeneration;
    _pendingMultiViewSlot = null;
    _pendingMultiViewRoomKey = null;
    _pendingMultiViewDecoder = null;
    _multiViewDebounce?.cancel();
    _multiViewDebounce = null;
    if (_activeMultiViewLeaseSlot != null || _snapshot.activeLease != null) {
      _activeMultiViewLeaseSlot = null;
      _activeMultiViewRoomKey = null;
      _activeMultiViewDecoder = null;
      _activeCaption = null;
      _activeCaptionBinding = null;
      _snapshot = _snapshot.copyWith(clearActiveLease: true);
      emitChange();
    }
  }

  @override
  Future<ProviderHealthResult> testConnection() async {
    if (_localTextApiKey.isEmpty) {
      _connectionSummary = '未配置 API 密钥';
      emitChange();
      return const ProviderHealthResult(
        ok: false,
        authenticated: false,
        latencyMs: 0,
        message: '请先配置本机 API 密钥',
        errorKind: TranslationErrorKind.authentication,
      );
    }
    _connectionSummary = '已校验本地凭据 · 就绪';
    emitChange();
    return const ProviderHealthResult(
      ok: true,
      authenticated: true,
      latencyMs: 1,
      message: '本机配置就绪',
    );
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
  }) async {
    _cloudTextProviderId = providerId;
    _cloudTextModel = textModel;
    final effectiveSpeechProvider =
        speechProviderId ?? (providerId == 'deepl' ? 'none' : providerId);
    _cloudSpeechProviderId = effectiveSpeechProvider == 'deepl'
        ? 'none'
        : effectiveSpeechProvider;
    _cloudSpeechModel = speechModel;
    if (speechSharesTextCredentials != null) {
      _cloudSpeechSharesTextCredentials =
          speechSharesTextCredentials &&
          _cloudSpeechProviderId == _cloudTextProviderId &&
          _cloudSpeechProviderId != 'none';
    } else if (_cloudSpeechProviderId != _cloudTextProviderId) {
      _cloudSpeechSharesTextCredentials = false;
    }
    if (apiKey != null) _localTextApiKey = apiKey.trim();
    if (customEndpoint != null) {
      _localTextCustomEndpoint = customEndpoint.trim();
    }
    if (speechApiKey != null) _localSpeechApiKey = speechApiKey.trim();
    if (speechEndpoint != null) {
      _localSpeechCustomEndpoint = speechEndpoint.trim();
    }
    emitChange();
  }

  @override
  Future<List<CompanionHostView>> scanCompanionHosts() async {
    emitChange();
    return _companionHosts;
  }

  @override
  Future<String> handshakeCompanion(String endpoint, String pairingCode) async =>
      '此客户端尚未接入局域网主机服务，未保存配置';

  @override
  Future<({bool ok, String message})> connectCompanionHost(
    CompanionHostView host,
  ) async => (ok: false, message: '此客户端尚未接入局域网主机服务');

  @override
  Future<void> performOfflineModelAction(OfflineModelItem item) async {
    if (!hardwareAdmitted || flavor != TranslationBuildFlavor.pureLiveAi) {
      return;
    }
    final next = switch (item.phase) {
      OfflineModelPhase.downloading => OfflineModelPhase.paused,
      _ => OfflineModelPhase.ready,
    };
    _modelPhases[item.id] = next;
    emitChange();
  }

  @override
  Future<void> deleteOfflineModel(OfflineModelItem item) async {
    if (item.inActiveUse) return;
    _modelPhases.remove(item.id);
    emitChange();
  }

  @override
  Future<void> clearOfflineCache() async {
    _modelPhases.removeWhere((_, phase) =>
        phase == OfflineModelPhase.paused || phase == OfflineModelPhase.failed);
    emitChange();
  }

  @override
  Future<void> startRecordingSubtitleJob(
    CapturedFile file,
    RecordingSubtitleExportOptions options,
  ) async {
    _recordingJobs[file.id] = RecordingSubtitleJobState(
      jobId: 'srt-${file.id}-${DateTime.now().millisecondsSinceEpoch}',
      recordingId: file.id,
      phase: RecordingSubtitlePhase.queued,
    );
    _recordingJobsActiveNotifier.value = _recordingJobs.isNotEmpty;
    emitChange();
  }

  @override
  Future<void> pauseRecordingSubtitleJob(String recordingId) async {
    final current = _recordingJobs[recordingId];
    if (current == null) return;
    _recordingJobs[recordingId] = current.copyWith(
      phase: RecordingSubtitlePhase.paused,
    );
    emitChange();
  }

  @override
  Future<void> resumeRecordingSubtitleJob(String recordingId) async {
    final current = _recordingJobs[recordingId];
    if (current == null) return;
    _recordingJobs[recordingId] = current.copyWith(
      phase: RecordingSubtitlePhase.resuming,
    );
    emitChange();
  }

  @override
  Future<void> cancelRecordingSubtitleJob(String recordingId) async {
    final current = _recordingJobs[recordingId];
    if (current == null) return;
    _recordingJobs[recordingId] = current.copyWith(
      phase: RecordingSubtitlePhase.cancelled,
    );
    emitChange();
  }

  @override
  Future<void> retryRecordingSubtitleJob(String recordingId) async {
    final current = _recordingJobs[recordingId];
    if (current == null) return;
    _recordingJobs[recordingId] = current.copyWith(
      phase: RecordingSubtitlePhase.queued,
      errorMessage: '',
    );
    emitChange();
  }

  @override
  Future<bool> shareRecordingSubtitles(RecordingSubtitleJobState job) async =>
      job.fileResults.any((f) => f.succeeded && f.outputPath.isNotEmpty);

  @override
  Future<bool> openRecordingSubtitleFolder(
    RecordingSubtitleJobState job,
  ) async => job.fileResults.any((f) => f.succeeded && f.outputPath.isNotEmpty);

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _transcripts.clearAll();
    ++_subtitleAttachGen;
    ++_multiViewLeaseGeneration;
    _pendingMultiViewSlot = null;
    _multiViewDebounce?.cancel();
    _multiViewDebounce = null;
    unawaited(_releaseSubtitleRenderOwnership());
    _activeNotifier.dispose();
    _recordingJobsActiveNotifier.dispose();
    _chatRevisionNotifier.dispose();
    unawaited(_changes.close());
  }
}

final Expando<DefaultTranslationHost> _fallbackTranslationHosts =
    Expando<DefaultTranslationHost>('fallbackTranslationHost');

TranslationHost _translationFor(Services s) =>
    s.translation ??
    (_fallbackTranslationHosts[s.library] ??= DefaultTranslationHost(
      s.library,
    ));

String _formatClockUs(int us) {
  final totalSeconds = (us / 1000000).floor().clamp(0, 359999);
  final h = totalSeconds ~/ 3600;
  final m = (totalSeconds % 3600) ~/ 60;
  final sec = totalSeconds % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
}

const Map<String, String> _translationLanguageLabels = {
  'zh-CN': '简体中文',
  'zh-TW': '繁體中文',
  'en': 'English',
  'ja': '日本語',
  'ko': '한국어',
};

const _sourceLanguageLabels = {'auto': '自动检测', ..._translationLanguageLabels};
String _langLabel(String code) => _translationLanguageLabels[code] ?? code;

OfflineLanguageMatrix? _offlineLanguages(TranslationHost host) {
  if (host.preferences.mode != TranslationMode.localOffline) return null;
  if (host case final OfflineLanguageAccess local) return local.offlineLanguages;
  return null;
}

String? _languageNotice(TranslationHost host) {
  final languages = _offlineLanguages(host);
  if (languages == null || !host.hardwareAdmitted) return null;
  final prefs = host.preferences;
  if (prefs.inputSource == TranslationInputSource.speechOnly &&
      !languages.canRecognize(prefs.sourceLanguage)) {
    return '请安装支持所选源语言的语音模型';
  }
  if (!languages.canTranslate(prefs.sourceLanguage, prefs.targetLanguage)) {
    return '未安装匹配的翻译模型';
  }
  return null;
}

TranslationEngineMode _toUiEngineMode(TranslationMode m) => switch (m) {
  TranslationMode.cloudByok => TranslationEngineMode.cloudByok,
  TranslationMode.companion => TranslationEngineMode.companion,
  TranslationMode.localOffline => TranslationEngineMode.localOffline,
};

TranslationMode _fromUiEngineMode(TranslationEngineMode m) => switch (m) {
  TranslationEngineMode.cloudByok => TranslationMode.cloudByok,
  TranslationEngineMode.companion => TranslationMode.companion,
  TranslationEngineMode.localOffline => TranslationMode.localOffline,
};

TranslationInputOrigin _toUiInputOrigin(TranslationInputSource s) =>
    switch (s) {
      TranslationInputSource.autoPreferExisting =>
        TranslationInputOrigin.autoPreferSubtitle,
      TranslationInputSource.existingSubtitleOnly =>
        TranslationInputOrigin.subtitleOnly,
      TranslationInputSource.speechOnly => TranslationInputOrigin.speechOnly,
    };

TranslationInputSource _fromUiInputOrigin(TranslationInputOrigin o) =>
    switch (o) {
      TranslationInputOrigin.autoPreferSubtitle =>
        TranslationInputSource.autoPreferExisting,
      TranslationInputOrigin.subtitleOnly =>
        TranslationInputSource.existingSubtitleOnly,
      TranslationInputOrigin.speechOnly => TranslationInputSource.speechOnly,
    };

CaptionDisplayFormat _toUiDisplayFormat(TranslationDisplayMode m) =>
    switch (m) {
      TranslationDisplayMode.bilingual => CaptionDisplayFormat.bilingual,
      TranslationDisplayMode.targetOnly => CaptionDisplayFormat.targetOnly,
      TranslationDisplayMode.sourceOnly => CaptionDisplayFormat.sourceOnly,
    };

TranslationDisplayMode _fromUiDisplayFormat(CaptionDisplayFormat f) =>
    switch (f) {
      CaptionDisplayFormat.bilingual => TranslationDisplayMode.bilingual,
      CaptionDisplayFormat.targetOnly => TranslationDisplayMode.targetOnly,
      CaptionDisplayFormat.sourceOnly => TranslationDisplayMode.sourceOnly,
    };

CaptionPreset _toUiPreset(TranslationAppearancePreset p) => switch (p) {
  TranslationAppearancePreset.clean => CaptionPreset.clean,
  TranslationAppearancePreset.cinema => CaptionPreset.cinema,
  TranslationAppearancePreset.highContrast => CaptionPreset.highContrast,
  TranslationAppearancePreset.standard => CaptionPreset.standard,
};

TranslationAppearancePreset _fromUiPreset(CaptionPreset p) => switch (p) {
  CaptionPreset.clean => TranslationAppearancePreset.clean,
  CaptionPreset.cinema => TranslationAppearancePreset.cinema,
  CaptionPreset.highContrast => TranslationAppearancePreset.highContrast,
  CaptionPreset.standard => TranslationAppearancePreset.standard,
};

CaptionAppearanceConfig _toUiAppearance(
  TranslationPreferences p, {
  TranslationDisplayMode? effectiveMode,
}) => CaptionAppearanceConfig(
      format: _toUiDisplayFormat(effectiveMode ?? p.displayMode),
      preset: _toUiPreset(p.appearancePreset),
      targetFontSize: p.targetFontSize,
      sourceFontSize: p.sourceFontSize,
      scrimOpacity: p.scrimOpacity,
      strokeEnabled: p.strokeEnabled,
      targetFirst: p.targetOnTop,
      preferLetterboxBottom: p.preferLetterboxBottom,
    );

CaptionCapabilityFlags _toUiCapabilities(TranslationCapabilities c) =>
    CaptionCapabilityFlags(
      supportsSource: c.supportsSourceText,
      supportsTarget: c.supportsTranslatedText,
      supportsBilingual: c.supportsBilingual,
      supportsSpeech: c.supportsSpeech,
      bilingualDisabledReason: c.unavailableReason.isEmpty
          ? '当前链路暂不支持双语对照'
          : c.unavailableReason,
      targetDisabledReason: c.unavailableReason.isEmpty
          ? '当前仅输出原文'
          : c.unavailableReason,
      sourceDisabledReason: c.unavailableReason.isEmpty
          ? '端到端直译源不可用'
          : c.unavailableReason,
    );

CaptionLineModel? _toUiCaptionLine(LiveCaptionEntry? entry) {
  if (entry == null) return null;
  final phase = switch (entry.phase) {
    CaptionPhase.draft => StudioCaptionPhase.draft,
    CaptionPhase.stabilized => StudioCaptionPhase.stabilized,
    CaptionPhase.committed => StudioCaptionPhase.committed,
  };
  return CaptionLineModel(
    utteranceId: entry.identity.utteranceId,
    phase: phase,
    sourceText: entry.sourceText,
    stablePrefixLength: entry.stableSourcePrefix.isEmpty
        ? null
        : entry.stableSourcePrefix.length,
    targetText: entry.translatedText,
    translationFailed:
        entry.translationStatus == CaptionTranslationStatus.failed,
  );
}

GuardBannerModel? _toGuardBanner(BuildContext context, TranslationRuntimeSnapshot snap) {
  GuardBannerModel info(String title, String message) => GuardBannerModel(
    kind: GuardBannerKind.playbackUnsupported,
    title: ClientWords.of(context, title),
    message: ClientWords.of(context, message),
    actionLabel: ClientWords.of(context, '查看设置'),
  );
  switch (snap.reason) {
    case TranslationStateReason.providerUnconfigured:
      return info('请先配置语音识别服务', snap.activeMode == TranslationMode.companion
          ? '请重新配对翻译主机。' : '请检查服务地址、密钥和模型权限。');
    case TranslationStateReason.authFailed:
      return info('翻译服务验证失败', snap.activeMode == TranslationMode.companion
          ? '请重新配对翻译主机。' : '请检查服务地址、密钥和模型权限。');
    case TranslationStateReason.providerBusy:
      return info('翻译请求过于频繁', '请稍后重试。');
    case TranslationStateReason.providerQuota:
      return info('服务商额度不足', '请检查服务商账户。调整本机预算不会增加服务商额度。');
    case TranslationStateReason.networkError:
      return info('翻译连接中断', '直播播放不受影响，已有字幕仍可查看。');
    case TranslationStateReason.hardwareUnsupported:
      return info('设备不支持本机推理', '请检查设备内存、架构和硬件解码状态。');
    case TranslationStateReason.mixAudioUnassigned:
      return info('混音中', '请选择一个窗格作为翻译声源。');
    case TranslationStateReason.allMuted:
      return info('所有画面已静音', '请选择一个窗格作为翻译声源。');
    case TranslationStateReason.speedExceeded:
      return info('当前倍速不支持实时取音', '恢复原速后将重新检查语音识别。');
    case TranslationStateReason.standaloneOrCastNoAudio:
      return info('当前播放模式不支持同步取音', '直播播放不受影响，已有字幕仍可查看。');
    case TranslationStateReason.noAudioSource:
      return info('当前线路没有可用的同步音轨', snap.capabilities.unavailableReason.isEmpty
          ? '直播播放不受影响，已有字幕仍可查看。' : snap.capabilities.unavailableReason);

    case TranslationStateReason.modelLoadFailed:
      return GuardBannerModel(
        kind: GuardBannerKind.playbackUnsupported,
        title: '请检查翻译模型和语言',
        message: snap.activeMode == TranslationMode.localOffline && snap.message.isNotEmpty
            ? snap.message : '当前模型未就绪，已生成的字幕仍可查看。',
        actionLabel: '查看设置',
      );
    case TranslationStateReason.thermalOrRtf:
      if (snap.thermalSeverity == ThermalSeverity.critical) {
        return const GuardBannerModel(
          kind: GuardBannerKind.thermalProtection,
          title: '设备过热 · 本机推理已暂停',
          message: '降温后会重新检查直播字幕。录播转写可在录制中心继续。',
          actionLabel: '查看状态',
        );
      }
      if (snap.thermalSeverity == ThermalSeverity.serious) {
        return const GuardBannerModel(
          kind: GuardBannerKind.thermalProtection,
          title: '设备温度偏高 · 已启用保护',
          message: '已立即停止预览修订并降低离线负载，绝不自动切换付费云端。',
          actionLabel: '查看状态',
        );
      }
      return const GuardBannerModel(
        kind: GuardBannerKind.rtfOverload,
        title: '已暂停预览修订',
        message: '设备计算负载较高（RTF > 0.7 持续 30s），仅在句末定稿以保障播放流畅。',
        actionLabel: '查看状态',
      );
    case TranslationStateReason.memoryLimit:
      return const GuardBannerModel(
        kind: GuardBannerKind.memoryDegraded,
        title: '本机离线已降级',
        message: 'AI 增量内存超过 500 MB 护栏，已依次释放本地译文/识别保障播录，绝不自动切换付费云端。',
        actionLabel: '查看状态',
      );
    case TranslationStateReason.recordPreempted:
      return const GuardBannerModel(
        kind: GuardBannerKind.recordingPreempted,
        title: '录制优先 · 语音翻译已暂停',
        message: '正在录制，已优先保障成片稳定。',
        actionLabel: '知道了',
      );
    case TranslationStateReason.budgetExhausted:
      if (snap.budgetStorageError) {
        return GuardBannerModel(
          kind: GuardBannerKind.budgetExhausted,
          title: ClientWords.of(context, '本机用量记录不可用'),
          message: ClientWords.of(context, '已暂停收费请求，请检查本机存储后重试。'),
          actionLabel: ClientWords.of(context, '查看设置'),
        );
      }
      return GuardBannerModel(
        kind: GuardBannerKind.budgetExhausted,
        title: ClientWords.of(context, '已达翻译预算上限'),
        message: ClientWords.of(context, '已停止新增收费请求，已有字幕记录仍可查看。'),
        actionLabel: ClientWords.of(context, '调整预算'),
      );
    default:
      return null;
  }
}

RecordingSubtitleView _toUiRecordingSubtitleView(
  String recordingId,
  RecordingSubtitleJobState? job,
) {
  if (job == null) {
    return RecordingSubtitleView(
      recordingId: recordingId,
      phase: StudioRecordingSubtitlePhase.idle,
    );
  }
  final uiPhase = switch (job.phase) {
    RecordingSubtitlePhase.idle => StudioRecordingSubtitlePhase.idle,
    RecordingSubtitlePhase.queued => StudioRecordingSubtitlePhase.queued,
    RecordingSubtitlePhase.running => StudioRecordingSubtitlePhase.running,
    RecordingSubtitlePhase.preempted =>
      StudioRecordingSubtitlePhase.yieldedForRecording,
    RecordingSubtitlePhase.paused => StudioRecordingSubtitlePhase.paused,
    RecordingSubtitlePhase.resuming => StudioRecordingSubtitlePhase.resuming,
    RecordingSubtitlePhase.completed => StudioRecordingSubtitlePhase.completed,
    RecordingSubtitlePhase.partialCompleted =>
      StudioRecordingSubtitlePhase.partialCompleted,
    RecordingSubtitlePhase.failed => StudioRecordingSubtitlePhase.failed,
    RecordingSubtitlePhase.cancelled => StudioRecordingSubtitlePhase.cancelled,
  };
  final totalCues = job.fileResults.fold<int>(
    job.checkpoint?.completedCueCount ?? 0,
    (prev, r) => math.max(prev, r.cueCount),
  );
  return RecordingSubtitleView(
    recordingId: recordingId,
    phase: uiPhase,
    stageLabel: job.fastModeFallbackReason == 'local_log_only'
        ? '本地原文 · 日志校验失败'
        : job.usedFastMode ? '快速模式 · 复用录制字幕日志' : '音轨后处理 · 识别与翻译',
    progress: job.progress,
    progressTimeLabel: job.totalUs.us > 0
        ? '${_formatClockUs(job.processedUs.us)} / ${_formatClockUs(job.totalUs.us)}'
        : '',
    fallbackNotice: switch (job.fastModeFallbackReason) {
      '' => null,
      'local_log_only' => null,
      'timeline_target_language_mismatch' || 'target_language_mismatch' ||
      'source_language_mismatch' => '字幕日志语种与本次选择不同，已切换到原声转写。',
      'caption_log_missing' || 'caption_log_no_committed_cues' ||
      'incomplete_source_text_for_variant' || 'incomplete_translated_text_for_variant' =>
        '录制字幕日志缺少所需内容，已切换到原声转写。',
      _ => '字幕日志与成片未通过一致性检查，已切换到原声转写。',
    },
    checkpointLabel: job.checkpoint == null || job.phase == RecordingSubtitlePhase.completed
        ? null
        : _formatClockUs(job.checkpoint!.completedUpToUs.us),
    cueCount: totalCues,
    files: [
      for (final f in job.fileResults)
        StudioRecordingSubtitleFile(
          fileName: _basename(f.outputPath),
          succeeded: f.succeeded,
          error: f.errorMessage.isEmpty ? null : f.errorMessage,
        ),
    ],
    errorReason: job.errorMessage.isEmpty ? null : job.errorMessage,
  );
}

String _translationStatusSummary(BuildContext context, TranslationHost host) {
  final p = host.preferences;
  if (!p.enabled) return ClientWords.of(context, '已关闭');
  final mode = switch (p.mode) {
    TranslationMode.cloudByok => '云端 BYOK',
    TranslationMode.companion => '局域网翻译主机',
    TranslationMode.localOffline => '本机离线',
  };
  return '${ClientWords.of(context, mode)} · ${_langLabel(p.targetLanguage)}';
}

Future<void> _openTranslationSettings(
  BuildContext context,
  Services s, {
  VoidCallback? onChanged,
  String? currentRoomKey,
  String? currentStreamerKey,
}) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _TranslationSettingsPage(
        services: s,
        onChanged: onChanged,
        currentRoomKey: currentRoomKey,
        currentStreamerKey: currentStreamerKey,
      ),
    ),
  );
  onChanged?.call();
}

Future<void> _openCompanionPairingPage(
  BuildContext context,
  Services s, {
  bool television = false,
}) async {
  final origin = television ? FocusManager.instance.primaryFocus : null;
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          _CompanionPairingPage(services: s, television: television),
    ),
  );
  if (!context.mounted || origin == null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted || ModalRoute.isCurrentOf(context) != true ||
        origin.context == null || !origin.canRequestFocus) return;
    origin.requestFocus();
  });
}

Future<void> _openGlossaryPage(
  BuildContext context,
  Services s, {
  String? currentRoomKey,
  String? currentStreamerKey,
}) async {
  await Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => _GlossaryPage(
        services: s,
        currentRoomKey: currentRoomKey,
        currentStreamerKey: currentStreamerKey,
      ),
    ),
  );
}

// Offsets belong to separate clocks. A repeated press can arrive before the
// controls rebuild, so take both the domain and the latest value at dispatch.
int? _stepCaptionOffset(TranslationHost host, int? delta) {
  final current = host.preferences;
  final speech = _isSpeechOffsetDomain(host);
  final value = speech ? current.speechOffsetMs : current.subtitleOffsetMs;
  final next = delta == null ? 0 : TranslationPreferences.clampOffsetMs(value + delta);
  if (next == value) return null;
  host.updateAppearancePreferences(speech
      ? current.copyWith(speechOffsetMs: next)
      : current.copyWith(subtitleOffsetMs: next));
  return next;
}

bool _canRetryTranslation(TranslationHost host, String? roomKey, TranslationRuntimeSnapshot snapshot) =>
    roomKey != null && host is TranslationFailureRecovery &&
    (host as TranslationFailureRecovery).canRetryTranslation(roomKey, snapshot);

({GuardBannerModel? banner, VoidCallback? activate}) _translationNotice(
  BuildContext context, TranslationHost host, TranslationRuntimeSnapshot snap, {
  required String? roomKey,
  required VoidCallback openSettings,
  required VoidCallback openPairing,
  required VoidCallback openBudget,
  required VoidCallback dismiss,
  VoidCallback? transcript,
  VoidCallback? restoreSpeed,
}) {
  final banner = _toGuardBanner(context, snap);
  if (banner == null || !host.preferences.enabled) return (banner: null, activate: null);
  var activate = openSettings;
  var label = '查看设置';
  if (_canRetryTranslation(host, roomKey, snap)) {
    label = '重试';
    activate = () => unawaited(
        (host as TranslationFailureRecovery).retryTranslation(roomKey!, snap));
  } else if (snap.reason == TranslationStateReason.standaloneOrCastNoAudio && transcript != null) {
    label = '字幕记录';
    activate = transcript;
  } else if (snap.reason == TranslationStateReason.speedExceeded && restoreSpeed != null) {
    label = '恢复原速';
    activate = restoreSpeed;
  } else if (snap.reason == TranslationStateReason.recordPreempted) {
    label = '知道了';
    activate = dismiss;
  } else if (snap.reason == TranslationStateReason.budgetExhausted && !snap.budgetStorageError) {
    label = '调整预算';
    activate = openBudget;
  } else if ((snap.reason == TranslationStateReason.authFailed ||
          snap.reason == TranslationStateReason.providerUnconfigured) &&
      snap.activeMode == TranslationMode.companion) {
    label = '局域网翻译主机';
    activate = openPairing;
  }
  final dispatch = activate;
  return (
    banner: GuardBannerModel(
      kind: banner.kind,
      title: ClientWords.of(context, banner.title),
      message: ClientWords.of(context, banner.message),
      actionLabel: ClientWords.of(context, label),
    ),
    activate: () {
      final latest = host.snapshot;
      if (!context.mounted || ModalRoute.isCurrentOf(context) == false ||
          !host.preferences.enabled || latest.reason != snap.reason ||
          latest.epoch != snap.epoch || latest.activeMode != snap.activeMode ||
          latest.activeLease != snap.activeLease) return;
      dispatch();
    },
  );
}

Future<void> _chooseTranslationBudget(BuildContext context, TranslationHost host,
    {VoidCallback? onChanged, bool television = false}) async {
  final choice = await _systemChoice(context, television, ClientWords.of(context, '调整预算'),
      [ClientWords.of(context, '单次直播会话上限'), ClientWords.of(context, '每日预算上限')]);
  if (choice == null || !context.mounted || host.preferences.mode != TranslationMode.cloudByok) return;
  await _changeTranslationBudget(context, host, session: choice == 0, onChanged: onChanged);
}

Future<void> _changeTranslationBudget(BuildContext context, TranslationHost host,
    {required bool session, VoidCallback? onChanged}) async {
    final p = host.preferences;
    final current = session ? p.sessionBudgetCents : p.dailyBudgetCents;
    final max = session ? 10000 : 100000;
    final raw = await ask(
      context,
      ClientWords.of(context, session ? '单次直播会话上限' : '每日预算上限') + ' (CNY)',
      ClientWords.of(context, '0 表示不限，最多两位小数'),
      initial: current > 0 ? (current / 100).toStringAsFixed(2) : '0',
    );
    if (raw == null || !context.mounted) return;
    final cents = parseTranslationBudgetCents(raw, maxCents: max * 100);
    if (cents == null) {
      notice(context, ClientWords.of(context, '请输入 0 至 {max} 元的金额，最多两位小数',
          args: {'max': max}));
      return;
    }
    // Other settings can change while the dialog is open.
    host.updatePreferences(host.preferences.copyWith(
      dailyBudgetCents: session ? null : cents,
      sessionBudgetCents: session ? cents : null,
    ));
    onChanged?.call();
  }

Future<void> _openTranslationControlSheet(
  BuildContext context,
  Services s, {
  required String roomKey,
  String? streamerKey,
  required bool locked,
  required bool lateral,
  required VoidCallback onEnterPositionEdit,
  required VoidCallback onOpenTranscript,
  VoidCallback? restoreSpeed,
  VoidCallback? onChanged,
}) async {
  final host = _translationFor(s);
  // Draft text, playback ticks and chat updates do not change the drawer.
  final controls = host.changes.map((_) {
    final snap = host.snapshot;
    final c = snap.capabilities;
    return (
      host.preferences, _isSpeechOffsetDomain(host), host.transcriptFor(roomKey).length,
      snap.reason, snap.activeMode, snap.thermalSeverity, snap.budgetStorageError, snap.message,
      snap.epoch, snap.activeLease, _canRetryTranslation(host, roomKey, snap),
      c.supportsSourceText, c.supportsTranslatedText, c.supportsBilingual,
      c.supportsSpeech, c.unavailableReason,
    );
  }).distinct();
  Widget buildBody(BuildContext sheetCtx) => StreamBuilder<Object>(
    stream: controls,
    builder: (ctx, _) {
      final p = host.preferences;
      final snap = host.snapshot;
      final isSpeechDomain = _isSpeechOffsetDomain(host);
      final offsetMs = isSpeechDomain ? p.speechOffsetMs : p.subtitleOffsetMs;
      final roomGlossaryCount = p.glossary.where((g) {
        if (g.scope == GlossaryScope.global) return true;
        if (g.scope == GlossaryScope.room) return g.roomKey == roomKey;
        if (g.scope == GlossaryScope.streamer) {
          return streamerKey != null && g.streamerKey == streamerKey;
        }
        return false;
      }).length;
      bool dismiss() {
        if (!sheetCtx.mounted || ModalRoute.isCurrentOf(sheetCtx) != true) return false;
        Navigator.pop(sheetCtx);
        return context.mounted;
      }
      void settings() {
        if (!dismiss()) return;
        unawaited(_openTranslationSettings(context, s, onChanged: onChanged,
            currentRoomKey: roomKey, currentStreamerKey: streamerKey));
      }
      void history() {
        if (dismiss()) onOpenTranscript();
      }
      final guard = _translationNotice(ctx, host, snap,
        roomKey: roomKey, dismiss: () { dismiss(); }, openSettings: settings,
        transcript: history, restoreSpeed: restoreSpeed,
        openBudget: () => unawaited(_chooseTranslationBudget(sheetCtx, host, onChanged: onChanged)),
        openPairing: () {
          if (dismiss()) unawaited(_openCompanionPairingPage(context, s));
        },
      );
      return TranslateControlSheet(
        enabled: p.enabled,
        statusBadge: _translationStatusSummary(ctx, host),
        inputOrigin: _toUiInputOrigin(p.inputSource),
        targetLanguageLabel: _langLabel(p.targetLanguage),
        displayFormat: _toUiDisplayFormat(p.displayMode),
        capabilities: _toUiCapabilities(
          p.enabled
              ? snap.capabilities
              : const TranslationCapabilities(
                  supportsCaptionOverlay: true,
                  supportsTextTranslation: true,
                  supportsSpeech: true,
                  supportsSourceText: true,
                  supportsTranslatedText: true,
                ),
        ),
        offsetMs: offsetMs,
        isSpeechOffsetDomain: isSpeechDomain,
        translateSuperChat: p.translateSuperChat,
        translateChat: p.translateVisibleChat,
        transcriptCount: host.transcriptFor(roomKey).length,
        glossaryCount: roomGlossaryCount,
        locked: locked,
        lateral: lateral,
        guardBanner: guard.banner,
        onGuardAction: guard.activate,
        onClose: () { dismiss(); },
        onToggleEnabled: (v) {
          unawaited(host.setSessionEnabled(v));
          onChanged?.call();
        },
        onPickInputOrigin: () async {
          final choice = await _systemChoice(sheetCtx, false, ClientWords.of(sheetCtx, '输入来源'), [
            ClientWords.of(sheetCtx, '自动（优先已有字幕）'),
            ClientWords.of(sheetCtx, '仅已有字幕'),
            ClientWords.of(sheetCtx, '语音实时识别'),
          ], selected: p.inputSource.index);
          if (choice == null || !sheetCtx.mounted || ModalRoute.isCurrentOf(sheetCtx) != true) return;
          host.updatePreferences(
            host.preferences.copyWith(inputSource: TranslationInputSource.values[choice]),
          );
          onChanged?.call();
        },
        onPickTargetLanguage: () async {
          final keys = _translationLanguageLabels.keys.toList();
          final choice = await _systemChoice(
            sheetCtx,
            false,
            ClientWords.of(sheetCtx, '目标语言'),
            _translationLanguageLabels.values.toList(),
            selected: keys.indexOf(p.targetLanguage),
          );
          if (choice == null || !sheetCtx.mounted || ModalRoute.isCurrentOf(sheetCtx) != true) return;
          host.updatePreferences(host.preferences.copyWith(targetLanguage: keys[choice]));
          onChanged?.call();
        },
        onSelectFormat: (fmt) {
          host.updateAppearancePreferences(
            host.preferences.copyWith(displayMode: _fromUiDisplayFormat(fmt)),
          );
          onChanged?.call();
        },
        onAdjustOffsetMs: (delta) {
          if (_stepCaptionOffset(host, delta) != null) onChanged?.call();
        },
        onResetOffset: () {
          if (_stepCaptionOffset(host, null) != null) onChanged?.call();
        },
        onEnterPositionEdit: () {
          if (!dismiss()) return;
          onEnterPositionEdit();
        },
        onToggleSuperChat: (v) {
          host.updateAppearancePreferences(host.preferences.copyWith(translateSuperChat: v));
          onChanged?.call();
        },
        onToggleChat: (v) {
          host.updateAppearancePreferences(host.preferences.copyWith(translateVisibleChat: v));
          onChanged?.call();
        },
        onOpenTranscript: history,
        onOpenGlossary: () {
          if (!dismiss()) return;
          unawaited(
            _openGlossaryPage(
              context,
              s,
              currentRoomKey: roomKey,
              currentStreamerKey: streamerKey,
            ),
          );
        },
        onOpenSettings: settings,
      );
    },
  );

  if (lateral) {
    final screenW = MediaQuery.sizeOf(context).width;
    final drawerW = (screenW * 0.39).clamp(360.0, 540.0);
    await _roomSheet<void>(
      context,
      Builder(builder: buildBody),
      width: drawerW,
      label: ClientWords.of(context, '关闭实时翻译控制'),
    );
  } else {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.84,
      ),
      builder: buildBody,
    );
  }
}

Future<void> _openTvTranslationMenu(
  BuildContext context,
  Services s, {
  String? roomKey,
  VoidCallback? restoreSpeed,
  VoidCallback? onChanged,
}) async {
  final host = _translationFor(s);
  final langKeys = _translationLanguageLabels.keys.toList();
  // Caption drafts, chat and recording progress do not affect the TV menu.
  final updates = host.changes.map((_) {
    final snap = host.snapshot;
    final capabilities = snap.capabilities;
    return (
      host.preferences, _isSpeechOffsetDomain(host), host.companionConnectedHost,
      snap.epoch, snap.activeLease, snap.reason, snap.activeMode,
      snap.budgetStorageError, snap.thermalSeverity, snap.message,
      _canRetryTranslation(host, roomKey ?? snap.activeLease?.roomId, snap),
      capabilities.supportsSourceText, capabilities.supportsTranslatedText,
      capabilities.supportsSpeech, capabilities.unavailableReason,
    );
  }).distinct();
  var pairing = false;
  await showDialog<void>(
    context: context,
    barrierColor: const Color(0xBF040811),
    builder: (dialogCtx) => StreamBuilder<Object>(
      stream: updates,
      builder: (ctx, _) {
        final p = host.preferences;
        final snap = host.snapshot;
        final isSpeechDomain = _isSpeechOffsetDomain(host);
        final offsetMs = isSpeechDomain ? p.speechOffsetMs : p.subtitleOffsetMs;
        final rawHost = host.companionConnectedHost;
        final engineLabel = switch (p.mode) {
          TranslationMode.companion =>
            (rawHost != null && rawHost.isNotEmpty) ? rawHost : ClientWords.of(ctx, '局域网翻译主机'),
          TranslationMode.cloudByok => ClientWords.of(ctx, '云端 BYOK'),
          TranslationMode.localOffline => ClientWords.of(ctx, '本机离线'),
        };
        void closeMenu() {
          if (dialogCtx.mounted && ModalRoute.isCurrentOf(dialogCtx) == true) {
            Navigator.pop(dialogCtx);
          }
        }
        Future<void> openPairing() async {
          if (pairing) return;
          pairing = true;
          try {
            await _openCompanionPairingPage(dialogCtx, s, television: true);
          } finally {
            pairing = false;
          }
        }
        final activeRoom = roomKey ?? snap.activeLease?.roomId;
        final guard = _translationNotice(ctx, host, snap,
          roomKey: activeRoom, openPairing: openPairing, dismiss: closeMenu,
          restoreSpeed: restoreSpeed,
          openBudget: () => unawaited(_chooseTranslationBudget(dialogCtx, host, onChanged: onChanged, television: true)),
          openSettings: () => unawaited(_openTranslationSettings(dialogCtx, s,
              currentRoomKey: activeRoom, onChanged: onChanged)),
        );
        return TvTranslationMenuDialog(
          guardBanner: guard.banner,
          onGuardAction: guard.activate,
          systemBack: s.operatingSystem == 'android',
          rowStyle: _tvMenuText(ctx),
          headingStyle: _tvMenuHeading(ctx),
          enabled: p.enabled,
          inputOrigin: _toUiInputOrigin(p.inputSource),
          engineMode: _toUiEngineMode(p.mode),
          engineLabel: engineLabel,
          sourceLanguageLabel: _sourceLanguageLabels[p.sourceLanguage] ?? p.sourceLanguage,
          onCycleSourceLanguage: (delta) {
            final current = host.preferences;
            final keys = _sourceLanguageLabels.keys.toList();
            final i = keys.indexOf(current.sourceLanguage);
            final next = i < 0 ? 0 : (i + delta) % keys.length;
            host.updatePreferences(current.copyWith(sourceLanguage: keys[next]));
          },
          targetLanguageLabel: _langLabel(p.targetLanguage),
          displayFormat: _toUiDisplayFormat(
            p.enabled ? snap.capabilities.resolveDisplayMode(p.displayMode) : p.displayMode,
          ),
          capabilities: _toUiCapabilities(
            p.enabled
                ? snap.capabilities
                : const TranslationCapabilities(
                    supportsCaptionOverlay: true,
                    supportsTextTranslation: true,
                    supportsSpeech: true,
                    supportsSourceText: true,
                    supportsTranslatedText: true,
                  ),
          ),
          offsetMs: offsetMs,
          onToggleEnabled: (v) {
            unawaited(host.setSessionEnabled(v));
          },
          onChangeInputOrigin: (o) {
            host.updatePreferences(
              host.preferences.copyWith(inputSource: _fromUiInputOrigin(o)),
            );
          },
          onChangeEngineMode: (m) {
            host.updatePreferences(host.preferences.copyWith(mode: _fromUiEngineMode(m)));
          },
          onCycleTargetLanguage: (delta) {
            final current = host.preferences;
            final index = langKeys.indexOf(current.targetLanguage);
            final next = index < 0 ? (delta > 0 ? 0 : langKeys.length - 1)
                : (index + delta) % langKeys.length;
            host.updatePreferences(current.copyWith(targetLanguage: langKeys[next]));
          },
          onChangeDisplayFormat: (f) {
            host.updatePreferences(
              host.preferences.copyWith(displayMode: _fromUiDisplayFormat(f)),
            );
          },
          onAdjustOffsetMs: (delta) {
            _stepCaptionOffset(host, delta);
          },
          onOpenCompanionPairing: openPairing,
          onClose: closeMenu,
        );
      },
    ),
  );
  if (context.mounted) onChanged?.call();
}

Future<void> _openRecordingSubtitleConfig(
  BuildContext context,
  Services s,
  CapturedFile file,
) async {
  final host = _translationFor(s);
  if (host.preferences.mode == TranslationMode.localOffline) {
    if (host case final OfflineModelInventory inventory) {
      await inventory.inspectOfflineModels();
      if (!context.mounted) return;
    }
  }
  final p = host.preferences;
  // P1-29: Resolve recording-specific capabilities independently of live session!
  final caps = host.recordingCapabilities;
  final languages = _offlineLanguages(host);
  final hasLog = host.supportsFastLogReuseFor(file);
  if (!caps.supportsRecordingSrt && !hasLog) {
    if (context.mounted) {
      notice(context, '当前引擎组合不支持录播音轨转写，请先配置支持语音识别的云端服务商、局域网主机或离线模型');
    }
    return;
  }
  final options = await showDialog<RecordingSubtitleExportOptions>(
    context: context,
    builder: (_) => RecordingSubtitleConfigDialog(
      recordingTitle: file.name,
      capabilities: _toUiCapabilities(caps),
      engineSummary: switch (p.mode) {
        TranslationMode.cloudByok => '云端 BYOK',
        TranslationMode.companion => '局域网翻译主机',
        TranslationMode.localOffline => 'PureLive AI 本机离线',
      },
      dailyBudgetCents: p.mode == TranslationMode.cloudByok ? p.dailyBudgetCents : null,
      initialSourceLanguage: p.sourceLanguage,
      initialTargetLanguage: p.targetLanguage,
      supportsFastLogMode: hasLog,
      canTranscribe: caps.supportsRecordingSrt,
      languageProblem: languages == null ? null : (source, target, translate) {
        if (!languages.canRecognize(source)) {
          return '当前语音模型不支持该原声语言，请调整语言或安装识别模型。';
        }
        if (translate && !languages.canTranslate(source, target, fromSpeech: true)) {
          return '识别与翻译模型没有匹配的语对，请调整语言，或取消译文并勾选仅原文。';
        }
        return null;
      },
    ),
  );
  if (options == null) return;
  if (!options.logOnly &&
      (host.preferences.mode != p.mode || !host.recordingCapabilities.supportsRecordingSrt)) {
    if (context.mounted) notice(context, '翻译引擎已变化，请重新确认字幕设置');
    return;
  }
  await host.startRecordingSubtitleJob(file, options);
  if (context.mounted) {
    notice(context, '已创建字幕任务，直播录制优先');
  }
}

class _TranslationSettingsPage extends StatefulWidget {
  const _TranslationSettingsPage({
    required this.services,
    this.onChanged,
    this.currentRoomKey,
    this.currentStreamerKey,
  });

  final Services services;
  final VoidCallback? onChanged;
  final String? currentRoomKey;
  final String? currentStreamerKey;

  @override
  State<_TranslationSettingsPage> createState() =>
      _TranslationSettingsPageState();
}

class _TranslationSettingsPageState extends State<_TranslationSettingsPage> {
  @override
  void initState() {
    super.initState();
    final host = _host;
    if (host case final TranslationUsageAccess usage) {
      usage.refreshTranslationUsage();
    }
    if (host.flavor == TranslationBuildFlavor.pureLiveAi) {
      if (host case final OfflineModelInventory inventory) {
        unawaited(inventory.inspectOfflineModels());
      }
    }
  }

  bool _testing = false;
  TranslationHost get _host => _translationFor(widget.services);

  Future<void> _editCloudProvider() async {
    final choice = await _systemChoice(
      context,
      false,
      '选择云端翻译与语音服务商',
      const [
        'OpenAI 兼容（文本 + 语音 Whisper）',
        'DeepL 文本翻译（仅文本 · 禁用语音外发）',
        'DeepL 文本翻译 + OpenAI 独立语音凭据',
      ],
      selected: _host.cloudTextProviderId == 'deepl'
          ? (_host.cloudSpeechProviderId == 'openai-compatible' ? 2 : 1)
          : 0,
    );
    if (choice == null || !mounted) return;
    if (choice == 0) {
      await _host.saveCloudConfig(
        providerId: 'openai-compatible',
        textModel: 'gpt-4o-mini',
        speechProviderId: 'openai-compatible',
        speechModel: 'whisper-1',
      );
    } else if (choice == 1) {
      await _host.saveCloudConfig(
        providerId: 'deepl',
        textModel: 'deepl-api',
        speechProviderId: 'none',
        speechModel: '',
      );
    } else {
      await _host.saveCloudConfig(
        providerId: 'deepl',
        textModel: 'deepl-api',
        speechProviderId: 'openai-compatible',
        speechModel: 'whisper-1',
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> _editApiKeyAndEndpoint() async {
    final textProvider = _host.cloudTextProviderId;
    final speechProvider = _host.cloudSpeechProviderId;
    final speechActive = speechProvider != 'none';
    final canShareTextCreds =
        speechActive &&
        speechProvider == textProvider &&
        textProvider != 'deepl';
    bool shareTextCredentials =
        canShareTextCreds && _host.cloudSpeechSharesTextCredentials;
    String keyVal = '';
    String endpointVal = '';
    String speechKeyVal = '';
    String speechEndpointVal = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('API 密钥与地址（$textProvider）'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '密钥与自定义地址仅保存在本机安全凭据库，绝不随 WebDAV 或局域网同步导出；文本与语音配置整体隔离，绝不交叉拼装。',
                  style: TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 12),
                TextField(
                  obscureText: true,
                  onChanged: (v) => keyVal = v,
                  decoration: InputDecoration(
                    labelText: '$textProvider 文本 API Key（留空保持不变）',
                    hintText: textProvider == 'deepl'
                        ? 'xxxxxxxx:fx'
                        : 'sk-...',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => endpointVal = v,
                  decoration: InputDecoration(
                    labelText: '$textProvider 文本 Base URL（可选）',
                    hintText: textProvider == 'deepl'
                        ? 'https://api-free.deepl.com/v2'
                        : 'https://api.openai.com/v1',
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (canShareTextCreds) ...[
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: const Text(
                      '语音整体复用文本凭据与端点',
                      style: TextStyle(fontSize: 13),
                    ),
                    subtitle: const Text(
                      '关闭后可为语音识别配置完全独立的 API Key 与 Base URL',
                      style: TextStyle(fontSize: 11.5),
                    ),
                    value: shareTextCredentials,
                    onChanged: (v) =>
                        setDialogState(() => shareTextCredentials = v ?? false),
                  ),
                ],
                // P0-1: Always allow independent speech credentials whenever
                // speech is enabled and not explicitly sharing text creds!
                if (speechActive && !shareTextCredentials) ...[
                  const SizedBox(height: 10),
                  TextField(
                    obscureText: true,
                    onChanged: (v) => speechKeyVal = v,
                    decoration: InputDecoration(
                      labelText: '$speechProvider 独立语音 API Key（留空保持不变）',
                      hintText: 'sk-...',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    onChanged: (v) => speechEndpointVal = v,
                    decoration: InputDecoration(
                      labelText: '$speechProvider 独立语音 Base URL（可选）',
                      hintText: 'https://api.openai.com/v1',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const AstraText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const AstraText('保存'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    // P0-1: Preserve selected text & speech providers + explicit sharing flag strictly!
    await _host.saveCloudConfig(
      providerId: textProvider,
      textModel: _host.cloudTextModel,
      speechProviderId: speechProvider,
      speechModel: _host.cloudSpeechModel,
      speechSharesTextCredentials: shareTextCredentials,
      apiKey: keyVal.trim().isEmpty ? null : keyVal.trim(),
      customEndpoint: endpointVal.trim().isEmpty ? null : endpointVal.trim(),
      speechApiKey: !shareTextCredentials && speechKeyVal.trim().isNotEmpty
          ? speechKeyVal.trim()
          : null,
      speechEndpoint:
          !shareTextCredentials && speechEndpointVal.trim().isNotEmpty
          ? speechEndpointVal.trim()
          : null,
    );
    if (mounted) {
      notice(context, '已安全保存到本机凭据库');
      setState(() {});
    }
  }

  Future<void> _editBudget({bool session = false}) =>
      _changeTranslationBudget(context, _host, session: session, onChanged: widget.onChanged);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: _host.changes,
      builder: (ctx, _) {
        final p = _host.preferences;
        final snap = _host.snapshot;
        final roomKeys = p.glossary
            .where((g) => g.scope == GlossaryScope.room)
            .map((g) => g.roomKey)
            .toSet();
        String limit(int cents) => cents <= 0
            ? ClientWords.of(context, '不限')
            : '¥${(cents / 100).toStringAsFixed(2)}';
        final budgetLabel = limit(p.dailyBudgetCents);
        final amount = (snap.dailyCostCents / 100.0).toStringAsFixed(2);
        final usageLabel = snap.budgetStorageError
            ? ClientWords.of(context, '本机用量记录不可用')
            : [
                '≈ ¥$amount',
                ClientWords.of(context, '直播与录播合计'),
                ClientWords.of(context, snap.serverUsageAvailable
                    ? '含服务端返回的用量' : '本机估算'),
              ].join(' · ');
        final guard = _toGuardBanner(context, snap);
        VoidCallback? recover;
        var label = '查看设置';
        final currentRoom = widget.currentRoomKey ?? snap.activeLease?.roomId;
        if (_canRetryTranslation(_host, currentRoom, snap)) {
          label = '重试';
          recover = () => unawaited(
              (_host as TranslationFailureRecovery).retryTranslation(currentRoom!, snap));
        } else if (snap.reason == TranslationStateReason.budgetExhausted &&
            !snap.budgetStorageError && p.mode == TranslationMode.cloudByok) {
          label = '调整预算';
          recover = () => unawaited(_chooseTranslationBudget(context, _host,
              onChanged: widget.onChanged, television: widget.services.televisionLayout));
        } else if (snap.reason == TranslationStateReason.authFailed ||
            snap.reason == TranslationStateReason.providerUnconfigured) {
          if (p.mode == TranslationMode.companion) {
            label = '局域网翻译主机';
            recover = () => unawaited(_openCompanionPairingPage(context, widget.services,
                television: widget.services.televisionLayout));
          } else if (p.mode == TranslationMode.cloudByok) {
            label = '检查配置';
            recover = _editApiKeyAndEndpoint;
          }
        }
        return TranslationSettingsPanel(
          onBack: () => Navigator.pop(context),
          isAiEdition: _host.flavor == TranslationBuildFlavor.pureLiveAi,
          mode: _toUiEngineMode(p.mode),
          targetLanguageLabel: _langLabel(p.targetLanguage),
          sourceLanguageLabel: _sourceLanguageLabels[p.sourceLanguage] ?? p.sourceLanguage,
          languageNotice: _languageNotice(_host),
          onPickSourceLanguage: () async {
            final keys = _sourceLanguageLabels.keys.toList();
            final choice = await _systemChoice(
              context, false, '源语言', _sourceLanguageLabels.values.toList(),
              selected: keys.indexOf(p.sourceLanguage),
            );
            if (choice == null || !mounted) return;
            _host.updatePreferences(_host.preferences.copyWith(sourceLanguage: keys[choice]));
            widget.onChanged?.call();
          },
          preferExistingSubtitles: p.preferExistingSubtitles,
          appearance: _toUiAppearance(p),
          silenceGate: p.silenceGateLevel == SilenceGateLevel.strict
              ? StudioSilenceGateLevel.strictMusic
              : StudioSilenceGateLevel.standard,
          cloudProviderSummary: _host.cloudProviderSummary,
          maskedApiKey: _host.maskedApiKey,
          connectionSummary: _host.connectionSummary,
          testingConnection: _testing,
          usageSummary: usageLabel,
          budgetLimitLabel: budgetLabel,
          glossaryRoomCount: roomKeys.length,
          glossaryEntryCount: p.glossary.length,
          offlineModels: _host.offlineModels,
          deviceRamGb: _host.deviceRamGb,
          hardwareAdmitted: _host.hardwareAdmitted,
          thermalStatus: switch (_host) {
            OfflineThermalStatus source => source.thermalStatus,
            _ => null,
          },
          hardwareAdmissionNote: switch (_host) {
            OfflineModelInventory inventory => inventory.offlineAdmissionNote,
            _ => null,
          },
          estimatedRuntimeRamMb: _host.estimatedRuntimeRamMb,
          diskCommittedMb: _host.diskCommittedMb,
          diskReservedTotalMb: _host.diskReservedTotalMb,
          companionHosts: _host.companionHosts,
          companionConnectedHost: _host.companionConnectedHost,
          showAppleTranslationOption: widget.services.operatingSystem == 'ios',
          showWindowsBridgeOption: widget.services.operatingSystem == 'windows',
          guardBanner: guard == null || !p.enabled ? null : GuardBannerModel(
            kind: guard.kind,
            title: ClientWords.of(context, guard.title),
            message: ClientWords.of(context, guard.message),
            actionLabel: ClientWords.of(context, label),
          ),
          onGuardAction: recover,
          onModeChanged: (m) {
            _host.updatePreferences(_host.preferences.copyWith(mode: _fromUiEngineMode(m)));
            widget.onChanged?.call();
          },
          onPickTargetLanguage: () async {
            final keys = _translationLanguageLabels.keys.toList();
            final choice = await _systemChoice(
              context,
              false,
              '默认目标语言',
              _translationLanguageLabels.values.toList(),
              selected: keys.indexOf(p.targetLanguage),
            );
            if (choice == null || !mounted) return;
            _host.updatePreferences(_host.preferences.copyWith(targetLanguage: keys[choice]));
            widget.onChanged?.call();
          },
          onTogglePreferExistingSubtitles: (v) {
            _host.updatePreferences(_host.preferences.copyWith(preferExistingSubtitles: v));
            widget.onChanged?.call();
          },
          onConfigureCloudProvider: _editCloudProvider,
          onConfigureApiKeyAndEndpoint: _editApiKeyAndEndpoint,
          onTestConnection: () async {
            setState(() => _testing = true);
            try {
              final mode = _host.preferences.mode;
              final res = await _host.testConnection();
              if (mounted && _host.preferences.mode == mode) {
                if (mode == TranslationMode.localOffline) {
                  notice(context, res.message.isEmpty ? '本机模型试加载结束' : res.message);
                  return;
                }
                notice(
                  context,
                  res.ok
                      ? '鉴权通过 · 延迟 ${res.latencyMs} ms${res.supportsNativeFinal ? ' · 支持原生 final' : ''}'
                      : '连接失败：${res.message}',
                );
              }
            } finally {
              if (mounted) setState(() => _testing = false);
            }
          },
          onConfigureBudget: () => _editBudget(),
          onConfigureSessionBudget: () => _editBudget(session: true),
          sessionBudgetLabel: limit(p.sessionBudgetCents),
          onAppearanceChanged: (app) {
            _host.updateAppearancePreferences(
              _host.preferences.copyWith(
                displayMode: _fromUiDisplayFormat(app.format),
                appearancePreset: _fromUiPreset(app.preset),
                targetFontSize: app.targetFontSize,
                sourceFontSize: app.sourceFontSize,
                scrimOpacity: app.scrimOpacity,
                strokeEnabled: app.strokeEnabled,
                targetOnTop: app.targetFirst,
                preferLetterboxBottom: app.preferLetterboxBottom,
              ),
            );
            widget.onChanged?.call();
          },
          onPickSilenceGate: () async {
            final choice = await _systemChoice(context, false, '静音幻觉门控', const [
              '标准（通用直播）',
              '严格（适合歌回与纯音乐直播）',
            ], selected: p.silenceGateLevel.index);
            if (choice == null || !mounted) return;
            _host.updatePreferences(
              _host.preferences.copyWith(silenceGateLevel: SilenceGateLevel.values[choice]),
            );
            widget.onChanged?.call();
          },
          onOpenGlossary: () => _openGlossaryPage(
            context,
            widget.services,
            currentRoomKey: widget.currentRoomKey,
            currentStreamerKey: widget.currentStreamerKey,
          ),
          onOpenCompanionPairing: () =>
              _openCompanionPairingPage(context, widget.services),
          onLearnAiEdition: () {
            showDialog<void>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('PureLive AI 手机离线增强版'),
                content: const Text(
                  'Standard 标准版保持零 ONNX 依赖以控制主包体积。'
                  '如需在手机端运行全离线 Silero VAD + Streaming Zipformer INT8 + MarianMT 翻译，'
                  '可安装独立的 PureLive AI 发行版（要求 Android ARM64 且 ≥ 6 GB RAM）。',
                ),
                actions: [
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('知道了'),
                  ),
                ],
              ),
            );
          },
          onModelPrimaryAction: (m) =>
              unawaited(_host.performOfflineModelAction(m)),
          onModelDelete: (m) => unawaited(_host.deleteOfflineModel(m)),
          onClearOfflineCache: () async {
            try {
              await _host.clearOfflineCache();
              if (mounted) notice(context, '已检查临时缓存，保留已安装模型');
            } on OfflineCacheCleanupIncomplete {
              if (mounted) notice(context, '清理未完成，请稍后再试');
            }
          },
        );
      },
    );
  }
}

class _CompanionPairingPage extends StatefulWidget {
  const _CompanionPairingPage({
    required this.services,
    this.television = false,
  });

  final Services services;
  final bool television;

  @override
  State<_CompanionPairingPage> createState() => _CompanionPairingPageState();
}

class _CompanionPairingPageState extends State<_CompanionPairingPage> {
  bool _scanning = false;
  bool _handshaking = false;
  String? _handshakeResult;
  TranslationHost get _host => _translationFor(widget.services);

  late final AppLifecycleListener _visibility;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _visibility = AppLifecycleListener(onHide: _leave, onPause: _leave, onDetach: _leave);
  }

  void _leave() {
    ++_request;
    if (_host case CompanionScanControl owner) {
      if (_scanning) owner.cancelCompanionScan();
      if (_handshaking) owner.cancelCompanionConnection();
    }
    if (mounted && (_scanning || _handshaking)) {
      setState(() {
        _scanning = false;
        _handshaking = false;
      });
    }
  }

  @override
  void dispose() {
    ++_request;
    _visibility.dispose();
    if (_host case CompanionScanControl owner) {
      if (_scanning) owner.cancelCompanionScan();
      if (_handshaking) owner.cancelCompanionConnection();
    }
    super.dispose();
  }

  bool _current(int request) =>
      mounted && request == _request && ModalRoute.isCurrentOf(context) != false;

  Future<void> _connect(String endpoint, Future<String> Function() operation) async {
    if (_handshaking || _scanning) return;
    final request = ++_request;
    setState(() {
      _handshaking = true;
      _handshakeResult = null;
    });
    try {
      final host = Uri.tryParse(endpoint.trim())?.host;
      final local = const {'localhost', '127.0.0.1', '::1'}.contains(host);
      if (!local && !await widget.services.localDevices(context, '连接局域网翻译主机')) return;
      if (!_current(request)) return;
      final result = await operation();
      if (_current(request)) setState(() => _handshakeResult = result);
    } catch (_) {
      if (_current(request)) setState(() => _handshakeResult = '连接失败，请核对主机地址和配对码');
    } finally {
      if (mounted && request == _request) setState(() => _handshaking = false);
    }
  }

  Future<void> _scan() async {
    if (_handshaking || _scanning) return;
    final request = ++_request;
    setState(() {
      _scanning = true;
      _handshakeResult = null;
    });
    try {
      if (!await widget.services.localDevices(context, '查找局域网翻译主机') ||
          !_current(request)) return;
      await _host.scanCompanionHosts();
    } catch (_) {
      if (mounted && request == _request) notice(context, '查找主机失败，可使用手动连接');
    } finally {
      if (mounted && request == _request) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The app is a Companion client. Phone input transfers only an address.
    // The actual pairing credential must come from the selected host.
    final code = _host.companionPairingCode.trim();
    return CompanionPairingPanel(
      hosts: _host.companionHosts,
      initialEndpoint: _host.companionEndpoint,
      pairingCode: code,
      qrWidget: code.isEmpty ? null : widget.services.qr?.call(
        Uri(scheme: 'purelive-companion', host: 'pair',
            queryParameters: {'code': code.replaceAll(' ', '')}).toString(),
      ),
      onScanPairing: widget.television || widget.services.scanCompanion == null
          ? null : () => widget.services.scanCompanion!(context),
      onReceiveEndpoint: widget.television
          ? () => widget.services.receiveText(context) : null,
      scanning: _scanning,
      handshaking: _handshaking,
      handshakeResult: _handshakeResult,
      television: widget.television,
      onBack: () => Navigator.pop(context),
      onScan: _scan,
      onConnectHost: (host) => _connect(host.endpoint, () async =>
          (await _host.connectCompanionHost(host)).message),
      onManualHandshake: (endpoint, code) =>
          _connect(endpoint, () => _host.handshakeCompanion(endpoint, code)),
    );
  }
}

class _GlossaryPage extends StatefulWidget {
  const _GlossaryPage({
    required this.services,
    this.currentRoomKey,
    this.currentStreamerKey,
  });

  final Services services;
  final String? currentRoomKey;
  final String? currentStreamerKey;

  @override
  State<_GlossaryPage> createState() => _GlossaryPageState();
}

class _GlossaryPageState extends State<_GlossaryPage> {
  TranslationHost get _host => _translationFor(widget.services);

  Future<void> _addEntry() async {
    String sourceTerm = '';
    String targetTerm = '';
    String sourceLang = 'ja';
    String targetLang = _host.preferences.targetLanguage;
    GlossaryScope scope = widget.currentRoomKey != null
        ? GlossaryScope.room
        : GlossaryScope.global;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('新增术语词条'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  onChanged: (v) => sourceTerm = v.trim(),
                  decoration: const InputDecoration(
                    labelText: '原文术语',
                    hintText: '例如 草 / スパチャ',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => targetTerm = v.trim(),
                  decoration: const InputDecoration(
                    labelText: '指定译名',
                    hintText: '例如 哈哈 / 醒目留言',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: sourceLang,
                  decoration: const InputDecoration(
                    labelText: '绑定源语言（防跨语种误杀）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(value: 'ja', child: Text('日语 (ja)')),
                    DropdownMenuItem(value: 'en', child: Text('英语 (en)')),
                    DropdownMenuItem(value: 'ko', child: Text('韩语 (ko)')),
                    DropdownMenuItem(value: 'zh', child: Text('中文 (zh)')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => sourceLang = v);
                  },
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<GlossaryScope>(
                  initialValue: scope,
                  decoration: const InputDecoration(
                    labelText: '作用域（房间 > 主播 > 全局）',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    if (widget.currentRoomKey != null)
                      const DropdownMenuItem(
                        value: GlossaryScope.room,
                        child: Text('当前房间'),
                      ),
                    if (widget.currentStreamerKey != null)
                      const DropdownMenuItem(
                        value: GlossaryScope.streamer,
                        child: Text('主播级'),
                      ),
                    const DropdownMenuItem(
                      value: GlossaryScope.global,
                      child: Text('全局'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => scope = v);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const AstraText('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const AstraText('保存'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true ||
        sourceTerm.isEmpty ||
        targetTerm.isEmpty ||
        !mounted) {
      return;
    }
    final p = _host.preferences;
    final entry = GlossaryEntry(
      id: '${scope.name}:$sourceLang>$targetLang:$sourceTerm:${DateTime.now().millisecondsSinceEpoch}',
      sourceTerm: sourceTerm,
      targetTerm: targetTerm,
      sourceLanguage: sourceLang,
      targetLanguage: targetLang,
      scope: scope,
      roomKey: scope == GlossaryScope.room ? (widget.currentRoomKey ?? '') : '',
      streamerKey: scope == GlossaryScope.streamer
          ? (widget.currentStreamerKey ?? '')
          : '',
    );
    _host.updatePreferences(
      p.copyWith(
        glossaryRevision: p.glossaryRevision + 1,
        glossary: [...p.glossary, entry],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<void>(
      stream: _host.changes,
      builder: (ctx, _) {
        final p = _host.preferences;
        final items = [
          for (final g in p.glossary)
            GlossaryItemView(
              id: g.id,
              sourceTerm: g.sourceTerm,
              targetTerm: g.targetTerm,
              languagePairLabel: '${g.sourceLanguage} → ${g.targetLanguage}',
              scope: switch (g.scope) {
                GlossaryScope.room => GlossaryScopeView.room,
                GlossaryScope.streamer => GlossaryScopeView.streamer,
                GlossaryScope.global => GlossaryScopeView.global,
              },
              note: g.scope == GlossaryScope.room
                  ? g.roomKey
                  : g.scope == GlossaryScope.streamer
                  ? g.streamerKey
                  : '允许随 WebDAV 偏好同步',
            ),
        ];
        return GlossaryManagerPanel(
          entries: items,
          currentRoomLabel: widget.currentRoomKey,
          onBack: () => Navigator.pop(context),
          onAddEntry: _addEntry,
          onDeleteEntry: (item) {
            final current = _host.preferences;
            final remaining = current.glossary.where((g) => g.id != item.id).toList();
            if (remaining.length == current.glossary.length) return;
            _host.updatePreferences(current.copyWith(
              glossaryRevision: current.glossaryRevision + 1,
              glossary: remaining,
            ));
          },
        );
      },
    );
  }
}

/// Convert only rows requested by the viewport or by an explicit search.
final class _TranscriptRows extends ListBase<TranscriptEntryView> {
  _TranscriptRows(this.source);
  final List<LiveCaptionEntry> source;
  @override
  int get length => source.length;
  @override
  TranscriptEntryView operator [](int index) {
    final e = source[index];
    return TranscriptEntryView(
      id: e.identity.utteranceId,
      timestampLabel: _formatClockUs(e.identity.mediaStartUs.us),
      sourceText: e.sourceText,
      targetText: e.translatedText,
    );
  }

  @override
  set length(int value) => throw UnsupportedError('Read-only transcript');
  @override
  void operator []=(int index, TranscriptEntryView value) =>
      throw UnsupportedError('Read-only transcript');
}

class _RoomTranscriptPane extends StatefulWidget {
  _RoomTranscriptPane({
    required this.services,
    required String roomKey,
    required this.onBack,
    this.returnHint,
  }) : roomKey = roomKey, super(key: ValueKey(roomKey));

  final Services services;
  final String roomKey;
  final VoidCallback onBack;
  final String? returnHint;
  @override
  State<_RoomTranscriptPane> createState() => _RoomTranscriptPaneState();
}

class _RoomTranscriptPaneState extends State<_RoomTranscriptPane> {
  late TranslationHost _host;
  late StreamSubscription<void> _changes;
  _TranscriptRows _rows = _TranscriptRows(const []);
  int _offset = 0;
  bool _truncated = false;

  @override
  void initState() {
    super.initState();
    _bind();
  }

  void _bind() {
    _host = _translationFor(widget.services);
    _read();
    _changes = _host.changes.listen((_) {
      if (mounted && _read()) setState(() {});
    });
  }

  bool _read() {
    final entries = _host.transcriptFor(widget.roomKey);
    final prefs = _host.preferences;
    final offset = _isSpeechOffsetDomain(_host)
        ? prefs.speechOffsetMs : prefs.subtitleOffsetMs;
    final truncated = _host.isTranscriptTruncated(widget.roomKey);
    final changed = !identical(entries, _rows.source);
    if (!changed && _offset == offset && _truncated == truncated) return false;
    if (changed) _rows = _TranscriptRows(entries);
    _offset = offset;
    _truncated = truncated;
    return true;
  }

  @override
  void didUpdateWidget(_RoomTranscriptPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(_host, _translationFor(widget.services))) {
      unawaited(_changes.cancel());
      _bind();
    } else if (oldWidget.roomKey != widget.roomKey) {
      _read();
    }
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  Future<void> _confirmClear() async {
    final host = _host;
    final room = widget.roomKey;
    final entries = _rows.source;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const AstraText('清空本房字幕记录？'),
        content: const AstraText('清空后无法恢复。其他房间和已导出的文件会保留。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AstraText('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const AstraText('清空')),
        ],
      ),
    );
    if (confirmed != true || !mounted || !identical(host, _host) || room != widget.roomKey) return;
    final current = host.transcriptFor(room);
    if (current.isEmpty || entries.isEmpty ||
        current.last.identity.epoch.sessionGeneration != entries.last.identity.epoch.sessionGeneration) {
      return;
    }
    host.clearTranscript(room);
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.roomKey;
    final canSave = widget.services.saveTranslation != null && _rows.isNotEmpty;
    return TranscriptDrawerPanel(
      key: ValueKey((_host, key)),
      entries: _rows,
      truncated: _truncated,
      canExportTimelineSrt: canSave && CaptionTranscriptStore.canExportSrt(_rows.source),
      offsetMs: _offset,
      returnHint: widget.returnHint,
      onBack: widget.onBack,
      onAdjustOffsetMs: (delta) {
        _stepCaptionOffset(_host, delta);
      },
      onClear: _rows.isEmpty ? null : _confirmClear,
      onExportTxt: canSave
          ? () => _exportTranslation(context, widget.services, _host, key, srt: false)
          : null,
      onExportSrt: canSave
          ? () => _exportTranslation(context, widget.services, _host, key, srt: true)
          : null,
    );
  }
}

Future<void> _exportTranslation(BuildContext context, Services services,
    TranslationHost host, String key, {required bool srt}) async {
  final value=srt?host.exportTranscriptSrt(key):host.exportTranscriptTxt(key);
  if(value==null || value.isEmpty){
    notice(context,srt?ClientWords.of(context, '当前时间轴暂无可导出的字幕'):ClientWords.of(context, '当前暂无可导出的字幕记录'));
    return;
  }
  final save=services.saveTranslation;
  if(save==null){notice(context,ClientWords.of(context, '此客户端暂不支持导出字幕'));return;}
  try{
    final saved=await save(value,srt:srt);
    if(context.mounted && saved) notice(context,srt?ClientWords.of(context, '已导出时间轴字幕 (.srt)'):ClientWords.of(context, '已导出字幕记录 (.txt)'));
  }catch(_){
    if(context.mounted) notice(context,ClientWords.of(context, '字幕保存失败，请检查目标文件夹'));
  }
}
