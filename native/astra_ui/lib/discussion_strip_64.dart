import 'package:flutter/widgets.dart';

/// Zone 4 owns its divider and touch insets. Tab state, badges, actions and
/// overflow remain under their original controllers.
class DiscussionStrip64 extends StatelessWidget {
  const DiscussionStrip64({
    super.key, required this.child, required this.divider,
    this.surface, this.thickness = .75, this.padding = EdgeInsets.zero,
  });
  final Widget child;
  final Color? surface;
  final Color divider;
  final double thickness;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: surface,
      border: Border(bottom: BorderSide(color: divider, width: thickness)),
    ),
    child: Padding(padding: padding, child: child),
  );
}
