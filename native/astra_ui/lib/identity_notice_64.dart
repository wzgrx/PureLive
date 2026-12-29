import 'package:material_ui/material_ui.dart';

class IdentityNotice64 extends StatelessWidget {
  const IdentityNotice64({
    super.key,
    required this.child,
    required this.accent,
    required this.surface,
    this.danger = false,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final Color accent;
  final Color surface;
  final bool danger;
  final EdgeInsetsGeometry padding;

  static const BorderRadius _radius = BorderRadius.all(Radius.circular(16));
  static const TextHeightBehavior _cjkHeightBehavior = TextHeightBehavior(
    leadingDistribution: TextLeadingDistribution.even,
  );

  static Color _tint(Color color, double alpha) =>
      color.withValues(alpha: (color.a * alpha).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color tone = danger ? scheme.error : accent;
    final double lum =
        (surface.a < 0.15 ? scheme.surface : surface).computeLuminance();
    final bool isDark =
        lum < 0.25 || (lum < 0.35 && theme.brightness == Brightness.dark);
    final bool isOled = isDark && lum < 0.015;

    final (double startA, double endA, double borderA) = danger
        ? (isOled ? (0.14, 0.065, 0.62) : (isDark ? (0.12, 0.055, 0.52) : (0.08, 0.03, 0.42)))
        : (isOled ? (0.09, 0.035, 0.38) : (isDark ? (0.075, 0.025, 0.30) : (0.05, 0.015, 0.22)));
    final double baseA = isOled ? 0.15 : (isDark ? 0.10 : 0.07);

    final Color washStart = Color.alphaBlend(_tint(tone, startA), surface);
    final Color washEnd = Color.alphaBlend(_tint(tone, endA), surface);
    final Color borderColor = Color.alphaBlend(
      _tint(tone, borderA),
      Color.alphaBlend(scheme.onSurface.withValues(alpha: baseA), surface),
    );

    final DefaultTextStyle baseText = DefaultTextStyle.of(context);
    final TextStyle resolvedStyle = baseText.style.copyWith(
      color: baseText.style.color ?? scheme.onSurface,
      height: baseText.style.height ?? 1.45,
      leadingDistribution:
          baseText.style.leadingDistribution ?? TextLeadingDistribution.even,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: _radius,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[washStart, washEnd],
        ),
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: _radius,
          border: Border.all(
            color: borderColor,
            width: danger ? 1.2 : 1.0,
            strokeAlign: BorderSide.strokeAlignInside,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: _radius,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: padding,
            child: DefaultTextStyle(
              style: resolvedStyle,
              textAlign: baseText.textAlign,
              softWrap: true,
              overflow: TextOverflow.visible,
              textWidthBasis: TextWidthBasis.parent,
              textHeightBehavior:
                  baseText.textHeightBehavior ?? _cjkHeightBehavior,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
