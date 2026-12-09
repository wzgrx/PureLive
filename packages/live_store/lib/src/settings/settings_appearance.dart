part of 'settings.dart';

abstract final class _AppearanceSettings {
  // ---- theme (theme_settings_controller.dart:17-24) ----

  /// `System`, `Dark` or `Light` (3.x's stored names).
  static const themeMode = StringSetting(
    'themeMode',
    section: 'theme',
    defaultValue: 'System',
    allowed: {'System', 'Dark', 'Light'},
  );

  /// Material You colours.
  static const enableDynamicTheme = BoolSetting('enableDynamicTheme', section: 'theme', defaultValue: false);

  /// Liquid glass (A01.5, A01.6): the home page's bottom bar floats as
  /// liquid glass over the page. On since 5.2 (user 2026-10-16: "增加类似
  /// Liquid Glass"); off: the plain bar as before.
  static const liquidGlass = BoolSetting('liquidGlass', section: 'theme', defaultValue: true);

  /// A tablet's home page keeps the phone's bottom bar instead of the side
  /// rail (V02.6, issue #4: "平板可以有玻璃底栏吗"); Android and iOS only.
  /// Off: the rail from 600 wide, as before.
  static const homeBottomBarOnWide = BoolSetting('homeBottomBarOnWide', section: 'theme', defaultValue: false);

  /// The home page's bottom bar is lower (V02.11, issue #9: "底栏高度太高"):
  /// the plain bar 64 instead of Material's 80, the glass capsule 56
  /// instead of 68. Off: as before.
  static const homeBottomBarCompact = BoolSetting('homeBottomBarCompact', section: 'theme', defaultValue: false);

  /// Android home navigation hides on upward content scrolling when enabled.
  static const homeNavigationAutoHide = BoolSetting('homeNavigationAutoHide', section: 'theme', defaultValue: false);

  /// The phone's navigation destinations keep their visible names by default.
  static const mobileNavigationLabels = BoolSetting('mobileNavigationLabels', section: 'theme', defaultValue: true);

  /// The desktop side rail keeps its visible names by default.
  static const desktopNavigationLabels = BoolSetting('desktopNavigationLabels', section: 'theme', defaultValue: true);

  /// How frosted the liquid glass is, 0 clear to 1 heavy frost (A01.8,
  /// iOS 27's "Liquid Glass" slider); 0.5, the middle, by default.
  static const liquidGlassFrost = DoubleSetting(
    'liquidGlassFrost',
    section: 'theme',
    defaultValue: 0.5,
    min: 0,
    max: 1,
  );

  /// Seed colour, `AARRGGBB` hex. The default is the brand blue (U.6b C-3);
  /// 3.x's default [legacyThemeColor] is moved to it once
  /// ([themeColorMigration], `LegacyRules.themeColor`).
  static const themeColorSwitch = StringSetting('themeColorSwitch', section: 'theme', defaultValue: brandThemeColor);

  /// The brand blue, the default theme colour.
  static const String brandThemeColor = 'FF2E6FE0';

  /// 3.x's default theme colour (`Colors.blue`); 3.x stored it on its first
  /// start, so an untouched 3.x install has it.
  static const String legacyThemeColor = 'FF2196F3';

  /// New (U.6b C-4): black backgrounds in the dark theme.
  static const pureBlackTheme = BoolSetting('pureBlackTheme', section: 'theme', defaultValue: false);

  /// Bookkeeping: 1 once a stored [legacyThemeColor] was moved to
  /// [brandThemeColor] (so a later pick of 3.x's blue stays).
  static const themeColorMigration = IntSetting(
    'themeColorMigration',
    section: 'meta',
    defaultValue: 0,
    scope: SettingScope.internal,
  );

  /// Language display name (`简体中文`, `English`, `日本語`…, the app's
  /// `AppLanguage.displayName`); 3.x's backups also used `languageName`.
  static const language = StringSetting(
    'language',
    section: 'theme',
    defaultValue: '简体中文',
    legacyKeys: ['languageName'],
  );

  /// Grid spacing.
  static const crossAxisSpacing = DoubleSetting('crossAxisSpacing', section: 'theme', defaultValue: 6, min: 0, max: 64);

  /// Grid spacing.
  static const mainAxisSpacing = DoubleSetting('mainAxisSpacing', section: 'theme', defaultValue: 6, min: 0, max: 64);

  /// Loading indicator style key.
  static const loadingStyle = StringSetting('loadingStyle', section: 'theme', defaultValue: 'default');

  /// Loading indicator colour; empty follows the theme.
  static const loadingStyleColorSwitch = StringSetting('loadingStyleColorSwitch', section: 'theme', defaultValue: '');

  // ---- font (font_settings_controller.dart:39-47) ----

  /// Text scale (0.5..2, font_settings_controller.dart:17-18).
  static const textScaleFactor = DoubleSetting('textScaleFactor', section: 'font', defaultValue: 1, min: 0.5, max: 2);

  /// Small text size (9..15, font_settings_controller.dart:19-33 gives
  /// every size's range).
  static const fontSizeBodySmall = DoubleSetting(
    'fontSizeBodySmall',
    section: 'font',
    defaultValue: 12,
    min: 9,
    max: 15,
  );

  /// Body text size (11..17).
  static const fontSizeBodyMedium = DoubleSetting(
    'fontSizeBodyMedium',
    section: 'font',
    defaultValue: 13,
    min: 11,
    max: 17,
  );

  /// Large body text size (12..18).
  static const fontSizeBodyLarge = DoubleSetting(
    'fontSizeBodyLarge',
    section: 'font',
    defaultValue: 14,
    min: 12,
    max: 18,
  );

  /// Heading size (13..20).
  static const fontSizeTitleMedium = DoubleSetting(
    'fontSizeTitleMedium',
    section: 'font',
    defaultValue: 15,
    min: 13,
    max: 20,
  );

  /// Large heading size (16..26).
  static const fontSizeTitleLarge = DoubleSetting(
    'fontSizeTitleLarge',
    section: 'font',
    defaultValue: 20,
    min: 16,
    max: 26,
  );

  /// App font id.
  static const fontFamilyName = StringSetting('fontFamilyName', section: 'font', defaultValue: 'Default');

  /// App font file (downloaded on this device).
  static const fontFamilyFileName = StringSetting('fontFamilyFileName', section: 'font', defaultValue: '');

  /// Danmaku font file (downloaded on this device).
  static const danmakuFontFamilyFileName = StringSetting(
    'danmakuFontFamilyFileName',
    section: 'font',
    defaultValue: '',
  );

  // ---- room card (room_card_settings_controller.dart:251-265) ----

  /// Phone card preset (`compact`, `normal`, `rich`, `custom`).
  static const roomCardMobilePreset = StringSetting(
    'room_card_mobile_preset',
    section: 'roomCard',
    defaultValue: 'normal',
    allowed: {'compact', 'normal', 'rich', 'custom'},
    backupKey: 'mobilePreset',
  );

  /// Desktop card preset.
  static const roomCardDesktopPreset = StringSetting(
    'room_card_desktop_preset',
    section: 'roomCard',
    defaultValue: 'normal',
    allowed: {'compact', 'normal', 'rich', 'custom'},
    backupKey: 'desktopPreset',
  );

  /// Phone card appearance; empty uses the preset.
  static const roomCardMobileConfig = JsonSetting(
    'room_card_mobile_config',
    section: 'roomCard',
    defaultValue: {},
    backupKey: 'mobileConfig',
  );

  /// Desktop card appearance; empty uses the preset.
  static const roomCardDesktopConfig = JsonSetting(
    'room_card_desktop_config',
    section: 'roomCard',
    defaultValue: {},
    backupKey: 'desktopConfig',
  );

  /// How large the room cards of a desktop grid are (V02.47): `smaller`,
  /// `small`, `standard` (the widths of UI.md §5.3), `large`, `xlarge` or
  /// `xxlarge`.
  static const roomCardSize = StringSetting(
    'room_card_size',
    section: 'roomCard',
    defaultValue: 'standard',
    allowed: {'smaller', 'small', 'standard', 'large', 'xlarge', 'xxlarge'},
    backupKey: 'cardSize',
  );

  /// Independent mobile card density; standard preserves existing layouts.
  static const roomCardMobileSize = StringSetting(
    'room_card_mobile_size',
    section: 'roomCard',
    defaultValue: 'standard',
    allowed: {'standard', 'large'},
    backupKey: 'mobileCardSize',
  );

  // ---- page (page_settings_controller.dart:14-19) ----

  /// Page-size selector.
  static const pageShowSizeSelector = BoolSetting(
    'page_show_size_selector',
    section: 'page',
    defaultValue: true,
    backupKey: 'showPageSizeSelector',
  );

  /// "Go to page" button.
  static const pageShowGotoButton = BoolSetting(
    'page_show_goto_button',
    section: 'page',
    defaultValue: true,
    backupKey: 'showGotoButton',
  );

  /// Scroll-to-top button.
  static const pageShowScrollTop = BoolSetting(
    'page_show_scroll_top',
    section: 'page',
    defaultValue: true,
    backupKey: 'showScrollToTopBtn',
  );

  /// Rooms per page; 0 = by screen width (20 above 960 logical px, else 12,
  /// page_settings_controller.dart:23-32), decided by the UI.
  static const pageDefaultSize = IntSetting(
    'page_default_size',
    section: 'page',
    defaultValue: 0,
    min: 0,
    max: 100,
    backupKey: 'defaultPageSize',
  );

  /// Page-size choices, comma separated (a list of numbers in backups).
  static const pageSizeOptions = StringSetting(
    'page_size_options_raw',
    section: 'page',
    defaultValue: '',
    backupKey: 'pageSizeOptions',
  );

  // ---- interface mode (M14.1) ----

  /// New (M14.1): which interface the app shows — `auto` (the TV interface on
  /// an Android TV, the phone/desktop one elsewhere), `phone` or `tv`. Kept
  /// on this device only: a phone's backup must not switch a TV to the phone
  /// interface, so it is never exported (and a settings reset keeps it).
  static const uiMode = StringSetting(
    'uiMode',
    section: 'app',
    defaultValue: 'auto',
    allowed: {'auto', 'phone', 'tv'},
    scope: SettingScope.internal,
  );

  /// New (docs/A-界面设计/A17-电视界面/A17.1-电视设计系统和通用组件 c2): the TV interface grows the focused card,
  /// button or tab by 5 %; a slow box can switch it off and keep only the
  /// focus ring.
  static const tvFocusZoom = BoolSetting('tvFocusZoom', section: 'app', defaultValue: true);

  /// The TV side menu always shows its names (A17.2 c2); off, it is a rail
  /// of icons that opens over the page when the focus moves in.
  static const tvMenuAlwaysExpanded = BoolSetting('tvMenuAlwaysExpanded', section: 'app', defaultValue: false);

  /// The TV home's mode (A17.2 X1): `live` or `video` (A17.6).
  static const tvMode = StringSetting('tvMode', section: 'app', defaultValue: 'live');

  /// The order of the TV side menu's entries (A17.9 c11; pane names): these
  /// first, the rest in the default order. Empty: the default order.
  static const tvMenuOrder = StringListSetting('tvMenuOrder', section: 'app', defaultValue: []);

  /// The TV side menu's entries hidden (A17.9 c11; pane names); at least
  /// one stays shown.
  static const tvMenuHidden = StringListSetting('tvMenuHidden', section: 'app', defaultValue: []);

  /// The TV side menu's own icons (A17.9-31; `pane:icon` pairs); the others
  /// keep their default icon.
  static const tvMenuIcons = StringListSetting('tvMenuIcons', section: 'app', defaultValue: []);

  /// The TV interface's background (A17.8 h1): `none` (the theme's plain
  /// colour), `color`, `gradient`, `image` or `video`.
  static const tvWallpaperKind = StringSetting('tvWallpaperKind', section: 'app', defaultValue: 'none');

  /// What [tvWallpaperKind] shows: a colour (`AARRGGBB`), a gradient's name,
  /// or the file of the picture (blurred already) or video.
  static const tvWallpaperValue = StringSetting('tvWallpaperValue', section: 'app', defaultValue: '');

  /// Where the picture or video came from (its address), so the grids can
  /// mark "✓ 当前", and the file the blur starts from.
  static const tvWallpaperSource = StringSetting('tvWallpaperSource', section: 'app', defaultValue: '');

  /// How the background fills the screen (A17.8 h1; `BoxFit` names; pure_live_TV `cover`).
  static const tvWallpaperFit = StringSetting('tvWallpaperFit', section: 'app', defaultValue: 'cover');

  /// The dark veil over the background, 0 to 1 (pure_live_TV 0.35).
  static const tvWallpaperMask = DoubleSetting('tvWallpaperMask', section: 'app', defaultValue: 0.35, min: 0, max: 1);

  /// The blur of a picture background (sigma; 0 is none), applied once when
  /// it is set (A17.8 h7).
  static const tvWallpaperBlur = DoubleSetting('tvWallpaperBlur', section: 'app', defaultValue: 0, min: 0, max: 48);

  // ---- music mode (A17.7) ----

  /// New (A17.7, pure_live_TV `musicDefaultPlayMode`): how the music queue
  /// moves on — `sequence`, `repeatOne` or `shuffle` (live_vod `PlayMode`
  /// names; the TV client stored `sequence`/`loopOne`/`random`).
  static const musicPlayMode = StringSetting(
    'musicPlayMode',
    section: 'music',
    defaultValue: 'sequence',
    allowed: {'sequence', 'repeatOne', 'shuffle'},
  );

  /// New (A17.7, pure_live_TV `musicDefaultAudioOnly`): music plays the
  /// audio only (cover and lyrics on screen); off shows the video picture.
  static const musicAudioOnly = BoolSetting('musicAudioOnly', section: 'music', defaultValue: true);

  /// New (A17.7, pure_live_TV `musicResumeOnOpen`): opening music mode
  /// restores the last queue at the last position.
  static const musicResumeOnOpen = BoolSetting('musicResumeOnOpen', section: 'music', defaultValue: false);

  /// New (A17.7, pure_live_TV `musicPlayerProgressBar`): a thin progress
  /// line along the bottom of the player while its controls are hidden.
  static const musicProgressLine = BoolSetting('musicProgressLine', section: 'music', defaultValue: true);

  /// New (A17.7): prefer the Hi-Res (FLAC) audio when the account gets it.
  static const musicLossless = BoolSetting('musicLossless', section: 'music', defaultValue: false);

  /// New (A17.7): the audio cache's size limit in MiB (0 turns caching off;
  /// a TV box has little storage).
  static const musicCacheLimitMb = IntSetting(
    'musicCacheLimitMb',
    section: 'music',
    defaultValue: 1024,
    min: 0,
    max: 20480,
  );

  /// New (A17.7): the third-party service addresses of music mode (playlist
  /// mirrors, lyric services; live_vod `ThirdPartyEndpoints.toJson`); empty
  /// keeps every default.
  static const musicThirdPartyEndpoints = JsonSetting('musicThirdPartyEndpoints', section: 'music', defaultValue: {});

  static const List<Setting<Object>> themeAndFont = [
    themeMode,
    enableDynamicTheme,
    liquidGlass,
    homeBottomBarOnWide,
    homeBottomBarCompact,
    homeNavigationAutoHide,
    mobileNavigationLabels,
    desktopNavigationLabels,
    liquidGlassFrost,
    themeColorSwitch,
    pureBlackTheme,
    themeColorMigration,
    language,
    crossAxisSpacing,
    mainAxisSpacing,
    loadingStyle,
    loadingStyleColorSwitch,
    textScaleFactor,
    fontSizeBodySmall,
    fontSizeBodyMedium,
    fontSizeBodyLarge,
    fontSizeTitleMedium,
    fontSizeTitleLarge,
    fontFamilyName,
    fontFamilyFileName,
    danmakuFontFamilyFileName,
  ];

  static const List<Setting<Object>> layout = [
    roomCardMobilePreset,
    roomCardDesktopPreset,
    roomCardMobileConfig,
    roomCardDesktopConfig,
    roomCardSize,
    roomCardMobileSize,
    pageShowSizeSelector,
    pageShowGotoButton,
    pageShowScrollTop,
    pageDefaultSize,
    pageSizeOptions,
  ];

  static const List<Setting<Object>> modes = [
    uiMode,
    tvFocusZoom,
    tvMenuAlwaysExpanded,
    tvMode,
    tvMenuOrder,
    tvMenuHidden,
    tvMenuIcons,
    tvWallpaperKind,
    tvWallpaperValue,
    tvWallpaperSource,
    tvWallpaperFit,
    tvWallpaperMask,
    tvWallpaperBlur,
    musicPlayMode,
    musicAudioOnly,
    musicResumeOnOpen,
    musicProgressLine,
    musicLossless,
    musicCacheLimitMb,
    musicThirdPartyEndpoints,
  ];
}
