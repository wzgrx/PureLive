import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/overlay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/video_fit.dart';

/// Stable-cell options: moving/replacing a displayed position cannot redirect
/// a pending fit/danmaku choice to another room or another cell.
Future<void> showMultiviewCellOptions(BuildContext context, MultiviewController controller, int index) async {
  if (index < 0 || index >= controller.cells.length) return;
  final cell = controller.cells[index];
  final roomKey = cell.room?.identityKey;
  bool same() => controller.cells.contains(cell) && cell.room?.identityKey == roomKey;
  final choice = await showAppOptionDialog<String>(
    context: context,
    title: i18n('multiview_cell_options'),
    options: [
      AppDialogOption(value: 'overlay', label: i18n('multiview_overlay')),
      if (controller.overlayConfig.enabled && controller.overlayProjection?.mainIndex != index)
        AppDialogOption(value: 'overlayMain', label: i18n('multiview_overlay_promote')),
      AppDialogOption(
        value: 'fit',
        label: i18n('multiview_cell_fit'),
        description: videoFitName(controller.fitIndexFor(index)),
      ),
      AppDialogOption(
        value: 'wall',
        label: i18n('multiview_wall_geometry'),
        description: i18n(controller.fillAvailable ? 'multiview_wall_fill' : 'multiview_wall_fit'),
      ),
      if (cell.room != null) ...[
        AppDialogOption(value: 'resetQuality', label: i18n('playback_reset_room_quality')),
        AppDialogOption(value: 'resetLine', label: i18n('playback_reset_room_line')),
      ],
      AppDialogOption(
        value: 'chat',
        label: i18n(
          controller.danmakuEnabled && cell.danmakuEnabled ? 'multiview_cell_danmaku_off' : 'multiview_cell_danmaku_on',
        ),
      ),
      AppDialogOption(
        value: 'scope',
        label: i18n('multiview_danmaku_scope'),
        description: i18n(
          controller.danmakuScope == MultiviewDanmakuScope.all ? 'multiview_danmaku_all' : 'multiview_danmaku_selected',
        ),
      ),
    ],
  );
  if (!context.mounted || !same() || choice == null) return;
  if (choice == 'overlay') {
    await showMultiviewOverlayControls(context, controller);
    return;
  }
  if (choice == 'overlayMain') {
    await controller.setOverlayMain(controller.cells.indexOf(cell));
    return;
  }

  if (choice == 'resetQuality') {
    await controller.resetQualityPreference(controller.cells.indexOf(cell));
    return;
  }
  if (choice == 'resetLine') {
    await controller.resetLinePreference(controller.cells.indexOf(cell));
    return;
  }
  if (choice == 'wall') {
    final value = await showAppOptionDialog<bool>(
      context: context,
      title: i18n('multiview_wall_geometry'),
      message: i18n('multiview_wall_hint'),
      selected: controller.fillAvailable,
      options: [
        AppDialogOption(value: false, label: i18n('multiview_wall_fit')),
        AppDialogOption(value: true, label: i18n('multiview_wall_fill')),
      ],
    );
    if (context.mounted && same() && value != null) controller.setFillAvailable(enabled: value);
    return;
  }
  if (choice == 'chat') {
    final enable = !(controller.danmakuEnabled && cell.danmakuEnabled);
    if (enable && !controller.danmakuEnabled) controller.setDanmakuEnabled(enabled: true);
    controller.setCellDanmakuEnabled(controller.cells.indexOf(cell), enabled: enable);
    return;
  }
  if (choice == 'fit') {
    final value = await showAppOptionDialog<int>(
      context: context,
      title: i18n('multiview_cell_fit'),
      selected: cell.fitIndex ?? -1,
      options: [
        AppDialogOption(value: -1, label: i18n('multiview_fit_global')),
        for (var i = 0; i < videoFits.length; i++) AppDialogOption(value: i, label: videoFitName(i)),
      ],
    );
    if (context.mounted && same() && value != null) {
      controller.setCellFit(controller.cells.indexOf(cell), value < 0 ? null : value);
    }
  }
  if (choice == 'scope' && context.mounted) {
    final value = await showAppOptionDialog<MultiviewDanmakuScope>(
      context: context,
      title: i18n('multiview_danmaku_scope'),
      selected: controller.danmakuScope,
      message: controller.danmakuEnabled ? null : i18n('multiview_danmaku_master_off'),
      options: [
        AppDialogOption(value: MultiviewDanmakuScope.selected, label: i18n('multiview_danmaku_selected')),
        AppDialogOption(value: MultiviewDanmakuScope.all, label: i18n('multiview_danmaku_all')),
      ],
    );
    if (context.mounted && same() && value != null) controller.setDanmakuScope(value);
  }
}
