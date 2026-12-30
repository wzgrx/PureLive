import 'package:material_ui/material_ui.dart';

import '../media_icons.dart';

/// Semantic icon, unit, and desktop-copy helpers shared across Studio 6.4
/// Settings surfaces (`settings_directory`, `settings_categories`,
/// `utility_controls`, `utility_preview`). Kept isolated from monolith files.
IconData utilityOptionIcon64(
  String label, {
  bool flag = false,
  bool destructive = false,
}) {
  if (destructive ||
      label.contains('清除') ||
      label.contains('清空') ||
      label.contains('删除')) {
    return Icons.delete_outline_rounded;
  }
  if (label.contains('恢复默认') || label.contains('重置')) {
    return Icons.restart_alt_rounded;
  }
  if (label.contains('图片') || label.contains('壁纸')) {
    return Icons.image_outlined;
  }
  if (label.contains('颜色') || label.contains('配色')) {
    return Icons.palette_outlined;
  }
  if (label.contains('适配') || label.contains('自适应')) {
    return Icons.fit_screen_outlined;
  }
  if (label.contains('时长') || label.contains('时间')) {
    return Icons.schedule_rounded;
  }
  if (label.contains('滚动') || label.contains('跑马灯')) {
    return Icons.text_rotation_none_rounded;
  }
  if (label.contains('卡片')) {
    return Icons.dashboard_customize_outlined;
  }
  if (label.contains('订阅') || label.contains('sing-box') || label.contains('节点')) {
    return Icons.hub_outlined;
  }
  if (label.contains('代理')) {
    return Icons.vpn_key_outlined;
  }
  if (label.contains('测试连接') || label.contains('测速')) {
    return Icons.network_check_rounded;
  }
  if (label.contains('实时字幕') || label.contains('字幕')) {
    return Icons.subtitles_outlined;
  }
  if (label.contains('翻译')) {
    return Icons.translate_rounded;
  }
  if (label.contains('弹幕')) {
    return AstraIcons.dan;
  }
  if (label.contains('位置')) {
    return Icons.place_outlined;
  }
  if (label.contains('网速')) {
    return Icons.speed_rounded;
  }
  if (label.contains('字号') || label.contains('字体')) {
    return Icons.format_size_rounded;
  }
  if (label.contains('备份')) {
    return Icons.save_outlined;
  }
  if (label.contains('恢复') || label.contains('同步')) {
    return Icons.sync_rounded;
  }
  if (label.contains('导入')) {
    return Icons.file_upload_outlined;
  }
  if (label.contains('导出')) {
    return Icons.file_download_outlined;
  }
  return flag ? Icons.toggle_on_outlined : Icons.tune_rounded;
}

String utilitySliderValueLabel64(String kind, String name, num value) {
  final text = value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(1);
  if (kind == 'type' || name.contains('字号')) return '${text}sp';
  if (kind == 'pip' && name == '速度') return '${text}px/s';
  if (name.contains('遮罩') ||
      name.contains('不透明度') ||
      name.contains('透明度') ||
      name.contains('速度')) {
    return '$text%';
  }
  if (name.contains('行距') || name.contains('间距') || name.contains('圆角')) {
    return '${text}dp';
  }
  return text;
}

String adaptSettingHelp64(
  String key,
  String help, {
  required bool desktop,
}) {
  if (!desktop || help.isEmpty) return help;
  if (key == 'setting.playback_hud') {
    return '全屏播放时在顶栏角落查看时间和网速';
  }
  if (help.contains('在电池旁')) {
    return help.replaceAll('在电池旁', '在顶栏角落');
  }
  return help;
}

IconData moreSettingsIcon64(String routeKey, IconData fallback) =>
    switch (routeKey) {
      'proxy.hub' => Icons.vpn_lock_rounded,
      'translation.settings' => Icons.subtitles_outlined,
      'translation.pinned_settings' => Icons.translate_rounded,
      'translation.companion_host' => Icons.dns_outlined,
      'route.SettingsDanmuShield' => Icons.shield_outlined,
      'route.Multiview' => AstraIcons.grid,
      'route.RecordPage' => AstraIcons.rec,
      'route.SettingsAccount' => Icons.manage_accounts_outlined,
      'route.SettingsTags' => Icons.sell_outlined,
      'route.Iptv' => Icons.live_tv_rounded,
      'route.Backup' => Icons.save_outlined,
      'route.WebDavPage' => Icons.cloud_sync_outlined,
      'route.RemoteSync' => Icons.devices_rounded,
      'route.PlaybackRemote' => Icons.settings_remote_outlined,
      'route.ScreenMirror' => Icons.screen_share_outlined,
      'route.Logs' => Icons.article_outlined,
      'route.About' => Icons.info_outline_rounded,
      'route.VersionHistory' => Icons.history_rounded,
      _ => fallback,
    };

const pipExtraSettings64 = <
  (String id, String title, String help, IconData icon, bool initial)
>[
  (
    'setting.pip_captions',
    '小窗显示实时字幕',
    '画中画窗口同步叠加实时双语字幕',
    Icons.subtitles_outlined,
    true,
  ),
  (
    'setting.pip_danmaku_translate',
    '小窗弹幕实时翻译',
    '小窗内收到的外语弹幕按当前目标语言即时译出',
    Icons.translate_rounded,
    false,
  ),
];

List<Widget> buildPipExtraTiles64({
  required bool pipEnabled,
  required bool dedicated,
  required bool landscape,
  required Color accent,
  required Color ink,
  required Color inkMuted,
  required Color inkSubtle,
  required dynamic Function(String id, dynamic fallback) readValue,
  required void Function(String id, bool value) onChanged,
}) => [
  for (final extra in pipExtraSettings64)
    Builder(
      builder: (_) {
        final on = readValue(extra.$1, extra.$5) == true;
        return ListTile(
          key: ValueKey('category-extra-${extra.$1}'),
          dense: landscape || dedicated,
          minTileHeight: dedicated ? 64 : null,
          minVerticalPadding: dedicated ? 8 : null,
          horizontalTitleGap: dedicated ? 10 : null,
          contentPadding: EdgeInsets.symmetric(
            horizontal: landscape ? 12 : 16,
            vertical: dedicated ? 0 : 3,
          ),
          leading: Icon(
            extra.$4,
            size: 20,
            color: pipEnabled ? accent : inkSubtle,
          ),
          title: Text(
            extra.$2,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 15,
              color: pipEnabled ? ink : inkMuted,
              fontWeight: FontWeight.w500,
            ),
          ),
          subtitle: Text(
            pipEnabled ? extra.$3 : '先开启「小窗显示弹幕」',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              color: pipEnabled ? inkMuted : accent,
            ),
          ),
          trailing: Switch.adaptive(
            value: on,
            onChanged: pipEnabled ? (v) => onChanged(extra.$1, v) : null,
          ),
          onTap: pipEnabled ? () => onChanged(extra.$1, !on) : null,
        );
      },
    ),
];

List<Widget> buildCategoryMoreTiles64({
  required Map<String, String> shortcuts,
  required Map data,
  required String filter,
  required IconData fallbackIcon,
  required bool dedicated,
  required bool landscape,
  required Color accent,
  required Color ink,
  required Color inkSubtle,
  required ValueChanged<String> onOpen,
}) => [
  for (final entry in shortcuts.entries)
    if (data.containsKey(entry.key) &&
        (filter.isEmpty ||
            entry.value.toLowerCase().contains(filter) ||
            entry.key.toLowerCase().contains(filter)))
      ListTile(
        key: ValueKey('category-more-${entry.key}'),
        dense: landscape || dedicated,
        minTileHeight: dedicated ? 52 : null,
        horizontalTitleGap: dedicated ? 10 : null,
        contentPadding: EdgeInsets.symmetric(
          horizontal: landscape ? 12 : 16,
          vertical: dedicated ? 0 : 3,
        ),
        leading: Icon(
          moreSettingsIcon64(entry.key, fallbackIcon),
          size: 20,
          color: accent,
        ),
        title: Text(
          entry.value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 15,
            color: ink,
            fontWeight: FontWeight.w500,
          ),
        ),
        trailing: Icon(Icons.chevron_right_rounded, size: 18, color: inkSubtle),
        onTap: () => onOpen(entry.key),
      ),
];
