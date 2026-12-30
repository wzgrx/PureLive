import 'package:material_ui/material_ui.dart';

import '../media_icons.dart';

class TopLevelSettingDirect64 {
  const TopLevelSettingDirect64({
    required this.groupIndex,
    required this.afterCategoryIndex,
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.targetRoute,
    required this.badge,
  });

  final int groupIndex;
  /// Original category index, or -1 for the start of the group.
  final int afterCategoryIndex;
  final String id, title, subtitle;
  final IconData icon;
  final String targetRoute, badge;
}

const topLevelDirectSettings64 = [
  TopLevelSettingDirect64(
    groupIndex: 1,
    afterCategoryIndex: 3,
    id: 'liveTranslation',
    title: '实时字幕与翻译',
    subtitle: '双语字幕、Cat 1–4 离线引擎、伴侣主机与 BYOK',
    icon: Icons.subtitles_outlined,
    targetRoute: 'translation.settings',
    badge: 'Cat 1–4',
  ),
  TopLevelSettingDirect64(
    groupIndex: 3,
    afterCategoryIndex: -1,
    id: 'proxyVpn',
    title: '代理与 VPN',
    subtitle: '内置 sing-box 环回订阅、测速与按平台分流',
    icon: Icons.vpn_lock_rounded,
    targetRoute: 'proxy.hub',
    badge: 'sing-box',
  ),
];

const _advancedAppearance = {
  'setting.liquid_glass', 'setting.liquid_glass_frost',
  'setting.custom_background', 'setting.loading_style',
  'setting.font_sizes', 'setting.cross_spacing', 'setting.main_spacing',
};

const _basicDanmaku = {
  'setting.danmaku_show', 'setting.danmaku_on_video',
  'search.video_danmaku_font', 'search.video_block_list',
  'search.local_interaction_entry', 'setting.danmaku_area',
  'setting.danmaku_opacity', 'setting.danmaku_speed',
  'setting.danmaku_font_size', 'setting.danmaku_font_weight',
  'setting.danmaku_stroke', 'setting.danmaku_list_style',
  'setting.danmaku_show_gifts', 'setting.pip_danmaku', 'setting.pip_auto_scale',
};

const _basicPlayback = {
  'setting.prefer_resolution', 'setting.prefer_resolution_cellular',
  'setting.show_cellular_warning', 'setting.preferred_codec',
  'setting.hardware_decoding', 'setting.video_fit',
  'setting.global_mute', 'setting.volume_boost',
  'setting.fullscreen_default', 'setting.screen_keep_on',
  'setting.playback_hud', 'setting.system_pip', 'setting.background_guide',
  'setting.pause_on_pip_close', 'setting.portrait_detect',
  'setting.live_play_pickers_in_video', 'setting.live_play_desktop_split_pickers',
};

const _basicGeneral = {
  'setting.refresh_rate', 'setting.match_video_frame_rate',
  'setting.startup', 'setting.remember_window_geometry',
  'setting.close_window', 'setting.new_window', 'setting.auto_exit',
  'setting.clipboard_rooms', 'setting.app_proxy', 'setting.player_proxy',
  'setting.cache_size', 'setting.local_watch_journal', 'setting.diagnostics_entry',
};

bool isAdvancedSetting64(String categoryId, String settingId) =>
    switch (categoryId) {
      'category.appearance' => _advancedAppearance.contains(settingId),
      'category.danmaku' => !_basicDanmaku.contains(settingId),
      'category.playback' => !_basicPlayback.contains(settingId),
      'category.general' => !_basicGeneral.contains(settingId),
      _ => false,
    };

const Map<String, ({int area, int opacity, int fontSize, bool stroke})>
danmakuPresets64 = {
  '默认均衡': (area: 100, opacity: 100, fontSize: 16, stroke: true),
  '轻盈通透': (area: 50, opacity: 75, fontSize: 15, stroke: true),
  '极简沉浸': (area: 25, opacity: 60, fontSize: 14, stroke: false),
  '大屏护眼': (area: 75, opacity: 90, fontSize: 20, stroke: true),
};

enum TvSettingKind64 { toggle, choice, link }

class TvSettingRowSpec64 {
  const TvSettingRowSpec64.toggle(this.id, this.title, this.icon,
      this.initialBool, this.subtitle)
      : kind = TvSettingKind64.toggle, initialValue = '', choices = const [],
        route = null, swatchColor = null;

  const TvSettingRowSpec64.choice(this.id, this.title, this.icon,
      this.initialValue, this.choices, {this.subtitle = '', this.swatchColor})
      : kind = TvSettingKind64.choice, initialBool = false, route = null;

  const TvSettingRowSpec64.link(this.id, this.title, this.icon, this.route,
      {this.subtitle = '', this.initialValue = ''})
      : kind = TvSettingKind64.link, initialBool = false, choices = const [],
        swatchColor = null;

  final String id, title, subtitle;
  final IconData icon;
  final TvSettingKind64 kind;
  final bool initialBool;
  final String initialValue;
  final List<String> choices;
  final String? route;
  final Color? swatchColor;
}

class TvSettingGroupSpec64 {
  const TvSettingGroupSpec64(this.title, this.rows);

  final String title;
  final List<TvSettingRowSpec64> rows;
}

const Map<String, List<TvSettingGroupSpec64>> tvDirectSettings64 = {
  'appearance': [
    TvSettingGroupSpec64('电视', [
      .choice('uiMode', '界面模式', Icons.live_tv_rounded, '自动',
          ['自动', '电视模式', '手机/桌面']),
      .toggle('focusZoom', '焦点放大', Icons.zoom_in_rounded, true,
          '获得焦点的卡片与按钮温和放大；低配盒子可关掉只留白框'),
      .toggle('navExpanded', '导航栏始终展开', Icons.menu_rounded, false,
          '关闭时导航栏只显示图标，焦点移进去时展开'),
      .link('wallpaper', '背景与壁纸', Icons.wallpaper, 'ui.tv.wallpaper',
          subtitle: '电视界面后面的颜色、图片或动态背景'),
    ]),
    TvSettingGroupSpec64('主题与质感', [
      .choice('themeColor', '主题颜色', Icons.palette_outlined, '海蓝',
          ['海蓝', '靛青', '翡翠', '琥珀'], swatchColor: Color(0xFF2B6CE6),
          subtitle: '切换软件的全局强调色'),
      .choice('language', '切换语言', Icons.language, '简体中文',
          ['简体中文', '繁體中文', 'English', '日本語'], subtitle: '切换软件的显示语言'),
      .choice('motion', '动效节奏', Icons.speed, '利落轻快',
          ['灵动弹簧', '利落轻快', '瞬切减动'], subtitle: '统一遥控器焦点与面板切换物理曲线'),
    ]),
  ],
  'navigation': [
    TvSettingGroupSpec64('导航与平台', [
      .link('menu', '导航显示', Icons.menu_rounded, 'ui.tv.menu-settings',
          subtitle: '调整左侧主导航栏顺序与显示项'),
      .link('platforms', '平台显示与排序', AstraIcons.grid, 'tv.route.SettingsHotAreas',
          subtitle: '遥控器上下排布 35 平台顺序'),
      .link('iptv', 'IPTV 设置', Icons.live_tv_rounded, 'tv.shell.Iptv',
          subtitle: '频道列表、EPG 节目单与组播源'),
      .link('tags', '标签管理', Icons.label_outline, 'tv.shell.SettingsTags',
          subtitle: '管理关注房间分组标签'),
    ]),
  ],
  'playback': [
    TvSettingGroupSpec64('播放与解码', [
      .choice('resolution', '首选画质', AstraIcons.quality, '原画',
          ['原画', '蓝光 1080P', '超清', '流畅']),
      .toggle('hardwareDecode', '硬件解码优先', Icons.memory, true,
          '优先启用 Android Media3 硬解与 SurfaceView 直通'),
      .toggle('overscan', '5% 过扫描安全边距', AstraIcons.fit, true,
          '适配电视边缘裁切，保证所有控件完整可见'),
      .link('playback', '播放偏好', AstraIcons.play, 'ui.tv.playback',
          subtitle: '画面比例、自动全屏与音频增益'),
      .link('recording', '录制设置', AstraIcons.rec, 'tv.shell.RecordSettings',
          subtitle: '独立录制画质、弹幕保存与目录上限'),
    ]),
  ],
  'danmaku': [
    TvSettingGroupSpec64('大屏弹幕', [
      .toggle('danmakuShow', '显示飞行弹幕', AstraIcons.dan, true,
          '10ft 远场高对比描边，防遮挡底部字幕'),
      .choice('danmakuArea', '显示区域', AstraIcons.area, '50%',
          ['25%', '50%', '75%', '100%']),
      .choice('danmakuOpacity', '透明度', Icons.opacity, '80%',
          ['100%', '80%', '60%', '40%']),
      .link('shield', '屏蔽规则', Icons.block, 'ui.tv.room-shield',
          subtitle: '关键词与用户屏蔽列表'),
      .link('interaction', '本地互动', AstraIcons.discussion, 'tv.shell.LocalInteraction',
          subtitle: '仅本机可见的昵称与本地消息样式'),
    ]),
  ],
  'translation': [
    TvSettingGroupSpec64('实时双语字幕', [
      .toggle('captions', '启用电视实时字幕', AstraIcons.captions, true,
          '仅显示稳定定稿，避免远场文字抖动'),
      .toggle('flipCaptions', '双语上下翻转', Icons.swap_vert, false,
          '默认译文在上、原文在下'),
      .link('captionFocus', '电视实时字幕焦点设置', AstraIcons.tune, 'tv.issue362_caption_focus',
          subtitle: '#362 两段式确定键与遥控器焦点配置'),
      .link('companion', '局域网翻译主机 (18765)', Icons.computer, 'translation.companion_host',
          subtitle: '连接桌面 Companion 主机卸载 Cat 1–4 推理'),
      .link('models', '离线模型与双语样式', Icons.translate, 'translation.settings',
          subtitle: 'Cat 1–4 引擎与字号描边配置'),
    ]),
  ],
  'proxy': [
    TvSettingGroupSpec64('内置 sing-box 环回代理', [
      .toggle('proxyCore', '启用内置环回核心', Icons.vpn_lock_rounded, true,
          '127.0.0.1 应用内分流，零系统 VPN 冲突'),
      .toggle('proxyOverseas', '16 海外平台自动走代理', Icons.language, true,
          '18 个国内平台与 IPTV 保持直连'),
      .link('subscriptions', '代理订阅与分流 (sing-box)', AstraIcons.line, 'proxy.tv',
          subtitle: '遥控器切换订阅、规则与扫码导入'),
      .link('nodes', '节点延迟测速', Icons.speed, 'proxy.nodes',
          subtitle: '三阶段流媒体连通与吞吐测速'),
    ]),
  ],
  'accounts': [
    TvSettingGroupSpec64('账号与多端协同', [
      .link('accounts', '平台账号', Icons.person_outline_rounded, 'tv.shell.SettingsAccount',
          initialValue: '已登录 0/9', subtitle: '通过扫码或手机辅助完成各站登录'),
      .link('webdav', 'WebDAV 云端备份', Icons.cloud_outlined, 'tv.shell.WebDavPage',
          subtitle: '仅同步布局与关注，隔离 7 类敏感密钥'),
      .link('sync', '局域网设备同步', Icons.sync, 'tv.shell.RemoteSync',
          subtitle: '同一网络扫码互传配置'),
      .link('remote', '播放遥控', AstraIcons.cast, 'tv.shell.PlaybackRemote',
          subtitle: '用手机选房并推送到电视播放'),
      .link('backup', '备份与恢复', Icons.restore, 'tv.shell.Backup',
          subtitle: '本地备份预览与合并恢复'),
    ]),
  ],
  'general': [
    TvSettingGroupSpec64('系统与更新', [
      .toggle('autoUpdate', '启动时检查更新', AstraIcons.refresh, true,
          '支持 GitHub / CDN 多镜像自动降级'),
      .link('logs', '日志管理', Icons.list, 'tv.shell.Logs',
          subtitle: '按级别筛选本机诊断日志'),
      .link('update', '检查更新', Icons.system_update, 'tv.shell.VersionPage',
          initialValue: 'v6.4', subtitle: '当前版本 PureLive 6.4'),
      .link('history', '版本历史', Icons.history, 'tv.shell.VersionHistory'),
      .link('about', '关于', Icons.info_outline_rounded, 'tv.shell.About'),
    ]),
  ],
};
