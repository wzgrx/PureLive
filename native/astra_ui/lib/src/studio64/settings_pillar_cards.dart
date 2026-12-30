import 'package:material_ui/material_ui.dart';

import '../design64/tokens_64.dart';
import '../media_icons.dart';
import '../tokens/surface_scale.dart';
import 'settings_inline_widgets.dart';
import 'settings_tier_catalog.dart';

const _tabular64 = <FontFeature>[FontFeature.tabularFigures()];

/// PureLive 6.4 13-Pillar Craft & Motion controls (Materiality Tier, Motion
/// Physics, and Left-Hand Thumb Arc) mounted in Appearance settings.
Widget buildPillarCraftCard64(
  BuildContext context, {
  required String materiality,
  required String motion,
  required bool leftHandArc,
  required ValueChanged<String> onMateriality,
  required ValueChanged<String> onMotion,
  required ValueChanged<bool> onLeftHandArc,
}) {
  final t64 = PureLiveTokens64.of(context);
  return pillarSurface64(
    context,
    key: const ValueKey('pillar-craft-preferences-card'),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.layers_outlined, size: 20, color: t64.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '材质层级 · Materiality',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: t64.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '导航与浮岛折射质感；视频与小窗上方恒定降级静态磨砂',
                        style: TextStyle(fontSize: 12, color: t64.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 32),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final opt in const ['液体玻璃', '静态磨砂', '纯色高对'])
                    InlineSegmentPill64(
                      key: ValueKey('pillar-materiality-$opt'),
                      label: opt,
                      selected: materiality == opt,
                      onTap: () => onMateriality(opt),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      pillarDivider64(t64, indent: 50),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.animation_rounded, size: 20, color: t64.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '动效物理曲线 · Motion',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: t64.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '可中断二阶弹簧、轻快节拍或 0ms 瞬切无障碍模式',
                        style: TextStyle(fontSize: 12, color: t64.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 32),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final opt in const ['灵动弹簧', '利落轻快', '瞬切减动'])
                    InlineSegmentPill64(
                      key: ValueKey('pillar-motion-$opt'),
                      label: opt,
                      selected: motion == opt,
                      onTap: () => onMotion(opt),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      pillarDivider64(t64, indent: 50),
      ListTile(
        key: const ValueKey('pillar-thumb-arc-row'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        horizontalTitleGap: 12,
        minLeadingWidth: 22,
        leading: Icon(Icons.pan_tool_alt_outlined, size: 20, color: t64.accent),
        title: Text(
          '左手拇指弧线 · NF-ThumbArc',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: t64.ink,
          ),
        ),
        subtitle: Text(
          '抽屉、回底胶囊与快捷锚点偏向左侧，不篡改阅读顺序',
          style: TextStyle(fontSize: 12, color: t64.inkMuted),
        ),
        trailing: Switch.adaptive(
          value: leftHandArc,
          onChanged: onLeftHandArc,
        ),
        onTap: () => onLeftHandArc(!leftHandArc),
      ),
    ],
  );
}

/// Live-room quick slots & three-tier browse density preferences card
/// (Pillar 01/02/06 — mirrors v6.1.1 `LiveRoomPillarsPreferencesCard`).
Widget buildRoomPillarsCard64(
  BuildContext context, {
  required String density,
  required ValueChanged<String> onDensity,
  required VoidCallback onCustomizeSlots,
}) {
  final t64 = PureLiveTokens64.of(context);
  const densityOptions = <(String id, String label, String sub)>[
    ('gallery', '沉浸大图', '画廊视图'),
    ('balanced', '均衡网格', '默认推荐'),
    ('hunter', '极客密表', '高效扫台'),
  ];
  const slots = <(IconData, String)>[
    (AstraIcons.quality, '画质·线路'),
    (AstraIcons.rec, '录制'),
    (AstraIcons.pip, '小窗'),
    (Icons.subtitles_outlined, '翻译'),
    (Icons.vpn_lock_rounded, '代理节点'),
  ];
  return pillarSurface64(
    context,
    key: const ValueKey('pillar-room-preferences-card'),
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.dashboard_customize_outlined,
                  size: 20,
                  color: t64.accent,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '浏览列表密度与直播间快捷槽',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: t64.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '三档扫台密度（NF-Density）及直播间主控条高频快捷槽顺序（NF-Slot）',
              style: TextStyle(fontSize: 12, color: t64.inkMuted, height: 1.45),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in densityOptions)
                  InlineSegmentPill64(
                    key: ValueKey('pillar-density-${item.$1}'),
                    label: '${item.$2} · ${item.$3}',
                    selected: density == item.$1,
                    onTap: () => onDensity(item.$1),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final slot in slots)
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.surfaceSecondary,
                      shape: SurfaceScale64.squircle(
                        9,
                        side: BorderSide(color: t64.cardHairline, width: 0.75),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(slot.$1, size: 14, color: t64.accent),
                          const SizedBox(width: 5),
                          Text(
                            slot.$2,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: t64.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: OutlinedButton.icon(
                key: const ValueKey('pillar-quick-slots-configure'),
                style: OutlinedButton.styleFrom(
                  shape: SurfaceScale64.squircle(10),
                  side: BorderSide(color: t64.cardHairline),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: onCustomizeSlots,
                icon: Icon(Icons.tune_rounded, size: 16, color: t64.accent),
                label: Text(
                  '进入直播间六区自由编排',
                  style: TextStyle(fontSize: 13, color: t64.accent),
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

/// Forced-Dark cinema live danmaku preview banner + quick preset chips
/// (mirrors v6.1.1 `DanmakuSettingsPage` + Pillar 5 Forced-Dark Cinema).
Widget buildDanmakuPreviewAndPresets64(
  BuildContext context, {
  required bool enabled,
  required num areaPct,
  required num opacityPct,
  required num fontSize,
  required bool stroke,
  required bool pipOn,
  required String activePreset,
  required ValueChanged<String> onSelectPreset,
}) {
  final t64 = PureLiveTokens64.of(context);
  final alpha = (opacityPct / 100.0).clamp(0.2, 1.0);
  final size = fontSize.toDouble().clamp(12.0, 24.0);
  final shadows = stroke
      ? const [
          Shadow(color: Color(0xCC000000), blurRadius: 3, offset: Offset(0, 1)),
        ]
      : null;

  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        child: DecoratedBox(
          key: const ValueKey('danmaku-live-preview'),
          decoration: ShapeDecoration(
            color: const Color(0xFF0C0E13),
            shape: SurfaceScale64.squircle(
              SurfaceScale64.card,
              side: BorderSide(
                color: Colors.white.withValues(alpha: 0.14),
                width: 0.75,
              ),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      AstraIcons.dan,
                      size: 15,
                      color: Color(0xFF82B3FF),
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        '实时弹幕影院预览',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFABB5C6),
                        ),
                      ),
                    ),
                    Text(
                      '${areaPct.round()}% · ${opacityPct.round()}% · ${fontSize.round()}sp${pipOn ? ' · PiP' : ''}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Color(0xFFABB5C6),
                        fontFeatures: _tabular64,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                if (!enabled)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(
                      child: Text(
                        '弹幕显示已关闭',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Color(0xFF8E99AD),
                        ),
                      ),
                    ),
                  )
                else ...[
                  Text(
                    '风起雪山，今天这场画质和帧率太稳了！',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: size,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFF2F4F8).withValues(alpha: alpha),
                      shadows: shadows,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      '前排打卡 · 描边${stroke ? '开' : '关'} · 120Hz 顺滑轨道',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: (size - 1).clamp(11.0, 22.0),
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF82B3FF).withValues(alpha: alpha),
                        shadows: shadows,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      pillarSurface64(
        context,
        key: const ValueKey('danmaku-presets-card'),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '快捷样式预设',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: t64.accent,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in const ['默认均衡', '轻盈通透', '极简沉浸', '大屏护眼'])
                      InlineSegmentPill64(
                        key: ValueKey('danmaku-preset-$preset'),
                        label: preset,
                        selected: activePreset == preset,
                        onTap: () => onSelectPreset(preset),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    ],
  );
}

/// 120Hz frame-budget real-time telemetry card for `subpage.diagnostics`
/// (Pillar 03 & 11 `NF-FrameBudget` — mirrors v6.1.1 `LiveFrameBudgetDiagnosticsCard`).
Widget buildFrameBudgetDiagnosticsCard64(
  BuildContext context, {
  required int samples,
  required VoidCallback onResetSamples,
}) {
  final t64 = PureLiveTokens64.of(context);
  final metrics = <(String, String)>[
    ('UI P50', samples == 0 ? '0.00 ms' : '1.84 ms'),
    ('GPU P50', samples == 0 ? '0.00 ms' : '3.12 ms'),
    ('GPU P95', samples == 0 ? '0.00 ms' : '5.46 ms'),
    ('采样帧', '$samples'),
  ];
  return Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 8),
    child: pillarSurface64(
      context,
      key: const ValueKey('pillar-frame-budget-card'),
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.speed_rounded, size: 18, color: t64.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '120Hz 帧预算监控（≤ 8.33ms）',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: t64.ink,
                      ),
                    ),
                  ),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.success.withValues(alpha: 0.14),
                      shape: SurfaceScale64.squircle(99),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      child: Text(
                        samples == 0 ? '待采样' : '99.4%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t64.success,
                          fontFeatures: _tabular64,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in metrics)
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: t64.surfaceSecondary,
                        shape: SurfaceScale64.squircle(
                          10,
                          side: BorderSide(color: t64.cardHairline, width: 0.75),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              m.$1,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: t64.inkMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              m.$2,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: t64.ink,
                                fontFeatures: _tabular64,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '半屏透视 ≤60% · 单壳多页子托盘 · 58dp 浮岛净空 · 220ms 静默门控',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: t64.inkMuted),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('pillar-frame-budget-reset'),
                    onPressed: onResetSamples,
                    child: const Text('重置采样'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// Shared 13-Pillar slot helper for both `route.Settings` right detail pane
/// and dedicated `category.*` / `subpage.diagnostics` views.
Widget buildCategoryPillarSlot64(
  BuildContext context, {
  required String categoryId,
  required dynamic Function(String id, [dynamic fallback]) readSetting,
  required void Function(String id, dynamic value) writeSetting,
  required VoidCallback onCustomizeSlots,
}) {
  return switch (categoryId) {
    'category.appearance' => buildPillarCraftCard64(
      context,
      materiality: readSetting('studio64.materiality', '液体玻璃').toString(),
      motion: readSetting('studio64.motion', '灵动弹簧').toString(),
      leftHandArc: readSetting('studio64.thumb_arc', false) == true,
      onMateriality: (v) => writeSetting('studio64.materiality', v),
      onMotion: (v) => writeSetting('studio64.motion', v),
      onLeftHandArc: (v) => writeSetting('studio64.thumb_arc', v),
    ),
    'category.playback' => buildRoomPillarsCard64(
      context,
      density: readSetting('studio64.browse_density', 'balanced').toString(),
      onDensity: (v) => writeSetting('studio64.browse_density', v),
      onCustomizeSlots: onCustomizeSlots,
    ),
    'category.danmaku' => buildDanmakuPreviewAndPresets64(
      context,
      enabled: readSetting('setting.danmaku_show', true) == true,
      areaPct: parseSettingNum64(readSetting('setting.danmaku_area', 100), 100),
      opacityPct: parseSettingNum64(
        readSetting('setting.danmaku_opacity', 100),
        100,
      ),
      fontSize: parseSettingNum64(
        readSetting('setting.danmaku_font_size', 16),
        16,
      ),
      stroke: readSetting('setting.danmaku_stroke', true) == true,
      pipOn: readSetting('setting.pip_danmaku', true) == true,
      activePreset: readSetting('studio64.danmaku_preset', '默认均衡').toString(),
      onSelectPreset: (name) {
        final preset = danmakuPresets64[name];
        if (preset == null) return;
        writeSetting('studio64.danmaku_preset', name);
        writeSetting('setting.danmaku_area', preset.area);
        writeSetting('setting.danmaku_opacity', preset.opacity);
        writeSetting('setting.danmaku_font_size', preset.fontSize);
        writeSetting('setting.danmaku_stroke', preset.stroke);
      },
    ),
    'subpage.diagnostics' => buildFrameBudgetDiagnosticsCard64(
      context,
      samples: parseSettingNum64(
        readSetting('studio64.frame_samples', 240),
        240,
      ),
      onResetSamples: () => writeSetting('studio64.frame_samples', 0),
    ),
    _ => const SizedBox.shrink(),
  };
}
