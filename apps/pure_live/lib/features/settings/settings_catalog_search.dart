part of 'settings_catalog.dart';

/// 100% Universal Settings Search descriptors (Wave 3 ST-004, ST-005, ST-236,
/// ST-273, Sheet 19): indexes ALL 120+ custom-page controls across Recording
/// (22/22), IPTV, Platform Accounts, WebDAV/LAN Sync/Remote/ScreenShare,
/// CustomBackground, PlaybackHud, FontSizes/FontManager/LoadingStyles,
/// RoomCardSettings, LocalInteraction, About/Updates, and Diagnostics with
/// Remix icons and domain breadcrumbs.
void _addUniversalSearchEntries(_Catalog c) {
  c
    // ---- D4: Recording Settings (21 remaining + 1 live = 22/22 indexed!) ----
    ..section = SettingsSection.recording
    ..subpage = null
    ..tier = SettingsTier.basic
    ..group = 'basic_config'
    ..searchItem(
      'rec_default_quality',
      'default_record_quality',
      AppIcons.recordQuality,
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '清晰度', '画质', '原画', 'record', 'quality'],
    )
    ..searchItem(
      'rec_pinyin_folder',
      'use_pinyin_folder',
      AppIcons.recordPinyin,
      desc: 'use_pinyin_folder_desc',
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '拼音', '文件夹', '目录', 'pinyin', 'folder'],
    )
    ..searchItem(
      'rec_danmaku',
      'record_danmaku',
      AppIcons.recordDanmaku,
      desc: 'record_danmaku_desc',
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '弹幕', 'XML', 'danmaku', 'record'],
    )
    ..group = 'record_files'
    ..searchItem(
      'rec_directory',
      'storage_directory',
      AppIcons.recordFolder,
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '目录', '路径', '保存位置', 'directory', 'folder'],
    )
    ..searchItem(
      'rec_size_limit',
      'record_size_limit',
      AppIcons.recordSizeLimit,
      desc: 'record_size_limit_desc',
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '大小', '限制', '空间', 'limit', 'storage'],
    )
    ..searchItem(
      'rec_size_cap',
      'record_size_cap',
      AppIcons.recordSizeCap,
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '上限', '容量', 'MB', 'GB', 'cap', 'quota'],
    )
    ..searchItem(
      'rec_used_space',
      'record_used_space',
      AppIcons.recordUsedSpace,
      desc: 'settings_record_used_recount',
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '已占用', '空间', '重新计算', 'used', 'space'],
    )
    ..searchItem(
      'rec_clear_all',
      'clear_all_cache',
      AppIcons.recordClear,
      desc: 'clear_all_cache_desc',
      route: RoutePath.kRecordSettings,
      keywords: ['录制', '清空', '清理', '删除', 'clear', 'delete'],
    )
    ..tier = SettingsTier.advanced
    ..group = 'record_performance_quality'
    ..searchItem(
      'rec_prefer_best_stream',
      'prefer_best_stream',
      AppIcons.recordBestStream,
      desc: 'prefer_best_stream_desc',
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '原画轨道', 'FFmpeg', 'stream'],
    )
    ..searchItem(
      'rec_rw_timeout',
      'rw_timeout',
      AppIcons.recordTimeout,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '超时', 'FFmpeg', 'rw_timeout', 'timeout'],
    )
    ..searchItem(
      'rec_queue_size',
      'queue_size',
      AppIcons.recordQueue,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '缓冲', '队列', 'FFmpeg', 'queue_size'],
    )
    ..searchItem(
      'rec_segment_duration',
      'segment_duration',
      AppIcons.recordSegment,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '切片', '分段', '时长', 'segment'],
    )
    ..searchItem(
      'rec_max_tasks',
      'max_record_tasks',
      AppIcons.recordMaxTasks,
      desc: 'record_max_tasks_desc',
      route: RoutePath.kRecordSettings,
      routeArgs: recordSettingsMaxTasks,
      keywords: ['录制', '并发', '同时', '任务数', 'max tasks'],
    )
    ..group = 'auto_reconnect'
    ..searchItem(
      'rec_auto_reconnect',
      'auto_reconnect_switch',
      AppIcons.recordReconnect,
      desc: 'auto_reconnect_desc',
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '断线', '重连', 'reconnect'],
    )
    ..searchItem(
      'rec_max_retries',
      'max_retry_count',
      AppIcons.recordRetries,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '重试', '次数', 'retries'],
    )
    ..searchItem(
      'rec_retry_delay',
      'retry_delay',
      AppIcons.recordInterval,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '重连', '间隔', 'delay'],
    )
    ..group = 'record_live_check'
    ..searchItem(
      'rec_enable_polling',
      'enable_polling',
      AppIcons.recordPolling,
      desc: 'enable_polling_desc',
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '开播检测', '轮询', 'polling'],
    )
    ..searchItem(
      'rec_check_interval',
      'check_interval',
      AppIcons.recordInterval,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '检测间隔', '轮询', 'interval'],
    )
    ..searchItem(
      'rec_enable_backoff',
      'enable_backoff',
      AppIcons.recordBackoff,
      desc: 'enable_backoff_desc',
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '退避', '指数退避', 'backoff'],
    )
    ..searchItem(
      'rec_max_check_interval',
      'max_check_interval',
      AppIcons.recordMaxInterval,
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '最大检测间隔', '轮询'],
    )
    ..searchItem(
      'rec_auto_start_boot',
      'auto_start_boot',
      AppIcons.recordResume,
      desc: 'auto_start_boot_desc',
      route: RoutePath.kRecordSettings,
      routeArgs: 'advanced',
      keywords: ['录制', '启动恢复', '待录任务', 'boot'],
    )
    // ---- Entry 6: Platform Accounts (all real platforms + Douyu auto-renew) & Entry 8: IPTV ----
    ..section = SettingsSection.platforms
    ..tier = SettingsTier.basic
    ..group = 'settings_accounts'
    ..searchItem(
      'accounts',
      'settings_accounts',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      keywords: ['账号', 'Cookie', '登录', '多账号', '扫码', 'account', 'login'],
    )
    ..searchItem(
      'account_bilibili',
      'site_bilibili',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.bilibili,
      keywords: ['B站', '哔哩哔哩', 'bilibili', '扫码', '二维码', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_douyu',
      'site_douyu',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.douyu,
      keywords: ['斗鱼', 'douyu', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'douyu_renew',
      'settings_douyu_renew',
      AppIcons.settingsDouyuRenew,
      desc: 'settings_douyu_renew_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.douyu,
      settings: [Settings.douyuForceRenew],
      keywords: ['斗鱼', 'douyu', 'Cookie', '续期', 'LTP0', 'dy_did'],
    )
    ..searchItem(
      'account_huya',
      'site_huya',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.huya,
      keywords: ['虎牙', 'huya', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_douyin',
      'site_douyin',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.douyin,
      keywords: ['抖音', 'douyin', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_kuaishou',
      'site_kuaishou',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.kuaishou,
      keywords: ['快手', 'kuaishou', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_twitch',
      'site_twitch',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.twitch,
      keywords: ['Twitch', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_yy',
      'site_yy',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.yy,
      keywords: ['YY', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_soop',
      'site_soop',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.soop,
      keywords: ['SOOP', 'Afreeca', 'Cookie', '登录', '账号'],
    )
    ..searchItem(
      'account_xiaohongshu',
      'site_xiaohongshu',
      AppIcons.platformAccounts,
      desc: 'settings_accounts_desc',
      category: SettingsCategory.accounts,
      route: RoutePath.kSettingsAccount,
      routeArgs: SiteIds.xiaohongshu,
      keywords: ['小红书', 'xiaohongshu', 'Cookie', '登录', '账号'],
    )
    ..section = SettingsSection.iptv
    ..group = 'iptv_settings'
    ..searchItem(
      'iptv_sources_link',
      'iptv_settings',
      AppIcons.settingsIptv,
      desc: 'manage_iptv_sources',
      category: SettingsCategory.iptv,
      route: RoutePath.kIptv,
      keywords: ['IPTV', '电视', '节目单', 'EPG', 'm3u', '订阅源', '直播源'],
    )
    ..searchItem(
      'iptv_epg_guide',
      'import_epg_source',
      AppIcons.iptvGuide,
      desc: 'manage_iptv_sources',
      route: RoutePath.kIptv,
      keywords: ['IPTV', 'EPG', '节目单', '电视', '频道', 'm3u'],
    )
    ..searchItem(
      'iptv_sync_sources',
      'iptv_sync_all',
      AppIcons.settingsIptv,
      desc: 'manage_iptv_sources',
      route: RoutePath.kIptv,
      keywords: ['IPTV', '同步', '刷新', '订阅源', 'm3u8'],
    )
    // ---- D1: CustomBackground (5), FontSizes (5), FontManager, LoadingStyles, RoomCard (11) ----
    ..section = SettingsSection.appearance
    ..tier = SettingsTier.advanced
    ..group = 'custom_background_title'
    ..searchItem(
      'bg_pick_image',
      'custom_background_image',
      AppIcons.settingsAutoCovers,
      desc: 'custom_background_image_desc',
      page: (_) => const CustomBackgroundPage(),
      keywords: ['背景', '图片', '壁纸', 'wallpaper', 'image'],
    )
    ..searchItem(
      'bg_pick_color',
      'custom_background_color',
      AppIcons.themeColor,
      page: (_) => const CustomBackgroundPage(),
      keywords: ['背景', '纯色', '颜色', 'background color'],
    )
    ..searchItem(
      'bg_fit',
      'custom_background_fit',
      AppIcons.settingsVideoFit,
      page: (_) => const CustomBackgroundPage(),
      keywords: ['背景', '填充', '适配', '裁剪', 'fit'],
    )
    ..searchItem(
      'bg_mask',
      'custom_background_mask',
      AppIcons.liquidGlassFrost,
      page: (_) => const CustomBackgroundPage(),
      keywords: ['背景', '遮罩', '透明', '模糊', 'mask', 'scrim'],
    )
    ..searchItem(
      'bg_clear',
      'custom_background_clear',
      AppIcons.delete,
      page: (_) => const CustomBackgroundPage(),
      keywords: ['背景', '清除', '恢复默认', 'clear background'],
    )
    ..group = 'settings_group_fonts'
    ..searchItem(
      'font_import_local',
      'font_import',
      AppIcons.openFolder,
      desc: 'font_import_hint',
      page: (_) => const FontManagerPage(),
      keywords: ['本地字体', '导入', 'ttf', 'otf', 'font'],
    )
    ..searchItem(
      'font_size_body_small',
      'font_body_small_title',
      AppIcons.fontSizes,
      desc: 'font_body_small_desc',
      page: (_) => const FontSizesPage(),
      keywords: ['字号', '小字', 'bodySmall', 'font'],
    )
    ..searchItem(
      'font_size_body_medium',
      'font_body_medium_title',
      AppIcons.fontBody,
      desc: 'font_body_medium_desc',
      page: (_) => const FontSizesPage(),
      keywords: ['字号', '正文', 'bodyMedium', 'font'],
    )
    ..searchItem(
      'font_size_body_large',
      'font_body_large_title',
      AppIcons.fontBodyLarge,
      desc: 'font_body_large_desc',
      page: (_) => const FontSizesPage(),
      keywords: ['字号', '列表标题', 'bodyLarge', 'font'],
    )
    ..searchItem(
      'font_size_title_medium',
      'font_title_medium_title',
      AppIcons.fontTitle,
      desc: 'font_title_medium_desc',
      page: (_) => const FontSizesPage(),
      keywords: ['字号', '卡片标题', 'titleMedium', 'font'],
    )
    ..searchItem(
      'font_size_title_large',
      'font_title_large_title',
      AppIcons.fontTitleLarge,
      desc: 'font_title_large_desc',
      page: (_) => const FontSizesPage(),
      keywords: ['字号', '页面标题', 'titleLarge', 'font'],
    )
    ..group = 'change_loading_style'
    ..searchItem(
      'loading_color',
      'change_loading_color',
      AppIcons.themeColor,
      desc: 'change_loading_color_subtitle',
      page: (_) => const LoadingStylePage(),
      keywords: ['加载', '动画', '颜色', 'loading', 'spinner'],
    )
    ..group = 'room_card_settings'
    ..searchItem(
      'card_presets',
      'room_card_presets',
      AppIcons.roomCardSettings,
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '紧凑', '标准', '详细', 'preset'],
    )
    ..searchItem(
      'card_show_avatar',
      'room_card_show_avatar',
      AppIcons.cardAvatar,
      desc: 'room_card_show_avatar_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '头像', 'avatar'],
    )
    ..searchItem(
      'card_show_anchor',
      'room_card_show_anchor',
      AppIcons.cardAnchor,
      desc: 'room_card_show_anchor_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '主播', '昵称', 'anchor'],
    )
    ..searchItem(
      'card_show_duration',
      'room_card_show_live_duration',
      AppIcons.liveDuration,
      desc: 'room_card_show_live_duration_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '开播时长', '时间', 'duration'],
    )
    ..searchItem(
      'card_text_scroll',
      'room_card_text_scroll',
      AppIcons.cardAnchor,
      desc: 'room_card_text_scroll_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '跑马灯', '滚动', 'marquee'],
    )
    ..searchItem(
      'card_show_platform',
      'room_card_show_platform',
      AppIcons.roomCardSettings,
      desc: 'room_card_show_platform_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '平台角标', 'platform'],
    )
    ..searchItem(
      'card_show_audience',
      'room_card_show_audience',
      AppIcons.cardAudience,
      desc: 'room_card_show_audience_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '人数', '热度', 'audience'],
    )
    ..searchItem(
      'card_show_replay',
      'room_card_show_replay',
      AppIcons.cardReplay,
      desc: 'room_card_show_replay_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '轮播', '录播', 'replay'],
    )
    ..searchItem(
      'card_size',
      'room_card_size',
      AppIcons.roomCardSettings,
      desc: 'room_card_size_desc',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '尺寸', '大小', 'size'],
    )
    ..searchItem(
      'card_layout',
      'room_card_layout',
      AppIcons.cardLayout,
      desc: 'room_card_layout_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '封面', '布局', 'layout'],
    )
    ..searchItem(
      'card_radius',
      'room_card_corner_radius',
      AppIcons.cornerRadius,
      desc: 'room_card_corner_radius_subtitle',
      page: (_) => const RoomCardSettingsPage(),
      keywords: ['卡片', '圆角', 'radius'],
    )
    // ---- D3: PlaybackHud (8) + Canonical Danmaku Font & Block List ----
    ..section = SettingsSection.video
    ..group = 'playback_hud_title'
    ..searchItem(
      'hud_mode',
      'playback_hud_mode',
      AppIcons.playbackInfo,
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '常驻', '显示模式', '时钟', '网速'],
    )
    ..searchItem(
      'hud_clock',
      'playback_hud_clock',
      AppIcons.liveDuration,
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '时间', '时钟', 'clock'],
    )
    ..searchItem(
      'hud_speed',
      'playback_hud_speed',
      AppIcons.recordQueue,
      desc: 'playback_hud_speed_desc',
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '网速', '码率', 'speed'],
    )
    ..searchItem(
      'hud_separate',
      'playback_hud_separate',
      AppIcons.cardLayout,
      desc: 'playback_hud_separate_desc',
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '分开设置', '时钟', '网速'],
    )
    ..searchItem(
      'hud_position',
      'playback_hud_position',
      AppIcons.cornerRadius,
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '角落', '位置', 'position'],
    )
    ..searchItem(
      'hud_font',
      'playback_hud_font',
      AppIcons.appFont,
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '字体', 'font'],
    )
    ..searchItem(
      'hud_size',
      'playback_hud_size',
      AppIcons.textSize,
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '字号', 'size'],
    )
    ..searchItem(
      'hud_color',
      'playback_hud_color',
      AppIcons.themeColor,
      page: (_) => const PlaybackHudPage(),
      keywords: ['HUD', '颜色', 'color'],
    )
    ..section = SettingsSection.playerKernel
    ..tier = SettingsTier.basic
    ..group = 'settings_group_decode'
    ..searchItem(
      'player_kernel_entry',
      'player_kernel',
      AppIcons.settingsKernel,
      desc: 'settings_player_kernel_desc',
      category: SettingsCategory.playback,
      keywords: ['解码', '内核', '播放器', 'MPV', 'MediaCodec', 'decoder', 'kernel'],
    )
    ..section = SettingsSection.danmaku
    ..tier = SettingsTier.basic
    ..group = 'settings_danmaku_font_block_group'
    ..searchItem(
      'video_danmaku_font',
      'change_danmaku_font_family',
      AppIcons.settingsDanmakuFont,
      page: (_) => const FontManagerPage(danmaku: true),
      settings: [Settings.danmakuFontFamilyName, Settings.danmakuFontFamilyFileName],
      keywords: ['弹幕字体', '字体', 'font', 'danmaku'],
    )
    ..searchItem(
      'video_block_list',
      'settings_danmaku_block',
      AppIcons.settingsDanmakuBlock,
      desc: 'settings_block_list_desc',
      route: RoutePath.kSettingsDanmuShield,
      settings: [
        Settings.filterDouyuSuspectedAutomatedMessages,
        Settings.enableDanmakuSimilarityFilter,
        Settings.danmakuSimilarityThreshold,
        Settings.danmakuSimilarityCacheDuration,
        Settings.danmakuSimilarityMaxCacheSize,
        Settings.blockEmoteOnlyDanmaku,
        Settings.blockLongDanmaku,
        Settings.blockLongDanmakuLength,
      ],
      keywords: [
        '屏蔽',
        '关键词',
        '过滤',
        'block',
        '相似',
        '刷屏',
        '斗鱼',
        '机器人',
        '正则',
        'regex',
        '只有表情',
        '超长',
        '字数',
        '标星',
        'shield',
      ],
    )
    ..searchItem(
      'pip_danmaku_entry',
      'pip_danmaku',
      AppIcons.settingsPipDanmaku,
      desc: 'settings_pip_danmaku_page_desc',
      page: (_) => const PipDanmakuPage(),
      keywords: ['小窗', '弹幕', 'PiP', '画中画'],
    )
    ..searchItem(
      'local_interaction_entry',
      'local_interaction_title',
      AppIcons.settingsLocalInteraction,
      desc: 'local_interaction_settings_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['本地互动', '体验币', '昵称', '礼物特效', '常用语', 'local interaction'],
    )
    // ---- Entry 5: Live Translation & Subtitles ----
    ..section = SettingsSection.danmaku
    ..tier = SettingsTier.basic
    ..group = 'settings_cat_live_translation'
    ..searchItem(
      'live_translation_entry',
      'settings_cat_live_translation',
      AppIcons.settingsLanguage,
      desc: 'settings_cat_live_translation_desc',
      category: SettingsCategory.liveTranslation,
      route: RoutePath.kLiveTranslation,
      keywords: [
        '实时字幕',
        '翻译',
        '字幕翻译',
        '弹幕翻译',
        '离线模型',
        '混元',
        'SenseVoice',
        'Nemotron',
        'Parakeet',
        '术语表',
        '黑话',
        'subtitle',
        'translate',
        'ASR',
      ],
    )
    // ---- Entry 10: Built-in VPN & Proxy Subscriptions ----
    ..section = SettingsSection.network
    ..tier = SettingsTier.basic
    ..group = 'settings_cat_proxy_vpn'
    ..searchItem(
      'proxy_vpn_entry',
      'settings_cat_proxy_vpn',
      AppIcons.settingsAppProxy,
      desc: 'settings_cat_proxy_vpn_desc',
      category: SettingsCategory.proxyVpn,
      route: RoutePath.kProxySubscriptions,
      keywords: ['VPN', '内置VPN', '订阅', '机场', 'v2ray', 'Clash', 'sing-box', '自动选优', '节点', 'proxy'],
    )
    // ---- Entry 9: Backup & Sync (WebDAV, LAN Sync, TV Sync, Local Backup) & Entry 10: Remote & Cast ----
    ..section = SettingsSection.backup
    ..tier = SettingsTier.basic
    ..group = 'settings_connect_cloud_group'
    ..searchItem(
      'connect_webdav',
      'webdav',
      AppIcons.backup,
      desc: 'backup_to_webdav',
      category: SettingsCategory.backupSync,
      route: RoutePath.kWebDavPage,
      keywords: ['WebDAV', '云端', '坚果云', 'Nextcloud', '同步', '备份', 'cloud'],
    )
    ..searchItem(
      'connect_webdav_auto',
      'webdav_auto_backup',
      AppIcons.settingsAutoRefresh,
      desc: 'backup_to_webdav',
      category: SettingsCategory.backupSync,
      route: RoutePath.kWebDavPage,
      keywords: ['WebDAV', '自动备份', '定时备份', 'auto backup'],
    )
    ..group = 'settings_connect_lan_group'
    ..searchItem(
      'connect_lan_sync',
      'remote_sync',
      AppIcons.deviceSync,
      desc: 'remote_sync_subtitle',
      category: SettingsCategory.backupSync,
      route: RoutePath.kRemoteSync,
      keywords: ['局域网', '设备同步', '二维码', 'mDNS', 'LAN', 'sync'],
    )
    ..searchItem(
      'connect_tv_sync',
      'sync_tv_data',
      AppIcons.syncTv,
      desc: 'sync_tv_data_subtitle',
      category: SettingsCategory.backupSync,
      route: RoutePath.kBackup,
      keywords: ['电视', 'TV', '同步', '推送配置'],
    )
    ..section = SettingsSection.playbackRemote
    ..group = '_remote_control'
    ..searchItem(
      'playback_remote',
      'remote_control_title',
      AppIcons.cast,
      desc: 'remote_control_settings_desc',
      category: SettingsCategory.remoteCast,
      route: RoutePath.kPlaybackRemote,
      keywords: ['遥控', '互联', '配对', '方向键', 'D-Pad', 'remote', 'LAN', 'pair'],
    )
    ..searchItem(
      'connect_screen_mirror',
      'settings_connect_screen_mirror',
      AppIcons.castDevice,
      desc: 'settings_connect_screen_mirror_desc',
      category: SettingsCategory.remoteCast,
      route: RoutePath.kPlaybackRemote,
      keywords: ['屏幕镜像', '投屏', '共享画面', 'mirror', 'screen share', 'WebRTC'],
    )
    // ---- D6: Local Interaction (11 controls) & Local Backup Details ----
    ..section = SettingsSection.localInteraction
    ..tier = SettingsTier.advanced
    ..group = 'local_interaction_title'
    ..searchItem(
      'local_enable',
      'local_interaction_enable',
      AppIcons.localInteraction,
      desc: 'local_interaction_enable_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['本地互动', '发弹幕', '体验'],
    )
    ..searchItem(
      'local_profile',
      'local_user_profile',
      AppIcons.cardAvatar,
      route: RoutePath.kLocalInteraction,
      keywords: ['本地昵称', '头衔', '个人资料', 'profile'],
    )
    ..searchItem(
      'local_growth',
      'local_growth',
      AppIcons.localGrowth,
      route: RoutePath.kLocalInteraction,
      keywords: ['成长', '等级', '经验', 'growth', 'level'],
    )
    ..searchItem(
      'local_overlay',
      'local_overlay_message',
      AppIcons.localOverlay,
      desc: 'local_overlay_message_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['本地弹幕', '飘屏', 'overlay'],
    )
    ..searchItem(
      'local_badge',
      'local_show_platform_badge',
      AppIcons.localBadge,
      desc: 'local_show_platform_badge_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['粉丝牌', '徽章', 'badge'],
    )
    ..searchItem(
      'local_level',
      'local_show_level_badge',
      AppIcons.localLevel,
      desc: 'local_show_level_badge_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['等级牌', '等级', 'level'],
    )
    ..searchItem(
      'local_replay',
      'local_replay_on_enter',
      AppIcons.localReplay,
      desc: 'local_replay_on_enter_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['回放', '历史弹幕', '进入房间'],
    )
    ..searchItem(
      'local_gift_fx',
      'local_gift_effects',
      AppIcons.localGiftEffects,
      desc: 'local_gift_effects_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['礼物', '特效', '动画', 'gift effects'],
    )
    ..searchItem(
      'local_style',
      'local_danmaku_style',
      AppIcons.localStyle,
      desc: 'local_danmaku_style_desc',
      route: RoutePath.kLocalInteraction,
      keywords: ['弹幕颜色', '样式', '调色板', 'color'],
    )
    ..searchItem(
      'local_phrases',
      'local_phrases',
      AppIcons.localPhrases,
      route: RoutePath.kLocalInteraction,
      keywords: ['常用语', '快捷短语', 'phrases'],
    )
    ..searchItem(
      'local_packs',
      'local_platform_pack',
      AppIcons.localCoins,
      route: RoutePath.kLocalInteraction,
      keywords: ['平台主题', '礼盒', '体验币', 'economy'],
    )
    ..section = SettingsSection.backup
    ..tier = SettingsTier.basic
    ..group = 'local_backup'
    ..searchItem(
      'local_backup_entry',
      'backup_recover',
      AppIcons.settingsBackup,
      desc: 'settings_backup_page_desc',
      category: SettingsCategory.backupSync,
      route: RoutePath.kBackup,
      keywords: ['备份', '恢复', '导出', '导入', 'backup', 'restore'],
    )
    ..searchItem(
      'backup_dir_search',
      'backup_directory',
      AppIcons.backupFolder,
      category: SettingsCategory.backupSync,
      route: RoutePath.kBackup,
      keywords: ['备份目录', '本地备份', '还原', 'JSON', 'folder'],
    )
    // ---- Entry 12: About & Updates ----
    ..section = SettingsSection.general
    ..tier = SettingsTier.basic
    ..group = 'about'
    ..searchItem(
      'auto_update',
      'enable_auto_check_update',
      AppIcons.settingsAutoUpdate,
      category: SettingsCategory.about,
      route: RoutePath.kAbout,
      settings: [Settings.enableAutoCheckUpdate],
      keywords: ['更新', 'update', '自动检查'],
    )
    ..searchItem(
      'online_update_entry',
      'online_update',
      AppIcons.download,
      desc: 'about_update_subtitle',
      category: SettingsCategory.about,
      route: RoutePath.kVersionPage,
      keywords: ['更新', '版本', '检查更新', 'update', 'release', 'GitHub'],
    )
    ..searchItem(
      'version_history_entry',
      'version_history',
      AppIcons.settingsGitHub,
      category: SettingsCategory.about,
      route: RoutePath.kVersionHistory,
      keywords: ['版本历史', '更新日志', 'changelog', 'releases', 'GitHub'],
    )
    ..searchItem(
      'about_entry',
      'about',
      AppIcons.about,
      category: SettingsCategory.about,
      route: RoutePath.kAbout,
      keywords: ['关于', '开源', '协议', '项目', 'about', 'license', '版本'],
    );
}
