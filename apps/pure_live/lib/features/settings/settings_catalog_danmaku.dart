part of 'settings_catalog.dart';

void _addDanmakuAndRecording(_Catalog c) {
  c
    // ---- danmaku (F02 c1) ----
    // The page is the live room's danmaku settings (DanmakuSettingsPage);
    // these rows only let search find its settings, in its groups and with
    // its ranges. Its templates are not settings of their own; the font and
    // the block list are found on the video page.
    ..section = SettingsSection.danmaku
    ..group = 'danmaku_group_screen_styles'
    ..toggle(
      'danmaku_scroll_enabled',
      'danmaku_style_scroll',
      Settings.danmakuScrollEnabled,
      null,
      keywords: ['滚动', '画面', '弹幕'],
    )
    ..choice(
      'danmaku_reverse',
      'danmaku_style_direction',
      Settings.danmakuReverse,
      null,
      () => [
        (value: false, label: i18n('danmaku_style_direction_default'), description: null),
        (value: true, label: i18n('danmaku_style_direction_reverse'), description: null),
      ],
      requires: () => [needsOn(Settings.danmakuScrollEnabled, 'danmaku_style_scroll')],
      keywords: ['方向', '反向', '弹幕'],
    )
    ..toggle('danmaku_top_enabled', 'danmaku_style_top', Settings.danmakuTopEnabled, null, keywords: ['顶部', '固定', '弹幕'])
    ..toggle(
      'danmaku_bottom_enabled',
      'danmaku_style_bottom',
      Settings.danmakuBottomEnabled,
      null,
      keywords: ['底部', '固定', '弹幕'],
    )
    ..toggle(
      'danmaku_list_enabled',
      'danmaku_style_list',
      Settings.danmakuListEnabled,
      null,
      desc: 'danmaku_style_list_desc',
      keywords: ['最近', '列表', '画面', '弹幕'],
    )
    ..slider(
      'danmaku_fixed_seconds',
      'danmaku_style_seconds',
      Settings.danmakuFixedSeconds,
      null,
      min: 3,
      max: 15,
      step: 1,
      format: (value) => i18n('danmaku_style_seconds_value', args: {'seconds': '${value.round()}'}),
      keywords: ['停留', '秒', '弹幕'],
    )
    ..slider(
      'danmaku_list_rows',
      'danmaku_style_list_rows',
      Settings.danmakuListRows,
      null,
      min: 1,
      max: 6,
      step: 1,
      format: (value) => i18n('danmaku_style_list_rows_value', args: {'count': '${value.round()}'}),
      requires: () => [needsOn(Settings.danmakuListEnabled, 'danmaku_style_list')],
      keywords: ['行数', '列表', '弹幕'],
    )
    ..group = 'danmaku_group_range'
    ..slider(
      'danmaku_area',
      'danmaku_area',
      Settings.danmakuArea,
      null,
      min: 0,
      max: 1,
      step: 0.01,
      format: _percent,
      desc: 'settings_danmaku_area_desc',
      keywords: ['范围', '弹幕'],
    )
    ..slider(
      'danmaku_top',
      'margin_top',
      Settings.danmakuTopArea,
      null,
      min: 0,
      max: 300,
      step: 1,
      format: _whole,
      desc: 'settings_danmaku_top_margin_desc',
      keywords: ['边距', '弹幕'],
    )
    ..slider(
      'danmaku_bottom',
      'margin_bottom',
      Settings.danmakuBottomArea,
      null,
      min: 0,
      max: 300,
      step: 1,
      format: _whole,
      desc: 'settings_danmaku_bottom_margin_desc',
      keywords: ['边距', '弹幕'],
    )
    ..choice(
      'danmaku_paused',
      'danmaku_paused_behavior',
      Settings.danmakuPausedBehavior,
      null,
      () => _keyed({
        DanmakuPausedBehavior.pause: 'danmaku_paused_pause',
        DanmakuPausedBehavior.fly: 'danmaku_paused_fly',
      }),
      desc: 'danmaku_paused_behavior_desc',
      keywords: ['暂停', '弹幕'],
    )
    // A08.12.
    ..toggle(
      'danmaku_fly_gifts',
      'danmaku_show_gifts',
      Settings.danmakuShowGifts,
      null,
      desc: 'danmaku_show_gifts_desc',
      keywords: ['礼物', '飞行', '画面', '横屏', '全屏', '弹幕', 'gift'],
    )
    ..group = 'style'
    ..slider(
      'danmaku_opacity',
      'opacity',
      Settings.danmakuOpacity,
      null,
      min: 0,
      max: 1,
      step: 0.01,
      format: _percent,
      keywords: ['透明', 'opacity', '弹幕'],
    )
    ..slider(
      'danmaku_speed',
      'speed',
      Settings.danmakuSpeed,
      null,
      min: 20,
      max: 400,
      step: 1,
      format: (value) => '${value.round()} px/s',
      desc: 'settings_danmaku_speed_desc',
      keywords: ['速度', 'speed', '弹幕'],
    )
    ..slider(
      'danmaku_font_size',
      'font_size',
      Settings.danmakuFontSize,
      null,
      min: 10,
      max: 60,
      step: 0.5,
      format: (value) => '${value.toStringAsFixed(1)} px',
      keywords: ['字号', 'size', '弹幕'],
    )
    ..slider(
      'danmaku_font_weight',
      'font_weight',
      Settings.danmakuFontWeight,
      null,
      min: 100,
      max: 900,
      step: 100,
      format: (value) => i18n(danmakuFontWeightNames[value.round()] ?? 'font_weight_medium'),
      keywords: ['粗细', 'weight', '弹幕'],
    )
    ..toggle(
      'danmaku_stroke',
      'danmaku_stroke',
      Settings.enableDanmakuStroke,
      null,
      desc: 'settings_danmaku_stroke_desc',
      keywords: ['描边', '弹幕'],
    )
    ..slider(
      'danmaku_stroke_width',
      'stroke',
      Settings.danmakuFontBorder,
      null,
      min: 0,
      max: 4,
      step: 0.1,
      format: (value) => '${value.toStringAsFixed(1)} px',
      requires: () => [needsOn(Settings.enableDanmakuStroke, 'danmaku_stroke')],
      keywords: ['描边', 'stroke', '弹幕'],
    )
    ..toggle(
      'danmaku_no_emoji',
      'danmaku_no_emoji',
      Settings.noEmojiMode,
      null,
      desc: 'settings_danmaku_no_emoji_desc',
      keywords: ['表情', 'emoji', '弹幕'],
    )
    ..group = 'danmaku_group_repeat'
    ..toggle(
      'collapse_repeated',
      'collapse_repeated_danmaku',
      Settings.collapseRepeatedDanmaku,
      null,
      desc: 'collapse_repeated_danmaku_desc',
      keywords: ['重复', '刷屏'],
    )
    ..slider(
      'repeat_window',
      'repeated_danmaku_window',
      Settings.repeatedDanmakuWindowSeconds,
      null,
      min: 1,
      max: 30,
      step: 1,
      format: _whole,
      requires: () => [needsOn(Settings.collapseRepeatedDanmaku, 'collapse_repeated_danmaku')],
      desc: 'settings_repeat_window_desc',
      keywords: ['重复', '刷屏'],
    )
    ..group = 'danmaku_group_interaction'
    ..toggle(
      'danmaku_tap',
      'danmaku_tap_action',
      Settings.enableDanmakuTapInteraction,
      null,
      desc: 'settings_danmaku_tap_desc',
      keywords: ['点击', '弹幕'],
    )
    ..toggle(
      'danmaku_long_press',
      'danmaku_long_press_action',
      Settings.enableDanmakuLongPressInteraction,
      null,
      desc: 'settings_danmaku_long_press_desc',
      keywords: ['长按', '弹幕'],
    )
    ..toggle(
      'danmaku_hold_on_press',
      'danmaku_hold_on_press',
      Settings.holdDanmakuOnPress,
      null,
      desc: 'danmaku_hold_on_press_desc',
      keywords: ['按住', '停住', '定住', '弹幕'],
    )
    ..group = 'danmaku_group_smoothness'
    ..toggle(
      'danmaku_auto_fps',
      'settings_danmaku_auto_fps',
      Settings.danmakuAutoFps,
      null,
      desc: 'danmaku_auto_fps_desc',
      keywords: ['帧率', 'fps', '弹幕'],
    )
    ..slider(
      'danmaku_fps',
      'danmaku_fps',
      Settings.danmakuFps,
      null,
      min: 30,
      max: 240,
      step: 1,
      format: (value) => '${value.round()} FPS',
      requires: () => [needsOff(Settings.danmakuAutoFps, 'settings_danmaku_auto_fps')],
      keywords: ['帧率', 'fps', '弹幕'],
    )
    ..slider(
      'danmaku_max_visible',
      'danmaku_max_visible',
      Settings.danmakuMaxVisibleCount,
      null,
      min: 10,
      max: 120,
      step: 2,
      format: (value) => i18n('danmaku_max_visible_value', args: {'count': '${value.round()}'}),
      desc: 'danmaku_max_visible_desc',
      keywords: ['同屏', '条数', '数量', '密度', '弹幕'],
    )
    // A08.6 c2: the room's chat list group, on the page before "更多".
    ..group = 'danmaku_list'
    ..choice(
      'danmaku_list_style',
      'danmaku_list_style',
      Settings.danmakuListStyle,
      null,
      () => _keyed({
        ChatListStyle.compact.name: 'danmaku_list_style_compact',
        ChatListStyle.card.name: 'danmaku_list_style_card',
      }),
      desc: 'danmaku_list_style_desc',
      keywords: ['聊天', '列表', '卡片', '紧凑'],
    )
    // A08.15: the slider's left end is the theme's size (stored as 0).
    ..slider(
      'danmaku_list_font_size',
      'danmaku_list_font_size',
      Settings.danmakuListFontSize,
      null,
      min: chatListFontSizeDefaultStop.toDouble(),
      max: 22,
      step: 1,
      format: (value) => chatListFontSizeText(value.round()),
      desc: 'danmaku_list_font_size_desc',
      keywords: ['字号', '文字大小', '字体大小', '字大', '聊天', '列表'],
    )
    ..choice(
      'danmaku_list_spacing',
      'danmaku_list_spacing',
      Settings.danmakuListLineSpacing,
      null,
      () => _keyed({for (final spacing in ChatSpacing.values) spacing.name: spacing.labelKey}),
      desc: 'danmaku_list_spacing_desc',
      keywords: ['行距', '行间距', '间距', '间隔', '密度', '聊天', '列表'],
    )
    ..toggle(
      'danmaku_show_names',
      'danmaku_list_show_names',
      Settings.showChatNames,
      null,
      desc: 'danmaku_list_show_names_desc',
      keywords: ['用户名', '昵称', '名字', '聊天', '列表'],
    )
    ..toggle(
      'danmaku_show_gifts',
      'live_play_show_gifts',
      Settings.showChatGifts,
      null,
      desc: 'live_play_show_gifts_desc',
      keywords: ['礼物', '聊天', 'gift'],
    )
    // A08.12.
    ..toggle(
      'danmaku_valuable_gifts',
      'danmaku_list_valuable_gifts',
      Settings.chatGiftsAboveTier,
      null,
      desc: 'danmaku_list_valuable_gifts_desc',
      requires: () => [needsOn(Settings.showChatGifts, 'live_play_show_gifts')],
      keywords: ['礼物', '值钱', '贵', '过滤', '聊天', 'gift'],
    )
    ..toggle(
      'danmaku_gift_yuan',
      'danmaku_list_gift_yuan',
      Settings.giftValueInYuan,
      null,
      desc: 'danmaku_list_gift_yuan_desc',
      requires: () => [needsOn(Settings.showChatGifts, 'live_play_show_gifts')],
      keywords: ['礼物', '价值', '元', '人民币', '金瓜子', '钻石', '抖币', 'gift'],
    )
    ..toggle(
      'danmaku_fullscreen_super_chat',
      'super_chat_fullscreen_entry',
      Settings.showFullscreenSuperChat,
      null,
      desc: 'super_chat_fullscreen_entry_desc',
      keywords: ['醒目留言', 'SC', '全屏', 'fullscreen'],
    )
    // D07.2.
    ..toggle(
      'danmaku_membership_cards',
      'super_chat_include_membership',
      Settings.superChatIncludesMembership,
      null,
      desc: 'super_chat_include_membership_desc',
      keywords: ['醒目留言', 'SC', '上舰', '舰长', '会员', '订阅', 'membership', 'subscription'],
    )
    ..group = 'more'
    ..toggle(
      'danmaku_show',
      'show_danmaku',
      Settings.enableDanmakuDisplay,
      null,
      desc: 'settings_danmaku_show_desc',
      keywords: ['弹幕'],
    )
    ..toggle(
      'danmaku_on_video',
      'live_play_danmaku_on_video',
      Settings.hideDanmaku,
      null,
      inverted: true,
      desc: 'settings_danmaku_on_video_desc',
      keywords: ['弹幕'],
    )
    ..toggle(
      'youtube_all_chat',
      'settings_youtube_all_chat',
      Settings.youtubeShowAllChat,
      null,
      desc: 'settings_youtube_all_chat_desc',
      keywords: ['YouTube', '聊天', '弹幕'],
    )
    // ---- recording (H01.8) ----
    // The page is the recording settings (RecordSettingsPage, its own
    // route); this row only lets search find the switch new in v4, in the
    // page's group.
    ..section = SettingsSection.recording
    ..group = 'basic_config'
    ..toggle(
      'record_danmaku_gifts',
      'record_danmaku_gifts',
      Settings.recordDanmakuGifts,
      AppIcons.chatGift,
      desc: 'record_danmaku_gifts_desc',
      keywords: ['录制', '录像', '弹幕', '礼物', '醒目留言', 'SC', 'XML', 'gift'],
    );
}
