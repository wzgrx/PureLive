import 'package:material_ui/material_ui.dart';

import '../design64/tokens_64.dart';
import '../tokens/surface_scale.dart';
import 'settings_tier_catalog.dart';

export 'settings_pillar_cards.dart';

/// PureLive 6.4 Settings inline editors, top-level direct rows, and
/// progressive disclosure widgets (aligned with v6.1.1 `origin/master`).

const _tabular64 = <FontFeature>[FontFeature.tabularFigures()];

int parseSettingNum64(dynamic raw, int fallback) {
  if (raw is num) return raw.round();
  if (raw is String) {
    final m = RegExp(r'\d+').firstMatch(raw);
    if (m != null) return int.tryParse(m.group(0)!) ?? fallback;
  }
  return fallback;
}

/// Top-level v6.1.1 direct entry row (`实时字幕与翻译` / `代理与 VPN`) rendered
/// identically on Mobile 4x14 overview cards and Desktop 248px compact rail.
Widget buildTopLevelDirectRow64(
  BuildContext context,
  TopLevelSettingDirect64 item, {
  required String keyPrefix,
  required bool rail,
  required bool compact,
  required double railRowHeight,
  required bool desktop,
  required bool showBadge,
  required VoidCallback onTap,
}) {
  final t64 = PureLiveTokens64.of(context);
  if (rail) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: ListTile(
        key: ValueKey('$keyPrefix-${item.id}'),
        dense: true,
        minTileHeight: railRowHeight,
        visualDensity: desktop
            ? const VisualDensity(vertical: -3.0)
            : VisualDensity.compact,
        minLeadingWidth: 20,
        horizontalTitleGap: 10,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        shape: SurfaceScale64.squircle(10),
        leading: Icon(item.icon, size: 18, color: t64.inkMuted),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
            color: t64.ink,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
  return ListTile(
    key: ValueKey('$keyPrefix-${item.id}'),
    dense: compact,
    horizontalTitleGap: 14,
    minLeadingWidth: 22,
    contentPadding: EdgeInsets.symmetric(
      horizontal: compact ? 12 : 16,
      vertical: compact ? 1 : 3,
    ),
    leading: Icon(item.icon, size: 20, color: t64.accent),
    title: Text(
      item.title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: t64.ink,
      ),
    ),
    subtitle: Text(
      item.subtitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: t64.inkMuted, height: 1.4),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showBadge)
          Padding(
            padding: const EdgeInsets.only(right: 5),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: t64.accentSoft,
                shape: SurfaceScale64.squircle(
                  8,
                  side: BorderSide(
                    color: t64.accent.withValues(alpha: t64.isDark ? 0.28 : 0.18),
                    width: 0.75,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                child: Text(
                  item.badge,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: t64.onAccentSoft,
                    fontFeatures: _tabular64,
                  ),
                ),
              ),
            ),
          ),
        Icon(Icons.chevron_right_rounded, size: 18, color: t64.inkSubtle),
      ],
    ),
    onTap: onTap,
  );
}

/// Inline segmented ThemeMode row matching v6.1.1 `desktop-settings.jpg`
/// (`[✓ 跟随系统] [深色模式] [浅色模式]`) with zero extra page jump.
Widget buildInlineThemeModeRow64(
  BuildContext context, {
  required Key? tileKey,
  required String value,
  required ValueChanged<String> onChanged,
  bool compact = false,
}) {
  final t64 = PureLiveTokens64.of(context);
  const options = <String>['跟随系统', '深色', '浅色'];
  const labels = <String, String>{
    '跟随系统': '跟随系统',
    '深色': '深色模式',
    '浅色': '浅色模式',
  };
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        key: tileKey,
        dense: compact,
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
        horizontalTitleGap: 12,
        minLeadingWidth: 22,
        leading: Icon(Icons.brightness_6_outlined, size: 20, color: t64.accent),
        title: Text(
          '主题模式',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: t64.ink,
          ),
        ),
        subtitle: Text(
          '切换系统 / 浅色 / 深色外观，切极性零灰帧瞬切',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: t64.inkMuted, height: 1.4),
        ),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(50, 0, 16, 12),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final opt in options)
              InlineSegmentPill64(
                key: ValueKey('inline-theme-mode-$opt'),
                label: labels[opt]!,
                selected: value == opt,
                showCheck: true,
                onTap: () => onChanged(opt),
              ),
          ],
        ),
      ),
    ],
  );
}

/// Inline TextScale slider row matching v6.1.1 `desktop-settings.jpg`:
/// tabular value pill (`100%`) at end + stepped inline Slider below.
Widget buildInlineTextScaleRow64(
  BuildContext context, {
  required Key? tileKey,
  required num value,
  required ValueChanged<int> onChanged,
  bool compact = false,
}) {
  final t64 = PureLiveTokens64.of(context);
  final clamped = value.round().clamp(80, 160);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        key: tileKey,
        dense: compact,
        contentPadding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        horizontalTitleGap: 12,
        minLeadingWidth: 22,
        leading: Icon(Icons.format_size_rounded, size: 20, color: t64.accent),
        title: Text(
          '文字大小',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: t64.ink,
          ),
        ),
        subtitle: Text(
          '在系统字体大小的基础上放大或缩小，弹幕字号单独设置',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: t64.inkMuted, height: 1.4),
        ),
        trailing: DecoratedBox(
          decoration: ShapeDecoration(
            color: t64.accentSoft,
            shape: SurfaceScale64.squircle(8),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            child: Text(
              '$clamped%',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: t64.onAccentSoft,
                fontFeatures: _tabular64,
              ),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(44, 0, 16, 8),
        child: Slider(
          key: const ValueKey('inline-text-scale-slider'),
          value: clamped.toDouble(),
          min: 80,
          max: 160,
          divisions: 8,
          onChanged: (v) => onChanged((v / 10).round() * 10),
        ),
      ),
    ],
  );
}

/// Progressive disclosure container for Advanced settings tiers
/// (mirrors v6.1.1 `SettingsDisclosureGroup`).
class SettingsDisclosure64 extends StatelessWidget {
  const SettingsDisclosure64({
    super.key,
    required this.toggleKey,
    required this.count,
    required this.expanded,
    required this.onToggle,
    required this.children,
  });

  final Key toggleKey;
  final int count;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        pillarSurface64(
          context,
          children: [
            ListTile(
              key: toggleKey,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 2,
              ),
              horizontalTitleGap: 12,
              minLeadingWidth: 22,
              leading: Icon(Icons.tune_rounded, size: 20, color: t64.accent),
              title: Text(
                expanded ? '收起高级设置' : '展开高级设置（$count 项）',
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: t64.ink,
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.surfaceSecondary,
                      shape: SurfaceScale64.squircle(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      child: Text(
                        '高级',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: t64.inkMuted,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: t64.inkMuted,
                  ),
                ],
              ),
              onTap: onToggle,
            ),
          ],
        ),
        if (expanded) ...children,
      ],
    );
  }
}

class InlineSegmentPill64 extends StatelessWidget {
  const InlineSegmentPill64({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.showCheck = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool showCheck;

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    return Material(
      color: selected ? t64.accentSoft : t64.surfaceSecondary,
      shape: SurfaceScale64.squircle(
        10,
        side: BorderSide(
          color: selected
              ? t64.accent.withValues(alpha: t64.isDark ? 0.55 : 0.40)
              : t64.cardHairline,
          width: selected ? 1.1 : 0.75,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showCheck && selected) ...[
                Icon(Icons.check_rounded, size: 15, color: t64.onAccentSoft),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? t64.onAccentSoft : t64.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget pillarSurface64(
  BuildContext context, {
  Key? key,
  required List<Widget> children,
}) {
  final t64 = PureLiveTokens64.of(context);
  return Material(
    key: key,
    color: t64.surface,
    clipBehavior: Clip.antiAlias,
    shape: SurfaceScale64.squircle(
      SurfaceScale64.card,
      side: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
    ),
    surfaceTintColor: Colors.transparent,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

Widget pillarDivider64(PureLiveTokens64 t64, {double indent = 16}) => Divider(
  height: 0.75,
  thickness: 0.75,
  indent: indent,
  endIndent: 16,
  color: t64.hairline.withValues(alpha: t64.isDark ? 0.85 : 0.72),
);
