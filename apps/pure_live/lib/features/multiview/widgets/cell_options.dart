import 'dart:async';

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/widgets/overlay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/video_fit.dart';
import 'package:pure_live/tv/tv_theme.dart';

/// Flattened single-level cell options sheet (RM-146): exposes inline segmented
/// and chip selectors for Fit, Wall Fill, Cell Danmaku, and Danmaku Scope
/// directly inside one grouped [AppModalDialog] instead of stacking nested
/// option dialogs. Selecting the overlay option closes this sheet cleanly
/// before opening the 2-Tab Live-Preview Overlay Sheet.
///
/// Inside Android TV ([TvTheme] ancestor), preserves the D-pad-friendly option
/// list flow expected by TV remote navigation.
Future<void> showMultiviewCellOptions(BuildContext context, MultiviewController controller, int index) async {
  if (index < 0 || index >= controller.cells.length) return;
  if (context.getInheritedWidgetOfExactType<TvTheme>() != null) {
    await _showTvMultiviewCellOptions(context, controller, index);
    return;
  }
  final cell = controller.cells[index];
  final roomKey = cell.room?.identityKey;
  final dark = Theme.of(context).brightness == Brightness.dark;
  bool same() => controller.cells.contains(cell) && cell.room?.identityKey == roomKey;
  final action = await showAppDialog<String>(
    context: context,
    forcedDark: dark,
    builder: (dialogContext) => _CellOptionsDialog(controller: controller, cell: cell, same: same),
  );
  if (!context.mounted || !same() || action == null) return;
  if (action == 'overlay') {
    await showMultiviewOverlayControls(context, controller);
  }
}

/// Preserved Android TV D-pad option list flow (used when a [TvTheme] ancestor
/// is active so D-pad Up/Down/Select navigation over cell options stays intact).
Future<void> _showTvMultiviewCellOptions(BuildContext context, MultiviewController controller, int index) async {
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
    await showMultiviewOverlayControls(context, controller, nativeTv: true);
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
    return;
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

class _CellOptionsDialog extends StatelessWidget {
  const new({required this.controller, required this.cell, required this.same});

  final MultiviewController controller;
  final MultiviewCell cell;
  final bool Function() same;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final scheme = theme.colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final index = controller.cells.indexOf(cell);
        if (index < 0 || !same()) {
          return AppModalDialog(
            title: i18n('multiview_cell_options'),
            actions: [DialogCancelButton(label: i18n('close'))],
          );
        }
        final isOverlay = controller.overlayConfig.enabled;
        final canPromote = isOverlay && controller.overlayProjection?.mainIndex != index;
        final currentFit = cell.fitIndex ?? -1;
        final cellDanmakuOn = controller.danmakuEnabled && cell.danmakuEnabled;

        Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
          child: Text(text, style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary)),
        );

        Widget card(List<Widget> children) => Material(
          color: tokens.surface2,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.md,
            side: BorderSide(color: tokens.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                children[i],
              ],
            ],
          ),
        );

        return AppModalDialog(
          key: const ValueKey('multiview-cell-options-dialog'),
          title:
              '${i18n('multiview_cell_options')} · ${i18n('multiview_cell_number', args: {'index': '${index + 1}'})}',
          icon: AppIcons.settingsVideo,
          wide: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canPromote) ...[
                FilledButton.icon(
                  key: const ValueKey('multiview-cell-option-promote'),
                  onPressed: () {
                    unawaited(controller.setOverlayMain(index));
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(AppIcons.layoutFocus, size: AppIconSizes.md),
                  label: Text(i18n('multiview_overlay_promote')),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              card([
                InkWell(
                  key: const ValueKey('multiview-cell-option-overlay'),
                  borderRadius: AppRadii.md,
                  onTap: () => Navigator.of(context).pop('overlay'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
                    child: Row(
                      children: [
                        Icon(AppIcons.settingsOverlayPermission, size: AppIconSizes.md, color: scheme.primary),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                i18n('multiview_overlay'),
                                style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: tokens.ink),
                              ),
                              Text(
                                i18n('multiview_overlay_hint'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Icon(AppIcons.navigate, size: AppIconSizes.md, color: tokens.inkMuted),
                      ],
                    ),
                  ),
                ),
              ]),
              sectionTitle(i18n('multiview_cell_fit')),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  AppChip(
                    key: const ValueKey('multiview-fit-global'),
                    label: i18n('multiview_fit_global'),
                    selected: currentFit == -1,
                    onSelected: () => controller.setCellFit(index, null),
                  ),
                  for (var i = 0; i < videoFits.length; i++)
                    AppChip(
                      key: ValueKey('multiview-fit-$i'),
                      label: videoFitName(i),
                      selected: currentFit == i,
                      onSelected: () => controller.setCellFit(index, i),
                    ),
                ],
              ),
              sectionTitle(i18n('multiview_wall_geometry')),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  AppChip(
                    key: const ValueKey('multiview-wall-fit'),
                    label: i18n('multiview_wall_fit'),
                    selected: !controller.fillAvailable,
                    onSelected: () => controller.setFillAvailable(enabled: false),
                  ),
                  AppChip(
                    key: const ValueKey('multiview-wall-fill'),
                    label: i18n('multiview_wall_fill'),
                    selected: controller.fillAvailable,
                    onSelected: () => controller.setFillAvailable(enabled: true),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                i18n('multiview_wall_hint'),
                style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
              ),
              sectionTitle(i18n('danmaku')),
              card([
                SwitchListTile(
                  key: const ValueKey('multiview-cell-option-danmaku'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  title: Text(
                    i18n(cellDanmakuOn ? 'multiview_cell_danmaku_off' : 'multiview_cell_danmaku_on'),
                    style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
                  ),
                  value: cellDanmakuOn,
                  onChanged: (enable) {
                    if (enable && !controller.danmakuEnabled) controller.setDanmakuEnabled(enabled: true);
                    controller.setCellDanmakuEnabled(index, enabled: enable);
                  },
                ),
                Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i18n('multiview_danmaku_scope'),
                        style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
                      ),
                      if (!controller.danmakuEnabled) ...[
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          i18n('multiview_danmaku_master_off'),
                          style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          AppChip(
                            key: const ValueKey('multiview-scope-selected'),
                            label: i18n('multiview_danmaku_selected'),
                            selected: controller.danmakuScope == MultiviewDanmakuScope.selected,
                            onSelected: () => controller.setDanmakuScope(MultiviewDanmakuScope.selected),
                          ),
                          AppChip(
                            key: const ValueKey('multiview-scope-all'),
                            label: i18n('multiview_danmaku_all'),
                            selected: controller.danmakuScope == MultiviewDanmakuScope.all,
                            onSelected: () => controller.setDanmakuScope(MultiviewDanmakuScope.all),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ]),
              if (cell.room != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('multiview-cell-reset-quality'),
                      onPressed: () {
                        unawaited(controller.resetQualityPreference(index));
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(AppIcons.restoreDefault, size: AppIconSizes.sm),
                      label: Text(i18n('playback_reset_room_quality')),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('multiview-cell-reset-line'),
                      onPressed: () {
                        unawaited(controller.resetLinePreference(index));
                        Navigator.of(context).pop();
                      },
                      icon: const Icon(AppIcons.restoreDefault, size: AppIconSizes.sm),
                      label: Text(i18n('playback_reset_room_line')),
                    ),
                  ],
                ),
              ],
            ],
          ),
          actions: [DialogCancelButton(label: i18n('close'))],
        );
      },
    );
  }
}
