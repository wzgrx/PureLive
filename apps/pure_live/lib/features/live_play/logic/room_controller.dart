import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_iptv/live_iptv.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_vod/live_vod.dart';
import 'package:pure_live/app/app_log.dart';
import 'package:pure_live/app/network.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/logic/blocked_count.dart';
import 'package:pure_live/features/live_play/logic/gift_combiner.dart';
import 'package:pure_live/features/live_play/logic/membership_cards.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/platform/system_access.dart';
import 'package:pure_live/shared/danmaku/emotes.dart';
import 'package:pure_live/shared/danmaku/gift_flights.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';
import 'package:pure_live/shared/rooms/platform_texts.dart';
import 'package:pure_live/shared/rooms/play_quality.dart';
import 'package:pure_live/shared/rooms/playback_diagnostics.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/playback_preferences.dart';
import 'package:pure_live/shared/rooms/playback_telemetry.dart';
import 'package:pure_live/shared/rooms/room_gain.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/translate/translation_room_binding.dart';
import 'package:pure_live/shared/watch_history/watch_journal_recorder.dart';

part 'room_controller_lifecycle.dart';
part 'room_controller_interruption.dart';
part 'room_controller_archive.dart';
part 'room_controller_playback.dart';
part 'room_controller_danmaku.dart';
part 'room_controller_superchat.dart';

/// Where the room page is (3.x kept `isLoading`, `success`, `isLiving` and
/// `loadError` as four flags that could contradict each other).
enum RoomStage {
  /// The room detail is being fetched.
  loading,

  /// The detail could not be fetched; [LiveRoomController.failure] says why.
  failed,

  /// The platform says the room is not broadcasting (offline, banned,
  /// carousel) or did not say (pending).
  offline,

  /// On air, but no stream could be resolved (no qualities, no URLs, or the
  /// platform refused: login, region, paid); [LiveRoomController.failure].
  unplayable,

  /// A stream is open in the session; its own state says playing, buffering
  /// or failed.
  playing,
}

/// Where the room's danmaku connection is, for the chat list's empty states
/// (docs/A-界面设计/A08-弹幕界面/A08.1-弹幕列表和弹幕设置页 c2: 3.x showed the same blank list whether it was
/// connecting, connected with nobody talking, timed out or not offered).
enum ChatConnection {
  /// Not asked for (loading, offline, danmaku switched off, IPTV).
  idle,

  /// Connecting.
  connecting,

  /// Connected.
  connected,

  /// The first attempt did not answer in time; it was released and may be
  /// tried again.
  timedOut,

  /// The connection failed or ended for good; it may be tried again.
  failed,

  /// The platform has no danmaku (3.x `EmptyDanmaku`, NetEase CC).
  unsupported,
}

/// What the chat list says above its lines about Bilibili's names (task
/// B06 c1): the server masked every name (`观***`) for a connection that
/// was not logged in; some guest connections now get full names, so the hint
/// stands on the names that arrive, not on the login alone.
enum ChatNameHint {
  /// Nothing to say: not Bilibili, no danmaku, or full names.
  none,

  /// No Bilibili login and the names come masked: "访客模式下哔哩哔哩会隐藏昵称
  /// · 去登录".
  guest,

  /// A login is stored but the names still come masked: "登录已失效 ·
  /// 重新登录".
  loginExpired,
}

/// The room page's logic (3.x `LivePlayController`, `PlayerController` and
/// `DanmakuController` without GetX): room detail, qualities and lines,
/// playback, danmaku, super chats, audience and the periodic refresh.
///
/// Everything it needs is passed in, so tests drive it with fakes.
class LiveRoomController extends ChangeNotifier implements TranslationRoomBinding, TranslationPlaybackClockBinding {
  /// Creates the controller for [room] on [site]; call [start].
  new({
    required this._room,
    required LiveSite site,
    required this.session,
    required this.danmaku,
    required this.danmakuSupported,
    required this.store,
    this.archiveSiteOf,
    this.mobile = false,
    this.archiveFactory,
    ArchiveSelection? initialArchive,
    PlaybackInterruptionRegistry? interruptions,
    this.mayRestoreInterruption,
    this.toast,
    this.onProxyFailover,
    this.sleepSessionOnStart = false,
    this.minuteLength = const Duration(minutes: 1),
    this.network,
    this.emotes,
    DateTime Function()? now,
    this.refreshInterval = const Duration(seconds: 60),
    this.danmakuStartTimeout = const Duration(seconds: 30),
    bool initialAudioOnly = false,
  }) : _liveSite = site,
       _now = now ?? DateTime.now {
    _audioOnly = initialAudioOnly;
    _archiveSelection = initialArchive;
    _filter = DanmakuMessageFilter(clock: _now)..shapeOf = chatTextShaper(emotes, _room.platform);
    _statusLines = DanmakuNoticeThrottle(clock: _now);
    _watchJournal = WatchJournalRecorder(
      store: store,
      session: session,
      room: () => room,
      now: _now,
      mayStart: () => !_disposed && !_interrupted && _stage == RoomStage.playing,
    );
    _preferenceCapture = PlaybackPreferenceCapture(
      session: session,
      current: () => !_disposed && !_interrupted && !isArchive && _stage == RoomStage.playing,
    );
    _unregisterInterruption = interruptions?.register(resource: session, owner: this, suspend: _suspendForInterruption);
  }

  /// Stronger than background audio preference: the original route must still
  /// own a foreground restoration while its fresh media resolver is pending.
  final bool Function()? mayRestoreInterruption;

  /// Route/lifecycle changes invalidate a restoration already in flight.
  void reevaluateInterruptionRestoration() => _reevaluateInterruptionRestoration();

  VoidCallback? _unregisterInterruption;
  late final WatchJournalRecorder _watchJournal;
  late final PlaybackPreferenceCapture _preferenceCapture;
  bool _interrupted = false;
  bool _started = false;
  bool _initialized = false;
  Future<void>? _startFuture;
  bool _interruptionNeedsReload = false;
  double? _interruptionVolumeOverride;
  Object? _interruptionRestoring;
  int _volumeIntentRevision = 0;
  double? _heldVolumeIntent;
  _RoomInterruption? _interruptionSnapshot;
  _RoomInterruption? _pendingInterruptionRestore;

  /// Advances on every volume adjustment, including repeated boundary hits.
  int get volumeIntentRevision => _volumeIntentRevision;

  /// An explicit foreground interruption fences every old media operation.
  bool get interruptionHeld => _interrupted;

  /// The platform.
  final LiveSite _liveSite;

  /// Captured registry lookup for a replay selected from another platform.
  final LiveSite? Function(String platform)? archiveSiteOf;

  /// The source of the media shown now; the live resolver stays separately held.
  LiveSite get site => isArchive ? archiveSiteOf?.call(_archiveSelection!.recording.platform) ?? _liveSite : _liveSite;

  /// The player; the page owns it and disposes it after this controller.
  final PlaybackSession session;

  PlaybackTelemetry? _telemetry;

  /// One lazily polled source for the HUD and the playback information panel.
  PlaybackTelemetry get telemetry => _telemetry ??= PlaybackTelemetry(
    identity: () => (session.engine, session.state.source, session.state.line, session.input),
    read: () async {
      final engine = session.engine;
      if (engine case final PlaybackStatsSource source) return await source.readStats();
      return null;
    },
  );

  /// The danmaku connection of [site].
  final DanmakuConnection danmaku;

  /// Whether the platform has danmaku at all (3.x: `engine is EmptyDanmaku`).
  final bool danmakuSupported;

  /// Settings, follows, history and block lists.
  final LiveStore store;

  /// A phone: the system volume governs (3.x forced 1.0 there).
  final bool mobile;

  /// Shows a short message (the app's SnackBar).
  final void Function(String message)? toast;

  /// Optional hook notifying the proxy subscription host on stream errors so
  /// an overseas room can auto-rotate to the next fastest healthy node.
  final Future<bool> Function(String site, String reason)? onProxyFailover;

  /// Starts as a sleep session: audio only with the sleep timer of
  /// `asmrSleepMinutes` (3.x's automatic ASMR mode on Android).
  final bool sleepSessionOnStart;

  /// A minute of the sleep timer (tests shorten it).
  final Duration minuteLength;

  /// Reads the network for the first quality: mobile data uses
  /// [Settings.preferResolutionCellular] (3.x `_setDefaultResolution`);
  /// null always uses [Settings.preferResolution].
  final NetworkProbe? network;

  /// How often the room detail is fetched again while the page is open.
  final Duration refreshInterval;

  /// The bundled emoticon lists: "屏蔽只有表情的弹幕" and "屏蔽超长弹幕" read
  /// a message as the chat list draws it (D02.2 c3); null knows only the
  /// codes a message names and Unicode emoji.
  final EmoteLibrary? emotes;

  /// Whether the periodic refresh may start playback by itself now (C01.5):
  /// the background policy answers false while the app is away and the room
  /// was not playing when it left, so a broadcast that begins then makes no
  /// sound nobody asked for (3.x had no periodic refresh at all). Null
  /// always may.
  bool Function()? mayAutoStart;

  /// A refresh found the room playable while it could not start; the
  /// background policy loads it when the app is back ([takeStartWhenBack]).
  bool _startWhenBack = false;

  /// Whether a refresh left the start for the app's return; reading clears it.
  bool takeStartWhenBack() {
    final start = _startWhenBack;
    _startWhenBack = false;
    return start;
  }

  /// How long the first danmaku attempt may take (Kuaishou's poll waits up
  /// to 20 s before it tries its backup host, so 3.x's 20 s cut it off).
  final Duration danmakuStartTimeout;

  final DateTime Function() _now;
  late final DanmakuMessageFilter _filter;
  final DanmakuNoticeThrottle _notices = DanmakuNoticeThrottle();

  /// Viewer activity lines ("来了", "为主播点赞了") that leave the list by
  /// themselves, as the website's notices do; their timers are cancelled
  /// with the room.
  final List<Timer> _presenceTimers = [];

  /// The app's own status lines: the same line twice within 3 s shows once
  /// (3.x `_addStatusMessage`).
  late final DanmakuNoticeThrottle _statusLines;

  /// The chat list; it tells its own listeners of new lines, at most once a
  /// frame (B08: the controller no longer notifies for each message); at
  /// most [GiftCombiner.maxGiftLines] of its lines are gifts (D07.1).
  final ChatFeed chat = ChatFeed(giftCapacity: GiftCombiner.maxGiftLines);

  /// Merges and limits the platform's gifts into [chat] (D07.1).
  late final GiftCombiner _gifts = GiftCombiner(feed: chat, clock: _now);

  /// The gifts that fly over the picture ("飞行弹幕显示礼物", A08.12).
  late final GiftFlights _giftFlights = GiftFlights(
    clock: _now,
    emit: (message) {
      if (!_disposed && flyGifts) _flying.add(message);
    },
    streamer: () => _room.nick,
  );

  /// The messages of this room the user's blocks hid ("本场已屏蔽 N 条",
  /// D02.2 c4).
  final BlockedCount blocked = BlockedCount();
  final StreamController<LiveMessage> _flying = StreamController.broadcast(sync: true);
  final StreamController<LiveRetraction> _retractions = StreamController.broadcast(sync: true);
  late final Stream<LiveMessage> _flyingStream = _flying.stream;
  late final Stream<LiveRetraction> _retractionsStream = _retractions.stream;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  LiveQualityDiscoveryScope _qualityScope = LiveQualityDiscoveryScope();
  Timer? _refreshTimer;
  Timer? _superChatTimer;
  int _epoch = 0;
  int _danmakuEpoch = 0;
  int _danmakuRenewRevision = 0;

  /// A refresh while playing found the room off air (C01.6): on air again
  /// is a new broadcast.
  bool _sawOffline = false;

  /// The stream open is the platform's carousel video ([playCarousel]), not
  /// a broadcast; a load forgets it.
  bool _carousel = false;
  bool _disposed = false;
  int _maskedChats = 0;
  int _namedChats = 0;
  Timer? _nameHintTimer;
  bool _nameHintDismissed = false;

  /// A brief, dismissible explanation, once per room visit (not per reconnect).
  void dismissNameHint() => _dismissNameHint();

  bool _unsupportedShown = false;
  bool _historyRecorded = false;
  // C01.4: entering the room says once that the platform served another
  // tier; a refresh or a reload does not say it again.
  bool _servedToastShown = false;
  int _loggedRecovery = 0;

  /// Counts the streams handed to the session: a recovery of an older one
  /// no longer names the quality shown ([_refreshPlan]).
  int _opens = 0;

  /// G03.1: the start-up marks of entering the room (T0 is this
  /// controller's creation: the page's `initState`, or the release of a
  /// swipe); only the first load's open is timed, so a refresh, a retry or
  /// a quality switch writes no timing line. Null once handed to the
  /// session or once the first load did not open a stream.
  StartupMarks? _startup = StartupMarks();

  /// The epoch of the first load, the one [_startup] times.
  int? _startupEpoch;

  LiveRoom _room;
  final Map<String, int> _roomInfoVersions = {};
  RoomStage _stage = RoomStage.loading;
  Object? _failure;
  List<LivePlayQuality> _qualities = const [];
  int _qualityIndex = 0;
  bool _switching = false;
  bool _switchingLine = false;
  List<LiveSuperChatMessage> _superChats = const [];
  List<LiveSuperChatMessage> _superChatHistory = const [];
  final Set<LiveSuperChatMessage> _readSuperChats = HashSet.identity();
  bool _audioOnly = false;
  Timer? _sleepTimer;
  DateTime? _sleepDeadline;
  bool _sleepTimerFinished = false;
  int _sleepMinutes = 60;
  bool _sleepSession = false;
  EpgProgramme? _catchup;
  ChatConnection _chatConnection = ChatConnection.idle;
  double? _volumeBeforeMute;
  bool _danmakuSuspended = false;
  bool _localReplayed = false;

  /// The room as known now (the card's data until the detail arrives).
  @override
  SubtitleTrackSource? get translationSubtitleSource => session.subtitleTrackSource;

  @override
  Object? get translationMediaInput => session.input;

  @override
  Stream<Object?> get translationMediaInputChanges => session.inputChanges;

  @override
  Duration? get playbackPosition => _disposed ? null : session.livePosition;

  @override
  Stream<Duration> get playbackPositionChanges => _disposed ? const Stream.empty() : session.livePositionChanges;

  @override
  double get playbackRate => _disposed ? 1.0 : session.playbackRate;

  @override
  Future<double?> readDemuxerStartTimeSeconds() =>
      _disposed ? Future.syncValue(null) : session.readDemuxerStartTimeSeconds();

  @override
  bool get isPlaybackPaused => session.state.status == PlaybackStatus.paused;

  @override
  Future<bool?> readHardwareVideoDecodeActive() async {
    if (_disposed || _audioOnly) return true;
    final engine = session.engine;
    const timeout = Duration(milliseconds: 500);
    try {
      final HardwareDecodeStatus status;
      if (engine case final HardwareDecodeStatusSource hwSource) {
        status = await hwSource.readHardwareDecodeStatus().timeout(timeout);
      } else if (engine case final PlaybackStatsSource source) {
        final stats = await source.readStats().timeout(timeout);
        status = stats.hardwareDecodeStatus;
      } else {
        return null;
      }
      return switch (status) {
        HardwareDecodeStatus.zeroCopy || HardwareDecodeStatus.copy => true,
        HardwareDecodeStatus.software || HardwareDecodeStatus.fallbackToSoftware => false,
        HardwareDecodeStatus.unknown => null,
      };
    } on Object {
      return null;
    }
  }

  @override
  Future<void> reopenForAudioObservation() async {
    if (_disposed || isArchive || _stage != RoomStage.playing) return;
    if (session.input is ObservableMediaInput) return;
    if (session.state.status == PlaybackStatus.paused) return;
    final plan = session.plan;
    final lineIndex = session.state.lineIndex;
    if (plan != null && lineIndex >= 0 && lineIndex < plan.sources.length) {
      // Re-open the exact current quality/line source via MediaOpener so quality,
      // line selection, volume, and danmaku remain completely intact.
      await session.selectLine(lineIndex);
      return;
    }
    await load(preservePause: true);
  }

  @override
  LiveRoom get room => isArchive
      ? _archiveSelection!.presenter.copyWith(
          title: '${i18n('archive_tab_label')} · $archiveTitle',
          liveStatus: LiveStatus.replay,
          nick: _archiveSelection!.presenter.nick.isNotEmpty
              ? _archiveSelection!.presenter.nick
              : switch (_archive?.video) {
                  final BilibiliArchivePart v => v.archive.owner.name,
                  final DouyuVodVideo v => v.authorName,
                  final HuyaArchiveVideo v => v.authorName,
                  _ => _archiveSelection?.recording.author ?? '',
                },
          link: switch (_archiveSelection?.recording.platform) {
            'bilibili' => 'https://www.bilibili.com/video/${_archiveSelection!.recording.id}/',
            'huya' => 'https://v.huya.com/play/${_archiveSelection!.recording.id}.html',
            'douyu' => 'https://v.douyu.com/show/${_archiveSelection!.recording.id}',
            'soop' => 'https://vod.sooplive.com/player/${_archiveSelection!.recording.id}',
            'chzzk' => 'https://chzzk.naver.com/video/${_archiveSelection!.recording.id}',
            _ => _room.link,
          },
        )
      : _room;

  /// Resolves VOD on this runtime's existing session, never another player.
  final ArchivePlaybackController Function(ArchiveRecording recording)? archiveFactory;
  ArchiveSelection? _archiveSelection;
  bool _archiveOpening = false;
  bool _leavingArchive = false;
  ArchivePlaybackController? _archive;
  final ReplayPositionTracker _archiveTracker = ReplayPositionTracker();
  Future<void> _archiveRetirement = Future.value();
  Future<void> _archiveTransition = Future.value();
  int _archiveGeneration = 0;
  StreamSubscription<LiveMessage>? _archiveMessages;
  StreamSubscription<LiveRetraction>? _archiveClears;

  /// Playback-mode metadata, independent of the live resolver.
  ArchiveSelection? get archiveSelection => _archiveSelection;

  /// Current official recording controller.
  ArchivePlaybackController? get archive => _archive;

  /// The room shell is currently presenting a recording.
  bool get isArchive => _archiveSelection != null;

  /// Synthetic standalone video ids are never treated as verified live rooms.
  bool get canReturnToLive => !_room.roomId.startsWith('archive-');

  /// Outstanding metadata writes after a replay controller is released.
  Future<void> get archiveRetirement => _archiveRetirement;

  /// Main title without a repeated per-part suffix.
  String get archiveTitle => archiveDisplayTitle(switch (_archive?.video) {
    final BilibiliArchivePart v => v.archive.title,
    final ArchiveVideo v => v.title,
    _ => _archiveSelection?.recording.title ?? '',
  }, author: _archiveSelection?.recording.author ?? '');

  /// Stops live traffic and switches media on the same native playback owner.
  Future<void> playArchive(ArchiveSelection selection, {String? partId, Duration? start}) => _playArchive(
    partId == null && start == null
        ? selection
        : selection.withPlayback(partId ?? selection.partId, start ?? selection.resumeAt),
  );

  /// Saves the recording and restores the original room's live resolver.
  Future<void> leaveArchive() => _leaveArchive();

  /// Whether an external playback owner may still restore this room.
  bool get isDisposed => _disposed;

  int? _vipCount;

  /// A VIP count received in this room session, separate from real viewers.
  int? get vipCount => _vipCount;

  /// Where the page is.
  RoomStage get stage => _stage;

  /// Why [stage] is [RoomStage.failed] or [RoomStage.unplayable].
  Object? get failure => _failure;

  /// The platform's qualities, best first.
  List<LivePlayQuality> get qualities => _qualities;

  /// The quality that plays.
  int get qualityIndex => _qualityIndex;

  /// A quality switch is resolving.
  bool get switching => _switching;

  /// A line switch is opening (3.x's `isStreamSwitching` covered both: the
  /// quality and line buttons wait while either switches).
  bool get switchingLine => _switchingLine;

  /// Super chats still on display, oldest first.
  List<LiveSuperChatMessage> get superChats => _superChats;

  /// Maximum paid messages retained in this room session, including active ones.
  static const int superChatHistoryLimit = 500;

  /// This room session's paid messages, oldest first, including expired ones.
  /// Kept only in memory; a new controller starts with an empty history.
  List<LiveSuperChatMessage> get superChatHistory => _superChatHistory;

  /// Active paid messages not yet viewed in this room session.
  int get unreadSuperChatCount => _superChats.where((card) => !_readSuperChats.contains(card)).length;

  /// Viewing a super-chat list reads its current messages, without deleting them.
  void markSuperChatsRead() => _markSuperChatsRead();

  /// Chat messages for the flying layer, as they pass the filters.
  Stream<LiveMessage> get flying => _flyingStream;

  /// Messages the platform took back (the flying layer removes them).
  Stream<LiveRetraction> get retractions => _retractionsStream;

  /// What "now" is (tests fix it).
  DateTime now() => _now();

  /// Gifts appear in the chat list (B-21): the `showChatGifts` setting
  /// (A08.6 c3; the room kept it in `meta` before).
  bool get showGifts => store.settings.get(Settings.showChatGifts);

  /// The platform's valuable gifts fly over the picture (A08.12: the
  /// `danmakuShowGifts` setting, whether or not the list shows gifts).
  bool get flyGifts => store.settings.get(Settings.danmakuShowGifts);

  /// Memberships and subscriptions are also cards among the super chats
  /// (D07.2: the `superChatIncludesMembership` setting, "上舰和开会员进醒目留言").
  bool get membershipCards => store.settings.get(Settings.superChatIncludesMembership);

  /// Video is off: only the sound plays (3.x's headphone button).
  bool get audioOnly => _audioOnly;

  /// When the sleep timer stops the room, or null when it is off.
  DateTime? get sleepDeadline => _sleepDeadline;

  /// The explicitly requested stop has fired; automatic room changes must
  /// not restart playback. A new timer choice or room clears this state.
  bool get sleepTimerFinished => _sleepTimerFinished;

  /// The sleep timer's last length in minutes (3.x `closeTimes`, 60).
  int get sleepMinutes => _sleepMinutes;

  /// A sleep session runs: it keeps playing in the background until its
  /// timer ends (`shouldContinueInBackground`).
  bool get sleepSessionActive => _sleepSession && _sleepDeadline != null;

  /// The IPTV programme being replayed, or null for the live channel.
  EpgProgramme? get catchup => _catchup;

  /// Where the danmaku connection is (the chat list's empty states).
  ChatConnection get chatConnection => _chatConnection;

  /// Connects the danmaku again after a timeout or a failure (the chat
  /// list's "重新连接", U.2e c2).
  Future<void> reconnectDanmaku() => _syncDanmaku(force: true);

  /// Masked chats in one connection, with no full name among them, after
  /// which the names count as hidden ([ChatNameHint]).
  static const int maskedChatsForExpiredLogin = 3;

  /// What the chat list says about Bilibili's names (B06 c1): nothing while
  /// the names come in full, including anonymous connections; once this
  /// connection got [maskedChatsForExpiredLogin] masked names and no full
  /// one, [ChatNameHint.guest] without a login and
  /// [ChatNameHint.loginExpired] with one.
  ChatNameHint get nameHint {
    if (_nameHintDismissed || _room.platform != SiteIds.bilibili) return ChatNameHint.none;
    if (_chatConnection == ChatConnection.idle || _chatConnection == ChatConnection.unsupported) {
      return ChatNameHint.none;
    }
    if (_maskedChats < maskedChatsForExpiredLogin || _namedChats > 0) return ChatNameHint.none;
    return _signedIn ? ChatNameHint.loginExpired : ChatNameHint.guest;
  }

  /// The carousel video plays ([playCarousel]): the room is still not on
  /// air.
  bool get playingCarousel => _carousel && _stage == RoomStage.playing;

  /// The player's volume, 0 to 1.
  double get volume => session.state.volume;

  /// Whether the danmaku is closed while the app is away ([setDanmakuSuspended]).
  bool get danmakuSuspended => _danmakuSuspended;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // Real instance method so addListener/removeListener share canonical tear-off identity.
  void _archiveChanged() => _handleArchiveChanged();

  /// G02.2: one app log line per recovery attempt of the session, with its
  /// count and the failure's code (no address, no headers), also on logcat:
  /// `playback: recovering #2 buffering_stall_timeout`.
  final _failureDiagnostics = PlaybackFailureDiagnostics();

  /// A short tag of a room for the timing line (no room number in the log):
  /// the first six hex digits of the 32-bit FNV-1a hash of
  /// `platform:roomId`.
  @visibleForTesting
  static String roomTag(String platform, String roomId) {
    var hash = 0x811c9dc5;
    for (final unit in '$platform:$roomId'.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0').substring(0, 6);
  }

  /// The start-up marks for an open of [epoch], handed over once.
  StartupMarks? _takeStartup(int epoch) {
    if (epoch != _startupEpoch) return null;
    final startup = _startup;
    _startup = null;
    return startup;
  }

  bool _current(int epoch) =>
      !_disposed &&
      !_interrupted &&
      epoch == _epoch &&
      (_interruptionRestoring == null || (mayRestoreInterruption?.call() ?? true));

  Future<void> _guard(Future<void> Function() action, String what) async {
    try {
      await action();
    } on Object catch (error, stackTrace) {
      developer.log('Saving $what failed', name: 'LivePlay', error: error, stackTrace: stackTrace);
    }
  }

  /// Subscribes to the session's recoveries, danmaku and settings, loads
  /// the room and starts the periodic refresh.
  Future<void> start() {
    if (_disposed || _interrupted) return Future.value();
    return _startFuture ??= _start();
  }

  /// Fetches the room detail and plays it when it is on air (3.x
  /// `onInitPlayerState`). Also the "refresh room" action and the retry
  /// after a failed detail.
  Future<void> load({bool preservePause = false}) => _load(preservePause: preservePause);

  /// The picture's "播放轮播" (E06.2 c1, UPGRADES 1-1; 3.x could not play a
  /// carousel): a room the platform loops old videos in plays the one in
  /// rotation from the platform's `play_time` ([LivePlayUrlResolution.start]).
  /// The room stays offline in the model ([LiveRoom.isPlayableNow]), so
  /// follows and recording are untouched; the video's end is no replay's
  /// end (`onDemand` stays false): recovery asks again and gets the next
  /// video. A refresh that finds the broadcast on air loads it instead.
  Future<void> playCarousel() => _playCarousel();

  /// Shared play action, including restarting a finished recording.
  Future<void> togglePlayback() => _togglePlayback();

  /// Mutes or restores this room's last audible volume across all controls.
  Future<void> toggleMute({bool save = true, double fallback = 0.5}) => _toggleMute(save: save, fallback: fallback);

  /// Sets the player's volume; [save] keeps it as this room's volume (3.x
  /// `LiveRoomVolumeManager`, the `roomVolumes` setting).
  Future<void> setVolume(double value, {bool save = false}) => _setVolume(value, save: save);

  /// Keeps the current volume as this room's.
  Future<void> saveVolume() => _saveVolume();

  /// Turns video off or on (3.x's headphone button); the stream stays.
  Future<void> setAudioOnly({required bool enabled}) => _setAudioOnly(enabled: enabled);

  /// Shows or hides gifts in the chat list of every room (the setting).
  Future<void> setShowGifts({required bool show}) => _setShowGifts(show: show);

  /// Starts (or restarts) the sleep timer for [minutes], or stops it (3.x
  /// `applyRoomPlaybackTimer`): when it ends the room pauses.
  void setSleepTimer({required bool enabled, required int minutes}) =>
      _setSleepTimer(enabled: enabled, minutes: minutes);

  /// Replays [programme] of this IPTV channel (3.x `playCatchup`); returns
  /// the text key of the reason when it cannot, null when it plays.
  Future<String?> playCatchup(EpgProgramme programme) => _playCatchup(programme);

  /// Leaves the replay for the live channel (3.x `returnToLive`).
  Future<void> backToLive() => _backToLive();

  /// Plays quality [index] (3.x `setResolution(changeQuality)`); the old
  /// stream keeps playing until the new one resolves.
  Future<void> selectQuality(int index) => _selectQuality(index);

  /// Clears this room's tier override and resolves the current global default.
  Future<void> resetQualityPreference() => _resetQualityPreference();

  /// Clears only the stable-line override, retaining the selected tier.
  Future<void> resetLinePreference() => _resetLinePreference();

  /// Plays line [index] of the current quality; the old line plays until
  /// the new one opens.
  Future<void> selectLine(int index) => _selectLine(index);

  /// The retry button: the stream again when only playback failed, else the
  /// whole room.
  Future<void> retry() => _retry();

  /// Fetches the detail again in the background (title, audience, state):
  /// a room that comes on air starts playing, and a danmaku connection that
  /// ended (a broadcast ended and restarted, B-24) connects again.
  Future<void> refreshDetail() => _refreshDetail();

  /// "后台断开弹幕" (O01.3 R8): away from the app the danmaku connection
  /// closes; back, it connects again (what was said meanwhile is not
  /// fetched; no platform offers it).
  Future<void> setDanmakuSuspended({required bool suspended}) => _setDanmakuSuspended(suspended: suspended);

  /// A message composed on this device (the local interaction, U.2k): a line
  /// in the chat list at once, and over the picture when [fly]. It skips the
  /// platform filters and the gift switch, as 3.x's local messages did; the
  /// list shows it without waiting for the next frame.
  /// Returns its line (null when nothing was added).
  ChatLine? addLocal(LiveMessage message, {required bool fly}) => _addLocal(message, fly: fly);

  /// A local gift's combo counted up (D08.4 c1): [message], its new count,
  /// takes [line]'s place as the newest line ([ChatFeed.replace], as D07.1's
  /// merged gifts: the line's "×N" pulses), at once and not over the
  /// picture. A line no longer in the list (cleared, gone off its old end)
  /// comes back as a new one. Returns the line now saying it.
  ChatLine? replaceLocal(ChatLine line, LiveMessage message) => _replaceLocal(line, message);

  /// Local danmaku sent here before the room was entered (D08.1 c6),
  /// oldest first: at the top of the chat list, not over the picture, not
  /// counted as new and past the platform filters, as [addLocal]. Once per
  /// controller: a room handed back by the floating window has them already.
  void replayLocal(List<LiveMessage> messages) => _replayLocal(messages);

  /// Blocks [userName]'s messages from now on and takes theirs off the list.
  Future<void> blockUser(String userName) => _blockUser(userName);

  /// Blocks messages containing [keyword] from now on and takes the matching
  /// ones off the list (3.x `DanmakuMessageActions.showKeywordDialog`); a
  /// `/…/` word matches as a pattern ([DanmakuBlockPattern], D02.2), checked
  /// by the field before. Returns whether the word was new.
  Future<bool> blockKeyword(String keyword) => _blockKeyword(keyword);

  @override
  void dispose() {
    if (_disposed) return;
    unawaited(_archiveMessages?.cancel());
    _archiveMessages = null;
    unawaited(_archiveClears?.cancel());
    _archiveClears = null;
    _disposeResources();
    super.dispose();
  }
}

/// [qualities] without blank labels and repeated options, in the platform's
/// order (3.x `normalizePlayQualities`).
List<LivePlayQuality> _normalizeQualities(List<LivePlayQuality> qualities) {
  final seen = <String>{};
  return [
    for (final quality in qualities)
      if (quality.quality.trim().isNotEmpty && seen.add('${quality.selectionId}')) quality,
  ];
}

/// The headers of an IPTV stream: the user's agent ([userAgent], the
/// `customIptvUserAgent` setting) under the channel's playlist headers
/// ([room]) and the line's own ([line]); 3.x `PlaybackHeaderResolver`.
Map<String, String> iptvPlayHeaders({
  required String userAgent,
  Map<String, String> room = const {},
  Map<String, String> line = const {},
}) {
  final headers = <String, String>{};
  final agent = userAgent.trim();
  if (agent.isNotEmpty) headers['user-agent'] = agent;
  for (final entry in [...room.entries, ...line.entries]) {
    headers
      ..removeWhere((key, _) => key.toLowerCase() == entry.key.toLowerCase())
      ..[entry.key] = entry.value;
  }
  return headers;
}
