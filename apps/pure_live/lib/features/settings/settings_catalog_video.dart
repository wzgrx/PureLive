part of 'settings_catalog.dart';

void _addVideoSettings(_Catalog c) {
  c
    // ---- video (U.6c c2) ----
    ..section = SettingsSection.video
    ..group = 'playback_hud_title'
    ..link(
      'playback_hud',
      'playback_hud_title',
      AppIcons.settingsVideo,
      page: (_) => const PlaybackHudPage(),
      desc: 'playback_hud_desc',
      settings: [Settings.playbackHud],
      keywords: ['时间', '时钟', '网速', '常驻', 'clock', 'speed', 'HUD'],
    )
    ..toggle(
      'playback_line_details',
      'playback_line_details',
      Settings.playbackLineDetails,
      AppIcons.settingsVideo,
      desc: 'playback_line_details_desc',
      keywords: ['线路', '编码', 'Raw', 'CDN', 'codec', 'line'],
    )
    ..group = 'audio_settings'
    ..toggle(
      'audio_mixing',
      'audio_mixing',
      Settings.allowAudioMixing,
      AppIcons.settingsVolumeBoost,
      desc: 'audio_mixing_desc',
      keywords: ['同时播放', '混音', 'mix', 'audio'],
      when: _mobile,
    )
    ..add(
      'global_mute',
      'global_mute',
      (context, entry) => GlobalMuteTile(entry: entry),
      desc: 'global_mute_subtitle',
      settings: [Settings.globalVolumeMute],
      keywords: ['静音', 'mute'],
    )
    ..slider(
      'mobile_volume',
      'mobile_default_volume',
      Settings.defaultMobileVolume,
      AppIcons.settingsPhoneVolume,
      min: 0,
      max: 1,
      step: 0.01,
      format: _percent,
      keywords: ['音量', 'volume'],
      when: _mobile,
    )
    ..slider(
      'desktop_volume',
      'desktop_default_volume',
      Settings.defaultDesktopVolume,
      AppIcons.settingsDesktopVolume,
      min: 0,
      max: 1,
      step: 0.01,
      format: _percent,
      keywords: ['音量', 'volume'],
      when: _desktop,
    )
    ..choice<int>(
      'volume_boost',
      'volume_boost',
      Settings.volumeBoostDb,
      AppIcons.settingsVolumeBoost,
      () => [
        for (final db in Settings.volumeBoostSteps)
          (value: db, label: db == 0 ? i18n('volume_boost_off') : '+$db dB', description: null),
      ],
      desc: 'volume_boost_desc',
      keywords: ['音量', '声音小', '增强', '响度', 'volume', 'boost', 'gain', 'loud'],
    )
    ..group = 'video_quality_settings'
    ..choice<String>(
      'prefer_resolution',
      'prefer_resolution',
      Settings.preferResolution,
      AppIcons.settingsQuality,
      () => _keyed(resolutionKeys),
      desc: 'prefer_resolution_subtitle',
      keywords: ['画质', 'quality', 'Wi-Fi'],
    )
    ..choice<String>(
      'prefer_resolution_cellular',
      'mobile_quality',
      Settings.preferResolutionCellular,
      AppIcons.settingsCellularQuality,
      () => _keyed(resolutionKeys),
      desc: 'mobile_quality_subtitle',
      keywords: ['画质', 'quality', '流量', '4G', '5G'],
      when: _mobile,
    )
    ..toggle(
      'show_cellular_warning',
      'settings_cellular_warning',
      Settings.showCellularWarning,
      AppIcons.settingsCellularQuality,
      desc: 'settings_cellular_warning_desc',
      keywords: ['流量', '蜂窝', 'mobile data', 'cellular'],
    )
    ..choice(
      'preferred_codec',
      'settings_preferred_codec',
      Settings.preferredVideoCodec,
      AppIcons.settingsH264,
      () => _keyed(
        const {
          'auto': 'codec_auto',
          'h264': 'codec_h264',
          'h265': 'codec_h265',
          'av1': 'codec_av1',
          'vp9': 'codec_vp9',
          'vp8': 'codec_vp8',
        },
        const {'auto': 'codec_auto_desc'},
      ),
      desc: 'settings_preferred_codec_desc',
      keywords: ['HEVC', 'H.265', 'H264', 'H.264', 'AV1', 'VP9', 'VP8', '编码', 'codec'],
    )
    ..toggle(
      'bilibili_raw',
      'bilibili_raw_title',
      Settings.bilibiliPreferRaw,
      AppIcons.settingsQuality,
      desc: 'bilibili_raw_desc',
      keywords: ['B站', '原画', 'Raw', '码率', 'bilibili'],
    )
    ..choice<int>(
      'video_fit',
      'settings_video_fit',
      Settings.videoFitIndex,
      AppIcons.settingsVideoFit,
      () => [for (var i = 0; i < videoFitKeys.length; i++) (value: i, label: i18n(videoFitKeys[i]), description: null)],
      desc: 'settings_video_fit_desc',
      keywords: ['比例', '裁剪', 'fit', 'crop'],
    )
    ..toggle(
      'video_mirror',
      'video_mirror',
      Settings.videoMirror,
      AppIcons.portraitDisplay,
      desc: 'video_mirror_subtitle',
      keywords: ['镜像', '翻转', '左右', 'mirror', 'flip'],
    )
    ..toggle(
      'remember_room_playback',
      'playback_remember_room',
      Settings.rememberRoomPlaybackSelection,
      AppIcons.settingsVideoFit,
      desc: 'playback_remember_room_hint',
      keywords: ['房间', '画质', '线路', '记住', 'room', 'quality', 'line'],
    )
    ..add(
      'reset_room_playback',
      'playback_reset_all_rooms',
      (context, entry) => RoomPlaybackPreferencesClearTile(entry: entry),
      desc: 'playback_reset_all_rooms_hint',
      settings: [Settings.roomPlaybackPreferences],
      keywords: ['房间', '画质', '线路', '重置', 'clear'],
    )
    ..group = 'playback_behavior_settings'
    ..toggle(
      'auto_switch_live_follows',
      'auto_switch_live_follows',
      Settings.autoSwitchLiveFollows,
      AppIcons.switchRoom,
      desc: 'auto_switch_live_follows_desc',
      keywords: ['自动换台', '下播', '播放失败', '关注', '多画面', 'auto', 'next'],
    )
    ..toggle(
      'auto_switch_probe_all',
      'auto_switch_probe_all',
      Settings.autoSwitchProbeAllFollows,
      AppIcons.switchRoom,
      desc: 'auto_switch_probe_all_desc',
      enabledBy: Settings.autoSwitchLiveFollows,
      keywords: ['异常', '未开播', '全面检查', 'cookies', 'fallback'],
    )
    ..number(
      'auto_switch_candidate_limit',
      'auto_switch_candidate_limit',
      Settings.autoSwitchCandidateLimit,
      AppIcons.switchRoom,
      presets: const [20, 50, 100, 0],
      label: (value) => value == 0 ? i18n('auto_switch_all_current') : '$value',
      desc: 'auto_switch_candidate_limit_desc',
      hint: 'auto_switch_candidate_limit_hint',
      requires: () => [needsOn(Settings.autoSwitchLiveFollows, 'auto_switch_live_follows')],
      keywords: ['检查', '数量', '全部', '备用', 'candidate'],
    )
    ..add(
      'auto_switch_fallback',
      'auto_switch_fallback_title',
      (context, entry) => AutoRoomFallbackTile(entry: entry),
      desc: 'auto_switch_fallback_desc',
      settings: [Settings.autoSwitchFallback],
      keywords: ['二级', '候播', '热门', '分区', '备用', 'fallback'],
    )
    ..add(
      'room_switch_preferences',
      'room_switch_preference_title',
      (context, entry) => Tooltip(
        message: i18n('room_switch_preference_hint'),
        child: RoomSwitchPreferencesTile(entry: entry),
      ),
      desc: 'room_switch_preference_summary',
      keywords: ['一级', '二级', '关键词', '标签', '特别关注', '排序', 'priority'],
    )
    ..toggle(
      'desktop_pause_when_minimized',
      'desktop_pause_when_minimized',
      Settings.desktopPauseWhenMinimized,
      AppIcons.settingsBackgroundPlay,
      desc: 'desktop_pause_when_minimized_desc',
      keywords: ['最小化', '暂停', 'minimize', 'pause'],
      when: _desktop,
    )
    ..toggle(
      'fullscreen_default',
      'enable_fullscreen_default',
      Settings.enableFullScreenDefault,
      AppIcons.settingsFullscreenDefault,
      desc: 'enable_fullscreen_default_subtitle',
      keywords: ['全屏', 'fullscreen'],
    )
    ..toggle(
      'screen_keep_on',
      'enable_screen_keep_on',
      Settings.enableScreenKeepOn,
      AppIcons.settingsScreenKeepOn,
      desc: 'enable_screen_keep_on_subtitle',
      when: _android,
    )
    ..link(
      'portrait',
      'portrait_live_settings',
      AppIcons.settingsPortrait,
      subpage: SettingsSubpage.portrait,
      desc: 'portrait_live_settings_desc',
      keywords: ['竖屏', 'portrait'],
    )
    ..toggle(
      'live_play_pickers_in_video',
      'enable_live_play_pickers_in_video',
      Settings.livePlayPickersInVideo,
      AppIcons.settingsQuality,
      desc: 'enable_live_play_pickers_in_video_subtitle',
      keywords: ['画质', '线路', '原画', '画面', '控制条', '弹幕窗口', 'quality', 'line', 'picker'],
    )
    ..toggle(
      'live_play_desktop_split_pickers',
      'enable_live_play_desktop_split_pickers',
      Settings.livePlayDesktopSplitPickers,
      AppIcons.switchLine,
      desc: 'enable_live_play_desktop_split_pickers_subtitle',
      keywords: ['画质', '线路', '拆分', '双按钮', '桌面', '宽屏', 'quality', 'line', 'split', 'desktop'],
      when: _desktop,
    )
    ..toggle(
      'live_play_long_press_switch',
      'enable_live_play_long_press_switch',
      Settings.livePlayLongPressSwitchRoom,
      AppIcons.switchRoom,
      desc: 'enable_live_play_long_press_switch_subtitle',
      keywords: ['长按', '切换直播间', '手势', 'long press', 'switch room'],
    )
    ..toggle(
      'live_play_right_edge_switch',
      'enable_live_play_right_edge_switch',
      Settings.livePlayRightEdgeSwitchRoom,
      AppIcons.switchRoom,
      desc: 'enable_live_play_right_edge_switch_subtitle',
      keywords: ['右缘', '边缘', '手势', '切换直播间', 'edge', 'swipe', 'switch room'],
    )
    ..toggle(
      'live_play_rewind',
      'enable_live_play_rewind',
      Settings.livePlayRewind,
      AppIcons.settingsQuality,
      desc: 'enable_live_play_rewind_subtitle',
      keywords: ['直播回退', '直播缓存', '回到直播', 'rewind', 'cache'],
    )
    ..choice<int>(
      'live_play_rewind_storage',
      'live_rewind_storage_target',
      Settings.livePlayRewindMiB,
      AppIcons.settingsQuality,
      () => [
        for (final mib in [256, 512, 1024, 2048, 4096, 8192])
          (value: mib, label: mib < 1024 ? '$mib MiB' : '${mib ~/ 1024} GiB', description: null),
      ],
      desc: 'live_rewind_storage_desc',
      requires: () => [needsOn(Settings.livePlayRewind, 'enable_live_play_rewind')],
      keywords: ['直播回看', '磁盘', '容量', 'rewind', 'storage'],
    )
    ..link(
      'audience',
      'audience_metric_settings',
      AppIcons.settingsAudience,
      subpage: SettingsSubpage.audience,
      desc: 'audience_metric_settings_desc',
      keywords: ['人数', '热度', '在线', 'viewers'],
    )
    ..group = 'settings_group_background_sleep'
    ..add(
      'background_play',
      'enable_background_play',
      (context, entry) => GatedToggleTile(
        entry: entry,
        setting: Settings.enableBackgroundPlay,
        icon: AppIcons.settingsBackgroundPlay,
        failedKey: 'background_play_apply_failed',
      ),
      desc: 'enable_background_play_subtitle',
      settings: [Settings.enableBackgroundPlay],
      keywords: ['后台', 'background'],
      // iOS too (U.17a).
      when: _mobile,
    )
    // O01.3: the phone's checks, the vendor's pages and the away switches.
    ..add(
      'background_guide',
      'background_play_settings',
      (context, entry) => BackgroundGuideLinkTile(entry: entry),
      desc: 'background_play_settings_desc',
      keywords: _backgroundGuideWords,
      when: _android,
      opens: true,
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
      keywords: ['睡眠', '定时', 'sleep', '助眠'],
      when: _android,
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
      keywords: ['睡眠', '定时', 'sleep', '助眠'],
      when: _android,
    )
    ..group = 'settings_group_mini_window'
    ..toggle(
      'float_play',
      'settings_leave_room_mini',
      Settings.floatPlay,
      AppIcons.settingsLeaveRoomMini,
      desc: 'settings_leave_room_mini_desc',
      keywords: ['画中画', '小窗', 'PiP', '悬浮窗'],
    )
    // A07.22 (V01.5): how big the in-app floating window is.
    ..add(
      'float_window_size',
      'mini_window_size',
      (context, entry) => MiniWindowSizeTile(entry: entry),
      desc: 'mini_window_size_desc',
      settings: [Settings.floatWindowSize, Settings.floatWindowLandscapeScale, Settings.floatWindowPortraitScale],
      keywords: ['小窗', '大小', '尺寸', '悬浮窗', '画中画'],
    )
    ..toggle(
      'auto_pip',
      'auto_mini_on_leave',
      Settings.autoPipOnLeave,
      AppIcons.settingsAutoPip,
      desc: 'auto_mini_on_leave_desc',
      keywords: ['画中画', '小窗', '悬浮窗', 'PiP'],
      when: _mobile,
    )
    // A07.25 c11, c12: the floating window over other apps needs the
    // system's permission; the system's picture-in-picture is the other way.
    ..add(
      'overlay_permission',
      'overlay_permission',
      (context, entry) => OverlayPermissionTile(entry: entry),
      desc: 'overlay_permission_desc',
      keywords: ['悬浮窗', '权限', '其他应用的上层', '小窗'],
      when: _android,
    )
    ..toggle(
      'system_pip',
      'use_system_pip',
      Settings.useSystemPip,
      AppIcons.settingsSystemPip,
      desc: 'use_system_pip_desc',
      keywords: ['画中画', '小窗', '悬浮窗', 'PiP'],
      when: _android,
    )
    ..add(
      'pip_on_top',
      'settings_pip_on_top',
      (context, entry) => PipOnTopTile(entry: entry),
      desc: 'windows_pip_always_on_top_subtitle',
      settings: [Settings.windowsPipAlwaysOnTop],
      keywords: ['画中画', '小窗', 'PiP', '置顶'],
      when: _desktop,
    )
    ..toggle(
      'pip_remember_position',
      'windows_pip_remember_position',
      Settings.rememberPipPosition,
      AppIcons.settingsPipRemember,
      desc: 'windows_pip_remember_position_subtitle',
      keywords: ['画中画', '小窗', 'PiP'],
      when: _desktop,
    )
    ..add(
      'pip_reset_position',
      'windows_pip_reset_position',
      (context, entry) => PipPositionResetTile(entry: entry),
      desc: 'windows_pip_reset_position_subtitle',
      settings: [
        Settings.windowsPipDisplayId,
        Settings.windowsPipWidth,
        Settings.windowsPipHeight,
        Settings.windowsPipX,
        Settings.windowsPipY,
      ],
      keywords: ['画中画', '小窗', 'PiP'],
      when: _desktop,
    )
    ..group = 'danmaku_settings'
    ..toggle(
      'video_danmaku_show',
      'show_danmaku',
      Settings.enableDanmakuDisplay,
      AppIcons.settingsShowDanmaku,
      desc: 'show_danmaku_subtitle',
      keywords: ['弹幕', 'danmaku'],
    )
    ..link(
      'danmaku_style',
      'settings_danmaku_style',
      AppIcons.settingsDanmakuStyle,
      page: (_) => const DanmakuStylePage(),
      desc: 'settings_danmaku_style_desc',
      keywords: ['弹幕', '字号', '速度', '透明度', 'danmaku'],
    )
    ..add(
      'video_danmaku_font',
      'change_danmaku_font_family',
      // The app font's icon (A01.4 c4: a font, whichever text it sets).
      (context, entry) =>
          FontFamilyTile(entry: entry, setting: Settings.danmakuFontFamilyName, icon: AppIcons.settingsDanmakuFont),
      settings: [Settings.danmakuFontFamilyName, Settings.danmakuFontFamilyFileName],
      keywords: ['字体', 'font', '弹幕'],
      opens: true,
    )
    ..link(
      'video_block_list',
      'settings_danmaku_block',
      AppIcons.settingsDanmakuBlock,
      route: RoutePath.kSettingsDanmuShield,
      // The block page also holds the platform's and the similarity filter
      // (the danmaku page's rows until F02) and the content blocks (D02.2);
      // the row carries them (J01.2).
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
        '纯表情',
        '超长',
        '字数',
        '彩色',
        '用户等级',
        '粉丝牌等级',
        'level',
        'color',
      ],
    )
    // ---- portrait streams (U.6c, a page of the video page) ----
    ..subpage = SettingsSubpage.portrait
    ..group = 'portrait_detection_group'
    ..toggle(
      'portrait_detect',
      'portrait_smart_detection',
      Settings.enablePortraitStreamAdaptation,
      AppIcons.portraitDetect,
      desc: 'portrait_smart_detection_desc',
      keywords: ['竖屏', 'portrait'],
    )
    ..toggle(
      'portrait_height',
      'portrait_adaptive_height',
      Settings.portraitAdaptiveHeight,
      AppIcons.portraitHeight,
      desc: 'portrait_adaptive_height_desc',
      requires: () => [needsOn(Settings.enablePortraitStreamAdaptation, 'portrait_smart_detection')],
      keywords: ['竖屏', 'portrait'],
    )
    ..choice<String>(
      'portrait_layout',
      'portrait_layout_mode',
      Settings.portraitLayoutMode,
      AppIcons.portraitLayout,
      () => _keyed({
        'balanced': 'portrait_layout_balanced',
        'immersive': 'portrait_layout_immersive',
        'compatibility': 'portrait_layout_compatibility',
      }),
      desc: 'portrait_layout_mode_desc',
      hint: 'portrait_layout_mode_desc',
      valueBelow: true,
      requires: () => [needsOn(Settings.enablePortraitStreamAdaptation, 'portrait_smart_detection')],
      keywords: ['竖屏', 'portrait'],
    )
    ..group = 'portrait_presentation_group'
    ..choice<String>(
      'portrait_fullscreen',
      'portrait_fullscreen_policy',
      Settings.portraitFullscreenPolicy,
      AppIcons.portraitFullscreen,
      () => _keyed({
        'followSource': 'portrait_fullscreen_follow_source',
        'followSystem': 'portrait_fullscreen_follow_system',
        'landscape': 'portrait_fullscreen_landscape',
      }),
      desc: 'portrait_fullscreen_policy_desc',
      hint: 'portrait_fullscreen_policy_desc',
      valueBelow: true,
      keywords: ['竖屏', 'portrait', '全屏'],
    )
    ..choice<String>(
      'portrait_display',
      'portrait_fullscreen_display_mode',
      Settings.portraitFullscreenDisplayMode,
      AppIcons.portraitDisplay,
      () => _keyed({
        'complete': 'portrait_fullscreen_display_complete',
        'ambient': 'portrait_fullscreen_display_ambient',
        'balanced': 'portrait_fullscreen_display_balanced',
        'cover': 'portrait_fullscreen_display_cover',
      }),
      desc: 'portrait_fullscreen_display_mode_desc',
      hint: 'portrait_fullscreen_display_mode_desc',
      valueBelow: true,
      keywords: ['竖屏', 'portrait', '全屏'],
    )
    // U.2b2 (U.2b c14, X1 A): new, off by default; phones only.
    ..toggle(
      'portrait_swipe',
      'portrait_fullscreen_swipe_switch',
      Settings.portraitFullscreenSwipeSwitch,
      AppIcons.switchRoom,
      desc: 'portrait_fullscreen_swipe_switch_desc',
      keywords: ['竖屏', 'portrait', '全屏', '换台', '上下滑', 'swipe'],
      when: _mobile,
    )
    ..toggle(
      'portrait_pip',
      'portrait_pip_follow_source',
      Settings.portraitPipFollowSource,
      AppIcons.portraitPip,
      desc: 'portrait_pip_follow_source_desc',
      keywords: ['竖屏', 'portrait', '小窗'],
      when: _android,
    )
    ..choice<String>(
      'portrait_chat_layout',
      'portrait_fullscreen_danmaku_layout',
      Settings.portraitFullscreenDanmakuLayout,
      AppIcons.portraitDanmaku,
      () => _keyed({'rolling': 'portrait_danmaku_rolling', 'stacked': 'portrait_danmaku_stacked'}),
      desc: 'portrait_fullscreen_danmaku_layout_desc',
      keywords: ['竖屏', 'portrait', '弹幕', '上滚', 'chat'],
    )
    ..choice<String>(
      'portrait_danmaku',
      'portrait_danmaku_mode',
      Settings.portraitDanmakuMode,
      AppIcons.portraitDanmaku,
      () => _keyed({
        'followGlobal': 'portrait_danmaku_follow_global',
        'upperQuarter': 'portrait_danmaku_upper_quarter',
        'reduced': 'portrait_danmaku_reduced',
        'hidden': 'portrait_danmaku_hidden',
      }),
      desc: 'portrait_danmaku_mode_desc',
      hint: 'portrait_danmaku_mode_desc',
      valueBelow: true,
      keywords: ['竖屏', 'portrait', '弹幕'],
    )
    ..toggle(
      'portrait_remember',
      'portrait_remember_room_override',
      Settings.rememberPortraitRoomOverride,
      AppIcons.portraitRemember,
      desc: 'portrait_remember_room_override_desc',
      keywords: ['竖屏', 'portrait'],
    )
    ..group = 'portrait_diagnostics_group'
    ..toggle(
      'portrait_diagnostics',
      'portrait_show_diagnostics',
      Settings.showPortraitDiagnostics,
      AppIcons.portraitDiagnostics,
      desc: 'portrait_show_diagnostics_desc',
      keywords: ['竖屏', 'portrait'],
    )
    ..add(
      'portrait_reset',
      'portrait_reset_settings',
      (context, entry) => RestoreDefaultsTile(
        entry: entry,
        settings: portraitSettings,
        confirmTitle: 'portrait_reset_settings',
        confirmMessage: 'settings_portrait_reset_confirm',
      ),
      desc: 'portrait_reset_settings_desc',
      settings: portraitSettings,
      keywords: ['竖屏', 'portrait', '默认', 'reset'],
    )
    // ---- audience counts (U.6c c15, a page of the video page) ----
    ..subpage = SettingsSubpage.audience
    ..group = 'audience_display_mode'
    ..add(
      'audience_heat',
      'audience_mode_heat',
      (context, entry) => AudienceModeTile(entry: entry, online: false),
      desc: 'audience_mode_heat_desc',
      settings: [Settings.preferRealOnlineCounts],
      keywords: ['人数', '热度', 'viewers'],
    )
    ..add(
      'audience_online',
      'audience_mode_online',
      (context, entry) => AudienceModeTile(entry: entry, online: true),
      desc: 'audience_mode_online_desc',
      settings: [Settings.preferRealOnlineCounts],
      keywords: ['人数', '在线', 'viewers'],
    )
    ..group = 'audience_online_platforms'
    ..add(
      'audience_platforms',
      'audience_online_platforms',
      (context, entry) => AudiencePlatformsTile(entry: entry),
      settings: [Settings.realOnlinePlatforms],
      keywords: ['人数', '在线', 'viewers', '平台'],
    )
    ..group = 'settings_group_audience_heat_only'
    ..add(
      'audience_heat_only',
      'settings_group_audience_heat_only',
      (context, entry) => AudienceHeatOnlyTile(entry: entry),
      keywords: ['人数', '热度', '累计'],
    )
    ..link(
      'audience_info',
      'settings_audience_info',
      null,
      page: (_) => const AudienceInfoPage(),
      desc: 'settings_audience_info_desc',
      keywords: ['人数', '口径', '来源'],
    )
    // ---- background play (O01.3, a page of the video page) ----
    ..subpage = SettingsSubpage.backgroundPlay
    ..group = 'background_guide_group'
    ..add(
      'background_guide_checks',
      'background_guide_checks',
      (context, entry) => BackgroundGuideTile(entry: entry),
      desc: 'background_guide_checks_desc',
      keywords: _backgroundGuideWords,
      when: _android,
    )
    ..group = 'background_away_group'
    ..toggle(
      'background_audio_only',
      'background_audio_only',
      Settings.backgroundAudioOnly,
      AppIcons.settingsBackgroundAudioOnly,
      desc: 'background_audio_only_desc',
      keywords: ['后台', '纯音频', '声音', '省电', 'audio'],
      when: _android,
    )
    ..toggle(
      'background_pause_danmaku',
      'background_pause_danmaku',
      Settings.backgroundPauseDanmaku,
      AppIcons.settingsBackgroundDanmaku,
      desc: 'background_pause_danmaku_desc',
      keywords: ['后台', '弹幕', '省电', '流量', 'danmaku'],
      when: _android,
    )
    ..toggle(
      'pause_on_pip_close',
      'pause_on_pip_close',
      Settings.pauseOnPipClose,
      AppIcons.settingsPipClosePause,
      desc: 'pause_on_pip_close_desc',
      keywords: ['画中画', '小窗', '关闭', '暂停', 'PiP'],
      when: _android,
    )
    ..subpage = null;
}

/// Settings of the portrait page; the restore also forgets the rooms'
/// remembered orientations (3.x `portrait_reset_settings_desc`).
const List<Setting<Object>> portraitSettings = [
  Settings.enablePortraitStreamAdaptation,
  Settings.portraitAdaptiveHeight,
  Settings.portraitLayoutMode,
  Settings.portraitFullscreenPolicy,
  Settings.portraitFullscreenDisplayMode,
  Settings.portraitPipFollowSource,
  Settings.portraitDanmakuMode,
  Settings.portraitFullscreenDanmakuLayout,
  Settings.rememberPortraitRoomOverride,
  Settings.portraitFullscreenSwipeSwitch,
  Settings.showPortraitDiagnostics,
  Settings.portraitRoomOverrides,
];
