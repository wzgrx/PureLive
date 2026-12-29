import 'package:material_ui/material_ui.dart';

class MediaChoices64 extends StatelessWidget {
  const MediaChoices64({
    super.key,
    this.direction = Axis.horizontal,
    this.alignment = WrapAlignment.start,
    this.spacing = 0.0,
    this.runAlignment = WrapAlignment.start,
    this.runSpacing = 0.0,
    this.crossAxisAlignment = WrapCrossAlignment.start,
    this.textDirection,
    this.verticalDirection = VerticalDirection.down,
    this.clipBehavior = Clip.none,
    this.children = const <Widget>[],
  });

  final Axis direction;
  final WrapAlignment alignment;
  final double spacing;
  final WrapAlignment runAlignment;
  final double runSpacing;
  final WrapCrossAlignment crossAxisAlignment;
  final TextDirection? textDirection;
  final VerticalDirection verticalDirection;
  final Clip clipBehavior;
  final List<Widget> children;

  static const double _compactLimit = 6.0;

  double _tighten(
    double value, {
    required bool isRun,
    required double? width,
    required bool largeText,
  }) {
    if (value <= _compactLimit) return value;
    if (width != null && width < 400.0) {
      final double factor = isRun ? (largeText ? 0.65 : 0.5) : 0.45;
      final double cap = isRun ? (largeText ? 12.0 : 10.0) : 8.0;
      final double scaled = _compactLimit + (value - _compactLimit) * factor;
      return scaled > cap ? cap : scaled;
    }
    if (width != null && width < 600.0) {
      final double factor =
          isRun ? (largeText ? 0.8 : 0.7) : (largeText ? 0.55 : 0.65);
      final double cap = isRun ? 12.0 : 10.0;
      final double scaled = _compactLimit + (value - _compactLimit) * factor;
      return scaled > cap ? cap : scaled;
    }
    if (largeText && !isRun && value > 8.0) {
      final double scaled = 8.0 + (value - 8.0) * 0.75;
      return scaled > 12.0 ? 12.0 : scaled;
    }
    return value;
  }

  @override
  Widget build(BuildContext context) {
    final Size? size = MediaQuery.maybeSizeOf(context);
    final double? width = size?.width;
    final bool landscape = size != null && size.width > size.height;
    final TextScaler? scaler = MediaQuery.maybeTextScalerOf(context);
    final bool largeText =
        scaler != null && (scaler.scale(14.0) / 14.0) >= 1.15;

    final WrapCrossAlignment effectiveCrossAxis =
        direction == Axis.horizontal &&
                crossAxisAlignment == WrapCrossAlignment.start &&
                (landscape || largeText)
            ? WrapCrossAlignment.center
            : crossAxisAlignment;

    final Widget wrap = Wrap(
      direction: direction,
      alignment: alignment,
      spacing: _tighten(spacing, isRun: false, width: width, largeText: largeText),
      runAlignment: runAlignment,
      runSpacing: _tighten(runSpacing, isRun: true, width: width, largeText: largeText),
      crossAxisAlignment: effectiveCrossAxis,
      textDirection: textDirection,
      verticalDirection: verticalDirection,
      clipBehavior: clipBehavior,
      children: children,
    );

    if (!largeText) return wrap;
    final DefaultTextStyle base = DefaultTextStyle.of(context);
    return DefaultTextStyle(
      style: base.style,
      textAlign: base.textAlign,
      softWrap: true,
      overflow: base.overflow == TextOverflow.ellipsis
          ? TextOverflow.clip
          : base.overflow,
      maxLines: null,
      textWidthBasis: TextWidthBasis.longestLine,
      textHeightBehavior: base.textHeightBehavior,
      child: wrap,
    );
  }
}
