part of 'settings_catalog.dart';

void _addGeneralNetworkAndData(_Catalog c) {
  c
    // ---- general (U.6d d2–d7) ----
    ..section = SettingsSection.general
    ..group = 'settings_group_display'
    ..add(
      'refresh_rate',
      'refresh_rate_mode',
      (context, entry) => RefreshRateTile(entry: entry),
      settings: [Settings.refreshRateMode],
      keywords: ['Hz', '高刷', 'refresh rate', '刷新率', '显示器'],
      when: _refreshRate,
    )
    // U.2i c2, c6: under the refresh rate; greyed out on a display with one rate.
    ..add(
      'match_video_frame_rate',
      'match_video_frame_rate',
      (context, entry) => ValueListenableBuilder(
        valueListenable: DisplayMode.info,
        builder: (context, info, _) => switch (info?.supportedRefreshRates) {
          [final only] => SettingsSwitchRow(
            key: entry.rowKey,
            title: entry.titleText,
            subtitle: entry.descriptionText,
            icon: AppIcons.matchFrameRate,
            value: false,
            enabled: false,
            disabledReason: i18n('match_video_frame_rate_single', args: {'rate': '${only.round()}'}),
            onChanged: null,
          ),
          _ => SettingToggleTile(entry: entry, setting: Settings.matchVideoFrameRate, icon: AppIcons.matchFrameRate),
        },
      ),
      desc: 'match_video_frame_rate_desc',
      settings: [Settings.matchVideoFrameRate],
      keywords: ['Hz', '帧率', 'frame rate'],
      when: _android,
    )
    ..group = 'settings_group_launch'
    ..add(
      'startup',
      'startup',
      (context, entry) => StartupTile(entry: entry),
      desc: 'settings_startup_desc',
      settings: [Settings.enableStartUp],
      keywords: ['开机', 'startup'],
      when: _desktopShell,
    )
    ..toggle(
      'remember_window_geometry',
      'remember_window_geometry',
      Settings.rememberWindowGeometry,
      AppIcons.settingsWindowSize,
      desc: 'remember_window_geometry_desc',
      when: _desktopShell,
    )
    ..add(
      'window_size',
      'window_size',
      (context, entry) => WindowSizeTile(entry: entry),
      settings: [Settings.windowWidth, Settings.windowHeight, Settings.rememberWindowGeometry],
      keywords: ['窗口', 'window'],
      when: _desktopShell,
    )
    ..toggle(
      'splash',
      'splash_animation',
      Settings.showSplashPage,
      AppIcons.settingsSplash,
      desc: 'splash_animation_subtitle',
    )
    ..group = 'settings_group_updates'
    ..toggle(
      'auto_update',
      'enable_auto_check_update',
      Settings.enableAutoCheckUpdate,
      AppIcons.settingsAutoUpdate,
      keywords: ['更新', 'update'],
    )
    ..add(
      'github_updates',
      'github_official_source_title',
      (context, entry) => SettingsLinkRow(
        key: entry.rowKey,
        title: entry.titleText,
        subtitle: entry.descriptionText,
        icon: AppIcons.settingsGitHub,
        value: 'GitHub',
        chevron: false,
        onTap: null,
      ),
      desc: 'github_official_source_desc',
      settings: [Settings.useGitHubOriginForUpdates],
      keywords: ['更新', 'update', 'GitHub'],
    )
    ..group = 'settings_group_window'
    ..add(
      'close_window',
      'settings_close_window',
      (context, entry) => CloseWindowTile(entry: entry),
      desc: 'settings_close_window_desc',
      settings: [Settings.dontAskExit, Settings.exitChoose],
      keywords: ['托盘', '关闭', 'close', '退出', '不再询问'],
      when: _desktopShell,
    )
    ..toggle(
      'menu_bar_icon',
      'settings_menu_bar_icon',
      Settings.showMenuBarIcon,
      AppIcons.settingsMenuBarIcon,
      desc: 'settings_menu_bar_icon_desc',
      keywords: ['菜单栏', '托盘', 'menu bar'],
      when: _mac,
    )
    ..toggle(
      'new_window',
      'open_new_window',
      Settings.enableNewWindowPlay,
      AppIcons.newPlayerWindow,
      desc: 'settings_new_window_desc',
      keywords: ['窗口', 'window'],
      when: _desktopShell,
    )
    ..group = 'settings_group_exit_timer'
    ..add(
      'auto_exit',
      'enable_countdown_close',
      (context, entry) => AutoExitTile(entry: entry),
      desc: 'enable_countdown_close_subtitle',
      settings: [Settings.enableAutoShutDownTime],
      keywords: ['定时', '关闭', 'timer'],
    )
    ..add(
      'auto_exit_minutes',
      'countdown_duration',
      (context, entry) => AutoExitMinutesTile(entry: entry),
      settings: [Settings.autoShutDownTime],
      keywords: ['定时', '关闭', 'timer'],
    )
    // F.0a: the clipboard's share codes (3.x always looked).
    ..group = 'settings_group_share'
    ..toggle(
      'clipboard_rooms',
      'settings_clipboard_rooms',
      Settings.detectClipboardRooms,
      AppIcons.settingsClipboardRooms,
      desc: 'settings_clipboard_rooms_desc',
      keywords: ['剪贴板', '口令', '分享', 'clipboard', 'share'],
    )
    // ---- network (U.6d d13, d14) ----
    ..section = SettingsSection.network
    ..group = 'app_proxy_group_title'
    ..add(
      'app_proxy',
      'enable_app_proxy',
      (context, entry) => ProxyEditorTile(entry: entry, proxy: ProxySettings.app),
      desc: 'enable_app_proxy_desc',
      settings: [Settings.enableAppProxy, Settings.appProxyHost, Settings.appProxyPort],
      keywords: ['代理', 'proxy', 'HTTP'],
    )
    ..group = 'player_proxy_group_title'
    ..add(
      'player_proxy',
      'enable_player_proxy',
      (context, entry) => ProxyEditorTile(entry: entry, proxy: ProxySettings.player),
      desc: 'enable_player_proxy_desc',
      settings: [Settings.enableProxy, Settings.proxyHost, Settings.proxyPort],
      keywords: ['代理', 'proxy', 'HTTP'],
    )
    // The custom receiver page also participates in the settings search.
    ..section = SettingsSection.playbackRemote
    ..group = '_remote_control'
    ..link(
      'playback_remote',
      'remote_control_title',
      AppIcons.deviceSync,
      route: RoutePath.kPlaybackRemote,
      desc: 'remote_control_settings_desc',
      keywords: ['遥控', '互联', '配对', 'remote', 'LAN', 'pair'],
    )
    // ---- cache and data (U.6e e2–e7) ----
    ..section = SettingsSection.cache
    ..group = 'settings_group_cache'
    ..add(
      'cache_size',
      'current_cache_size',
      (context, entry) => CacheSizeTile(entry: entry),
      desc: 'settings_cache_size_desc',
      keywords: ['缓存', 'cache'],
    )
    ..add(
      'refresh_covers_now',
      'refresh_thumbnails',
      (context, entry) => RefreshCoversTile(entry: entry),
      desc: 'refresh_thumbnails_desc',
      keywords: ['封面', '缩略图', 'cover', 'thumbnail'],
    )
    ..add(
      'clear_cache',
      'clear_local_cache',
      (context, entry) => ClearCacheTile(entry: entry),
      desc: 'clear_local_cache_desc',
      keywords: ['缓存', 'cache', '清理', '清除'],
    )
    ..group = 'settings_group_download'
    ..add(
      'download_directory',
      'download_directory',
      (context, entry) => DownloadDirectoryTile(entry: entry),
      settings: [Settings.downloadDirectoryPath],
      keywords: ['下载', '更新', 'download', '目录'],
    )
    ..add(
      'download_reset',
      'settings_download_reset',
      (context, entry) => DownloadResetTile(entry: entry),
      settings: [Settings.downloadDirectoryPath],
      keywords: ['下载', 'download', '默认'],
    );
}
