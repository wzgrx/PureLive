import 'dart:math' as math;

import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_island_host.dart';
import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Option item displayed by [showLiveAnchoredPopover].
@immutable
final class LivePopoverItem<T> {
  /// Creates an origin-anchored popover menu item.
  const new({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
    this.selected = false,
    this.danger = false,
    this.key,
  });

  /// Result value returned when selected.
  final T value;

  /// Primary row text.
  final String label;

  /// Optional secondary caption.
  final String? subtitle;

  /// Optional leading icon.
  final IconData? icon;

  /// Highlights the item as active.
  final bool selected;

  /// Renders the item in destructive error tint.
  final bool danger;

  /// Optional key attached to the tappable row.
  final Key? key;
}

/// Opens an origin-anchored spring popover adjacent to [anchorContext],
/// replacing oversized bottom drawers for 2–7 contextual actions.
Future<T?> showLiveAnchoredPopover<T>(
  BuildContext anchorContext, {
  required List<LivePopoverItem<T>> items,
  String? title,
  double maxWidth = 240,
}) {
  if (items.isEmpty) return Future<T?>.value();
  final box = anchorContext.findRenderObject() as RenderBox?;
  final overlay = Overlay.maybeOf(anchorContext, rootOverlay: true)?.context.findRenderObject() as RenderBox?;
  final Rect anchorRect;
  if (box != null && box.hasSize && overlay != null && overlay.hasSize) {
    anchorRect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  } else {
    final size = MediaQuery.sizeOf(anchorContext);
    anchorRect = Rect.fromCenter(center: Offset(size.width / 2, size.height * 0.45), width: 44, height: 36);
  }
  final motion = LivePillarConfig.motionProfileOf(anchorContext);
  final leftHand = LivePillarConfig.leftHandArcOf(anchorContext);
  LiveHaptics.tick(anchorContext);
  return Navigator.of(anchorContext).push<T>(
    _LiveAnchoredPopoverRoute<T>(
      anchorRect: anchorRect,
      title: title,
      items: items,
      maxWidth: maxWidth,
      motion: motion,
      leftHand: leftHand,
    ),
  );
}

class _LiveAnchoredPopoverRoute<T> extends PopupRoute<T> {
  new({
    required this.anchorRect,
    required this.items,
    required this.maxWidth,
    required this.motion,
    required this.leftHand,
    this.title,
  });

  final Rect anchorRect;
  final String? title;
  final List<LivePopoverItem<T>> items;
  final double maxWidth;
  final LiveMotionProfile motion;
  final bool leftHand;

  @override
  Color? get barrierColor => const Color(0x14080B10);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => '关闭浮层';

  @override
  Duration get transitionDuration => motion.popoverDuration;

  @override
  Duration get reverseTransitionDuration => motion.isInstant ? Duration.zero : const Duration(milliseconds: 110);

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final tokens = LiveColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final media = MediaQuery.of(context);
    final screenW = media.size.width;
    final screenH = media.size.height;
    final padTop = media.padding.top + 8;
    final padBot = media.padding.bottom + 12;
    final popW = math.min<double>(maxWidth, screenW - 24);
    final estH = (title != null ? 32.0 : 8.0) + items.length * 46.0 + 8.0;
    final showAbove = (anchorRect.bottom + 6 + estH > screenH - padBot) && (anchorRect.top - 6 - estH >= padTop);

    var left = leftHand ? anchorRect.left : anchorRect.center.dx - popW / 2;
    if (!leftHand) {
      if (anchorRect.right > screenW * 0.68) left = anchorRect.right - popW;
      if (anchorRect.left < screenW * 0.32) left = anchorRect.left;
    }
    left = left.clamp(12.0, math.max<double>(12, screenW - popW - 12));
    final originX = (((anchorRect.center.dx - left) / popW) * 2 - 1).clamp(-0.9, 0.9);
    final alignment = Alignment(originX, showAbove ? 1 : -1);

    final card = Material(
      key: const ValueKey('live_anchored_popover_card'),
      color: tokens.elevated,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: tokens.borderStrong),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: math.min<double>(156, popW),
          maxWidth: popW,
          maxHeight: math.min<double>(440, screenH * 0.66),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null && title!.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 5, 12, 6),
                  child: Text(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tokens.inkMuted),
                  ),
                ),
                Divider(height: 1, thickness: 0.7, color: tokens.borderSubtle),
              ],
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 0.6, indent: 12, endIndent: 12, color: tokens.borderSubtle),
                _buildRow(context, items[i], tokens),
              ],
            ],
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: left,
          top: showAbove ? null : (anchorRect.bottom + 6).clamp(padTop, screenH - 80),
          bottom: showAbove ? (screenH - anchorRect.top + 6).clamp(padBot, screenH - 80) : null,
          width: popW,
          child: AnimatedBuilder(
            animation: animation,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.14),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: card,
            ),
            builder: (ctx, child) {
              final t = animation.value.clamp(0.0, 1.0);
              return Opacity(
                opacity: t,
                child: Transform.scale(alignment: alignment, scale: 0.9 + 0.1 * t, child: child),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRow(BuildContext context, LivePopoverItem<T> item, LiveColorTokens tokens) {
    final fg = item.danger ? tokens.error : (item.selected ? tokens.brand : tokens.ink);
    return LiveTactilePressable(
      key: item.key,
      pressedScale: 0.98,
      onTap: () {
        LiveHaptics.snap(context);
        Navigator.of(context).pop<T>(item.value);
      },
      child: ColoredBox(
        color: item.selected ? tokens.brandSoft : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9.5),
          child: Row(
            children: [
              if (item.icon != null) ...[Icon(item.icon, size: 15.5, color: fg), const SizedBox(width: 9)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: item.selected ? FontWeight.w700 : FontWeight.w600,
                        color: fg,
                      ),
                    ),
                    if (item.subtitle != null && item.subtitle!.isNotEmpty)
                      Text(
                        item.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: tokens.inkSecondary),
                      ),
                  ],
                ),
              ),
              if (item.selected) Icon(AppIcons.selected, size: 15, color: tokens.brand),
            ],
          ),
        ),
      ),
    );
  }
}
