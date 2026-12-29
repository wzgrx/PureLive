import 'package:material_ui/material_ui.dart';

/// Color and geometry tokens for [SettingsDirectory64].
///
/// All colors are passed explicitly by the caller so PureLive 6.4 token-driven
/// screens and Material-themed hosts share one directory implementation without
/// leaking default theme colors across light, dark, or OLED surfaces.
@immutable
class SettingsDirectoryPalette64 {
  const SettingsDirectoryPalette64({
    required this.isDark,
    required this.cardSurface,
    required this.cardBorder,
    required this.divider,
    required this.accent,
    required this.selectedBackground,
    required this.selectedForeground,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    this.phoneGroupTitle,
    this.railGroupTitle,
    this.selectedIconBackground,
    this.selectedIconForeground,
    this.hoverColor,
    this.focusColor,
    this.splashColor,
    this.highlightColor,
    this.fontFamily,
    this.borderWidth = 1.0,
    this.cardRadius = 16.0,
    this.railItemRadius = 10.0,
  });

  final bool isDark;
  final Color cardSurface;
  final Color cardBorder;
  final Color divider;
  final Color accent;
  final Color selectedBackground;
  final Color selectedForeground;
  final Color ink;
  final Color inkMuted;
  final Color inkSubtle;
  final Color? phoneGroupTitle;
  final Color? railGroupTitle;
  final Color? selectedIconBackground;
  final Color? selectedIconForeground;
  final Color? hoverColor;
  final Color? focusColor;
  final Color? splashColor;
  final Color? highlightColor;
  final String? fontFamily;
  final double borderWidth;
  final double cardRadius;
  final double railItemRadius;
}

/// A single destination row inside a [SettingsDirectoryGroup64].
@immutable
class SettingsDirectoryItem64 {
  const SettingsDirectoryItem64({
    this.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle = '',
    this.value = '',
    this.iconColor,
    this.iconBackgroundColor,
    this.iconForegroundColor,
    this.selected = false,
  });

  final Key? key;
  final String title;
  final String subtitle;
  final String value;
  final IconData icon;
  final Color? iconColor;
  final Color? iconBackgroundColor;
  final Color? iconForegroundColor;
  final VoidCallback onTap;
  final bool selected;
}

/// A titled group of destination rows in [SettingsDirectory64].
@immutable
class SettingsDirectoryGroup64 {
  const SettingsDirectoryGroup64({
    required this.title,
    required this.items,
  });

  final String title;
  final List<SettingsDirectoryItem64> items;
}

/// Shared PureLive 6.4 settings directory supporting both phone grouped cards
/// and compact wide-screen navigation rails.
///
/// All groups are mounted eagerly in a [SingleChildScrollView] column so callers
/// that restore a [ScrollController] offset can reach the last category on the
/// first frame.
class SettingsDirectory64 extends StatelessWidget {
  const SettingsDirectory64({
    super.key,
    required this.groups,
    required this.palette,
    required this.rail,
    this.controller,
    this.primary,
    this.scrollKey,
    this.padding,
  });

  final List<SettingsDirectoryGroup64> groups;
  final SettingsDirectoryPalette64 palette;
  final bool rail;
  final ScrollController? controller;
  final bool? primary;
  final Key? scrollKey;
  final EdgeInsetsGeometry? padding;

  Color get _hoverColor =>
      palette.hoverColor ??
      palette.accent.withValues(alpha: palette.isDark ? 0.10 : 0.06);

  Color get _focusColor =>
      palette.focusColor ??
      palette.accent.withValues(alpha: palette.isDark ? 0.18 : 0.12);

  Color get _splashColor =>
      palette.splashColor ??
      palette.accent.withValues(alpha: palette.isDark ? 0.14 : 0.09);

  Color get _highlightColor =>
      palette.highlightColor ??
      palette.accent.withValues(alpha: palette.isDark ? 0.08 : 0.05);

  static double _contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final lighter = la > lb ? la : lb;
    final darker = la > lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static Color _ensureContrast(Color fg, Color bg, {double minRatio = 5.5}) {
    if (_contrastRatio(fg, bg) >= minRatio) return fg;
    final target = bg.computeLuminance() < 0.5 ? Colors.white : Colors.black;
    var low = 0.0;
    var high = 1.0;
    var best = target;
    for (int i = 0; i < 10; i++) {
      final mid = (low + high) / 2;
      final candidate = Color.lerp(fg, target, mid)!;
      if (_contrastRatio(candidate, bg) >= minRatio) {
        best = candidate;
        high = mid;
      } else {
        low = mid;
      }
    }
    return best;
  }

  (Color, Color) _resolveIconColors(
    SettingsDirectoryItem64 item, {
    required bool selected,
    required double lightAlpha,
  }) {
    final baseColor = item.iconColor ?? palette.accent;
    final Color badgeBg;
    if (selected && palette.selectedIconBackground != null) {
      badgeBg = palette.selectedIconBackground!;
    } else {
      badgeBg = item.iconBackgroundColor ??
          (palette.isDark
              ? baseColor.withValues(alpha: 0.24)
              : baseColor.withValues(alpha: lightAlpha));
    }

    final Color iconFg;
    if (selected && palette.selectedIconForeground != null) {
      iconFg = palette.selectedIconForeground!;
    } else if (item.iconForegroundColor != null) {
      iconFg = item.iconForegroundColor!;
    } else {
      final surfaceRef = Color.alphaBlend(badgeBg, palette.cardSurface);
      iconFg = palette.isDark
          ? _ensureContrast(baseColor, surfaceRef, minRatio: 5.5)
          : baseColor;
    }

    return (badgeBg, iconFg);
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return rail
        ? _buildRailDirectory(textScale)
        : _buildPhoneDirectory(textScale);
  }

  Widget _buildRailDirectory(double textScale) {
    final groupTitleColor = palette.railGroupTitle ?? palette.inkSubtle;
    return SingleChildScrollView(
      key: scrollKey,
      controller: controller,
      primary: primary ?? (controller == null ? null : false),
      padding: padding ?? const EdgeInsets.fromLTRB(10, 2, 10, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final group in groups)
            if (group.items.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 6, 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    group.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: groupTitleColor,
                      fontFamily: palette.fontFamily,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              for (final item in group.items) _buildRailTile(item, textScale),
            ],
        ],
      ),
    );
  }

  Widget _buildRailTile(SettingsDirectoryItem64 item, double textScale) {
    final selected = item.selected;
    final (badgeBg, iconFg) = _resolveIconColors(
      item,
      selected: selected,
      lightAlpha: 0.13,
    );
    final tileBg = selected ? palette.selectedBackground : Colors.transparent;
    final titleColor = selected ? palette.selectedForeground : palette.ink;
    final valueColor =
        selected ? palette.selectedForeground : palette.inkSubtle;
    final radius = BorderRadius.circular(palette.railItemRadius);
    final value = item.value;
    final hasValue = value.isNotEmpty;

    final titleText = Text(
      item.title,
      maxLines: textScale > 1.3 ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13.5,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        height: 1.25,
        color: titleColor,
        fontFamily: palette.fontFamily,
        decoration: TextDecoration.none,
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: tileBg,
        elevation: 0,
        shadowColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        textStyle: TextStyle(
          color: titleColor,
          fontFamily: palette.fontFamily,
          decoration: TextDecoration.none,
        ),
        child: InkWell(
          key: item.key,
          borderRadius: radius,
          onTap: item.onTap,
          hoverColor: _hoverColor,
          focusColor: _focusColor,
          splashColor: _splashColor,
          highlightColor: _highlightColor,
          child: Semantics(
            selected: selected,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Icon(item.icon, size: 15, color: iconFg),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: hasValue
                        ? LayoutBuilder(
                            builder: (context, constraints) {
                              final avail = constraints.maxWidth;
                              if (avail < 72) {
                                return titleText;
                              }
                              if (textScale > 1.35) {
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    titleText,
                                    const SizedBox(height: 1),
                                    Text(
                                      value,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: valueColor,
                                        fontFamily: palette.fontFamily,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ],
                                );
                              }
                              const gap = 6.0;
                              final maxValueWidth = ((avail - gap) * 0.38)
                                  .clamp(0.0, 76.0)
                                  .toDouble();
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(child: titleText),
                                  const SizedBox(width: gap),
                                  ConstrainedBox(
                                    constraints: BoxConstraints(
                                      maxWidth: maxValueWidth,
                                    ),
                                    child: Text(
                                      value,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.end,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: valueColor,
                                        fontFamily: palette.fontFamily,
                                        decoration: TextDecoration.none,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          )
                        : titleText,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneDirectory(double textScale) {
    final groupTitleColor = palette.phoneGroupTitle ?? palette.accent;
    final cardRadius = BorderRadius.circular(palette.cardRadius);
    final dividerThickness = palette.borderWidth.clamp(0.5, 1.5).toDouble();
    final dividerHeight = dividerThickness > 1.0 ? dividerThickness : 1.0;

    return SingleChildScrollView(
      key: scrollKey,
      controller: controller,
      primary: primary ?? (controller == null ? null : false),
      padding: padding ?? const EdgeInsets.fromLTRB(16, 2, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final group in groups)
            if (group.items.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                child: Semantics(
                  header: true,
                  child: Text(
                    group.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: groupTitleColor,
                      letterSpacing: 0.2,
                      fontFamily: palette.fontFamily,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
              Material(
                color: palette.cardSurface,
                elevation: 0,
                shadowColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: cardRadius,
                  side: BorderSide(
                    color: palette.cardBorder,
                    width: palette.borderWidth,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                textStyle: TextStyle(
                  color: palette.ink,
                  fontFamily: palette.fontFamily,
                  decoration: TextDecoration.none,
                ),
                child: Column(
                  children: [
                    for (int i = 0; i < group.items.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: dividerHeight,
                          thickness: dividerThickness,
                          indent: 62,
                          endIndent: 0,
                          color: palette.divider,
                        ),
                      _buildPhoneTile(group.items[i], textScale),
                    ],
                  ],
                ),
              ),
            ],
        ],
      ),
    );
  }

  Widget _buildPhoneTile(SettingsDirectoryItem64 item, double textScale) {
    final selected = item.selected;
    final (badgeBg, iconFg) = _resolveIconColors(
      item,
      selected: selected,
      lightAlpha: 0.12,
    );
    final value = item.value;
    final hasValue = value.isNotEmpty;
    final hasSubtitle = item.subtitle.isNotEmpty;

    final titleText = Text(
      item.title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: selected ? palette.selectedForeground : palette.ink,
        fontFamily: palette.fontFamily,
        decoration: TextDecoration.none,
      ),
    );

    return Ink(
      color: selected ? palette.selectedBackground : null,
      child: InkWell(
        key: item.key,
        onTap: item.onTap,
        hoverColor: _hoverColor,
        focusColor: _focusColor,
        splashColor: _splashColor,
        highlightColor: _highlightColor,
        child: Semantics(
          selected: selected,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(item.icon, size: 19, color: iconFg),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      titleText,
                      if (hasValue && textScale > 1.35) ...[
                        const SizedBox(height: 2),
                        Text(
                          value,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: palette.inkSubtle,
                            fontFamily: palette.fontFamily,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                      if (hasSubtitle) ...[
                        const SizedBox(height: 2),
                        Text(
                          item.subtitle,
                          maxLines: textScale > 1.3 ? 3 : 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.3,
                            color: palette.inkMuted,
                            fontFamily: palette.fontFamily,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (hasValue && textScale <= 1.35) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 96),
                    child: Text(
                      value,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: palette.inkSubtle,
                        fontFamily: palette.fontFamily,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: palette.inkSubtle,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
