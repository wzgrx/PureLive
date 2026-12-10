part of 'settings_catalog.dart';

void _addSourcesAndRefresh(_Catalog c) {
  c
    // ---- D2: platforms & sources (Basic) ----
    ..section = SettingsSection.platforms
    ..subpage = null
    ..tier = SettingsTier.basic
    ..group = 'settings_group_platforms'
    ..link(
      'platform_list',
      'platform_display',
      AppIcons.settingsPlatformList,
      route: RoutePath.kSettingsHotAreas,
      desc: 'platform_display_subtitle',
      settings: [Settings.hotAreasList],
      keywords: ['平台', '排序', '隐藏', 'platform'],
    )
    ..add(
      'prefer_platform',
      'prefer_platform',
      (context, entry) => PreferPlatformTile(entry: entry),
      desc: 'prefer_platform_subtitle',
      settings: [Settings.preferPlatform],
      keywords: ['平台', '首选', 'platform'],
      searchIcon: AppIcons.settingsPreferPlatform,
    )
    ..link(
      'iptv_sources_link',
      'iptv_settings',
      AppIcons.settingsIptv,
      route: RoutePath.kIptv,
      desc: 'manage_iptv_sources',
      keywords: ['IPTV', '电视', '节目单', 'EPG', 'm3u', '订阅源'],
    )
    ..link(
      'tags',
      'tag_management',
      AppIcons.tag,
      route: RoutePath.kSettingsTags,
      desc: 'tag_management_subtitle',
      keywords: ['分组', '标签', 'tag'],
    )
    // ---- D2: platforms (Advanced; duplicate douyu_renew removed ST-060, audience moved from Video ST-104) ----
    ..tier = SettingsTier.advanced
    ..group = 'settings_group_discover'
    ..toggle(
      'show_unplayable',
      'settings_show_unplayable',
      Settings.showUnplayableInDiscover,
      AppIcons.settingsUnplayable,
      desc: 'settings_show_unplayable_desc',
      keywords: ['付费', '加锁', '受限', '不可播放'],
    )
    ..add(
      'twitch_languages',
      'settings_twitch_languages',
      (context, entry) => TwitchLanguagesTile(entry: entry),
      desc: 'settings_twitch_languages_desc',
      settings: [Settings.twitchLanguages],
      keywords: ['Twitch', '语言', 'language'],
      searchIcon: AppIcons.settingsTwitchLanguages,
    )
    ..link(
      'audience',
      'audience_metric_settings',
      AppIcons.settingsAudience,
      subpage: SettingsSubpage.audience,
      desc: 'audience_metric_settings_desc',
      keywords: ['人数', '热度', '在线', '排行', 'viewers'],
    )
    // ---- D2: audience subpage (re-homed from Video, ST-104, ST-120..ST-121) ----
    ..tier = SettingsTier.basic
    ..subpage = SettingsSubpage.audience
    ..group = 'audience_display_mode'
    ..add(
      'audience_heat',
      'audience_mode_heat',
      (context, entry) => AudienceModeTile(entry: entry, online: false),
      desc: 'audience_mode_heat_desc',
      settings: [Settings.preferRealOnlineCounts],
      keywords: ['人数', '热度', 'viewers'],
      searchIcon: AppIcons.audienceHeat,
    )
    ..add(
      'audience_online',
      'audience_mode_online',
      (context, entry) => AudienceModeTile(entry: entry, online: true),
      desc: 'audience_mode_online_desc',
      settings: [Settings.preferRealOnlineCounts],
      keywords: ['人数', '在线', 'viewers'],
      searchIcon: AppIcons.audienceOnline,
    )
    ..group = 'audience_online_platforms'
    ..add(
      'audience_platforms',
      'audience_online_platforms',
      (context, entry) => AudiencePlatformsTile(entry: entry),
      settings: [Settings.realOnlinePlatforms],
      keywords: ['人数', '在线', 'viewers', '平台'],
      searchIcon: AppIcons.settingsPlatforms,
    )
    ..group = 'settings_group_audience_heat_only'
    ..add(
      'audience_heat_only',
      'settings_group_audience_heat_only',
      (context, entry) => AudienceHeatOnlyTile(entry: entry),
      keywords: ['人数', '热度', '累计'],
      searchIcon: AppIcons.audienceHeat,
    )
    ..link(
      'audience_info',
      'settings_audience_info',
      AppIcons.about,
      page: (_) => const AudienceInfoPage(),
      desc: 'settings_audience_info_desc',
      keywords: ['人数', '口径', '来源'],
    )
    ..subpage = null
    // ---- D2: refresh & alerts (Basic) ----
    ..section = SettingsSection.refresh
    ..tier = SettingsTier.basic
    ..group = 'settings_group_follow_list'
    ..toggle(
      'auto_refresh',
      'auto_refresh_follow',
      Settings.autoRefreshFavorite,
      AppIcons.settingsAutoRefresh,
      desc: 'auto_refresh_follow_subtitle',
      keywords: ['刷新', 'refresh', '关注'],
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
      keywords: ['刷新', '间隔', 'refresh'],
    )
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
      searchIcon: AppIcons.settingsLiveAlert,
    )
    ..add(
      'live_alert_tags',
      'live_alert_tags',
      (context, entry) => LiveAlertTagsTile(entry: entry),
      desc: 'live_alert_tags_desc',
      settings: [Settings.liveAlertTagIds, Settings.liveAlertRoomKeys],
      keywords: ['开播', '提醒', '标签', 'tag'],
      when: _android,
      searchIcon: AppIcons.tag,
    )
    // ---- D2: refresh triggers, concurrency, covers (Advanced, distinct icons ST-064..ST-077) ----
    ..tier = SettingsTier.advanced
    ..group = 'settings_refresh_triggers_group'
    ..toggle(
      'refresh_on_resume',
      'settings_refresh_on_resume',
      Settings.refreshFavoriteOnResume,
      AppIcons.settingsRefreshOnResume,
      desc: 'settings_refresh_on_resume_desc',
      keywords: ['刷新', 'refresh', '收藏', '切回'],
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
      searchIcon: AppIcons.settingsConcurrency,
    )
    ..toggle(
      'refresh_on_start',
      'favorite_refresh_on_start',
      Settings.refreshFavoriteOnStart,
      AppIcons.play,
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
      AppIcons.pageGoto,
      desc: 'favorite_refresh_on_page_change_desc',
      keywords: ['关注', '分页', '刷新', 'refresh'],
    )
    ..toggle(
      'refresh_on_category_change',
      'favorite_refresh_on_category_change',
      Settings.refreshFavoriteOnCategoryChange,
      AppIcons.tag,
      desc: 'favorite_refresh_on_category_change_desc',
      keywords: ['关注', '标签', '分类', '刷新', 'refresh'],
    )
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
      AppIcons.recordMaxInterval,
      () => _minutes(coverRefreshMinutes),
      requires: () => [needsOn(Settings.autoRefreshThumbnails, 'auto_refresh_thumbnails')],
      keywords: ['封面', 'cover', '间隔'],
    );
}
