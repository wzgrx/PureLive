import 'package:live_core/live_core.dart';
import 'package:live_store/src/settings/setting.dart';

part 'settings_app.dart';
part 'settings_appearance.dart';
part 'settings_danmaku.dart';
part 'settings_local_interaction.dart';
part 'settings_player.dart';
part 'settings_recorder.dart';
part 'settings_sources_window.dart';

/// Every setting the app stores, with 3.x's keys and defaults
/// (`lib/common/services/settings/*_controller.dart` at v3.2.11) plus the
/// settings added by approved upgrades (docs/specs/UPGRADES.md).
///
/// Accounts (cookies, WebDAV passwords) are not settings: they live in the
/// encrypted `SecretStore`. Follows, history, tags and block lists have their
/// own stores.
abstract final class Settings {
  // ---- app (app_settings_controller.dart:42-69) ----
  /// 3.x stored it but nothing outside the settings page read it.
  static const IntSetting autoRefreshTime = _AppSettings.autoRefreshTime;

  /// Compact cards on the follow page.
  static const BoolSetting enableDenseFavorites = _AppSettings.enableDenseFavorites;

  /// Keep playing in the background.
  static const BoolSetting enableBackgroundPlay = _AppSettings.enableBackgroundPlay;

  /// Pause desktop playback only while the native window is minimized.
  static const BoolSetting desktopPauseWhenMinimized = _AppSettings.desktopPauseWhenMinimized;

  /// Away from the app with background play on, only the sound plays (the video decoder stops).
  static const BoolSetting backgroundAudioOnly = _AppSettings.backgroundAudioOnly;

  /// Away from the app the room's danmaku connection closes; back, it connects again (O01.3).
  static const BoolSetting backgroundPauseDanmaku = _AppSettings.backgroundPauseDanmaku;

  /// Closing the system picture-in-picture window pauses a room that would play on in the background (O01.3).
  static const BoolSetting pauseOnPipClose = _AppSettings.pauseOnPipClose;

  /// Sleep timer for audio streams.
  static const BoolSetting enableAsmrSleepMode = _AppSettings.enableAsmrSleepMode;

  /// Sleep timer length in minutes (1 minute.. 1 year).
  static const IntSetting asmrSleepMinutes = _AppSettings.asmrSleepMinutes;

  /// Follow the device orientation in the player.
  static const BoolSetting enableRotateScreen = _AppSettings.enableRotateScreen;

  /// Keep the screen on while playing.
  static const BoolSetting enableScreenKeepOn = _AppSettings.enableScreenKeepOn;

  /// Check for updates on start.
  static const BoolSetting enableAutoCheckUpdate = _AppSettings.enableAutoCheckUpdate;

  /// Legacy preference retained for backup compatibility; updates now always use GitHub.
  static const BoolSetting useGitHubOriginForUpdates = _AppSettings.useGitHubOriginForUpdates;

  /// New: the version the user asked not to be reminded of ("不再提醒这个版本").
  static const StringSetting skippedUpdateVersion = _AppSettings.skippedUpdateVersion;

  /// Enter full screen when a room opens.
  static const BoolSetting enableFullScreenDefault = _AppSettings.enableFullScreenDefault;

  /// Switch an ended or unrecoverable live room to another online follow.
  static const BoolSetting autoSwitchLiveFollows = _AppSettings.autoSwitchLiveFollows;

  /// Revalidate offline/unknown follows after the current live input fails.
  static const BoolSetting autoSwitchProbeAllFollows = _AppSettings.autoSwitchProbeAllFollows;

  /// Optional second-level candidate source; a new/updated install stops by default.
  static const JsonSetting autoSwitchFallback = _AppSettings.autoSwitchFallback;

  /// Per-source finite candidate budget; zero checks the entire current list.
  static const IntSetting autoSwitchCandidateLimit = _AppSettings.autoSwitchCandidateLimit;

  /// Verified open-on-live ordering and stable-view preferences, without arming rules.
  static const JsonSetting roomLiveOpenPolicy = _AppSettings.roomLiveOpenPolicy;

  /// Opt-in simultaneous audio in multiview; each cell keeps its room volume.
  static const BoolSetting multiviewMixAudio = _AppSettings.multiviewMixAudio;

  /// Optional full-screen multiview chrome hiding; upgrades retain visible controls.
  static const BoolSetting multiviewAutoHideControls = _AppSettings.multiviewAutoHideControls;

  /// Physical corner of the full-screen controls, independent of video layout.
  static const StringSetting multiviewControlsCorner = _AppSettings.multiviewControlsCorner;

  /// Remembered display, empty for the current screen, unset before selection.
  static const StringSetting multiviewProjectionDisplay = _AppSettings.multiviewProjectionDisplay;

  /// TV view geometry is local to this device, independent from desktop state.
  static const StringSetting tvMultiviewLayout = _AppSettings.tvMultiviewLayout;

  /// Show the splash page.
  static const BoolSetting showSplashPage = _AppSettings.showSplashPage;

  /// Display refresh-rate policy.
  static const StringSetting refreshRateMode = _AppSettings.refreshRateMode;

  /// While a stream plays, ask for a display refresh rate that is a whole multiple of its frame rate.
  static const BoolSetting matchVideoFrameRate = _AppSettings.matchVideoFrameRate;

  /// Prefer real online counts over popularity where a platform has both.
  static const BoolSetting preferRealOnlineCounts = _AppSettings.preferRealOnlineCounts;

  /// Platforms whose real online count is preferred.
  static const StringListSetting realOnlinePlatforms = _AppSettings.realOnlinePlatforms;

  /// Bottom-menu entries, in order.
  static const StringListSetting savedMenuIds = _AppSettings.savedMenuIds;

  /// Multi-view entry.
  static const BoolSetting enableMultiView = _AppSettings.enableMultiView;

  /// "Open in new window" entry (Windows).
  static const BoolSetting enableNewWindowPlay = _AppSettings.enableNewWindowPlay;

  /// New: the Mac's menu bar icon; off leaves the Dock icon, recording goes on.
  static const BoolSetting showMenuBarIcon = _AppSettings.showMenuBarIcon;

  /// New (unified rule "受限……"): discovery pages hide rooms that cannot be played; on shows them.
  static const BoolSetting showUnplayableInDiscover = _AppSettings.showUnplayableInDiscover;

  /// New (F.0a): on start and one second after the app comes back, a share code on the clipboard is offered as.
  static const BoolSetting detectClipboardRooms = _AppSettings.detectClipboardRooms;

  /// New (UPGRADES 2-1): renew the Douyu cookie every 5 minutes after login.
  static const BoolSetting douyuForceRenew = _AppSettings.douyuForceRenew;

  /// New (UPGRADES 8-3): Twitch directory languages; empty = no filter.
  static const StringListSetting twitchLanguages = _AppSettings.twitchLanguages;

  /// 3.x's Twitch language filter (Chinese and Korean streams only).
  static const List<String> twitchLegacyLanguages = _AppSettings.twitchLegacyLanguages;

  // ---- favorite (favorite_room_controller.dart:16-24) ----
  /// Platforms shown on the home tabs, in order.
  static const StringListSetting hotAreasList = _AppSettings.hotAreasList;

  /// The platform opened first.
  static const StringSetting preferPlatform = _AppSettings.preferPlatform;

  // ---- history (history_controller.dart:8-15) ----
  /// History entries kept.
  static const IntSetting historyLimit = _AppSettings.historyLimit;

  /// Explicit device-local opt-in; backups cannot enable watching records.
  static const BoolSetting watchJournalEnabled = _AppSettings.watchJournalEnabled;

  /// Collect successful playback starts when the local journal is enabled.
  static const BoolSetting watchJournalStarts = _AppSettings.watchJournalStarts;

  /// Collect local playback ownership stops when the journal is enabled.
  static const BoolSetting watchJournalStops = _AppSettings.watchJournalStops;

  // ---- theme (theme_settings_controller.dart:17-24) ----
  /// `System`, `Dark` or `Light` (3.x's stored names).
  static const StringSetting themeMode = _AppearanceSettings.themeMode;

  /// Material You colours.
  static const BoolSetting enableDynamicTheme = _AppearanceSettings.enableDynamicTheme;

  /// Liquid glass (A01.5, A01.6): the home page's bottom bar floats as liquid glass over the page.
  static const BoolSetting liquidGlass = _AppearanceSettings.liquidGlass;

  /// A tablet's home page keeps the phone's bottom bar instead of the side rail (V02.6, issue #4: "平板可以有玻璃底栏吗").
  static const BoolSetting homeBottomBarOnWide = _AppearanceSettings.homeBottomBarOnWide;

  /// The home page's bottom bar is lower (V02.11, issue #9: "底栏高度太高"): the plain bar 64 instead of Material's 80.
  static const BoolSetting homeBottomBarCompact = _AppearanceSettings.homeBottomBarCompact;

  /// Android home navigation hides on upward content scrolling when enabled.
  static const BoolSetting homeNavigationAutoHide = _AppearanceSettings.homeNavigationAutoHide;

  /// The phone's navigation destinations keep their visible names by default.
  static const BoolSetting mobileNavigationLabels = _AppearanceSettings.mobileNavigationLabels;

  /// The desktop side rail keeps its visible names by default.
  static const BoolSetting desktopNavigationLabels = _AppearanceSettings.desktopNavigationLabels;

  /// How frosted the liquid glass is, 0 clear to 1 heavy frost (A01.8, iOS 27's "Liquid Glass" slider).
  static const DoubleSetting liquidGlassFrost = _AppearanceSettings.liquidGlassFrost;

  /// Seed colour, `AARRGGBB` hex.
  static const StringSetting themeColorSwitch = _AppearanceSettings.themeColorSwitch;

  /// The brand blue, the default theme colour.
  static const String brandThemeColor = _AppearanceSettings.brandThemeColor;

  /// 3.x's default theme colour (`Colors.blue`).
  static const String legacyThemeColor = _AppearanceSettings.legacyThemeColor;

  /// New (U.6b C-4): black backgrounds in the dark theme.
  static const BoolSetting pureBlackTheme = _AppearanceSettings.pureBlackTheme;

  /// Bookkeeping: 1 once a stored [legacyThemeColor] was moved to [brandThemeColor].
  static const IntSetting themeColorMigration = _AppearanceSettings.themeColorMigration;

  /// Language display name (`简体中文`, `English`, `日本語`…, the app's `AppLanguage.displayName`).
  static const StringSetting language = _AppearanceSettings.language;

  /// Grid spacing.
  static const DoubleSetting crossAxisSpacing = _AppearanceSettings.crossAxisSpacing;

  /// Grid spacing.
  static const DoubleSetting mainAxisSpacing = _AppearanceSettings.mainAxisSpacing;

  /// Loading indicator style key.
  static const StringSetting loadingStyle = _AppearanceSettings.loadingStyle;

  /// Loading indicator colour; empty follows the theme.
  static const StringSetting loadingStyleColorSwitch = _AppearanceSettings.loadingStyleColorSwitch;

  // ---- font (font_settings_controller.dart:39-47) ----
  /// Text scale (0.5..2, font_settings_controller.dart:17-18).
  static const DoubleSetting textScaleFactor = _AppearanceSettings.textScaleFactor;

  /// Small text size (9..15, font_settings_controller.dart:19-33 gives every size's range).
  static const DoubleSetting fontSizeBodySmall = _AppearanceSettings.fontSizeBodySmall;

  /// Body text size (11..17).
  static const DoubleSetting fontSizeBodyMedium = _AppearanceSettings.fontSizeBodyMedium;

  /// Large body text size (12..18).
  static const DoubleSetting fontSizeBodyLarge = _AppearanceSettings.fontSizeBodyLarge;

  /// Heading size (13..20).
  static const DoubleSetting fontSizeTitleMedium = _AppearanceSettings.fontSizeTitleMedium;

  /// Large heading size (16..26).
  static const DoubleSetting fontSizeTitleLarge = _AppearanceSettings.fontSizeTitleLarge;

  /// App font id.
  static const StringSetting fontFamilyName = _AppearanceSettings.fontFamilyName;

  /// App font file (downloaded on this device).
  static const StringSetting fontFamilyFileName = _AppearanceSettings.fontFamilyFileName;

  /// Danmaku font file (downloaded on this device).
  static const StringSetting danmakuFontFamilyFileName = _AppearanceSettings.danmakuFontFamilyFileName;

  // ---- player (player_settings_controller.dart:33-71) ----
  /// Index into contain, cover, fill, fitHeight, fitWidth, scaleDown.
  static const IntSetting videoFitIndex = _PlayerSettings.videoFitIndex;

  /// Horizontal reflection of playback video, independent of source decoding.
  static const BoolSetting videoMirror = _PlayerSettings.videoMirror;

  /// Explicit room quality/line choices override the existing global defaults.
  static const BoolSetting rememberRoomPlaybackSelection = _PlayerSettings.rememberRoomPlaybackSelection;

  /// Bounded opaque room and option digests; never contains source requests.
  static const JsonSetting roomPlaybackPreferences = _PlayerSettings.roomPlaybackPreferences;

  /// Reset intent generations; local bookkeeping never enters a backup.
  static const JsonSetting roomPlaybackPreferenceEpochs = _PlayerSettings.roomPlaybackPreferenceEpochs;

  /// 3.x's player engine; v4 plays everything with mpv, kept for backups.
  static const StringSetting videoPlayerKey = _PlayerSettings.videoPlayerKey;

  /// Preferred quality name on Wi-Fi (`原画`, `蓝光8M`, `蓝光4M`, `超清`, `流畅`).
  static const StringSetting preferResolution = _PlayerSettings.preferResolution;

  /// Preferred quality name on mobile data.
  static const StringSetting preferResolutionCellular = _PlayerSettings.preferResolutionCellular;

  /// 3.x's quality names (player_consts.dart:25).
  static const Set<String> resolutions = _PlayerSettings.resolutions;

  /// Hardware decoding.
  static const BoolSetting enableCodec = _PlayerSettings.enableCodec;

  /// The video codec to prefer (UPGRADES unified rule, 22-3, 14-5, 33-2, 8-8 — 3.x only knew "H.264 or nothing").
  static const VideoCodecSetting preferredVideoCodec = _PlayerSettings.preferredVideoCodec;

  /// Opt-in Bilibili Raw candidates, followed by every official play line.
  static const BoolSetting bilibiliPreferRaw = _PlayerSettings.bilibiliPreferRaw;

  /// Compatibility output.
  static const BoolSetting playerCompatMode = _PlayerSettings.playerCompatMode;

  /// Android TV native `SurfaceView` direct hardware overlay.
  static const BoolSetting tvNativeSurfaceView = _PlayerSettings.tvNativeSurfaceView;

  /// Custom mpv outputs.
  static const BoolSetting customPlayerOutput = _PlayerSettings.customPlayerOutput;

  /// Opt-in separate mpv window on Windows/Linux for newly created room players.
  static const BoolSetting standaloneMpvWindow = _PlayerSettings.standaloneMpvWindow;

  /// User-selected player executable, local to this computer and never backed up.
  static const StringSetting externalPlayerExecutablePath = _PlayerSettings.externalPlayerExecutablePath;

  /// Fixed typed argument profile for the selected local executable.
  static const StringSetting externalPlayerKind = _PlayerSettings.externalPlayerKind;

  /// mpv `vo`.
  static const StringSetting videoOutputDriver = _PlayerSettings.videoOutputDriver;

  /// mpv `ao`.
  static const StringSetting audioOutputDriver = _PlayerSettings.audioOutputDriver;

  /// mpv `hwdec`.
  static const StringSetting videoHardwareDecoder = _PlayerSettings.videoHardwareDecoder;

  /// Picture-in-picture on leaving.
  static const BoolSetting floatPlay = _PlayerSettings.floatPlay;

  /// New: how big the in-app floating window is ("小窗大小"): `small`, `medium` or `large`, 0.8, 1 and 1.25 × the size.
  static const StringSetting floatWindowSize = _PlayerSettings.floatWindowSize;

  /// New (A07.22, as [floatWindowSize]): the in-app floating window's size for a landscape picture as the user.
  static const DoubleSetting floatWindowLandscapeScale = _PlayerSettings.floatWindowLandscapeScale;

  /// New (A07.25 c6, the user: "位置也要记住，跨重启保存"): where the in-app floating window was left, kept across restarts.
  static const StringSetting floatWindowPosition = _PlayerSettings.floatWindowPosition;

  /// New (A07.22): [floatWindowLandscapeScale] for a portrait picture's window.
  static const DoubleSetting floatWindowPortraitScale = _PlayerSettings.floatWindowPortraitScale;

  /// Windows PiP on top.
  static const BoolSetting windowsPipAlwaysOnTop = _PlayerSettings.windowsPipAlwaysOnTop;

  /// Leaving the app from a playing room goes into the mini window by itself (U.2j, choice J1): the app's floating.
  static const BoolSetting autoPipOnLeave = _PlayerSettings.autoPipOnLeave;

  /// New (A07.25 c12, D-042, "改用系统画中画"): the mini window button, leaving the app with the mini window and.
  static const BoolSetting useSystemPip = _PlayerSettings.useSystemPip;

  /// New (A07.25 c9): the toast saying the floating window can stay over other apps ("显示在其他应用的上层") was shown.
  static const BoolSetting floatOverlayTipShown = _PlayerSettings.floatOverlayTipShown;

  /// NVIDIA RTX video super resolution.
  static const BoolSetting enableRtxVsr = _PlayerSettings.enableRtxVsr;

  /// Hard stop on exit.
  static const BoolSetting useHardStopOnExit = _PlayerSettings.useHardStopOnExit;

  /// Portrait stream adaptation.
  static const BoolSetting enablePortraitStreamAdaptation = _PlayerSettings.enablePortraitStreamAdaptation;

  /// Portrait adaptive height.
  static const BoolSetting portraitAdaptiveHeight = _PlayerSettings.portraitAdaptiveHeight;

  /// Portrait layout.
  static const StringSetting portraitLayoutMode = _PlayerSettings.portraitLayoutMode;

  /// Portrait full-screen policy.
  static const StringSetting portraitFullscreenPolicy = _PlayerSettings.portraitFullscreenPolicy;

  /// Portrait full-screen display mode.
  static const StringSetting portraitFullscreenDisplayMode = _PlayerSettings.portraitFullscreenDisplayMode;

  /// Portrait PiP follows the source.
  static const BoolSetting portraitPipFollowSource = _PlayerSettings.portraitPipFollowSource;

  /// Portrait danmaku mode.
  static const StringSetting portraitDanmakuMode = _PlayerSettings.portraitDanmakuMode;

  /// New (A08.17): optional upward chat only in portrait fullscreen.
  static const StringSetting portraitFullscreenDanmakuLayout = _PlayerSettings.portraitFullscreenDanmakuLayout;

  /// Remember per-room portrait overrides.
  static const BoolSetting rememberPortraitRoomOverride = _PlayerSettings.rememberPortraitRoomOverride;

  /// New: in the portrait fullscreen an upward swipe in the middle of the picture opens the next room of the list.
  static const BoolSetting portraitFullscreenSwipeSwitch = _PlayerSettings.portraitFullscreenSwipeSwitch;

  /// Portrait diagnostics overlay.
  static const BoolSetting showPortraitDiagnostics = _PlayerSettings.showPortraitDiagnostics;

  /// Per-room portrait layout, `{"platform:roomId": "<layout>"}`.
  static const JsonSetting portraitRoomOverrides = _PlayerSettings.portraitRoomOverrides;

  /// The wide room's chat column is folded away.
  static const BoolSetting livePlayChatCollapsed = _PlayerSettings.livePlayChatCollapsed;

  /// Wide rooms keep the figures and the time on air under the picture rather than above the chat.
  static const BoolSetting livePlayWideFooter = _PlayerSettings.livePlayWideFooter;

  /// Keep the quality and line pickers in the player's control bar outside the fullscreen too, rather than above.
  static const BoolSetting livePlayPickersInVideo = _PlayerSettings.livePlayPickersInVideo;

  /// Split the merged quality and line pill into two separate buttons on wide desktop viewports (≥1000 px).
  static const BoolSetting livePlayDesktopSplitPickers = _PlayerSettings.livePlayDesktopSplitPickers;

  /// Enables disk-backed history on the next single-room live open.
  static const BoolSetting livePlayRewind = _PlayerSettings.livePlayRewind;

  /// Disk allocation target in MiB, sampled independently of packet metadata.
  static const IntSetting livePlayRewindMiB = _PlayerSettings.livePlayRewindMiB;

  /// A long press on the live picture opens the room switch panel.
  static const BoolSetting livePlayLongPressSwitchRoom = _PlayerSettings.livePlayLongPressSwitchRoom;

  /// Opens the room panel after a deliberate leftward right-edge swipe.
  static const BoolSetting livePlayRightEdgeSwitchRoom = _PlayerSettings.livePlayRightEdgeSwitchRoom;

  /// Last chosen rotation interval; the active timer is never persisted.
  static const IntSetting roomRotationSeconds = _PlayerSettings.roomRotationSeconds;

  /// Last chosen order, independent of the saved queue itself.
  static const StringSetting roomRotationOrder = _PlayerSettings.roomRotationOrder;

  /// New: how the live room's "切换直播间" panel shows the rooms, kept from the panel's style button: `grid`.
  static const StringSetting roomSwitcherLayout = _PlayerSettings.roomSwitcherLayout;

  // ---- danmaku (danmaku_settings_controller.dart:58-111) ----
  /// Optional connection policy: Managed.
  static const BoolSetting danmakuConnectionManaged = _DanmakuSettings.danmakuConnectionManaged;

  /// Optional connection policy: RetryEnabled.
  static const BoolSetting danmakuConnectionRetryEnabled = _DanmakuSettings.danmakuConnectionRetryEnabled;

  /// Optional connection policy: RetryCount.
  static const IntSetting danmakuConnectionRetryCount = _DanmakuSettings.danmakuConnectionRetryCount;

  /// Optional connection policy: RetrySeconds.
  static const IntSetting danmakuConnectionRetrySeconds = _DanmakuSettings.danmakuConnectionRetrySeconds;

  /// Optional connection policy: PeriodicEnabled.
  static const BoolSetting danmakuConnectionPeriodicEnabled = _DanmakuSettings.danmakuConnectionPeriodicEnabled;

  /// Optional connection policy: PeriodicSeconds.
  static const IntSetting danmakuConnectionPeriodicSeconds = _DanmakuSettings.danmakuConnectionPeriodicSeconds;

  /// Optional connection policy: CountdownEnabled.
  static const BoolSetting danmakuConnectionCountdownEnabled = _DanmakuSettings.danmakuConnectionCountdownEnabled;

  /// Optional connection policy: CountdownSeconds.
  static const IntSetting danmakuConnectionCountdownSeconds = _DanmakuSettings.danmakuConnectionCountdownSeconds;

  /// Optional connection policy: DailyEnabled.
  static const BoolSetting danmakuConnectionDailyEnabled = _DanmakuSettings.danmakuConnectionDailyEnabled;

  /// Optional connection policy: DailyMinute.
  static const IntSetting danmakuConnectionDailyMinute = _DanmakuSettings.danmakuConnectionDailyMinute;

  /// Remote scrolling remains the default screen style.
  static const BoolSetting danmakuScrollEnabled = _DanmakuSettings.danmakuScrollEnabled;

  /// Reverse remote scrolling without mirroring the text.
  static const BoolSetting danmakuReverse = _DanmakuSettings.danmakuReverse;

  /// Also show bounded remote messages at the top.
  static const BoolSetting danmakuTopEnabled = _DanmakuSettings.danmakuTopEnabled;

  /// Also show bounded remote messages at the bottom.
  static const BoolSetting danmakuBottomEnabled = _DanmakuSettings.danmakuBottomEnabled;

  /// The optional recent-message reading layer, separate from full chat history.
  static const BoolSetting danmakuListEnabled = _DanmakuSettings.danmakuListEnabled;

  /// Lifetime of optional fixed/list rows; legacy portrait rows keep eight seconds.
  static const IntSetting danmakuFixedSeconds = _DanmakuSettings.danmakuFixedSeconds;

  /// Maximum rows in the optional recent-message layer.
  static const IntSetting danmakuListRows = _DanmakuSettings.danmakuListRows;

  /// Hide danmaku.
  static const BoolSetting hideDanmaku = _DanmakuSettings.hideDanmaku;

  /// Hide emoji danmaku.
  static const BoolSetting noEmojiMode = _DanmakuSettings.noEmojiMode;

  /// Space kept free above the danmaku, in logical pixels.
  static const DoubleSetting danmakuTopArea = _DanmakuSettings.danmakuTopArea;

  /// Display area.
  static const DoubleSetting danmakuArea = _DanmakuSettings.danmakuArea;

  /// Space kept free below the danmaku, in logical pixels (0..300, see [danmakuTopArea]; 3.x's default is 0.5).
  static const DoubleSetting danmakuBottomArea = _DanmakuSettings.danmakuBottomArea;

  /// Scroll speed, pixels per second.
  static const DoubleSetting danmakuSpeed = _DanmakuSettings.danmakuSpeed;

  /// Font size (10..60); the existing default stays 16.
  static const DoubleSetting danmakuFontSize = _DanmakuSettings.danmakuFontSize;

  /// Font weight (100..900 in hundreds: 550 reads 600, danmaku_settings_controller.dart:41-44; J01.3).
  static const IntSetting danmakuFontWeight = _DanmakuSettings.danmakuFontWeight;

  /// Stroke width.
  static const DoubleSetting danmakuFontBorder = _DanmakuSettings.danmakuFontBorder;

  /// Opacity.
  static const DoubleSetting danmakuOpacity = _DanmakuSettings.danmakuOpacity;

  /// Show danmaku.
  static const BoolSetting enableDanmakuDisplay = _DanmakuSettings.enableDanmakuDisplay;

  /// Stroke.
  static const BoolSetting enableDanmakuStroke = _DanmakuSettings.enableDanmakuStroke;

  /// The chat list's look in the room (U.2a): `compact` lines ("用户名：" in a secondary colour, then the message) or.
  static const StringSetting danmakuListStyle = _DanmakuSettings.danmakuListStyle;

  /// Gifts appear as lines in the room's chat list (B-21; A08.6 c3, G1 A).
  static const BoolSetting showChatGifts = _DanmakuSettings.showChatGifts;

  /// New: the size of the room's chat list text ("列表文字大小"), 12..22.
  static const IntSetting danmakuListFontSize = _DanmakuSettings.danmakuListFontSize;

  /// New (A08.15): how far apart the chat list's lines sit ("行间距"): `compact` (half the gaps, the text 1.4 high).
  static const StringSetting danmakuListLineSpacing = _DanmakuSettings.danmakuListLineSpacing;

  /// New: the chat list keeps only the platform's gifts worth a mark.
  static const BoolSetting chatGiftsAboveTier = _DanmakuSettings.chatGiftsAboveTier;

  /// New (A08.12): a gift line writes the value of the platforms whose rate is fixed in yuan.
  static const BoolSetting giftValueInYuan = _DanmakuSettings.giftValueInYuan;

  /// New (A08.12): the platform's gifts worth a mark fly over the picture as danmaku of their own look.
  static const BoolSetting danmakuShowGifts = _DanmakuSettings.danmakuShowGifts;

  /// Shows an entry over fullscreen video while a super chat is active.
  static const BoolSetting showFullscreenSuperChat = _DanmakuSettings.showFullscreenSuperChat;

  /// New: a membership or subscription the platform reports.
  static const BoolSetting superChatIncludesMembership = _DanmakuSettings.superChatIncludesMembership;

  /// New: the room's chat list names who sent each line ("显示用户名"); off, it shows only what was said.
  static const BoolSetting showChatNames = _DanmakuSettings.showChatNames;

  /// New: what the platform's flying danmaku do while the video is paused ("暂停时的弹幕"): `pause` stands them with the.
  static const StringSetting danmakuPausedBehavior = _DanmakuSettings.danmakuPausedBehavior;

  /// Frame rate.
  static const IntSetting danmakuFps = _DanmakuSettings.danmakuFps;

  /// Automatic frame rate.
  static const BoolSetting danmakuAutoFps = _DanmakuSettings.danmakuAutoFps;

  /// New: at most this many of the platform's danmaku fly over the picture at once.
  static const IntSetting danmakuMaxVisibleCount = _DanmakuSettings.danmakuMaxVisibleCount;

  /// Tap a danmaku for actions.
  static const BoolSetting enableDanmakuTapInteraction = _DanmakuSettings.enableDanmakuTapInteraction;

  /// Long-press a danmaku for actions.
  static const BoolSetting enableDanmakuLongPressInteraction = _DanmakuSettings.enableDanmakuLongPressInteraction;

  /// New: a finger pressing a flying danmaku on the room's picture pins that one where it is, the others fly on.
  static const BoolSetting holdDanmakuOnPress = _DanmakuSettings.holdDanmakuOnPress;

  /// Collapse repeats.
  static const BoolSetting collapseRepeatedDanmaku = _DanmakuSettings.collapseRepeatedDanmaku;

  /// Repeat window, seconds (1..30, danmaku_settings_controller.dart:260).
  static const IntSetting repeatedDanmakuWindowSeconds = _DanmakuSettings.repeatedDanmakuWindowSeconds;

  /// Saved danmaku template.
  static const StringSetting savedDanmakuTemplate = _DanmakuSettings.savedDanmakuTemplate;

  /// Danmaku font id.
  static const StringSetting danmakuFontFamilyName = _DanmakuSettings.danmakuFontFamilyName;

  /// Danmaku in PiP.
  static const BoolSetting enablePipDanmaku = _DanmakuSettings.enablePipDanmaku;

  /// Translated danmaku in PiP / mini windows when live translation is enabled.
  static const BoolSetting enablePipDanmakuTranslate = _DanmakuSettings.enablePipDanmakuTranslate;

  /// Compact speech captions in PiP / mini windows when live translation is enabled.
  static const BoolSetting enablePipCaptions = _DanmakuSettings.enablePipCaptions;

  /// PiP danmaku scaling.
  static const BoolSetting pipDanmakuAutoScale = _DanmakuSettings.pipDanmakuAutoScale;

  /// PiP: hide emoji (3.x's Hive key is misspelt; backups use the right name).
  static const BoolSetting pipDanmakuNoEmojiMode = _DanmakuSettings.pipDanmakuNoEmojiMode;

  /// PiP: original colours.
  static const BoolSetting pipDanmakuUseOriginalColor = _DanmakuSettings.pipDanmakuUseOriginalColor;

  /// PiP colour, ARGB.
  static const IntSetting pipDanmakuColor = _DanmakuSettings.pipDanmakuColor;

  /// PiP font size (8..24).
  static const DoubleSetting pipDanmakuFontSize = _DanmakuSettings.pipDanmakuFontSize;

  /// PiP font weight (100..900 in hundreds, as [danmakuFontWeight]).
  static const IntSetting pipDanmakuFontWeight = _DanmakuSettings.pipDanmakuFontWeight;

  /// PiP speed (20..400).
  static const DoubleSetting pipDanmakuSpeed = _DanmakuSettings.pipDanmakuSpeed;

  /// PiP opacity (0.1..1).
  static const DoubleSetting pipDanmakuOpacity = _DanmakuSettings.pipDanmakuOpacity;

  /// PiP area (0.1..1).
  static const DoubleSetting pipDanmakuArea = _DanmakuSettings.pipDanmakuArea;

  /// PiP visible count (1..20).
  static const IntSetting pipDanmakuMaxVisibleCount = _DanmakuSettings.pipDanmakuMaxVisibleCount;

  /// PiP emit interval, seconds (0.05..2).
  static const DoubleSetting pipDanmakuEmitInterval = _DanmakuSettings.pipDanmakuEmitInterval;

  /// PiP frame rate (15..240).
  static const IntSetting pipDanmakuFps = _DanmakuSettings.pipDanmakuFps;

  /// PiP automatic frame rate.
  static const BoolSetting pipDanmakuAutoFps = _DanmakuSettings.pipDanmakuAutoFps;

  /// Drop Douyu's suspected bot messages.
  static const BoolSetting filterDouyuSuspectedAutomatedMessages =
      _DanmakuSettings.filterDouyuSuspectedAutomatedMessages;

  /// Show only chromatic platform chat; off for existing installations.
  static const BoolSetting danmakuColoredOnly = _DanmakuSettings.danmakuColoredOnly;

  /// Minimum known sender level; zero leaves levels unrestricted.
  static const IntSetting danmakuMinUserLevel = _DanmakuSettings.danmakuMinUserLevel;

  /// Minimum known fan badge level; zero leaves badge levels unrestricted.
  static const IntSetting danmakuMinFansLevel = _DanmakuSettings.danmakuMinFansLevel;

  /// Persistent list reminder; closing its banner does not disable it.
  static const BoolSetting showCellularWarning = _DanmakuSettings.showCellularWarning;

  /// Similarity filter.
  static const BoolSetting enableDanmakuSimilarityFilter = _DanmakuSettings.enableDanmakuSimilarityFilter;

  /// Similarity threshold, percent (50..100).
  static const IntSetting danmakuSimilarityThreshold = _DanmakuSettings.danmakuSimilarityThreshold;

  /// Similarity cache duration (1..60, danmaku_settings_controller.dart:126).
  static const IntSetting danmakuSimilarityCacheDuration = _DanmakuSettings.danmakuSimilarityCacheDuration;

  /// Similarity cache size (20..1000, danmaku_settings_controller.dart:127).
  static const IntSetting danmakuSimilarityMaxCacheSize = _DanmakuSettings.danmakuSimilarityMaxCacheSize;

  /// New: a platform message that is nothing but emoticons (pictures or Unicode emoji) is hidden ("屏蔽只有表情的弹幕").
  static const BoolSetting blockEmoteOnlyDanmaku = _DanmakuSettings.blockEmoteOnlyDanmaku;

  /// New (D02.2, as [blockEmoteOnlyDanmaku]): a platform message longer than [blockLongDanmakuLength] characters is.
  static const BoolSetting blockLongDanmaku = _DanmakuSettings.blockLongDanmaku;

  /// New (D02.2): the most characters [blockLongDanmaku] lets through, an emoticon counting as one (10..100).
  static const IntSetting blockLongDanmakuLength = _DanmakuSettings.blockLongDanmakuLength;

  /// New (UPGRADES B-13): YouTube "Live chat" (every message) instead of the web page's default "Top chat".
  static const BoolSetting youtubeShowAllChat = _DanmakuSettings.youtubeShowAllChat;

  // ---- volume (volume_settings_controller.dart:8-11) ----
  /// Default volume on phones.
  static const DoubleSetting defaultMobileVolume = _PlayerSettings.defaultMobileVolume;

  /// Default volume on desktops.
  static const DoubleSetting defaultDesktopVolume = _PlayerSettings.defaultDesktopVolume;

  /// "音量增强" (issue wzgrx/pure_live#38): extra gain in dB on top of the volume, for streams quieter than the.
  static const IntSetting volumeBoostDb = _PlayerSettings.volumeBoostDb;

  /// The choices of [volumeBoostDb].
  static const List<int> volumeBoostSteps = _PlayerSettings.volumeBoostSteps;

  /// Mute everything.
  static const BoolSetting globalVolumeMute = _PlayerSettings.globalVolumeMute;

  /// Per-room volume, `{"room_vol_<platform>_<roomId>": 0..1}`.
  static const JsonSetting roomVolumes = _PlayerSettings.roomVolumes;

  /// Optional per-room signed dB overrides; absent entries inherit the global gain.
  static const JsonSetting roomVolumeGains = _PlayerSettings.roomVolumeGains;

  /// Application capture banner visibility; OS privacy indicators are unaffected.
  static const StringSetting screenCaptureHint = _PlayerSettings.screenCaptureHint;

  /// Optional local image or colour behind phone and desktop pages.
  static const JsonSetting customBackground = _PlayerSettings.customBackground;

  /// Local clock and media input-rate presentation; absent keys retain defaults.
  static const JsonSetting playbackHud = _PlayerSettings.playbackHud;

  /// Opt-in codec, Raw and CDN annotations; older installations stay concise.
  static const BoolSetting playbackLineDetails = _PlayerSettings.playbackLineDetails;

  /// Opt-in coexistence with external media; system interruptions still apply.
  static const BoolSetting allowAudioMixing = _PlayerSettings.allowAudioMixing;

  // ---- room card (room_card_settings_controller.dart:251-265) ----
  /// Phone card preset (`compact`, `normal`, `rich`, `custom`).
  static const StringSetting roomCardMobilePreset = _AppearanceSettings.roomCardMobilePreset;

  /// Desktop card preset.
  static const StringSetting roomCardDesktopPreset = _AppearanceSettings.roomCardDesktopPreset;

  /// Phone card appearance; empty uses the preset.
  static const JsonSetting roomCardMobileConfig = _AppearanceSettings.roomCardMobileConfig;

  /// Desktop card appearance; empty uses the preset.
  static const JsonSetting roomCardDesktopConfig = _AppearanceSettings.roomCardDesktopConfig;

  /// How large the room cards of a desktop grid are (V02.47): `smaller`, `small`, `standard`.
  static const StringSetting roomCardSize = _AppearanceSettings.roomCardSize;

  /// Independent mobile card density; standard preserves existing layouts.
  static const StringSetting roomCardMobileSize = _AppearanceSettings.roomCardMobileSize;

  // ---- page (page_settings_controller.dart:14-19) ----
  /// Page-size selector.
  static const BoolSetting pageShowSizeSelector = _AppearanceSettings.pageShowSizeSelector;

  /// "Go to page" button.
  static const BoolSetting pageShowGotoButton = _AppearanceSettings.pageShowGotoButton;

  /// Scroll-to-top button.
  static const BoolSetting pageShowScrollTop = _AppearanceSettings.pageShowScrollTop;

  /// Rooms per page; 0 = by screen width (20 above 960 logical px, else 12, page_settings_controller.dart:23-32).
  static const IntSetting pageDefaultSize = _AppearanceSettings.pageDefaultSize;

  /// Page-size choices, comma separated (a list of numbers in backups).
  static const StringSetting pageSizeOptions = _AppearanceSettings.pageSizeOptions;

  // ---- refresh (refresh_config_controller.dart:21-30) ----
  /// Follow pages keep their existing device policy unless explicitly chosen.
  static const StringSetting favoritePagingMode = _SourcesWindowSettings.favoritePagingMode;

  /// Zero keeps the established automatic/global size; explicit sizes are local pages.
  static const IntSetting favoritePageSize = _SourcesWindowSettings.favoritePageSize;

  /// Keeps the existing first-session verification on by default.
  static const BoolSetting refreshFavoriteOnStart = _SourcesWindowSettings.refreshFavoriteOnStart;

  /// Keeps the existing refresh on reselecting follows on by default.
  static const BoolSetting refreshFavoriteOnReselect = _SourcesWindowSettings.refreshFavoriteOnReselect;

  /// Optional exact-page refresh after explicit pagination.
  static const BoolSetting refreshFavoriteOnPageChange = _SourcesWindowSettings.refreshFavoriteOnPageChange;

  /// Optional refresh after an explicit platform/tag/view change, never each search keystroke.
  static const BoolSetting refreshFavoriteOnCategoryChange = _SourcesWindowSettings.refreshFavoriteOnCategoryChange;

  /// Refresh follows on a timer.
  static const BoolSetting autoRefreshFavorite = _SourcesWindowSettings.autoRefreshFavorite;

  /// Refresh follows when the app returns.
  static const BoolSetting refreshFavoriteOnResume = _SourcesWindowSettings.refreshFavoriteOnResume;

  /// Minutes between follow refreshes (5..360).
  static const IntSetting autoRefreshInterval = _SourcesWindowSettings.autoRefreshInterval;

  /// Parallel refresh requests (1..20).
  static const IntSetting maxConcurrentRefresh = _SourcesWindowSettings.maxConcurrentRefresh;

  /// "开播提醒": a system notification when a followed streamer goes live, while the app runs.
  static const BoolSetting liveAlertEnabled = _SourcesWindowSettings.liveAlertEnabled;

  /// The tags whose follows [liveAlertEnabled] covers; empty covers every follow (O01.1).
  static const StringListSetting liveAlertTagIds = _SourcesWindowSettings.liveAlertTagIds;

  /// The follows given their own "开播提醒" switch (A09.13; identity keys, `platform:roomId`): covered besides.
  static const StringListSetting liveAlertRoomKeys = _SourcesWindowSettings.liveAlertRoomKeys;

  /// [liveAlertEnabled] also checks after Android froze or cleared the app.
  static const BoolSetting liveAlertBackground = _SourcesWindowSettings.liveAlertBackground;

  /// Refresh covers on a timer.
  static const BoolSetting autoRefreshThumbnails = _SourcesWindowSettings.autoRefreshThumbnails;

  /// Minutes between cover refreshes (5..360).
  static const IntSetting thumbnailRefreshInterval = _SourcesWindowSettings.thumbnailRefreshInterval;

  // ---- iptv (iptv_settings_controller.dart:22-27) ----
  /// Selected source name.
  static const StringSetting selectedSourceName = _SourcesWindowSettings.selectedSourceName;

  /// Selected source id.
  static const StringSetting selectedSourceId = _SourcesWindowSettings.selectedSourceId;

  /// Automatic sync.
  static const BoolSetting isAutoSyncEnabled = _SourcesWindowSettings.isAutoSyncEnabled;

  /// Sync interval in hours (2..72).
  static const IntSetting autoSyncHoursInterval = _SourcesWindowSettings.autoSyncHoursInterval;

  /// IPTV User-Agent.
  static const StringSetting customIptvUserAgent = _SourcesWindowSettings.customIptvUserAgent;

  /// Playlist folder (3.x's default is the literal key).
  static const StringSetting m3uDirectory = _SourcesWindowSettings.m3uDirectory;

  /// The playlist the popular page's IPTV tab shows (V02.9, issue #6): a playlist id.
  static const StringSetting iptvPopularPlaylist = _SourcesWindowSettings.iptvPopularPlaylist;

  /// The built-in hot list was deleted (V02.9): it is not imported again until restored on the IPTV page.
  static const BoolSetting iptvHotRemoved = _SourcesWindowSettings.iptvHotRemoved;

  // ---- proxy (proxy_settings_controller.dart:11-18) ----
  /// Player proxy.
  static const BoolSetting enableProxy = _SourcesWindowSettings.enableProxy;

  /// Player proxy host.
  static const StringSetting proxyHost = _SourcesWindowSettings.proxyHost;

  /// Player proxy port; outside 1..65535 reads 7897 (3.x `normalizeStoredProxyPort`, proxy_routing.dart:9; J01.3).
  static const IntSetting proxyPort = _SourcesWindowSettings.proxyPort;

  /// App (request) proxy.
  static const BoolSetting enableAppProxy = _SourcesWindowSettings.enableAppProxy;

  /// App proxy host.
  static const StringSetting appProxyHost = _SourcesWindowSettings.appProxyHost;

  /// App proxy port; outside 1..65535 reads 7897 (as [proxyPort]).
  static const IntSetting appProxyPort = _SourcesWindowSettings.appProxyPort;

  /// Global proxy routing mode (`manual`, `subscription`, `localBridge`).
  static const StringSetting proxyRoutingMode = _SourcesWindowSettings.proxyRoutingMode;

  /// Scoring preference for subscription nodes.
  static const StringSetting proxySelectionStrategy = _SourcesWindowSettings.proxySelectionStrategy;

  /// Automatically select a healthy proxy on room entry.
  static const BoolSetting proxyAutoSelectBest = _SourcesWindowSettings.proxyAutoSelectBest;

  /// Ordered quick tools for the room chat header.
  static const StringSetting roomChatHeaderQuickTools = _SourcesWindowSettings.roomChatHeaderQuickTools;

  /// Non-secret metadata list of imported proxy subscriptions (JSON).
  static const StringSetting proxySubscriptionsJson = _SourcesWindowSettings.proxySubscriptionsJson;

  /// Non-secret metadata list of parsed proxy nodes (JSON; credentials stripped).
  static const StringSetting proxyNodesMetaJson = _SourcesWindowSettings.proxyNodesMetaJson;

  /// Per-platform proxy split-routing rules (JSON).
  static const StringSetting proxySiteRulesJson = _SourcesWindowSettings.proxySiteRulesJson;

  /// Local Clash / Mihomo / sing-box External Controller API base URL.
  static const StringSetting proxyClashApiUrl = _SourcesWindowSettings.proxyClashApiUrl;

  /// Active Clash selector group name for auto node switching.
  static const StringSetting proxyClashGroup = _SourcesWindowSettings.proxyClashGroup;

  /// Allows the external bridge to switch the selected Clash node.
  static const BoolSetting proxyAllowClashControl = _SourcesWindowSettings.proxyAllowClashControl;

  /// Local loopback HTTP proxy port exposed by v2rayNG / Clash / sing-box.
  static const IntSetting proxyLocalRelayPort = _SourcesWindowSettings.proxyLocalRelayPort;

  /// Opt-in flag routing Live Translation AI requests through the smart proxy.
  static const BoolSetting proxyRouteTranslation = _SourcesWindowSettings.proxyRouteTranslation;

  /// Whether to show the compact live VPN latency badge inside the live room header.
  static const BoolSetting proxyShowRoomBadge = _SourcesWindowSettings.proxyShowRoomBadge;

  // ---- window, exit, startup (window_size_controller.dart, exit_settings_controller.dart, startup_controller.dart) ----
  /// Restore the main window's last normal bounds and maximized state.
  static const BoolSetting rememberWindowGeometry = _SourcesWindowSettings.rememberWindowGeometry;

  /// Window width.
  static const DoubleSetting windowWidth = _SourcesWindowSettings.windowWidth;

  /// Window height.
  static const DoubleSetting windowHeight = _SourcesWindowSettings.windowHeight;

  /// Remember the PiP window position.
  static const BoolSetting rememberPipPosition = _SourcesWindowSettings.rememberPipPosition;

  /// PiP display.
  static const StringSetting windowsPipDisplayId = _SourcesWindowSettings.windowsPipDisplayId;

  /// PiP geometry (0..16384, window_size_controller.dart:308, J01.2; 0 = nothing remembered).
  static const DoubleSetting windowsPipWidth = _SourcesWindowSettings.windowsPipWidth;

  /// PiP geometry (as [windowsPipWidth]).
  static const DoubleSetting windowsPipHeight = _SourcesWindowSettings.windowsPipHeight;

  /// PiP geometry.
  static const DoubleSetting windowsPipX = _SourcesWindowSettings.windowsPipX;

  /// PiP geometry.
  static const DoubleSetting windowsPipY = _SourcesWindowSettings.windowsPipY;

  /// Do not ask on exit.
  static const BoolSetting dontAskExit = _SourcesWindowSettings.dontAskExit;

  /// `exit` or `minimize`.
  static const StringSetting exitChoose = _SourcesWindowSettings.exitChoose;

  /// Shutdown timer, minutes.
  static const IntSetting autoShutDownTime = _SourcesWindowSettings.autoShutDownTime;

  /// Shutdown timer.
  static const BoolSetting enableAutoShutDownTime = _SourcesWindowSettings.enableAutoShutDownTime;

  /// Start with Windows (3.x's default is on).
  static const BoolSetting enableStartUp = _SourcesWindowSettings.enableStartUp;

  // ---- recorder (lib/recorder/consts/recorder_keys.dart, recorder_config.dart) ----
  /// Segment length, seconds.
  static const IntSetting recordSegmentTime = _RecorderSettings.recordSegmentTime;

  /// Concurrent recordings.
  static const IntSetting recordMaxTaskCount = _RecorderSettings.recordMaxTaskCount;

  /// Retry an interrupted recording.
  static const BoolSetting recordAutoReconnect = _RecorderSettings.recordAutoReconnect;

  /// Size limit of the recording folder, MiB.
  static const IntSetting recordMaxCacheMB = _RecorderSettings.recordMaxCacheMB;

  /// Delete the oldest recordings above [recordMaxCacheMB].
  static const BoolSetting recordEnableCacheLimit = _RecorderSettings.recordEnableCacheLimit;

  /// Parent folder of the recordings ('' = the app's default).
  static const StringSetting recordSavePath = _RecorderSettings.recordSavePath;

  /// The recording quality preference, best first (3.x `PlayerConsts.resolutions`; the stored values are 3.x's).
  static const List<String> recordQualityChoices = _RecorderSettings.recordQualityChoices;

  /// Default recording quality, one of [recordQualityChoices].
  static const StringSetting recordDefaultQuality = _RecorderSettings.recordDefaultQuality;

  /// Retries before waiting for the room again.
  static const IntSetting recordMaxRetryCount = _RecorderSettings.recordMaxRetryCount;

  /// Retry delay, seconds.
  static const IntSetting recordRetryDelay = _RecorderSettings.recordRetryDelay;

  /// Check waiting rooms until they go live.
  static const BoolSetting recordEnablePolling = _RecorderSettings.recordEnablePolling;

  /// Live check interval, seconds.
  static const IntSetting recordLiveCheckInterval = _RecorderSettings.recordLiveCheckInterval;

  /// Double the delays after each failure.
  static const BoolSetting recordEnableBackoff = _RecorderSettings.recordEnableBackoff;

  /// Upper bound of backed-off delays, seconds.
  static const IntSetting recordMaxCheckInterval = _RecorderSettings.recordMaxCheckInterval;

  /// Resume waiting and interrupted recordings when the app starts.
  static const BoolSetting recordAutoStartOnBoot = _RecorderSettings.recordAutoStartOnBoot;

  /// Record only the first video and audio stream.
  static const BoolSetting recordPreferBestStream = _RecorderSettings.recordPreferBestStream;

  /// FFmpeg read/write timeout, seconds (15, 30 or 60).
  static const IntSetting recordRwTimeout = _RecorderSettings.recordRwTimeout;

  /// FFmpeg input thread queue size (512 to 8192).
  static const IntSetting recordThreadQueueSize = _RecorderSettings.recordThreadQueueSize;

  /// Name the platform and streamer folders in pinyin.
  static const BoolSetting recordPinyinFolders = _RecorderSettings.recordPinyinFolders;

  /// Save the chat beside each recording.
  static const BoolSetting recordDanmaku = _RecorderSettings.recordDanmaku;

  /// New: the saved chat file also has the room's gifts and super chats.
  static const BoolSetting recordDanmakuGifts = _RecorderSettings.recordDanmakuGifts;

  /// The recorder's settings, in 3.x's key order, then v4's.
  static const List<Setting<Object>> recorder = _RecorderSettings.recorder;

  // ---- local interaction (modules/live_play/widgets/local_interaction/
  /// The local interaction (local danmaku, gifts) is on.
  static const BoolSetting localInteractionEnabled = _LocalInteractionSettings.localInteractionEnabled;

  /// The local nickname (at most 20 characters).
  static const StringSetting localInteractionUserName = _LocalInteractionSettings.localInteractionUserName;

  /// The local title's id.
  static const StringSetting localInteractionTitle = _LocalInteractionSettings.localInteractionTitle;

  /// Local danmaku fly over the picture (they always join the chat list).
  static const BoolSetting localInteractionShowAsDanmaku = _LocalInteractionSettings.localInteractionShowAsDanmaku;

  /// The platform's badge before the local name.
  static const BoolSetting localInteractionShowPlatformBadge =
      _LocalInteractionSettings.localInteractionShowPlatformBadge;

  /// The local level in the badge.
  static const BoolSetting localInteractionShowLevelBadge = _LocalInteractionSettings.localInteractionShowLevelBadge;

  /// The banner over the picture when a local gift is sent.
  static const BoolSetting localInteractionEnableGiftEffects =
      _LocalInteractionSettings.localInteractionEnableGiftEffects;

  /// The platform pack previewed in the settings.
  static const StringSetting localInteractionPreviewPlatform =
      _LocalInteractionSettings.localInteractionPreviewPlatform;

  /// Local coins.
  static const IntSetting localInteractionCoins = _LocalInteractionSettings.localInteractionCoins;

  /// Local experience (a level per 500).
  static const IntSetting localInteractionExperience = _LocalInteractionSettings.localInteractionExperience;

  /// Gifts and coins added, newest first (at most 30).
  static const StringListSetting localInteractionHistory = _LocalInteractionSettings.localInteractionHistory;

  /// The local danmaku template's id, or `custom`.
  static const StringSetting localDanmakuPreset = _LocalInteractionSettings.localDanmakuPreset;

  /// The local danmaku colour, ARGB.
  static const IntSetting localDanmakuColor = _LocalInteractionSettings.localDanmakuColor;

  /// The local danmaku font size.
  static const DoubleSetting localDanmakuFontSize = _LocalInteractionSettings.localDanmakuFontSize;

  /// The local danmaku speed, pixels per second.
  static const DoubleSetting localDanmakuSpeed = _LocalInteractionSettings.localDanmakuSpeed;

  /// The local danmaku font weight.
  static const IntSetting localDanmakuFontWeight = _LocalInteractionSettings.localDanmakuFontWeight;

  /// The local danmaku outline.
  static const BoolSetting localDanmakuShowStroke = _LocalInteractionSettings.localDanmakuShowStroke;

  /// The outline width.
  static const DoubleSetting localDanmakuStrokeWidth = _LocalInteractionSettings.localDanmakuStrokeWidth;

  /// Where local danmaku fly: `scroll`, `top` or `bottom`.
  static const StringSetting localDanmakuPlacement = _LocalInteractionSettings.localDanmakuPlacement;

  /// The local danmaku font: `system`, `rounded`, `serif` or `mono`.
  static const StringSetting localDanmakuFontFamily = _LocalInteractionSettings.localDanmakuFontFamily;

  /// Italic local danmaku.
  static const BoolSetting localDanmakuItalic = _LocalInteractionSettings.localDanmakuItalic;

  /// The local danmaku opacity.
  static const DoubleSetting localDanmakuOpacity = _LocalInteractionSettings.localDanmakuOpacity;

  /// The local danmaku letter spacing.
  static const DoubleSetting localDanmakuLetterSpacing = _LocalInteractionSettings.localDanmakuLetterSpacing;

  /// The outline colour, ARGB.
  static const IntSetting localDanmakuStrokeColor = _LocalInteractionSettings.localDanmakuStrokeColor;

  /// The shadow (glow) of local danmaku.
  static const BoolSetting localDanmakuShowShadow = _LocalInteractionSettings.localDanmakuShowShadow;

  /// The shadow colour, ARGB.
  static const IntSetting localDanmakuShadowColor = _LocalInteractionSettings.localDanmakuShadowColor;

  /// The shadow blur.
  static const DoubleSetting localDanmakuShadowBlur = _LocalInteractionSettings.localDanmakuShadowBlur;

  /// The shadow offset.
  static const DoubleSetting localDanmakuShadowOffset = _LocalInteractionSettings.localDanmakuShadowOffset;

  /// How long a fixed (top or bottom) local danmaku stays, milliseconds.
  static const IntSetting localDanmakuFixedDurationMs = _LocalInteractionSettings.localDanmakuFixedDurationMs;

  /// Entering a room puts the local danmaku sent there in the last 24 hours (at most 20) back at the top of the.
  static const BoolSetting localInteractionReplayOnEnter = _LocalInteractionSettings.localInteractionReplayOnEnter;

  /// The user's phrases (D08.2), in their order: chips over the local danmaku composer, a tap sends one.
  static const StringListSetting localInteractionPhrases = _LocalInteractionSettings.localInteractionPhrases;

  /// The most phrases kept (D08.2).
  static const int localPhraseLimit = _LocalInteractionSettings.localPhraseLimit;

  /// Local growth (D08.3): watching a room, the first room of the day and local danmaku earn experience and coins.
  static const BoolSetting localInteractionGrowthEnabled = _LocalInteractionSettings.localInteractionGrowthEnabled;

  /// What local growth gave today (D08.3), JSON kept by the app (`LocalGrowthDay`): the local date, the time.
  static const StringSetting localInteractionGrowthDay = _LocalInteractionSettings.localInteractionGrowthDay;

  /// Which local gifts show their effect over the picture (D08.5 c2, "显示本地礼物特效" as three choices): `all`.
  static const StringSetting localInteractionGiftEffectLevel =
      _LocalInteractionSettings.localInteractionGiftEffectLevel;

  /// The local interaction's settings, in 3.x's order.
  static const List<Setting<Object>> localInteraction = _LocalInteractionSettings.localInteraction;

  // ---- backup (backup_controller.dart:37) ----
  /// Last backup folder (this device).
  static const StringSetting backupDirectory = _SourcesWindowSettings.backupDirectory;

  /// The kind of file "创建备份" wrote last (J03.1), the way Obtainium's "包含在备份中" remembers its choice: `data`.
  static const StringSetting backupContents = _SourcesWindowSettings.backupContents;

  /// Uploads a backup to the current WebDAV server while the app runs (J04.2, V01.9).
  static const BoolSetting webdavAutoBackupEnabled = _SourcesWindowSettings.webdavAutoBackupEnabled;

  /// Hours between automatic WebDAV backups (J04.2).
  static const IntSetting webdavAutoBackupHours = _SourcesWindowSettings.webdavAutoBackupHours;

  /// What an automatic WebDAV backup holds: `all` or `follows` (J04.2).
  static const StringSetting webdavAutoBackupScope = _SourcesWindowSettings.webdavAutoBackupScope;

  /// Folder below the WebDAV server's base URL (J04.2).
  static const StringSetting webdavAutoBackupFolder = _SourcesWindowSettings.webdavAutoBackupFolder;

  /// Automatic WebDAV backups kept in [webdavAutoBackupFolder] (J04.2).
  static const IntSetting webdavAutoBackupKeep = _SourcesWindowSettings.webdavAutoBackupKeep;

  /// Automatic WebDAV backups include cookies and WebDAV passwords (J04.2); off by default, as manual backups.
  static const BoolSetting webdavAutoBackupIncludeAccounts = _SourcesWindowSettings.webdavAutoBackupIncludeAccounts;

  /// Where update packages are downloaded (3.x `CacheController`'s `downloadDirectoryPath`).
  static const StringSetting downloadDirectoryPath = _SourcesWindowSettings.downloadDirectoryPath;

  /// Whether the user answered the download folder prompt (3.x `CacheController.downloadDirectoryDecisionPrefKey`).
  static const BoolSetting downloadDirectoryDecisionMade = _SourcesWindowSettings.downloadDirectoryDecisionMade;

  // ---- log (new; 3.x's switch lasted one session) ----
  /// Write the app log to a file.
  static const BoolSetting enableLocalLog = _AppSettings.enableLocalLog;

  /// The lowest level the log keeps: `debug`, `info`, `warning` or `error`.
  static const StringSetting logLevel = _AppSettings.logLevel;

  // ---- accounts, outside the cookie secrets ----
  /// Bilibili user id of the stored cookie (not secret).
  static const IntSetting bilibiliUid = _AppSettings.bilibiliUid;

  /// The nickname last verified for the stored Xiaohongshu cookie ('' when unknown).
  static const StringSetting xiaohongshuAccountName = _AppSettings.xiaohongshuAccountName;

  /// SHA-256 of the Xiaohongshu cookie that [xiaohongshuAccountName] belongs to; no cookie is stored in settings.
  static const StringSetting xiaohongshuCookieTag = _AppSettings.xiaohongshuCookieTag;

  /// When the Douyu cookie was saved (epoch seconds, 0 = unknown).
  static const IntSetting douyuCookieSavedAt = _AppSettings.douyuCookieSavedAt;

  // ---- interface mode (M14.1) ----
  /// New (M14.1): which interface the app shows.
  static const StringSetting uiMode = _AppearanceSettings.uiMode;

  /// New: the TV interface grows the focused card, button or tab by 5 %.
  static const BoolSetting tvFocusZoom = _AppearanceSettings.tvFocusZoom;

  /// The TV side menu always shows its names (A17.2 c2).
  static const BoolSetting tvMenuAlwaysExpanded = _AppearanceSettings.tvMenuAlwaysExpanded;

  /// The TV home's mode (A17.2 X1): `live` or `video` (A17.6).
  static const StringSetting tvMode = _AppearanceSettings.tvMode;

  /// The order of the TV side menu's entries (A17.9 c11; pane names): these first, the rest in the default order.
  static const StringListSetting tvMenuOrder = _AppearanceSettings.tvMenuOrder;

  /// The TV side menu's entries hidden (A17.9 c11; pane names); at least one stays shown.
  static const StringListSetting tvMenuHidden = _AppearanceSettings.tvMenuHidden;

  /// The TV side menu's own icons (A17.9-31; `pane:icon` pairs); the others keep their default icon.
  static const StringListSetting tvMenuIcons = _AppearanceSettings.tvMenuIcons;

  /// The TV interface's background (A17.8 h1): `none` (the theme's plain colour), `color`, `gradient`, `image` or.
  static const StringSetting tvWallpaperKind = _AppearanceSettings.tvWallpaperKind;

  /// What [tvWallpaperKind] shows: a colour (`AARRGGBB`), a gradient's name, or the file of the picture.
  static const StringSetting tvWallpaperValue = _AppearanceSettings.tvWallpaperValue;

  /// Where the picture or video came from (its address), so the grids can mark "✓ 当前", and the file the blur starts.
  static const StringSetting tvWallpaperSource = _AppearanceSettings.tvWallpaperSource;

  /// How the background fills the screen (A17.8 h1; `BoxFit` names; pure_live_TV `cover`).
  static const StringSetting tvWallpaperFit = _AppearanceSettings.tvWallpaperFit;

  /// The dark veil over the background, 0 to 1 (pure_live_TV 0.35).
  static const DoubleSetting tvWallpaperMask = _AppearanceSettings.tvWallpaperMask;

  /// The blur of a picture background (sigma; 0 is none), applied once when it is set (A17.8 h7).
  static const DoubleSetting tvWallpaperBlur = _AppearanceSettings.tvWallpaperBlur;

  // ---- music mode (A17.7) ----
  /// New (A17.7, pure_live_TV `musicDefaultPlayMode`): how the music queue moves on.
  static const StringSetting musicPlayMode = _AppearanceSettings.musicPlayMode;

  /// New (A17.7, pure_live_TV `musicDefaultAudioOnly`): music plays the audio only (cover and lyrics on screen).
  static const BoolSetting musicAudioOnly = _AppearanceSettings.musicAudioOnly;

  /// New (A17.7, pure_live_TV `musicResumeOnOpen`): opening music mode restores the last queue at the last.
  static const BoolSetting musicResumeOnOpen = _AppearanceSettings.musicResumeOnOpen;

  /// New (A17.7, pure_live_TV `musicPlayerProgressBar`): a thin progress line along the bottom of the player while.
  static const BoolSetting musicProgressLine = _AppearanceSettings.musicProgressLine;

  /// New (A17.7): prefer the Hi-Res (FLAC) audio when the account gets it.
  static const BoolSetting musicLossless = _AppearanceSettings.musicLossless;

  /// New (A17.7): the audio cache's size limit in MiB (0 turns caching off; a TV box has little storage).
  static const IntSetting musicCacheLimitMb = _AppearanceSettings.musicCacheLimitMb;

  /// New (A17.7): the third-party service addresses of music mode.
  static const JsonSetting musicThirdPartyEndpoints = _AppearanceSettings.musicThirdPartyEndpoints;

  // ---- internal ----
  /// The LAN-sync device id 3.x generated (remote_sync_service.dart:134).
  static const StringSetting remoteSyncDeviceId = _AppSettings.remoteSyncDeviceId;

  /// Every setting, in registry order.
  static const List<Setting<Object>> all = [
    ..._AppSettings.appCore,
    ..._AppearanceSettings.themeAndFont,
    ..._PlayerSettings.player,
    ..._DanmakuSettings.danmaku,
    ..._PlayerSettings.volume,
    ..._AppearanceSettings.layout,
    ..._SourcesWindowSettings.sourcesAndWindow,
    ...recorder,
    ...localInteraction,
    ..._LocalInteractionSettings.extras,
    ..._SourcesWindowSettings.backup,
    ..._AppSettings.meta,
    ..._AppearanceSettings.modes,
  ];

  static final Map<String, Setting<Object>> _byKey = {for (final setting in all) setting.key: setting};

  /// The setting stored under [key], if any.
  static Setting<Object>? byKey(String key) => _byKey[key];
}
