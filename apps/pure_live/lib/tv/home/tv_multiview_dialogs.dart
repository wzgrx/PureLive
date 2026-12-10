import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/video_fit.dart';
import 'package:pure_live/tv/room/tv_danmaku_drawer.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

/// One icon-labelled cell action shown inside [showTvMultiviewCellActions].
final class TvMultiviewActionItem<T> {
  /// Creates an action tile.
  const new({required this.value, required this.label, required this.icon, this.danger = false});

  /// Action return value.
  final T value;

  /// Localized action title.
  final String label;

  /// Remix/App icon.
  final IconData icon;

  /// Highlights destructive actions (e.g. clear cell).
  final bool danger;
}

/// Compact 2-column TV action grid for a MultiView cell (`TV-050`).
///
/// Replaces the tall 12-row text-only list that clipped mid-row on 720p.
Future<T?> showTvMultiviewCellActions<T>(
  BuildContext context, {
  required String title,
  required List<TvMultiviewActionItem<T>> items,
}) => showTvDialog<T>(
  context,
  builder: (dialogContext) {
    final scale = TvScale.of(dialogContext);
    return TvDialog(
      key: const ValueKey('tv-multiview-cell-actions'),
      title: title,
      size: TvDialogSize.md,
      actions: [
        TvButton(
          key: const ValueKey('tv-multiview-cell-actions-close'),
          label: i18n('close'),
          onTap: () => Navigator.pop(dialogContext),
        ),
      ],
      child: Padding(
        padding: EdgeInsets.only(top: scale.px(12)),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i += 2) ...[
                if (i > 0) SizedBox(height: scale.px(8)),
                Row(
                  children: [
                    Expanded(
                      child: TvButton(
                        icon: items[i].icon,
                        label: items[i].label,
                        kind: items[i].danger ? TvButtonKind.danger : TvButtonKind.normal,
                        autofocus: i == 0,
                        onTap: () => Navigator.pop(dialogContext, items[i].value),
                      ),
                    ),
                    SizedBox(width: scale.px(8)),
                    Expanded(
                      child: i + 1 < items.length
                          ? TvButton(
                              icon: items[i + 1].icon,
                              label: items[i + 1].label,
                              kind: items[i + 1].danger ? TvButtonKind.danger : TvButtonKind.normal,
                              onTap: () => Navigator.pop(dialogContext, items[i + 1].value),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  },
);

/// Read-only TV remote cheat-sheet dialog for MultiView (`TV-052`).
Future<void> showTvMultiviewHelpDialog(BuildContext context) => showTvDialog<void>(
  context,
  builder: (dialogContext) {
    final scale = TvScale.of(dialogContext);
    return TvDialog(
      key: const ValueKey('tv-multiview-help-dialog'),
      title: i18n('multiview_title'),
      size: TvDialogSize.md,
      actions: [
        TvButton(
          key: const ValueKey('tv-multiview-help-close'),
          label: i18n('confirm'),
          autofocus: true,
          onTap: () => Navigator.pop(dialogContext),
        ),
      ],
      child: Padding(
        padding: EdgeInsets.only(top: scale.px(12)),
        child: TvDialogText(i18n('tv_multiview_controls_hint')),
      ),
    );
  },
);

/// Native dark TV recording dialog for a MultiView cell (`TV-050`).
Future<void> showTvMultiviewRecordDialog(BuildContext context, {required LiveRoom Function() room}) =>
    showTvDialog<void>(
      context,
      builder: (dialogContext) => TvDialog(
        key: const ValueKey('tv-multiview-record-dialog'),
        title: i18n('tv_multiview_record'),
        size: TvDialogSize.md,
        actions: [TvButton(label: i18n('close'), onTap: () => Navigator.pop(dialogContext))],
        child: SizedBox(
          height: MediaQuery.sizeOf(dialogContext).height * 0.52,
          child: TvRecordDrawerBody(room: room),
        ),
      ),
    );

/// Native TV-dark cell display & danmaku options (`TV-050`), replacing phone
/// `showMultiviewCellOptions` (`showAppOptionDialog`).
Future<void> showTvMultiviewCellOptions(
  BuildContext context,
  MultiviewController controller,
  int index, {
  Future<void> Function()? onOpenOverlay,
}) async {
  if (index < 0 || index >= controller.cells.length) return;
  final cell = controller.cells[index];
  final roomKey = cell.room?.identityKey;
  bool same() => controller.cells.contains(cell) && cell.room?.identityKey == roomKey;
  final openOverlay = await showTvDialog<bool>(
    context,
    builder: (dialogContext) => ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final at = controller.cells.indexOf(cell);
        if (at < 0 || !same()) {
          return TvDialog(
            title: i18n('multiview_cell_options'),
            size: TvDialogSize.md,
            actions: [TvButton(label: i18n('close'), onTap: () => Navigator.pop(dialogContext))],
            child: const SizedBox.shrink(),
          );
        }
        final scale = TvScale.of(context);
        final cellDanmakuOn = controller.danmakuEnabled && cell.danmakuEnabled;
        final canPromote = controller.overlayConfig.enabled && controller.overlayProjection?.mainIndex != at;
        return TvDialog(
          key: const ValueKey('tv-multiview-cell-options'),
          title: i18n('multiview_cell_options'),
          size: TvDialogSize.md,
          actions: [TvButton(label: i18n('close'), onTap: () => Navigator.pop(dialogContext))],
          child: Padding(
            padding: EdgeInsets.only(top: scale.px(12)),
            child: SingleChildScrollView(
              child: TvSettingsGroup(
                children: [
                  if (onOpenOverlay != null)
                    TvSettingsRow(
                      id: 'mv-cell-overlay',
                      title: i18n('multiview_overlay'),
                      subtitle: i18n('multiview_overlay_hint'),
                      icon: AppIcons.settingsOverlayPermission,
                      autofocus: true,
                      onTap: () => Navigator.pop(dialogContext, true),
                    ),
                  if (canPromote)
                    TvSettingsRow(
                      id: 'mv-cell-promote',
                      title: i18n('multiview_overlay_promote'),
                      icon: AppIcons.layoutFocus,
                      onTap: () {
                        unawaited(controller.setOverlayMain(at));
                        Navigator.pop(dialogContext);
                      },
                    ),
                  TvChoiceRow<int>(
                    id: 'mv-cell-fit',
                    title: i18n('multiview_cell_fit'),
                    value: cell.fitIndex ?? -1,
                    autofocus: onOpenOverlay == null,
                    options: [
                      TvChoice(value: -1, label: i18n('multiview_fit_global')),
                      for (var i = 0; i < videoFits.length; i++) TvChoice(value: i, label: videoFitName(i)),
                    ],
                    onChanged: (value) {
                      controller.setCellFit(at, value < 0 ? null : value);
                      Navigator.pop(dialogContext);
                    },
                  ),
                  TvChoiceRow<bool>(
                    id: 'mv-cell-wall',
                    title: i18n('multiview_wall_geometry'),
                    subtitle: i18n('multiview_wall_hint'),
                    value: controller.fillAvailable,
                    options: [
                      TvChoice(value: false, label: i18n('multiview_wall_fit')),
                      TvChoice(value: true, label: i18n('multiview_wall_fill')),
                    ],
                    onChanged: (value) {
                      controller.setFillAvailable(enabled: value);
                      Navigator.pop(dialogContext);
                    },
                  ),
                  TvSwitchRow(
                    id: 'mv-cell-danmaku',
                    title: i18n(cellDanmakuOn ? 'multiview_cell_danmaku_off' : 'multiview_cell_danmaku_on'),
                    value: cellDanmakuOn,
                    onChanged: (enable) {
                      if (enable && !controller.danmakuEnabled) controller.setDanmakuEnabled(enabled: true);
                      controller.setCellDanmakuEnabled(at, enabled: enable);
                      Navigator.pop(dialogContext);
                    },
                  ),
                  TvChoiceRow<MultiviewDanmakuScope>(
                    id: 'mv-cell-danmaku-scope',
                    title: i18n('multiview_danmaku_scope'),
                    subtitle: controller.danmakuEnabled ? null : i18n('multiview_danmaku_master_off'),
                    value: controller.danmakuScope,
                    options: [
                      TvChoice(value: MultiviewDanmakuScope.selected, label: i18n('multiview_danmaku_selected')),
                      TvChoice(value: MultiviewDanmakuScope.all, label: i18n('multiview_danmaku_all')),
                    ],
                    onChanged: (scope) {
                      controller.setDanmakuScope(scope);
                      Navigator.pop(dialogContext);
                    },
                  ),
                  if (cell.room != null) ...[
                    TvSettingsRow(
                      id: 'mv-cell-reset-quality',
                      title: i18n('playback_reset_room_quality'),
                      icon: AppIcons.restoreDefault,
                      onTap: () {
                        unawaited(controller.resetQualityPreference(at));
                        Navigator.pop(dialogContext);
                      },
                    ),
                    TvSettingsRow(
                      id: 'mv-cell-reset-line',
                      title: i18n('playback_reset_room_line'),
                      icon: AppIcons.restoreDefault,
                      onTap: () {
                        unawaited(controller.resetLinePreference(at));
                        Navigator.pop(dialogContext);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  if ((openOverlay ?? false) && context.mounted && same() && onOpenOverlay != null) {
    await onOpenOverlay();
  }
}

const List<MultiviewOverlayAnchor> _presetAnchors = [
  MultiviewOverlayAnchor.topRight,
  MultiviewOverlayAnchor.bottomRight,
  MultiviewOverlayAnchor.topLeft,
  MultiviewOverlayAnchor.bottomLeft,
  MultiviewOverlayAnchor.center,
];

String _anchorName(MultiviewOverlayAnchor anchor) =>
    i18n(anchor == MultiviewOverlayAnchor.center ? 'multiview_overlay_center' : 'multiview_chrome_${anchor.name}');

String _shapeName(MultiviewOverlayShape shape) => i18n('multiview_overlay_${shape.name}');

String _cellName(MultiviewController controller, int index) {
  if (index < 0 || index >= controller.cells.length) return i18n('multiview_overlay_empty');
  final room = controller.cells[index].room;
  return '${index + 1}. ${room == null
      ? i18n('multiview_overlay_empty')
      : room.nick.isEmpty
      ? room.roomId
      : room.nick}';
}

/// 100% TV-native Forced-Dark MultiView Overlay Controls (`TV-051`).
///
/// Uses only [TvDialog], [TvTabBar], [TvSwitchRow], [TvChoiceRow], and
/// [TvSliderRow] — zero mobile `showNumberDialog` or `showColorDialog` leaks.
Future<void> showTvMultiviewOverlayControls(
  BuildContext context,
  MultiviewController controller, {
  Future<void> Function(int cellIndex)? onPick,
}) async {
  ModalRoute<dynamic>? ownRoute;
  final picked = await showTvDialog<int>(
    context,
    builder: (dialogContext) {
      ownRoute = ModalRoute.of(dialogContext);
      return _TvOverlayControlsDialog(controller: controller, canPick: onPick != null);
    },
  );
  final route = ownRoute;
  if (route != null) {
    await route.completed;
  } else {
    await WidgetsBinding.instance.endOfFrame;
  }
  if (!context.mounted || picked == null || onPick == null) return;
  final index = controller.cells.indexWhere((cell) => cell.id == picked);
  if (index >= 0) await onPick(index);
}

class _TvOverlayControlsDialog extends StatefulWidget {
  const new({required this.controller, required this.canPick});

  final MultiviewController controller;
  final bool canPick;

  @override
  State<_TvOverlayControlsDialog> createState() => _TvOverlayControlsDialogState();
}

class _TvOverlayControlsDialogState extends State<_TvOverlayControlsDialog> {
  MultiviewController get c => widget.controller;
  int _tab = 0;
  int _activeSlot = 0;
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on Object {
      if (mounted) setState(() => _error = i18n('multiview_overlay_failed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyPreset(String id) {
    final count =
        (id == 'singleCorner'
                ? 1
                : id == 'fourCorners'
                ? 4
                : 5)
            .clamp(0, c.maxOverlayAux);
    return _run(
      () => c.setOverlayConfig(
        c.overlayConfig.copyWith(
          presetId: id,
          sharedStyle: const MultiviewOverlayStyle(),
          slots: [
            for (final (i, slot) in c.overlayConfig.slots.indexed)
              slot.copyWith(enabled: i < count, anchor: _presetAnchors[i], clearStyle: true),
          ],
        ),
      ),
    );
  }

  Future<void> _changeSharedStyle(MultiviewOverlayStyle Function(MultiviewOverlayStyle) change) => _run(
    () => c.setOverlayConfig(
      c.overlayConfig.copyWith(sharedStyle: change(c.overlayConfig.sharedStyle), presetId: 'custom'),
    ),
  );

  void _pickRoom(int cellIndex) {
    if (cellIndex < 0 || cellIndex >= c.cells.length) return;
    Navigator.pop(context, c.cells[cellIndex].id);
  }

  Widget _buildLayoutTab() {
    final cfg = c.overlayConfig;
    final projection = c.overlayProjection;
    final mainIndex = projection?.mainIndex ?? cfg.mainIndex;
    if (_activeSlot >= cfg.slots.length) _activeSlot = 0;
    final slot = cfg.slots[_activeSlot];
    final placement = projection?.auxiliaries.where((p) => p.slotIndex == _activeSlot).firstOrNull;
    final canEnableSlot = slot.enabled || cfg.requestedAuxCount < c.maxOverlayAux;
    return TvSettingsGroup(
      children: [
        TvSwitchRow(
          key: const ValueKey('overlay-enabled'),
          id: 'mv-overlay-enabled',
          title: i18n('multiview_overlay_enabled'),
          subtitle: i18n('multiview_overlay_limit', args: {'count': '${c.maxOverlayAux}'}),
          value: cfg.enabled,
          autofocus: true,
          onChanged: _busy ? null : (value) => unawaited(_run(() => c.setOverlayEnabled(enabled: value))),
        ),
        TvChoiceRow<String>(
          key: const ValueKey('overlay-presets'),
          id: 'mv-overlay-presets',
          title: i18n('multiview_overlay_presets'),
          value: cfg.presetId,
          options: [
            for (final id in const ['singleCorner', 'fourCorners', 'fivePoints'])
              TvChoice(value: id, label: i18n('multiview_overlay_preset_$id')),
          ],
          onChanged: (value) {
            if (!_busy) unawaited(_applyPreset(value));
          },
        ),
        if (c.maxOverlayAux >= 1)
          TvSliderRow(
            key: const ValueKey('overlay-count'),
            id: 'mv-overlay-count',
            title: i18n('multiview_overlay_count'),
            value: cfg.requestedAuxCount.clamp(1, c.maxOverlayAux).toDouble(),
            min: 1,
            max: c.maxOverlayAux.toDouble(),
            step: 1,
            label: '${cfg.requestedAuxCount.clamp(1, c.maxOverlayAux)}',
            onChanged: (v) {
              if (!_busy) unawaited(_run(() => c.setOverlayAuxCount(v.round())));
            },
          ),
        if (cfg.enabled)
          TvChoiceRow<int>(
            key: const ValueKey('overlay-main'),
            id: 'mv-overlay-main',
            title: i18n('multiview_overlay_select_main'),
            value: mainIndex,
            options: [for (var i = 0; i < c.cells.length; i++) TvChoice(value: i, label: _cellName(c, i))],
            onChanged: (value) {
              if (!_busy) unawaited(_run(() => c.setOverlayMain(value)));
            },
          ),
        if (widget.canPick && projection != null)
          TvSettingsRow(
            key: const ValueKey('overlay-main-room'),
            id: 'mv-overlay-main-room',
            title: i18n('multiview_overlay_select_main_room'),
            subtitle: _cellName(c, projection.mainIndex),
            onTap: _busy ? null : () => _pickRoom(projection.mainIndex),
          ),
        TvChoiceRow<int>(
          id: 'mv-overlay-active-slot',
          title: i18n('multiview_overlay_aux', args: {'index': '${_activeSlot + 1}'}),
          subtitle: _anchorName(slot.anchor),
          value: _activeSlot,
          options: [
            for (var i = 0; i < cfg.slots.length; i++)
              TvChoice(
                value: i,
                label: i18n('multiview_overlay_aux', args: {'index': '${i + 1}'}),
              ),
          ],
          onChanged: (value) => setState(() => _activeSlot = value),
        ),
        TvSwitchRow(
          key: ValueKey('overlay-slot-$_activeSlot'),
          id: 'mv-overlay-slot-$_activeSlot',
          title: '${i18n('multiview_overlay_aux', args: {'index': '${_activeSlot + 1}'})} · ${i18n('enable')}',
          value: slot.enabled,
          onChanged: _busy || !canEnableSlot
              ? null
              : (value) => unawaited(
                  _run(
                    () => c.setOverlayConfig(
                      c.overlayConfig.copyWith(
                        presetId: 'custom',
                        slots: [
                          for (final (i, s) in c.overlayConfig.slots.indexed)
                            if (i == _activeSlot) s.copyWith(enabled: value) else s,
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        if (slot.enabled) ...[
          TvChoiceRow<MultiviewOverlayAnchor>(
            key: ValueKey('overlay-slot-$_activeSlot-anchor'),
            id: 'mv-overlay-slot-$_activeSlot-anchor',
            title: i18n('multiview_overlay_position'),
            value: slot.anchor,
            options: [for (final a in MultiviewOverlayAnchor.values) TvChoice(value: a, label: _anchorName(a))],
            onChanged: (anchor) {
              if (!_busy) unawaited(_run(() => c.setOverlayAnchor(_activeSlot, anchor)));
            },
          ),
          if (widget.canPick && placement != null)
            TvSettingsRow(
              key: ValueKey('overlay-slot-$_activeSlot-room'),
              id: 'mv-overlay-slot-$_activeSlot-room',
              title: i18n('multiview_overlay_select_aux'),
              subtitle: _cellName(c, placement.cellIndex),
              onTap: _busy ? null : () => _pickRoom(placement.cellIndex),
            ),
        ],
      ],
    );
  }

  Widget _buildStyleTab() {
    final style = c.overlayConfig.sharedStyle;
    final projection = c.overlayProjection;
    return TvSettingsGroup(
      children: [
        TvChoiceRow<MultiviewOverlayShape>(
          key: const ValueKey('overlay-style-shape'),
          id: 'mv-overlay-style-shape',
          title: i18n('multiview_overlay_shape'),
          value: style.shape,
          options: [for (final s in MultiviewOverlayShape.values) TvChoice(value: s, label: _shapeName(s))],
          onChanged: (value) {
            if (!_busy) unawaited(_changeSharedStyle((s) => s.copyWith(shape: value)));
          },
        ),
        TvSliderRow(
          key: const ValueKey('overlay-style-size'),
          id: 'mv-overlay-style-size',
          title: i18n('multiview_overlay_size'),
          subtitle: i18n('multiview_overlay_size_hint'),
          value: (style.scale * 100).roundToDouble(),
          min: 10,
          max: 45,
          step: 5,
          label: '${(style.scale * 100).round()}%',
          onChanged: (v) {
            if (!_busy) unawaited(_changeSharedStyle((s) => s.copyWith(scale: v.round() / 100)));
          },
        ),
        if (style.shape == MultiviewOverlayShape.rounded)
          TvSliderRow(
            key: const ValueKey('overlay-style-radius'),
            id: 'mv-overlay-style-radius',
            title: i18n('multiview_overlay_radius'),
            value: style.radius,
            min: 0,
            max: 48,
            step: 4,
            label: '${style.radius.round()} px',
            onChanged: (v) {
              if (!_busy) unawaited(_changeSharedStyle((s) => s.copyWith(radius: v.roundToDouble())));
            },
          ),
        TvSwitchRow(
          key: const ValueKey('overlay-style-inset'),
          id: 'mv-overlay-style-inset',
          title: i18n('multiview_overlay_inset'),
          value: style.inset,
          onChanged: _busy ? null : (v) => unawaited(_changeSharedStyle((s) => s.copyWith(inset: v))),
        ),
        if (style.inset)
          TvSliderRow(
            key: const ValueKey('overlay-style-margin'),
            id: 'mv-overlay-style-margin',
            title: i18n('multiview_overlay_margin'),
            value: style.margin,
            min: 0,
            max: 48,
            step: 4,
            label: '${style.margin.round()} px',
            onChanged: (v) {
              if (!_busy) unawaited(_changeSharedStyle((s) => s.copyWith(margin: v.roundToDouble())));
            },
          ),
        TvSwitchRow(
          key: const ValueKey('overlay-style-border'),
          id: 'mv-overlay-style-border',
          title: i18n('multiview_overlay_border'),
          value: style.borderEnabled,
          onChanged: _busy ? null : (v) => unawaited(_changeSharedStyle((s) => s.copyWith(borderEnabled: v))),
        ),
        if (style.borderEnabled)
          TvSliderRow(
            key: const ValueKey('overlay-style-border-width'),
            id: 'mv-overlay-style-border-width',
            title: i18n('multiview_overlay_border_width'),
            value: style.borderWidth,
            min: 0,
            max: 8,
            step: 1,
            label: '${style.borderWidth.round()} px',
            onChanged: (v) {
              if (!_busy) unawaited(_changeSharedStyle((s) => s.copyWith(borderWidth: v.roundToDouble())));
            },
          ),
        TvSwitchRow(
          key: const ValueKey('overlay-danmaku-master'),
          id: 'mv-overlay-danmaku-master',
          title: i18n('danmaku'),
          subtitle: i18n('multiview_overlay_danmaku_hint'),
          value: c.danmakuEnabled,
          onChanged: (value) => c.setDanmakuEnabled(enabled: value),
        ),
        TvChoiceRow<MultiviewDanmakuScope>(
          key: const ValueKey('overlay-danmaku-scope'),
          id: 'mv-overlay-danmaku-scope',
          title: i18n('multiview_danmaku_scope'),
          value: c.danmakuScope,
          options: [
            TvChoice(value: MultiviewDanmakuScope.selected, label: i18n('multiview_overlay_danmaku_main')),
            TvChoice(value: MultiviewDanmakuScope.all, label: i18n('multiview_overlay_danmaku_visible')),
          ],
          onChanged: c.setDanmakuScope,
        ),
        if (projection != null)
          TvSwitchRow(
            key: const ValueKey('overlay-main-danmaku'),
            id: 'mv-overlay-main-danmaku',
            title: '${i18n('multiview_overlay_main')} · ${i18n('danmaku')}',
            value: c.cells[projection.mainIndex].danmakuEnabled,
            onChanged: (value) => c.setCellDanmakuEnabled(projection.mainIndex, enabled: value),
          ),
        TvSwitchRow(
          key: const ValueKey('overlay-style-compact-danmaku'),
          id: 'mv-overlay-style-compact-danmaku',
          title: i18n('multiview_overlay_compact_danmaku'),
          value: style.compactDanmaku,
          onChanged: _busy ? null : (v) => unawaited(_changeSharedStyle((s) => s.copyWith(compactDanmaku: v))),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    return AnimatedBuilder(
      animation: c,
      builder: (context, _) => TvDialog(
        key: const ValueKey('overlay-options'),
        title: i18n('multiview_overlay'),
        subtitle: i18n('multiview_overlay_hint'),
        size: TvDialogSize.lg,
        actions: [
          TvButton(
            key: const ValueKey('overlay-options-close'),
            label: i18n('close'),
            onTap: () => Navigator.pop(context),
          ),
        ],
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.56,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: scale.px(8)),
              TvTabBar(
                small: true,
                tabs: [
                  TvTab(id: 'layout', label: i18n('tv_multiview_layout')),
                  TvTab(id: 'style', label: i18n('multiview_overlay_shared_style')),
                ],
                selected: _tab,
                onSelect: (index) => setState(() => _tab = index),
              ),
              if (_error != null) ...[
                SizedBox(height: scale.px(6)),
                Text(
                  _error!,
                  key: const ValueKey('overlay-options-error'),
                  style: scale.font(TvTextSize.small, color: palette.danger),
                ),
              ],
              SizedBox(height: scale.px(8)),
              Expanded(
                child: SingleChildScrollView(
                  key: const ValueKey('overlay-options-scroll'),
                  padding: EdgeInsets.only(right: scale.px(6)),
                  child: _tab == 0 ? _buildLayoutTab() : _buildStyleTab(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
