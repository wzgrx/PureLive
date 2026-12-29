import 'package:material_ui/material_ui.dart';

class StreamPill64 extends StatelessWidget {
  const StreamPill64({
    super.key,
    required this.label,
    required this.arrow,
    required this.accent,
    this.active = false,
    this.gap = 3,
    this.inset = 8,
    this.height,
    this.vertical = 0,
  });

  final String label;
  final Widget arrow;
  final Color accent;
  final bool active;
  final double gap, inset, vertical;
  final double? height;

  static const _radius = BorderRadius.all(Radius.circular(16));
  static const _style = TextStyle(
    color: Colors.white,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
    height: 1.15,
  );

  @override
  Widget build(BuildContext context) {
    final bg = active ? accent : Colors.black.withValues(alpha: 0.42);
    final edge = active ? accent : Colors.white.withValues(alpha: 0.18);
    final safeInset = inset < 0 ? 0.0 : inset;
    final safeVert = vertical < 0 ? 0.0 : vertical;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final finite = maxW.isFinite;
        final padH = finite && maxW < safeInset * 4 ? maxW * 0.2 : safeInset;
        final padV = height != null && safeVert * 2 >= height! ? height! * 0.2 : safeVert;
        final innerW = finite ? (maxW - padH * 2).clamp(0.0, maxW) : maxW;
        final showLabel = label.isNotEmpty && (!finite || innerW >= 20);
        final showArrow = !showLabel || !finite || innerW >= 44;
        final child = showLabel
            ? Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: _style,
                    ),
                  ),
                  if (showArrow && gap > 0) SizedBox(width: gap),
                  if (showArrow) arrow,
                ],
              )
            : FittedBox(fit: BoxFit.scaleDown, child: arrow);
        return Container(
          height: height,
          padding: EdgeInsets.symmetric(horizontal: padH, vertical: padV),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: _radius,
            border: Border.all(color: edge, width: 0.8),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        );
      },
    );
  }
}

class RoomIdentity64 extends StatelessWidget {
  const RoomIdentity64({super.key, this.avatar, required this.details, this.gap = 8});

  final Widget? avatar;
  final Widget details;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final maxW = constraints.maxWidth;
      final finite = maxW.isFinite;
      final showAvatar = avatar != null && (!finite || maxW >= 72);
      final spacing = gap <= 0 ? 0.0 : (finite && maxW < 100 && gap > 4 ? 4.0 : gap);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showAvatar) ...[avatar!, if (spacing > 0) SizedBox(width: spacing)],
          Flexible(child: details),
        ],
      );
    },
  );
}
