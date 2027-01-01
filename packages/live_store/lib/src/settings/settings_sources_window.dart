part of 'settings.dart';

abstract final class _SourcesWindowSettings {
  // ---- refresh (refresh_config_controller.dart:21-30) ----

  /// Follow pages keep their existing device policy unless explicitly chosen.
  static const favoritePagingMode = StringSetting(
    'favoritePagingMode',
    section: 'refresh',
    defaultValue: 'auto',
    allowed: {'auto', 'on', 'off'},
  );

  /// Zero keeps the established automatic/global size; explicit sizes are local pages.
  static const favoritePageSize = IntSetting(
    'favoritePageSize',
    section: 'refresh',
    defaultValue: 0,
    min: 0,
    max: 1000,
  );

  /// Keeps the existing first-session verification on by default.
  static const refreshFavoriteOnStart = BoolSetting('refreshFavoriteOnStart', section: 'refresh', defaultValue: true);

  /// Keeps the existing refresh on reselecting follows on by default.
  static const refreshFavoriteOnReselect = BoolSetting(
    'refreshFavoriteOnReselect',
    section: 'refresh',
    defaultValue: true,
  );

  /// Optional exact-page refresh after explicit pagination.
  static const refreshFavoriteOnPageChange = BoolSetting(
    'refreshFavoriteOnPageChange',
    section: 'refresh',
    defaultValue: false,
  );

  /// Optional refresh after an explicit platform/tag/view change, never each search keystroke.
  static const refreshFavoriteOnCategoryChange = BoolSetting(
    'refreshFavoriteOnCategoryChange',
    section: 'refresh',
    defaultValue: false,
  );

  /// Refresh follows on a timer.
  static const autoRefreshFavorite = BoolSetting('autoRefreshFavorite', section: 'refresh', defaultValue: false);

  /// Refresh follows when the app returns.
  static const refreshFavoriteOnResume = BoolSetting('refreshFavoriteOnResume', section: 'refresh', defaultValue: true);

  /// Minutes between follow refreshes (5..360).
  static const autoRefreshInterval = IntSetting(
    'autoRefreshInterval',
    section: 'refresh',
    defaultValue: 30,
    min: 5,
    max: 360,
  );

  /// Parallel refresh requests (1..20).
  static const maxConcurrentRefresh = IntSetting(
    'maxConcurrentRefresh',
    section: 'refresh',
    defaultValue: 4,
    min: 1,
    max: 20,
  );

  /// "开播提醒": a system notification when a followed streamer goes live,
  /// while the app runs (O01.1, V01.1; new in v4, off as D-036 asks).
  static const liveAlertEnabled = BoolSetting('liveAlertEnabled', section: 'refresh', defaultValue: false);

  /// The tags whose follows [liveAlertEnabled] covers; empty covers every
  /// follow (O01.1).
  static const liveAlertTagIds = StringListSetting('liveAlertTagIds', section: 'refresh', defaultValue: []);

  /// The follows given their own "开播提醒" switch (A09.13; identity keys,
  /// `platform:roomId`): covered besides [liveAlertTagIds]'s. New in v4,
  /// empty: as before.
  static const liveAlertRoomKeys = StringListSetting('liveAlertRoomKeys', section: 'refresh', defaultValue: []);

  /// [liveAlertEnabled] also checks after Android froze or cleared the
  /// app (O01.2, WorkManager every 15 minutes or later). New in v4, on:
  /// only does anything while [liveAlertEnabled] is on.
  static const liveAlertBackground = BoolSetting('liveAlertBackground', section: 'refresh', defaultValue: true);

  /// Refresh covers on a timer.
  static const autoRefreshThumbnails = BoolSetting('autoRefreshThumbnails', section: 'refresh', defaultValue: false);

  /// Minutes between cover refreshes (5..360).
  static const thumbnailRefreshInterval = IntSetting(
    'thumbnailRefreshInterval',
    section: 'refresh',
    defaultValue: 30,
    min: 5,
    max: 360,
  );

  // ---- iptv (iptv_settings_controller.dart:22-27) ----

  /// Selected source name.
  static const selectedSourceName = StringSetting('selectedSourceName', section: 'iptv', defaultValue: '');

  /// Selected source id.
  static const selectedSourceId = StringSetting('selectedSourceId', section: 'iptv', defaultValue: '');

  /// Automatic sync.
  static const isAutoSyncEnabled = BoolSetting('isAutoSyncEnabled', section: 'iptv', defaultValue: false);

  /// Sync interval in hours (2..72).
  static const autoSyncHoursInterval = IntSetting(
    'autoSyncHoursInterval',
    section: 'iptv',
    defaultValue: 24,
    min: 2,
    max: 72,
  );

  /// IPTV User-Agent.
  static const customIptvUserAgent = StringSetting('customIptvUserAgent', section: 'iptv', defaultValue: '');

  /// Playlist folder (3.x's default is the literal key).
  static const m3uDirectory = StringSetting('m3uDirectory', section: 'iptv', defaultValue: 'm3uDirectory');

  /// The playlist the popular page's IPTV tab shows (V02.9, issue #6): a
  /// playlist id; empty for the built-in hot list (3.x showed only that).
  static const iptvPopularPlaylist = StringSetting('iptvPopularPlaylist', section: 'iptv', defaultValue: '');

  /// The built-in hot list was deleted (V02.9): it is not imported again
  /// until restored on the IPTV page (3.x imported it again on every visit).
  static const iptvHotRemoved = BoolSetting('iptvHotRemoved', section: 'iptv', defaultValue: false);

  // ---- proxy (proxy_settings_controller.dart:11-18) ----

  /// Player proxy.
  static const enableProxy = BoolSetting('enableProxy', section: 'proxy', defaultValue: false);

  /// Player proxy host.
  static const proxyHost = StringSetting('proxyHost', section: 'proxy', defaultValue: '');

  /// Player proxy port; outside 1..65535 reads 7897 (3.x
  /// `normalizeStoredProxyPort`, proxy_routing.dart:9; J01.3).
  static const proxyPort = IntSetting(
    'proxyPort',
    section: 'proxy',
    defaultValue: 7897,
    min: 1,
    max: 65535,
    resetOutOfRange: true,
  );

  /// App (request) proxy.
  static const enableAppProxy = BoolSetting('enableAppProxy', section: 'proxy', defaultValue: false);

  /// App proxy host.
  static const appProxyHost = StringSetting('appProxyHost', section: 'proxy', defaultValue: '');

  /// App proxy port; outside 1..65535 reads 7897 (as [proxyPort]).
  static const appProxyPort = IntSetting(
    'appProxyPort',
    section: 'proxy',
    defaultValue: 7897,
    min: 1,
    max: 65535,
    resetOutOfRange: true,
  );

  /// Global proxy routing mode (`manual`, `subscription`, `localBridge`).
  static const proxyRoutingMode = StringSetting('proxyRoutingMode', section: 'proxy', defaultValue: 'manual');

  /// Non-secret metadata list of imported proxy subscriptions (JSON).
  static const proxySubscriptionsJson = StringSetting('proxySubscriptionsJson', section: 'proxy', defaultValue: '[]');

  /// Non-secret metadata list of parsed proxy nodes (JSON; credentials stripped).
  static const proxyNodesMetaJson = StringSetting('proxyNodesMetaJson', section: 'proxy', defaultValue: '[]');

  /// Per-platform proxy split-routing rules (JSON).
  static const proxySiteRulesJson = StringSetting('proxySiteRulesJson', section: 'proxy', defaultValue: '[]');

  /// Local Clash / Mihomo / sing-box External Controller API base URL.
  static const proxyClashApiUrl = StringSetting(
    'proxyClashApiUrl',
    section: 'proxy',
    defaultValue: 'http://127.0.0.1:9090',
  );

  /// Active Clash selector group name for auto node switching.
  static const proxyClashGroup = StringSetting('proxyClashGroup', section: 'proxy', defaultValue: 'PROXY');

  /// Allows the external bridge to switch the selected Clash node.
  static const proxyAllowClashControl = BoolSetting('proxyAllowClashControl', section: 'iptv', defaultValue: false);

  /// Local loopback HTTP proxy port exposed by v2rayNG / Clash / sing-box.
  static const proxyLocalRelayPort = IntSetting(
    'proxyLocalRelayPort',
    section: 'proxy',
    defaultValue: 10809,
    min: 1,
    max: 65535,
    resetOutOfRange: true,
  );

  /// Opt-in flag routing Live Translation AI requests through the smart proxy.
  static const proxyRouteTranslation = BoolSetting('proxyRouteTranslation', section: 'proxy', defaultValue: false);

  /// Whether to show the compact live VPN latency badge inside the live room header.
  static const proxyShowRoomBadge = BoolSetting('proxyShowRoomBadge', section: 'proxy', defaultValue: true);

  static const proxySelectionStrategy = StringSetting(
    'proxySelectionStrategy',
    section: 'proxy',
    defaultValue: 'balanced',
  );
  static const proxyAutoSelectBest = BoolSetting('proxyAutoSelectBest', section: 'proxy', defaultValue: true);
  static const roomChatHeaderQuickTools = StringSetting(
    'roomChatHeaderQuickTools',
    section: 'danmaku',
    defaultValue: 'vpn,translate,danmaku',
  );

  // ---- window, exit, startup (window_size_controller.dart, exit_settings_controller.dart, startup_controller.dart) ----

  /// Restore the main window's last normal bounds and maximized state.
  static const rememberWindowGeometry = BoolSetting(
    'rememberWindowGeometry',
    section: 'windowSize',
    defaultValue: true,
  );

  /// Window width.
  static const windowWidth = DoubleSetting(
    'window_width',
    section: 'windowSize',
    defaultValue: 1280,
    min: 400,
    max: 16384,
  );

  /// Window height.
  static const windowHeight = DoubleSetting(
    'window_height',
    section: 'windowSize',
    defaultValue: 720,
    min: 300,
    max: 16384,
  );

  /// Remember the PiP window position.
  static const rememberPipPosition = BoolSetting('rememberPipPosition', section: 'windowSize', defaultValue: true);

  /// PiP display.
  static const windowsPipDisplayId = StringSetting(
    'windows_pip_display_id',
    section: 'windowSize',
    defaultValue: '',
    backupKey: 'displayId',
  );

  /// PiP geometry (0..16384, window_size_controller.dart:308, J01.2; 0 =
  /// nothing remembered).
  static const windowsPipWidth = DoubleSetting(
    'windows_pip_width',
    section: 'windowSize',
    defaultValue: 0,
    min: 0,
    max: 16384,
    backupKey: 'windowsPipWidth',
  );

  /// PiP geometry (as [windowsPipWidth]).
  static const windowsPipHeight = DoubleSetting(
    'windows_pip_height',
    section: 'windowSize',
    defaultValue: 0,
    min: 0,
    max: 16384,
    backupKey: 'windowsPipHeight',
  );

  /// PiP geometry.
  static const windowsPipX = DoubleSetting(
    'windows_pip_x',
    section: 'windowSize',
    defaultValue: 0,
    backupKey: 'windowsPipX',
  );

  /// PiP geometry.
  static const windowsPipY = DoubleSetting(
    'windows_pip_y',
    section: 'windowSize',
    defaultValue: 0,
    backupKey: 'windowsPipY',
  );

  /// Do not ask on exit.
  static const dontAskExit = BoolSetting('dontAskExit', section: 'exit', defaultValue: false);

  /// `exit` or `minimize`.
  static const exitChoose = StringSetting(
    'exitChoose',
    section: 'exit',
    defaultValue: 'exit',
    allowed: {'exit', 'minimize'},
  );

  /// Shutdown timer, minutes.
  static const autoShutDownTime = IntSetting(
    'autoShutDownTime',
    section: 'exit',
    defaultValue: 120,
    min: 1,
    max: 525600,
  );

  /// Shutdown timer.
  static const enableAutoShutDownTime = BoolSetting('enableAutoShutDownTime', section: 'exit', defaultValue: false);

  /// Start with Windows (3.x's default is on).
  static const enableStartUp = BoolSetting('enableStartUp', section: 'startup', defaultValue: true);

  // ---- backup (backup_controller.dart:37) ----

  /// Last backup folder (this device).
  static const backupDirectory = StringSetting(
    'backupDirectory',
    section: 'backup',
    defaultValue: '',
    scope: SettingScope.internal,
  );

  /// The kind of file "创建备份" wrote last (J03.1), the way Obtainium's
  /// "包含在备份中" remembers its choice: `data`, `settings` or
  /// `sensitive`. A choice of this device, so backups do not carry it.
  static const backupContents = StringSetting(
    'backupContents',
    section: 'backup',
    defaultValue: 'settings',
    allowed: {'data', 'settings', 'sensitive'},
    scope: SettingScope.internal,
  );

  /// Uploads a backup to the current WebDAV server while the app runs
  /// (J04.2, V01.9).
  static const webdavAutoBackupEnabled = BoolSetting(
    'webdavAutoBackupEnabled',
    section: 'backup',
    defaultValue: false,
    scope: SettingScope.local,
  );

  /// Hours between automatic WebDAV backups (J04.2).
  static const webdavAutoBackupHours = IntSetting(
    'webdavAutoBackupHours',
    section: 'backup',
    defaultValue: 24,
    min: 1,
    max: 168,
    scope: SettingScope.local,
  );

  /// What an automatic WebDAV backup holds: `all` or `follows` (J04.2).
  static const webdavAutoBackupScope = StringSetting(
    'webdavAutoBackupScope',
    section: 'backup',
    defaultValue: 'all',
    allowed: {'all', 'follows'},
  );

  /// Folder below the WebDAV server's base URL (J04.2).
  static const webdavAutoBackupFolder = StringSetting(
    'webdavAutoBackupFolder',
    section: 'backup',
    defaultValue: 'purelive',
  );

  /// Automatic WebDAV backups kept in [webdavAutoBackupFolder] (J04.2).
  static const webdavAutoBackupKeep = IntSetting(
    'webdavAutoBackupKeep',
    section: 'backup',
    defaultValue: 7,
    min: 1,
    max: 100,
    scope: SettingScope.local,
  );

  /// Automatic WebDAV backups include cookies and WebDAV passwords
  /// (J04.2); off by default, as manual backups.
  static const webdavAutoBackupIncludeAccounts = BoolSetting(
    'webdavAutoBackupIncludeAccounts',
    section: 'backup',
    defaultValue: false,
    scope: SettingScope.local,
  );

  /// Where update packages are downloaded (3.x `CacheController`'s
  /// `downloadDirectoryPath`); empty is the platform default. A path of this
  /// device, so backups do not carry it.
  static const downloadDirectoryPath = StringSetting(
    'downloadDirectoryPath',
    section: 'cache',
    defaultValue: '',
    scope: SettingScope.internal,
  );

  /// Whether the user answered the download folder prompt (3.x
  /// `CacheController.downloadDirectoryDecisionPrefKey`): with it, an empty
  /// [downloadDirectoryPath] means the default folder without asking.
  static const downloadDirectoryDecisionMade = BoolSetting(
    'downloadDirectoryDecisionMade',
    section: 'cache',
    defaultValue: false,
    scope: SettingScope.internal,
  );

  static const List<Setting<Object>> sourcesAndWindow = [
    favoritePagingMode,
    favoritePageSize,
    refreshFavoriteOnStart,
    refreshFavoriteOnReselect,
    refreshFavoriteOnPageChange,
    refreshFavoriteOnCategoryChange,
    autoRefreshFavorite,
    refreshFavoriteOnResume,
    autoRefreshInterval,
    maxConcurrentRefresh,
    liveAlertEnabled,
    liveAlertTagIds,
    liveAlertRoomKeys,
    liveAlertBackground,
    autoRefreshThumbnails,
    thumbnailRefreshInterval,
    selectedSourceName,
    selectedSourceId,
    isAutoSyncEnabled,
    autoSyncHoursInterval,
    customIptvUserAgent,
    m3uDirectory,
    iptvPopularPlaylist,
    iptvHotRemoved,
    enableProxy,
    proxyHost,
    proxyPort,
    enableAppProxy,
    appProxyHost,
    appProxyPort,
    proxyRoutingMode,
    proxySelectionStrategy,
    proxyAutoSelectBest,
    roomChatHeaderQuickTools,
    proxySubscriptionsJson,
    proxyNodesMetaJson,
    proxySiteRulesJson,
    proxyClashApiUrl,
    proxyClashGroup,
    proxyAllowClashControl,
    proxyLocalRelayPort,
    proxyRouteTranslation,
    proxyShowRoomBadge,
    rememberWindowGeometry,
    windowWidth,
    windowHeight,
    rememberPipPosition,
    windowsPipDisplayId,
    windowsPipWidth,
    windowsPipHeight,
    windowsPipX,
    windowsPipY,
    dontAskExit,
    exitChoose,
    autoShutDownTime,
    enableAutoShutDownTime,
    enableStartUp,
  ];

  static const List<Setting<Object>> backup = [
    backupDirectory,
    backupContents,
    webdavAutoBackupEnabled,
    webdavAutoBackupHours,
    webdavAutoBackupScope,
    webdavAutoBackupFolder,
    webdavAutoBackupKeep,
    webdavAutoBackupIncludeAccounts,
    downloadDirectoryPath,
    downloadDirectoryDecisionMade,
  ];
}
