part of 'settings_catalog.dart';

void _addGeneralNetworkAndData(_Catalog c) {
  c
    // ---- D6: General (Basic) ----
    ..section = SettingsSection.general
    ..subpage = null
    ..tier = SettingsTier.basic
    ..group = 'settings_group_display'
    ..add(
      'refresh_rate',
      'refresh_rate_mode',
      (context, entry) => RefreshRateTile(entry: entry),
      settings: [Settings.refreshRateMode],
      keywords: ['Hz', '高刷', 'refresh rate', '刷新率', '显示器'],
      when: _refreshRate,
      searchIcon: AppIcons.settingsRefreshRate,
    )
    ..tier = SettingsTier.advanced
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
      searchIcon: AppIcons.matchFrameRate,
    )
    ..tier = SettingsTier.basic
    ..group = 'settings_group_launch'
    ..add(
      'startup',
      'startup',
      (context, entry) => StartupTile(entry: entry),
      desc: 'settings_startup_desc',
      settings: [Settings.enableStartUp],
      keywords: ['开机', 'startup'],
      when: _desktopShell,
      searchIcon: AppIcons.settingsStartup,
    )
    ..toggle(
      'remember_window_geometry',
      'remember_window_geometry',
      Settings.rememberWindowGeometry,
      AppIcons.restoreDefault,
      desc: 'remember_window_geometry_desc',
      when: _desktopShell,
      keywords: ['窗口', '位置', '记住', 'window'],
    )
    ..toggle(
      'splash',
      'splash_animation',
      Settings.showSplashPage,
      AppIcons.settingsSplash,
      desc: 'splash_animation_subtitle',
      keywords: ['启动', 'Logo', 'splash', '动画'],
    )
    ..add(
      'close_window',
      'settings_close_window',
      (context, entry) => CloseWindowTile(entry: entry),
      desc: 'settings_close_window_desc',
      settings: [Settings.dontAskExit, Settings.exitChoose],
      keywords: ['托盘', '关闭', 'close', '退出', '不再询问'],
      when: _desktopShell,
      searchIcon: AppIcons.settingsCloseWindow,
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
    // ---- Unified Sleep / Auto-Exit Timer (ST-107 + ST-196) ----
    ..group = 'settings_group_exit_timer'
    ..add(
      'auto_exit',
      'enable_countdown_close',
      (context, entry) => AutoExitTile(entry: entry),
      desc: 'enable_countdown_close_subtitle',
      settings: [Settings.enableAutoShutDownTime],
      keywords: ['定时', '关闭', '退出', '睡眠', 'timer', 'sleep'],
      searchIcon: AppIcons.settingsExitTimer,
    )
    ..add(
      'auto_exit_minutes',
      'countdown_duration',
      (context, entry) => AutoExitMinutesTile(entry: entry),
      settings: [Settings.autoShutDownTime],
      keywords: ['定时', '关闭', '时长', 'timer'],
      searchIcon: AppIcons.settingsExitMinutes,
    )
    ..add(
      'asmr_sleep',
      'asmr_sleep_mode',
      (context, entry) => GatedToggleTile(
        entry: entry,
        setting: Settings.enableAsmrSleepMode,
        icon: AppIcons.settingsAutoSleep,
        failedKey: 'asmr_sleep_mode_apply_failed',
      ),
      desc: 'asmr_sleep_mode_desc',
      settings: [Settings.enableAsmrSleepMode],
      keywords: ['睡眠', '定时', 'sleep', '助眠', 'ASMR'],
      when: _android,
      searchIcon: AppIcons.settingsAutoSleep,
    )
    ..number(
      'asmr_minutes',
      'asmr_sleep_timer',
      Settings.asmrSleepMinutes,
      AppIcons.settingsSleepMinutes,
      presets: const [15, 30, 45, 60, 90, 120, 240, 480, 720, 1440],
      label: formatDuration,
      unit: 'minute',
      desc: 'asmr_sleep_timer_desc',
      hint: 'settings_asmr_timer_hint',
      inputLabel: 'custom_sleep_minutes',
      rangeText: 'custom_sleep_minutes_range',
      requires: () => [needsOn(Settings.enableAsmrSleepMode, 'asmr_sleep_mode')],
      keywords: ['睡眠', '定时', 'sleep', '助眠', 'ASMR'],
      when: _android,
    )
    ..group = 'settings_group_share'
    ..toggle(
      'clipboard_rooms',
      'settings_clipboard_rooms',
      Settings.detectClipboardRooms,
      AppIcons.settingsClipboardRooms,
      desc: 'settings_clipboard_rooms_desc',
      keywords: ['剪贴板', '口令', '分享', 'clipboard', 'share'],
    )
    // ---- D6: Integrated About & Updates (dead github_updates ST-194 REMOVED!) ----
    ..group = 'settings_about_updates_group'
    ..toggle(
      'auto_update',
      'enable_auto_check_update',
      Settings.enableAutoCheckUpdate,
      AppIcons.settingsAutoUpdate,
      keywords: ['更新', 'update', '自动检查'],
    )
    ..link(
      'online_update_entry',
      'online_update',
      AppIcons.download,
      route: RoutePath.kVersionPage,
      desc: 'about_update_subtitle',
      keywords: ['更新', '版本', '检查更新', 'update', 'release', 'GitHub'],
    )
    ..link(
      'version_history_entry',
      'version_history',
      AppIcons.settingsGitHub,
      route: RoutePath.kVersionHistory,
      keywords: ['版本历史', '更新日志', 'changelog', 'releases', 'GitHub'],
    )
    ..link(
      'about_entry',
      'about',
      AppIcons.about,
      route: RoutePath.kAbout,
      keywords: ['关于', '开源', '协议', '项目', 'about', 'license'],
    )
    // ---- D6: General (Advanced) ----
    ..tier = SettingsTier.advanced
    ..group = 'settings_group_launch'
    ..add(
      'window_size',
      'window_size',
      (context, entry) => WindowSizeTile(entry: entry),
      settings: [Settings.windowWidth, Settings.windowHeight, Settings.rememberWindowGeometry],
      keywords: ['窗口', '尺寸', 'window'],
      when: _desktopShell,
      searchIcon: AppIcons.settingsWindowSize,
    )
    ..group = 'settings_diagnostics_title'
    ..link(
      'local_interaction_entry',
      'local_interaction_title',
      AppIcons.settingsLocalInteraction,
      route: RoutePath.kLocalInteraction,
      desc: 'local_interaction_settings_desc',
      keywords: ['本地互动', '体验币', '昵称', '礼物特效', '常用语', 'local interaction'],
    )
    ..link(
      'local_watch_journal',
      'watch_journal_title',
      AppIcons.watchHistory,
      page: (_) => const WatchJournalPage(),
      desc: 'watch_journal_enable_hint',
      settings: [Settings.watchJournalEnabled, Settings.watchJournalStarts, Settings.watchJournalStops],
      keywords: ['本地', '观看', '时间', '统计', 'watch', 'journal'],
    )
    ..link(
      'diagnostics_entry',
      'settings_diagnostics_title',
      AppIcons.settingsConfigPreview,
      subpage: SettingsSubpage.diagnostics,
      desc: 'settings_diagnostics_desc',
      keywords: ['诊断', '日志', '配置', 'JSON', 'log', 'config', 'diagnostics'],
    )
    // ---- D6: Advanced Diagnostics subpage (Logs + ConfigPreview, ST-206) ----
    ..tier = SettingsTier.basic
    ..subpage = SettingsSubpage.diagnostics
    ..group = 'settings_diagnostics_title'
    ..link(
      'diagnostics_logs',
      'log_manage',
      AppIcons.settingsLog,
      route: RoutePath.kLogs,
      desc: 'settings_log_desc',
      keywords: ['日志', '导出', 'log', 'debug', '诊断'],
    )
    ..link(
      'diagnostics_config_preview',
      'settings_config_preview',
      AppIcons.settingsConfigPreview,
      page: (_) => const ConfigPreviewPage(),
      desc: 'settings_config_preview_local_desc',
      keywords: ['配置', 'JSON', '预览', 'config', 'preview', '诊断'],
    )
    ..subpage = null
    // ---- D6: Network Proxy (Basic, ST-198..ST-199) ----
    ..section = SettingsSection.network
    ..tier = SettingsTier.basic
    ..group = 'app_proxy_group_title'
    ..add(
      'app_proxy',
      'enable_app_proxy',
      (context, entry) => ProxyEditorTile(entry: entry, proxy: ProxySettings.app),
      desc: 'enable_app_proxy_desc',
      settings: [Settings.enableAppProxy, Settings.appProxyHost, Settings.appProxyPort],
      keywords: ['代理', '测试', 'proxy', 'HTTP'],
      searchIcon: AppIcons.settingsAppProxy,
    )
    ..group = 'player_proxy_group_title'
    ..add(
      'player_proxy',
      'enable_player_proxy',
      (context, entry) => ProxyEditorTile(entry: entry, proxy: ProxySettings.player),
      desc: 'enable_player_proxy_desc',
      settings: [Settings.enableProxy, Settings.proxyHost, Settings.proxyPort],
      keywords: ['代理', '播放器代理', '测试', 'proxy', 'HTTP'],
      searchIcon: AppIcons.settingsStreamProxy,
    )
    // ---- D5: playback remote search anchor ----
    ..section = SettingsSection.playbackRemote
    ..tier = SettingsTier.basic
    ..group = '_remote_control'
    ..searchItem(
      'playback_remote',
      'remote_control_title',
      AppIcons.deviceSync,
      domain: SettingsDomain.connect,
      route: RoutePath.kPlaybackRemote,
      desc: 'remote_control_settings_desc',
      keywords: ['遥控', '互联', '配对', '方向键', 'D-Pad', 'remote', 'LAN', 'pair'],
    )
    // ---- D6: Storage, Local Backup & Cache (Basic / Advanced) ----
    ..section = SettingsSection.cache
    ..tier = SettingsTier.basic
    ..group = 'settings_group_cache'
    ..link(
      'local_backup_entry',
      'backup_recover',
      AppIcons.settingsBackup,
      route: RoutePath.kBackup,
      desc: 'settings_backup_page_desc',
      keywords: ['备份', '恢复', '导出', '导入', 'backup', 'restore'],
    )
    ..add(
      'cache_size',
      'current_cache_size',
      (context, entry) => CacheSizeTile(entry: entry),
      desc: 'settings_cache_size_desc',
      keywords: ['缓存', '大小', 'cache'],
      searchIcon: AppIcons.settingsCacheSize,
    )
    ..add(
      'refresh_covers_now',
      'refresh_thumbnails',
      (context, entry) => RefreshCoversTile(entry: entry),
      desc: 'refresh_thumbnails_desc',
      keywords: ['封面', '缩略图', 'cover', 'thumbnail'],
      searchIcon: AppIcons.settingsRefreshCovers,
    )
    ..add(
      'clear_cache',
      'clear_local_cache',
      (context, entry) => ClearCacheTile(entry: entry),
      desc: 'clear_local_cache_desc',
      keywords: ['缓存', 'cache', '清理', '清除'],
      searchIcon: AppIcons.settingsClearCache,
    )
    ..number(
      'history_limit',
      'history_limit',
      Settings.historyLimit,
      AppIcons.settingsHistoryLimit,
      presets: const [0, 20, 50, 100, 200, 500],
      label: (value) => value == 0 ? i18n('settings_no_limit') : '$value',
      desc: 'settings_history_limit_desc',
      keywords: ['历史', '上限', 'history'],
    )
    ..tier = SettingsTier.advanced
    ..group = 'settings_group_download'
    ..add(
      'download_directory',
      'download_directory',
      (context, entry) => DownloadDirectoryTile(entry: entry),
      settings: [Settings.downloadDirectoryPath],
      keywords: ['下载', '更新', 'download', '目录'],
      searchIcon: AppIcons.settingsDownloadFolder,
    )
    ..add(
      'download_reset',
      'settings_download_reset',
      (context, entry) => DownloadResetTile(entry: entry),
      settings: [Settings.downloadDirectoryPath],
      keywords: ['下载', 'download', '默认'],
      searchIcon: AppIcons.settingsDownloadReset,
    );
}
