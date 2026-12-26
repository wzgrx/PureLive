import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_fluid_sheet_physics.dart';
import 'package:live_ui/src/pillars/live_motion_bar.dart';
import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/pillars/live_sub_tray.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Draggable header bar shared by PureLive's fluid sheet with grabber pill,
/// `<- 返回` breadcrumb, half/full detent toggle, and close button.
class LiveFluidSheetHeader extends StatelessWidget {
  /// Builds the pinned draggable header for [page].
  const new({
    required this.page,
    required this.fraction,
    required this.dragging,
    required this.canPopPage,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onToggleDetent,
    required this.onPopPage,
    required this.onClose,
    super.key,
  });

  /// Active tray page metadata.
  final LiveTrayPage page;

  /// Current normalized viewport fraction (`0.24..0.94`).
  final double fraction;

  /// Whether the user is actively dragging the header.
  final bool dragging;

  /// Whether a `<- 返回` sub-tray breadcrumb should be shown.
  final bool canPopPage;

  /// Drag start callback.
  final GestureDragStartCallback onDragStart;

  /// Drag update callback.
  final GestureDragUpdateCallback onDragUpdate;

  /// Drag end callback.
  final GestureDragEndCallback onDragEnd;

  /// Toggles between half-screen (`58%`) and full (`90%`) detents.
  final VoidCallback onToggleDetent;

  /// Pops the top sub-tray page.
  final VoidCallback onPopPage;

  /// Closes the fluid sheet route.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final isExpanded = fraction > 0.72;
    return GestureDetector(
      key: const ValueKey('live_fluid_sheet_drag_header'),
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: onDragStart,
      onVerticalDragUpdate: onDragUpdate,
      onVerticalDragEnd: onDragEnd,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: onToggleDetent,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 7, 24, 3),
              child: LiveSpringValueBuilder(
                target: dragging ? 48 : 36,
                kind: LiveSpringKind.snappy,
                builder: (ctx, width, _, _) => Container(
                  width: width.clamp(30, 56),
                  height: 4,
                  decoration: BoxDecoration(
                    color: (dragging || fraction <= kLiveSheetClearScrimThreshold)
                        ? tokens.brand.withValues(alpha: 0.72)
                        : tokens.borderStrong,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 7, 10, 9),
            child: Row(
              children: [
                if (canPopPage) ...[
                  LiveTactilePressable(
                    key: const ValueKey('live_tray_back_btn'),
                    onTap: onPopPage,
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      decoration: BoxDecoration(
                        color: tokens.brandSoft,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: tokens.brand.withValues(alpha: 0.4), width: 0.8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(AppIcons.back, size: 14, color: tokens.brand),
                          const SizedBox(width: 4),
                          Text(
                            '返回',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tokens.brand),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        page.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: tokens.ink),
                      ),
                      if (page.subtitle != null && page.subtitle!.isNotEmpty)
                        Text(
                          page.subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11.5, color: tokens.inkSecondary),
                        ),
                    ],
                  ),
                ),
                ...page.headerActions,
                LiveTactilePressable(
                  key: const ValueKey('live_fluid_sheet_detent_toggle'),
                  onTap: onToggleDetent,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: !isExpanded ? tokens.brandSoft : tokens.surface2,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      isExpanded ? AppIcons.dropDown : AppIcons.foldUp,
                      size: 16,
                      color: !isExpanded ? tokens.brand : tokens.inkSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                LiveTactilePressable(
                  key: const ValueKey('live_fluid_sheet_close'),
                  onTap: onClose,
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: tokens.surface2, borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: Icon(AppIcons.close, size: 16, color: tokens.inkSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
