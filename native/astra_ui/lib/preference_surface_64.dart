import 'package:material_ui/material_ui.dart';

class PreferenceSurface64 extends StatelessWidget {
  const PreferenceSurface64({
    super.key,
    required this.child,
    required this.surface,
    required this.border,
    this.padding = EdgeInsets.zero,
    this.radius = 16,
  });

  final Widget child;
  final Color surface;
  final Color border;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final double cornerRadius = radius < 0 ? 0 : radius;
    final BorderSide borderSide =
        border.a == 0 ? BorderSide.none : BorderSide(color: border);
    final Widget content =
        padding == EdgeInsets.zero
            ? child
            : Padding(padding: padding, child: child);

    return Material(
      type: MaterialType.canvas,
      color: surface,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      textStyle: DefaultTextStyle.of(context).style,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(cornerRadius),
        side: borderSide,
      ),
      child: content,
    );
  }
}

class PreferenceSectionLabel64 extends StatelessWidget {
  const PreferenceSectionLabel64({
    super.key,
    required this.text,
    required this.color,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 6),
  });

  final String text;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final TextStyle inherited = DefaultTextStyle.of(context).style;
    final TextStyle base = textTheme.titleSmall ?? inherited;
    final bool hasCustomInheritedFont =
        inherited.fontFamily != null &&
        inherited.fontFamily != textTheme.bodyMedium?.fontFamily;
    final TextStyle style = base.copyWith(
      color: color,
      fontWeight: FontWeight.w600,
      fontFamily:
          hasCustomInheritedFont ? inherited.fontFamily : base.fontFamily,
      fontFamilyFallback:
          hasCustomInheritedFont
              ? inherited.fontFamilyFallback
              : (base.fontFamilyFallback ?? inherited.fontFamilyFallback),
      fontFeatures: inherited.fontFeatures ?? base.fontFeatures,
      fontVariations: inherited.fontVariations ?? base.fontVariations,
    );

    return Padding(
      padding: padding,
      child: Semantics(
        header: true,
        child: Text(
          text,
          textAlign: TextAlign.start,
          softWrap: true,
          style: style,
        ),
      ),
    );
  }
}
