import 'package:material_ui/material_ui.dart';

class ChatOptions64 extends StatelessWidget {
  const ChatOptions64({
    super.key,
    required this.children,
    this.spacing = 8,
    this.runSpacing = 6,
    this.alignment = WrapAlignment.start,
    this.crossAxisAlignment = WrapCrossAlignment.center,
  });

  final List<Widget> children;
  final double spacing;
  final double runSpacing;
  final WrapAlignment alignment;
  final WrapCrossAlignment crossAxisAlignment;

  static const double _compactWidth = 400;
  static const double _narrowWidth = 340;
  static const double _largeTextThreshold = 1.2;
  static const double _extraLargeTextThreshold = 1.45;
  static const double _referenceFontSize = 14;

  double _resolveSpacing(double viewportWidth, double textScale) {
    if (spacing <= 0) {
      return 0;
    }
    double scale = 1;
    if (viewportWidth > 0 && viewportWidth < _narrowWidth) {
      scale = 0.72;
    } else if (viewportWidth > 0 && viewportWidth < _compactWidth) {
      scale = 0.85;
    }
    if (textScale >= _extraLargeTextThreshold && scale < 0.85) {
      scale = 0.85;
    }
    final double scaled = spacing * scale;
    final double floor = spacing < 4 ? spacing : 4;
    return scaled < floor ? floor : scaled;
  }

  double _resolveRunSpacing(double viewportWidth, double textScale) {
    if (runSpacing <= 0) {
      return 0;
    }
    double resolved = runSpacing;
    if (viewportWidth > 0 && viewportWidth < _narrowWidth) {
      resolved = runSpacing * 0.8;
    } else if (viewportWidth > 0 && viewportWidth < _compactWidth) {
      resolved = runSpacing * 0.9;
    }
    if (textScale >= _largeTextThreshold) {
      final double extra = (textScale - 1) * 6;
      final double cappedExtra = extra > 6 ? 6 : extra;
      final double base = resolved < runSpacing ? runSpacing : resolved;
      resolved = base + cappedExtra;
    }
    final double floor = runSpacing < 4 ? runSpacing : 4;
    return resolved < floor ? floor : resolved;
  }

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) {
      return const SizedBox.shrink();
    }

    final double viewportWidth = MediaQuery.maybeSizeOf(context)?.width ?? 0;
    final TextScaler textScaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    final double textScale =
        textScaler.scale(_referenceFontSize) / _referenceFontSize;
    final TextDirection textDirection =
        Directionality.maybeOf(context) ?? TextDirection.ltr;

    return FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: Wrap(
        direction: Axis.horizontal,
        alignment: alignment,
        spacing: _resolveSpacing(viewportWidth, textScale),
        runAlignment: WrapAlignment.start,
        runSpacing: _resolveRunSpacing(viewportWidth, textScale),
        crossAxisAlignment: crossAxisAlignment,
        textDirection: textDirection,
        verticalDirection: VerticalDirection.down,
        clipBehavior: Clip.none,
        children: children,
      ),
    );
  }
}
