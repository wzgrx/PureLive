part of 'settings.dart';

abstract final class _PlayerSettings {
  // ---- player (player_settings_controller.dart:33-71) ----

  /// Index into contain, cover, fill, fitHeight, fitWidth, scaleDown; any
  /// other reads 0 (3.x `normalizeVideoFitIndex`; J01.3).
  static const videoFitIndex = IntSetting(
    'videoFitIndex',
    section: 'player',
    defaultValue: 0,
    min: 0,
    max: 5,
    resetOutOfRange: true,
  );

  /// Horizontal reflection of playback video, independent of source decoding.
  static const videoMirror = BoolSetting('videoMirror', section: 'player', defaultValue: false);

  /// Explicit room quality/line choices override the existing global defaults.
  static const rememberRoomPlaybackSelection = BoolSetting(
    'rememberRoomPlaybackSelection',
    section: 'player',
    defaultValue: true,
  );

  /// Bounded opaque room and option digests; never contains source requests.
  static const roomPlaybackPreferences = JsonSetting('roomPlaybackPreferences', section: 'player', defaultValue: {});

  /// Reset intent generations; local bookkeeping never enters a backup.
  static const roomPlaybackPreferenceEpochs = JsonSetting(
    'roomPlaybackPreferenceEpochs',
    section: 'player',
    defaultValue: {},
    scope: SettingScope.internal,
  );

  /// 3.x's player engine; v4 plays everything with mpv, kept for backups.
  static const videoPlayerKey = StringSetting('videoPlayerKey', section: 'player', defaultValue: 'mpv');

  /// Preferred quality name on Wi-Fi (`原画`, `蓝光8M`, `蓝光4M`, `超清`, `流畅`).
  static const preferResolution = StringSetting(
    'preferResolution',
    section: 'player',
    defaultValue: '原画',
    allowed: resolutions,
  );

  /// Preferred quality name on mobile data.
  static const preferResolutionCellular = StringSetting(
    'preferResolutionCellular',
    section: 'player',
    defaultValue: '原画',
    allowed: resolutions,
  );

  /// 3.x's quality names (player_consts.dart:25).
  static const Set<String> resolutions = {'原画', '蓝光8M', '蓝光4M', '超清', '流畅'};

  /// Hardware decoding.
  static const enableCodec = BoolSetting('enableCodec', section: 'player', defaultValue: true);

  /// The video codec to prefer (UPGRADES unified rule, 22-3, 14-5, 33-2,
  /// 8-8 — 3.x only knew "H.264 or nothing"): 'h264' (the default, the
  /// most compatible one, so HEVC is only played when chosen by hand),
  /// 'h265', 'av1', 'vp9', 'vp8', or 'auto' for the platform's own order
  /// ([VideoCodecs.preferences]).
  static const preferredVideoCodec = VideoCodecSetting(
    'preferredVideoCodec',
    section: 'player',
    defaultValue: 'h264',
    allowed: {'auto', 'h264', 'h265', 'av1', 'vp9', 'vp8'},
    // The key this choice replaced; a bool true was H.264 only, false let
    // every codec through (now `auto`).
    legacyKeys: ['preferH264'],
  );

  /// Opt-in Bilibili Raw candidates, followed by every official play line.
  static const bilibiliPreferRaw = BoolSetting('bilibiliPreferRaw', section: 'player', defaultValue: false);

  /// Compatibility output.
  static const playerCompatMode = BoolSetting('playerCompatMode', section: 'player', defaultValue: false);

  /// Android TV native `SurfaceView` direct hardware overlay (`mediacodec_embed`
  /// on a dedicated underlay `SurfaceView` behind transparent `FlutterSurfaceView`).
  static const tvNativeSurfaceView = BoolSetting('tvNativeSurfaceView', section: 'player', defaultValue: false);

  /// Custom mpv outputs.
  static const customPlayerOutput = BoolSetting('customPlayerOutput', section: 'player', defaultValue: false);

  /// Opt-in separate mpv window on Windows/Linux for newly created room players.
  /// App danmaku/overlays remain in the app; multiview and music do not follow it.
  static const standaloneMpvWindow = BoolSetting('standaloneMpvWindow', section: 'player', defaultValue: false);

  /// User-selected player executable, local to this computer and never backed up.
  static const externalPlayerExecutablePath = StringSetting(
    'externalPlayerExecutablePath',
    section: 'player',
    defaultValue: '',
    scope: SettingScope.local,
  );

  /// Fixed typed argument profile for the selected local executable.
  static const externalPlayerKind = StringSetting(
    'externalPlayerKind',
    section: 'player',
    defaultValue: 'mpv',
    allowed: {'mpv', 'vlc'},
    scope: SettingScope.local,
  );

  /// mpv `vo`.
  static const videoOutputDriver = StringSetting('videoOutputDriver', section: 'player', defaultValue: 'gpu');

  /// mpv `ao`.
  static const audioOutputDriver = StringSetting('audioOutputDriver', section: 'player', defaultValue: 'auto');

  /// mpv `hwdec`.
  static const videoHardwareDecoder = StringSetting('videoHardwareDecoder', section: 'player', defaultValue: 'auto');

  /// Picture-in-picture on leaving.
  static const floatPlay = BoolSetting('floatPlay', section: 'player', defaultValue: false);

  /// New (docs/A-界面设计/A07-直播间界面/A07.22-小窗改大小和尺寸设置; V01.5, D-036): how big the
  /// in-app floating window is ("小窗大小"): `small`, `medium` or `large`,
  /// 0.8, 1 and 1.25 × the size A07.8 c6 gives it. `medium` (the default)
  /// is that size, so nothing changes for a user who never picks one; 3.x
  /// had no such setting.
  static const floatWindowSize = StringSetting(
    'floatWindowSize',
    section: 'player',
    defaultValue: 'medium',
    allowed: {'small', 'medium', 'large'},
  );

  /// New (A07.22, as [floatWindowSize]): the in-app floating window's size
  /// for a landscape picture as the user pulled it (the grip or two
  /// fingers), as a factor of [floatWindowSize]'s; 1 = not changed. A
  /// factor, not pixels, so it fits another screen as well. Picking a size
  /// puts it back to 1.
  static const floatWindowLandscapeScale = DoubleSetting(
    'floatWindowLandscapeScale',
    section: 'player',
    defaultValue: 1,
    min: 0.25,
    max: 4,
  );

  /// New (A07.25 c6, the user: "位置也要记住，跨重启保存"): where the in-app
  /// floating window was left, kept across restarts — `x,y` as fractions of
  /// the screen's width and height, or `left,y` / `right,y` tucked into a
  /// side; empty for the corner. Internal: a place on this device's screen,
  /// not for backups.
  static const floatWindowPosition = StringSetting(
    'floatWindowPosition',
    section: 'player',
    defaultValue: '',
    scope: SettingScope.internal,
  );

  /// New (A07.22): [floatWindowLandscapeScale] for a portrait picture's
  /// window (each kept on its own, as upstream pure_live a25facd94).
  static const floatWindowPortraitScale = DoubleSetting(
    'floatWindowPortraitScale',
    section: 'player',
    defaultValue: 1,
    min: 0.25,
    max: 4,
  );

  /// Windows PiP on top.
  static const windowsPipAlwaysOnTop = BoolSetting('windowsPipAlwaysOnTop', section: 'player', defaultValue: false);

  /// Leaving the app from a playing room goes into the mini window by itself
  /// (U.2j, choice J1): the app's floating window, or the system's
  /// picture-in-picture with [useSystemPip] (A07.25; before, always the
  /// picture-in-picture). New in v4, off by default; 3.x only had the button.
  static const autoPipOnLeave = BoolSetting('autoPipOnLeave', section: 'player', defaultValue: false);

  /// New (A07.25 c12, D-042, "改用系统画中画"): the mini window button,
  /// leaving the app with the mini window and [autoPipOnLeave] use the
  /// system's picture-in-picture instead of the in-app window and its
  /// floating window over other apps ("显示在其他应用的上层"). Off by default;
  /// a user who had [autoPipOnLeave] on keeps the picture-in-picture (set
  /// once at start, `keepPictureInPicture`).
  static const useSystemPip = BoolSetting('useSystemPip', section: 'player', defaultValue: false);

  /// New (A07.25 c9): the toast saying the floating window can stay over
  /// other apps ("显示在其他应用的上层") was shown; it shows once. Internal: a
  /// note of this device's.
  static const floatOverlayTipShown = BoolSetting(
    'floatOverlayTipShown',
    section: 'player',
    defaultValue: false,
    scope: SettingScope.internal,
  );

  /// NVIDIA RTX video super resolution.
  static const enableRtxVsr = BoolSetting('enableRtxVsr', section: 'player', defaultValue: false);

  /// Hard stop on exit.
  static const useHardStopOnExit = BoolSetting('useHardStopOnExit', section: 'player', defaultValue: false);

  /// Portrait stream adaptation.
  static const enablePortraitStreamAdaptation = BoolSetting(
    'enablePortraitStreamAdaptation',
    section: 'player',
    defaultValue: true,
  );

  /// Portrait adaptive height.
  static const portraitAdaptiveHeight = BoolSetting('portraitAdaptiveHeight', section: 'player', defaultValue: true);

  /// Portrait layout.
  static const portraitLayoutMode = StringSetting('portraitLayoutMode', section: 'player', defaultValue: 'balanced');

  /// Portrait full-screen policy.
  static const portraitFullscreenPolicy = StringSetting(
    'portraitFullscreenPolicy',
    section: 'player',
    defaultValue: 'followSource',
  );

  /// Portrait full-screen display mode.
  static const portraitFullscreenDisplayMode = StringSetting(
    'portraitFullscreenDisplayMode',
    section: 'player',
    defaultValue: 'ambient',
  );

  /// Portrait PiP follows the source.
  static const portraitPipFollowSource = BoolSetting('portraitPipFollowSource', section: 'player', defaultValue: true);

  /// Portrait danmaku mode.
  static const portraitDanmakuMode = StringSetting(
    'portraitDanmakuMode',
    section: 'player',
    defaultValue: 'followGlobal',
  );

  /// New (A08.17): optional upward chat only in portrait fullscreen.
  static const portraitFullscreenDanmakuLayout = StringSetting(
    'portraitFullscreenDanmakuLayout',
    section: 'player',
    defaultValue: 'rolling',
    allowed: {'rolling', 'stacked'},
  );

  /// Remember per-room portrait overrides.
  static const rememberPortraitRoomOverride = BoolSetting(
    'rememberPortraitRoomOverride',
    section: 'player',
    defaultValue: true,
  );

  /// New (docs/A-界面设计/A07-直播间界面/A07.2-竖屏流和竖屏全屏 c14, U.2b2; 3.x has no such setting): in the
  /// portrait fullscreen an upward swipe in the middle of the picture opens
  /// the next room of the list the room was opened from, a downward one the
  /// previous. Off by default.
  static const portraitFullscreenSwipeSwitch = BoolSetting(
    'portraitFullscreenSwipeSwitch',
    section: 'player',
    defaultValue: false,
  );

  /// Portrait diagnostics overlay.
  static const showPortraitDiagnostics = BoolSetting('showPortraitDiagnostics', section: 'player', defaultValue: false);

  /// Per-room portrait layout, `{"platform:roomId": "<layout>"}`.
  static const portraitRoomOverrides = JsonSetting('portraitRoomOverrides', section: 'player', defaultValue: {});

  /// The wide room's chat column is folded away (docs/A-界面设计/A07-直播间界面/A07.5-宽屏左右分栏
  /// change 7; new in v4, remembered for the next room).
  static const livePlayChatCollapsed = BoolSetting('livePlayChatCollapsed', section: 'player', defaultValue: false);

  /// Wide rooms keep the figures and the time on air under the picture
  /// rather than above the chat (docs/A-界面设计/A07-直播间界面/A07.44-宽屏视频底栏开关,
  /// GitHub issue #180; new in v4, the bar 5.6.3 shipped with). The quality
  /// and line pickers follow [livePlayPickersInVideo].
  static const livePlayWideFooter = BoolSetting('livePlayWideFooter', section: 'player', defaultValue: true);

  /// Keep the quality and line pickers in the player's control bar outside
  /// the fullscreen too, rather than above the chat or in the wide footer
  /// (docs/A-界面设计/A07-直播间界面/A07.46-画质线路移入画面开关; off by default).
  static const livePlayPickersInVideo = BoolSetting('livePlayPickersInVideo', section: 'player', defaultValue: false);

  /// Split the merged quality and line pill into two separate 8 px buttons on
  /// wide desktop screens (≥1000 px); off keeps the default single merged pill.
  static const livePlayDesktopSplitPickers = BoolSetting(
    'livePlayDesktopSplitPickers',
    section: 'player',
    defaultValue: false,
  );

  /// Enables disk-backed history on the next single-room live open.
  static const livePlayRewind = BoolSetting('livePlayRewind', section: 'player', defaultValue: false);

  /// Disk allocation target in MiB, sampled independently of packet metadata.
  static const livePlayRewindMiB = IntSetting(
    'livePlayRewindMiB',
    section: 'player',
    defaultValue: 1024,
    min: 256,
    max: 8192,
  );

  /// A long press on the live picture opens the room switch panel. A
  /// danmaku item still keeps its own long-press action.
  static const livePlayLongPressSwitchRoom = BoolSetting(
    'livePlayLongPressSwitchRoom',
    section: 'player',
    defaultValue: false,
  );

  /// Opens the room panel after a deliberate leftward right-edge swipe.
  static const livePlayRightEdgeSwitchRoom = BoolSetting(
    'livePlayRightEdgeSwitchRoom',
    section: 'player',
    defaultValue: false,
  );

  /// Last chosen rotation interval; the active timer is never persisted.
  static const roomRotationSeconds = IntSetting(
    'roomRotationSeconds',
    section: 'player',
    defaultValue: 60,
    min: 5,
    max: 86400,
  );

  /// Last chosen order, independent of the saved queue itself.
  static const roomRotationOrder = StringSetting(
    'roomRotationOrder',
    section: 'player',
    defaultValue: 'ordered',
    allowed: {'ordered', 'shuffled'},
  );

  /// New (docs/A-界面设计/A07-直播间界面/A07.13-切换直播间面板/brief.md, docs/A-界面设计/A07-直播间界面/A07.13-切换直播间面板 c4; 3.x has no such
  /// setting): how the live room's "切换直播间" panel shows the rooms, kept
  /// from the panel's style button: `grid` (the default, 3.x's small cards,
  /// GitHub issue #37) or `list` (rows with a 16:9 cover).
  static const roomSwitcherLayout = StringSetting(
    'roomSwitcherLayout',
    section: 'player',
    defaultValue: 'grid',
    allowed: {'grid', 'list'},
  );

  // ---- volume (volume_settings_controller.dart:8-11) ----

  /// Default volume on phones.
  static const defaultMobileVolume = DoubleSetting(
    'defaultMobileVolume',
    section: 'volume',
    defaultValue: 0.5,
    min: 0,
    max: 1,
  );

  /// Default volume on desktops.
  static const defaultDesktopVolume = DoubleSetting(
    'defaultDesktopVolume',
    section: 'volume',
    defaultValue: 1,
    min: 0,
    max: 1,
  );

  /// "音量增强" (issue wzgrx/pure_live#38): extra gain in dB on top of the
  /// volume, for streams quieter than the platforms' own apps (which raise
  /// their sound); one of [volumeBoostSteps], 0 is off.
  static const volumeBoostDb = IntSetting(
    'volumeBoostDb',
    section: 'volume',
    defaultValue: 0,
    min: 0,
    max: 12,
    resetOutOfRange: true,
  );

  /// The choices of [volumeBoostDb].
  static const volumeBoostSteps = [0, 3, 6, 9, 12];

  /// Mute everything.
  static const globalVolumeMute = BoolSetting('globalVolumeMute', section: 'volume', defaultValue: false);

  /// Per-room volume, `{"room_vol_<platform>_<roomId>": 0..1}`.
  static const roomVolumes = JsonSetting('roomVolumes', section: 'volume', defaultValue: {});

  /// Optional per-room signed dB overrides; absent entries inherit the global gain.
  static const roomVolumeGains = JsonSetting('roomVolumeGains', section: 'volume', defaultValue: {});

  /// Application capture banner visibility; OS privacy indicators are unaffected.
  static const screenCaptureHint = StringSetting('screenCaptureHint', section: 'app', defaultValue: 'full');

  /// Optional local image or colour behind phone and desktop pages.
  static const customBackground = JsonSetting('customBackground', section: 'app', defaultValue: {});

  /// Local clock and media input-rate presentation; absent keys retain defaults.
  static const playbackHud = JsonSetting('playbackHud', section: 'player', defaultValue: {});

  /// Opt-in codec, Raw and CDN annotations; older installations stay concise.
  static const playbackLineDetails = BoolSetting('playbackLineDetails', section: 'player', defaultValue: false);

  /// Opt-in coexistence with external media; system interruptions still apply.
  static const allowAudioMixing = BoolSetting('allowAudioMixing', section: 'volume', defaultValue: false);

  static const List<Setting<Object>> player = [
    videoFitIndex,
    videoMirror,
    rememberRoomPlaybackSelection,
    roomPlaybackPreferences,
    roomPlaybackPreferenceEpochs,
    videoPlayerKey,
    preferResolution,
    preferResolutionCellular,
    enableCodec,
    preferredVideoCodec,
    bilibiliPreferRaw,
    playerCompatMode,
    tvNativeSurfaceView,
    customPlayerOutput,
    standaloneMpvWindow,
    externalPlayerExecutablePath,
    externalPlayerKind,
    videoOutputDriver,
    audioOutputDriver,
    videoHardwareDecoder,
    floatPlay,
    floatWindowSize,
    floatWindowLandscapeScale,
    floatWindowPortraitScale,
    floatWindowPosition,
    windowsPipAlwaysOnTop,
    autoPipOnLeave,
    useSystemPip,
    floatOverlayTipShown,
    enableRtxVsr,
    useHardStopOnExit,
    enablePortraitStreamAdaptation,
    portraitAdaptiveHeight,
    portraitLayoutMode,
    portraitFullscreenPolicy,
    portraitFullscreenDisplayMode,
    portraitPipFollowSource,
    portraitDanmakuMode,
    portraitFullscreenDanmakuLayout,
    rememberPortraitRoomOverride,
    portraitFullscreenSwipeSwitch,
    showPortraitDiagnostics,
    portraitRoomOverrides,
    livePlayChatCollapsed,
    livePlayWideFooter,
    livePlayPickersInVideo,
    livePlayDesktopSplitPickers,
    livePlayRewind,
    livePlayRewindMiB,
    livePlayLongPressSwitchRoom,
    livePlayRightEdgeSwitchRoom,
    roomSwitcherLayout,
    roomRotationSeconds,
    roomRotationOrder,
  ];

  static const List<Setting<Object>> volume = [
    defaultMobileVolume,
    defaultDesktopVolume,
    volumeBoostDb,
    globalVolumeMute,
    roomVolumes,
    roomVolumeGains,
    playbackHud,
    playbackLineDetails,
    customBackground,
    screenCaptureHint,
    allowAudioMixing,
  ];
}
