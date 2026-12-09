part of 'settings_catalog.dart';

void _addSourcesAndRefresh(_Catalog c) {
  c
    // ---- platforms (U.6d d8) ----
    ..section = SettingsSection.platforms
    ..group = 'settings_group_platforms'
    ..link(
      'platform_list',
      'platform_display',
      AppIcons.settingsPlatformList,
      route: RoutePath.kSettingsHotAreas,
      desc: 'platform_display_subtitle',
      settings: [Settings.hotAreasList],
      keywords: ['平台', 'platform'],
    )
    ..add(
      'prefer_platform',
      'prefer_platform',
      (context, entry) => PreferPlatformTile(entry: entry),
      desc: 'prefer_platform_subtitle',
      settings: [Settings.preferPlatform],
      keywords: ['平台', 'platform'],
    )
    ..group = 'settings_group_accounts_tags'
    ..link(
      'accounts',
      'settings_accounts',
      AppIcons.platformAccounts,
      route: RoutePath.kSettingsAccount,
      desc: 'settings_accounts_desc',
      keywords: ['Cookie', '登录', 'login', '账号', '三方认证'],
    )
    ..link(
      'tags',
      'tag_management',
      AppIcons.tag,
      route: RoutePath.kSettingsTags,
      desc: 'tag_management_subtitle',
      keywords: ['分组', 'tag'],
    )
    // v4's own platform options (UPGRADES 2-1, 8-3, 不可播放).
    ..group = 'settings_group_discover'
    ..toggle(
      'show_unplayable',
      'settings_show_unplayable',
      Settings.showUnplayableInDiscover,
      AppIcons.settingsUnplayable,
      desc: 'settings_show_unplayable_desc',
      keywords: ['付费', '加锁', '受限'],
    )
    ..add(
      'twitch_languages',
      'settings_twitch_languages',
      (context, entry) => TwitchLanguagesTile(entry: entry),
      desc: 'settings_twitch_languages_desc',
      settings: [Settings.twitchLanguages],
      keywords: ['Twitch', '语言', 'language'],
    )
    ..toggle(
      'douyu_renew',
      'settings_douyu_renew',
      Settings.douyuForceRenew,
      AppIcons.settingsDouyuRenew,
      desc: 'settings_douyu_renew_desc',
      keywords: ['斗鱼', 'douyu', 'Cookie'],
    )
    // ---- refresh (U.6d d10–d12) ----
    ..section = SettingsSection.refresh
    ..group = 'settings_group_follow_list'
    ..toggle(
      'auto_refresh',
      'auto_refresh_follow',
      Settings.autoRefreshFavorite,
      AppIcons.settingsAutoRefresh,
      desc: 'auto_refresh_follow_subtitle',
      keywords: ['刷新', 'refresh'],
    )
    ..number(
      'refresh_interval',
      'auto_refresh_interval',
      Settings.autoRefreshInterval,
      AppIcons.settingsInterval,
      presets: followRefreshMinutes,
      label: formatMinutes,
      unit: 'minute',
      inputLabel: 'favorite_refresh_custom_interval',
      rangeText: 'favorite_refresh_interval_range',
      requires: () => [needsOn(Settings.autoRefreshFavorite, 'auto_refresh_follow')],
      keywords: ['刷新', 'refresh'],
    )
    ..toggle(
      'refresh_on_resume',
      'settings_refresh_on_resume',
      Settings.refreshFavoriteOnResume,
      AppIcons.settingsRefreshOnResume,
      desc: 'settings_refresh_on_resume_desc',
      keywords: ['刷新', 'refresh', '收藏'],
    )
    ..add(
      'refresh_concurrency',
      'max_concurrent_refresh',
      (context, entry) => SettingCounterTile(
        entry: entry,
        setting: Settings.maxConcurrentRefresh,
        icon: AppIcons.settingsConcurrency,
        min: 1,
        max: 20,
      ),
      desc: 'settings_refresh_concurrency_desc',
      settings: [Settings.maxConcurrentRefresh],
      keywords: ['刷新', 'refresh', '并发'],
    )
    ..choice<String>(
      'favorite_paging_mode',
      'favorite_paging_mode_title',
      Settings.favoritePagingMode,
      AppIcons.pageSizeOptions,
      () => _keyed({'auto': 'favorite_paging_auto', 'on': 'favorite_paging_on', 'off': 'favorite_paging_off'}),
      desc: 'favorite_paging_mode_desc',
      keywords: ['关注', '分页', 'favorite', 'page'],
    )
    ..number(
      'favorite_page_size',
      'favorite_page_size_title',
      Settings.favoritePageSize,
      AppIcons.pageDefaultSize,
      presets: const [0, 12, 20, 30, 50, 100],
      label: (value) => value == 0 ? i18n('favorite_page_size_inherit') : '$value',
      unit: 'items_per_page',
      desc: 'favorite_page_size_desc',
      keywords: ['关注', '分页', 'favorite', 'page'],
    )
    ..toggle(
      'refresh_on_start',
      'favorite_refresh_on_start',
      Settings.refreshFavoriteOnStart,
      AppIcons.settingsAutoRefresh,
      desc: 'favorite_refresh_on_start_desc',
      keywords: ['关注', '启动', '刷新', 'refresh'],
    )
    ..toggle(
      'refresh_on_reselect',
      'favorite_refresh_on_reselect',
      Settings.refreshFavoriteOnReselect,
      AppIcons.refresh,
      desc: 'favorite_refresh_on_reselect_desc',
      keywords: ['关注', '导航', '刷新', 'refresh'],
    )
    ..toggle(
      'refresh_on_page_change',
      'favorite_refresh_on_page_change',
      Settings.refreshFavoriteOnPageChange,
      AppIcons.pageSizeOptions,
      desc: 'favorite_refresh_on_page_change_desc',
      keywords: ['关注', '分页', '刷新', 'refresh'],
    )
    ..toggle(
      'refresh_on_category_change',
      'favorite_refresh_on_category_change',
      Settings.refreshFavoriteOnCategoryChange,
      AppIcons.settingsAutoRefresh,
      desc: 'favorite_refresh_on_category_change_desc',
      keywords: ['关注', '标签', '分类', '刷新', 'refresh'],
    )
    // O01.1 (V01.1): "开播提醒", a system notification, so Android only.
    ..group = 'settings_group_live_alert'
    ..add(
      'live_alert',
      'live_alert',
      (context, entry) => GatedToggleTile(
        entry: entry,
        setting: Settings.liveAlertEnabled,
        icon: AppIcons.settingsLiveAlert,
        failedKey: 'live_alert_apply_failed',
      ),
      desc: 'live_alert_desc',
      settings: [Settings.liveAlertEnabled],
      keywords: ['开播', '提醒', '通知', 'notification'],
      when: _android,
    )
    ..add(
      'live_alert_tags',
      'live_alert_tags',
      (context, entry) => LiveAlertTagsTile(entry: entry),
      desc: 'live_alert_tags_desc',
      settings: [Settings.liveAlertTagIds, Settings.liveAlertRoomKeys],
      keywords: ['开播', '提醒', '标签', 'tag'],
      when: _android,
    )
    // O01.2: WorkManager's periodic check after the app is frozen or cleared.
    ..toggle(
      'live_alert_background',
      'live_alert_background',
      Settings.liveAlertBackground,
      AppIcons.settingsLiveAlertBackground,
      desc: 'live_alert_background_desc',
      enabledBy: Settings.liveAlertEnabled,
      keywords: ['开播', '提醒', '后台', 'background'],
      when: _android,
    )
    ..group = 'settings_group_covers'
    ..toggle(
      'refresh_covers',
      'auto_refresh_thumbnails',
      Settings.autoRefreshThumbnails,
      AppIcons.settingsAutoCovers,
      desc: 'auto_refresh_thumbnails_subtitle',
      keywords: ['封面', 'cover'],
    )
    ..choice<int>(
      'cover_interval',
      'thumbnail_refresh_interval',
      Settings.thumbnailRefreshInterval,
      AppIcons.settingsInterval,
      () => _minutes(coverRefreshMinutes),
      requires: () => [needsOn(Settings.autoRefreshThumbnails, 'auto_refresh_thumbnails')],
      keywords: ['封面', 'cover'],
    )
    // 3.x kept the history size on the history page; v4 put it here.
    ..group = 'history'
    ..number(
      'history_limit',
      'history_limit',
      Settings.historyLimit,
      AppIcons.settingsHistoryLimit,
      presets: const [0, 20, 50, 100, 200, 500],
      label: (value) => value == 0 ? i18n('settings_no_limit') : '$value',
      desc: 'settings_history_limit_desc',
      keywords: ['历史', 'history'],
    )
    ..link(
      'local_watch_journal',
      'watch_journal_title',
      AppIcons.settingsLog,
      page: (_) => const WatchJournalPage(),
      desc: 'watch_journal_enable_hint',
      settings: [Settings.watchJournalEnabled, Settings.watchJournalStarts, Settings.watchJournalStops],
      keywords: ['本地', '观看', '时间', 'watch', 'journal'],
    );
}
