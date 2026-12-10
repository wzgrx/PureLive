import 'dart:async';
import 'dart:math' as math;

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_geometry.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/danmaku/danmaku_color_palette.dart';
import 'package:pure_live/shared/settings/value_dialogs.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Live geometry controls over the existing sole playback owner. A source
/// picker starts only after this drawer/dialog's surfaces and route have
/// retired.
///
/// Non-TV platforms present the v6.0 Forced-Dark **2-Tab Live-Preview Overlay
/// Sheet** (RM-147, Sheet 08 & Sheet 20) with ZERO nested modal dialogs.
/// Android TV (`nativeTv: true`) keeps its D-pad native [TvDialog] shell.
Future<void> showMultiviewOverlayControls(
  BuildContext context,
  MultiviewController controller, {
  bool nativeTv = false,
  Future<void> Function(int cellIndex)? onPick,
}) async {
  ModalRoute<dynamic>? ownRoute;
  int? picked;
  if (nativeTv) {
    picked = await showTvDialog<int>(
      context,
      builder: (dialog) {
        ownRoute = ModalRoute.of(dialog);
        return TvSettingsStyle(
          child: _TvOverlayControls(controller: controller, canPick: onPick != null),
        );
      },
    );
  } else {
    final darkTheme = LiveTheme.forcedDarkOverlay(context);
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    picked = await showGeneralDialog<int>(
      context: context,
      barrierDismissible: true,
      barrierLabel: i18n('close'),
      barrierColor: AppScrims.modal,
      transitionDuration: disableAnimations ? Duration.zero : AppDurations.normal,
      pageBuilder: (dialog, _, _) {
        ownRoute = ModalRoute.of(dialog);
        return Theme(
          data: darkTheme,
          child: _OverlaySheetHost(controller: controller, canPick: onPick != null),
        );
      },
      transitionBuilder: (dialog, animation, _, child) {
        if (disableAnimations) return child;
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: AppCurves.standard),
          child: child,
        );
      },
    );
  }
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

String _cellShortName(MultiviewController controller, int index) {
  if (index < 0 || index >= controller.cells.length) return '${index + 1}';
  final room = controller.cells[index].room;
  if (room == null) return i18n('multiview_cell_number', args: {'index': '${index + 1}'});
  final nick = room.nick.isEmpty ? room.roomId : room.nick;
  return '${index + 1} · $nick';
}

const List<MultiviewOverlayAnchor> _presetAnchors = [
  MultiviewOverlayAnchor.topRight,
  MultiviewOverlayAnchor.bottomRight,
  MultiviewOverlayAnchor.topLeft,
  MultiviewOverlayAnchor.bottomLeft,
  MultiviewOverlayAnchor.center,
];

// ============================================================================
// PureLive v6.0 Forced-Dark 2-Tab Live-Preview Overlay Sheet (RM-147)
// ============================================================================

class _OverlaySheetHost extends StatelessWidget {
  const new({required this.controller, required this.canPick});

  final MultiviewController controller;
  final bool canPick;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final tokens = LiveColorTokens.of(context);
    final side = size.width > size.height && size.width >= 560;
    final sheet = _TwoTabOverlaySheet(controller: controller, canPick: canPick, showHandle: !side);
    if (side) {
      final width = math.min<double>(420, math.max<double>(320, size.width * 0.48));
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: SizedBox(
          width: width,
          height: size.height,
          child: Material(
            key: const ValueKey('overlay-options'),
            color: tokens.surface,
            elevation: 8,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: AppRadii.panelSideDirectional,
              side: BorderSide(color: tokens.borderSubtle),
            ),
            child: SafeArea(left: false, child: sheet),
          ),
        ),
      );
    }
    final maxHeight = math.min<double>(size.height * 0.84, 720);
    return Align(
      alignment: Alignment.bottomCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 560, maxHeight: maxHeight),
        child: Material(
          key: const ValueKey('overlay-options'),
          color: tokens.surface,
          elevation: 8,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.panelTop,
            side: BorderSide(color: tokens.borderSubtle),
          ),
          child: SafeArea(top: false, child: sheet),
        ),
      ),
    );
  }
}

class _TwoTabOverlaySheet extends StatefulWidget {
  const new({required this.controller, required this.canPick, required this.showHandle});

  final MultiviewController controller;
  final bool canPick;
  final bool showHandle;

  @override
  State<_TwoTabOverlaySheet> createState() => _TwoTabOverlaySheetState();
}

class _TwoTabOverlaySheetState extends State<_TwoTabOverlaySheet> {
  MultiviewController get c => widget.controller;

  /// `0` = Tab 1 (Layout & Canvas), `1` = Tab 2 (Appearance & Style).
  int _tab = 0;

  /// Currently focused auxiliary slot index (`0..4`) for anchor/cell/override controls.
  int _activeSlot = 0;

  /// When `false`, style edits apply to `sharedStyle`; when `true`, to `_activeSlot`.
  bool _editSlotOverride = false;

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

  MultiviewOverlayStyle get _effectiveStyle {
    final cfg = c.overlayConfig;
    if (_editSlotOverride && _activeSlot < cfg.slots.length) {
      return cfg.slots[_activeSlot].styleOverride ?? cfg.sharedStyle;
    }
    return cfg.sharedStyle;
  }

  Future<void> _applyStyle(MultiviewOverlayStyle Function(MultiviewOverlayStyle) change) => _run(() {
    final cfg = c.overlayConfig;
    if (!_editSlotOverride) {
      return c.setOverlayConfig(cfg.copyWith(sharedStyle: change(cfg.sharedStyle), presetId: 'custom'));
    }
    return c.setOverlayConfig(
      cfg.copyWith(
        presetId: 'custom',
        slots: [
          for (final (i, slot) in cfg.slots.indexed)
            if (i == _activeSlot) slot.copyWith(styleOverride: change(slot.styleOverride ?? cfg.sharedStyle)) else slot,
        ],
      ),
    );
  });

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

  Future<void> _assignSlotCell(int slotIndex, int cellIndex) => _run(() {
    final current = c.overlayConfig;
    final old = current.slots[slotIndex].cellIndex;
    return c.setOverlayConfig(
      current.copyWith(
        presetId: 'custom',
        slots: [
          for (final (i, slot) in current.slots.indexed)
            if (i == slotIndex)
              slot.copyWith(cellIndex: cellIndex)
            else if (slot.cellIndex == cellIndex)
              slot.copyWith(cellIndex: old, clearCellIndex: old == null)
            else
              slot,
        ],
      ),
    );
  });

  void _pickRoom(int cellIndex) {
    if (cellIndex < 0 || cellIndex >= c.cells.length) return;
    Navigator.of(context).pop(c.cells[cellIndex].id);
  }

  Widget _card(LiveColorTokens tokens, List<Widget> children) => Material(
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

  Widget _sliderRow({
    required String keyName,
    required String title,
    required double value,
    required double min,
    required double max,
    required String display,
    required ValueChanged<double>? onChanged,
    int? divisions,
  }) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final scheme = theme.colorScheme;
    final enabled = onChanged != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.bodyMedium?.regular.copyWith(color: enabled ? tokens.ink : tokens.inkMuted),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              DecoratedBox(
                decoration: BoxDecoration(color: tokens.brandSoft, borderRadius: AppRadii.sm),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 2),
                  child: Text(
                    display,
                    key: ValueKey('$keyName-value'),
                    style: theme.textTheme.bodySmall?.emphasis.tabular.copyWith(
                      color: enabled ? scheme.primary : tokens.inkMuted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Slider(
            key: ValueKey(keyName),
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            semanticFormatterCallback: (_) => '$title $display',
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildLayoutTab(ThemeData theme, LiveColorTokens tokens) {
    final cfg = c.overlayConfig;
    final projection = c.overlayProjection;
    final slotCount = cfg.slots.length;
    if (_activeSlot >= slotCount) _activeSlot = 0;
    final activeSlot = cfg.slots[_activeSlot];
    final activePlacement = projection?.auxiliaries.where((p) => p.slotIndex == _activeSlot).firstOrNull;
    final mainIndex = projection?.mainIndex ?? cfg.mainIndex;
    final style = _effectiveStyle;
    final canEnableSlot = activeSlot.enabled || cfg.requestedAuxCount < c.maxOverlayAux;

    return [
      _card(tokens, [
        SwitchListTile(
          key: const ValueKey('overlay-enabled'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(
            i18n('multiview_overlay_enabled'),
            style: theme.textTheme.bodyLarge?.emphasis.copyWith(color: tokens.ink),
          ),
          subtitle: Text(
            i18n('multiview_overlay_limit', args: {'count': '${c.maxOverlayAux}'}),
            style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
          ),
          value: cfg.enabled,
          onChanged: _busy ? null : (value) => unawaited(_run(() => c.setOverlayEnabled(enabled: value))),
        ),
      ]),
      const SizedBox(height: AppSpacing.sm),
      // Live 9-Point Anchor Preview Canvas (Sheet 08 & Sheet 20)
      _AnchorPreviewCanvas(
        controller: c,
        activeSlot: _activeSlot,
        onSelectSlot: (slot) => setState(() => _activeSlot = slot),
        onSelectAnchor: _busy ? null : (anchor) => unawaited(_run(() => c.setOverlayAnchor(_activeSlot, anchor))),
      ),
      const SizedBox(height: AppSpacing.sm),
      // Presets + Count + Active Slot Switcher (ZERO nested modals)
      _card(tokens, [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                i18n('multiview_overlay_presets'),
                style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final id in const ['singleCorner', 'fourCorners', 'fivePoints'])
                    AppChip(
                      key: ValueKey('overlay-preset-$id'),
                      label: i18n('multiview_overlay_preset_$id'),
                      selected: cfg.presetId == id,
                      onSelected: _busy ? null : () => unawaited(_applyPreset(id)),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (c.maxOverlayAux >= 1)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i18n('multiview_overlay_count'),
                  style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (var n = 1; n <= c.maxOverlayAux; n++)
                      AppChip(
                        key: ValueKey('overlay-count-$n'),
                        label: '$n',
                        selected: cfg.requestedAuxCount == n,
                        onSelected: _busy ? null : () => unawaited(_run(() => c.setOverlayAuxCount(n))),
                      ),
                  ],
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      i18n('multiview_overlay_select_main'),
                      style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
                    ),
                  ),
                  if (widget.canPick && projection != null)
                    TextButton.icon(
                      key: const ValueKey('overlay-main-room'),
                      onPressed: _busy ? null : () => _pickRoom(projection.mainIndex),
                      icon: const Icon(AppIcons.changeRoom, size: AppIconSizes.sm),
                      label: Text(i18n('multiview_change_room')),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  for (var i = 0; i < c.cells.length; i++)
                    AppChip(
                      key: ValueKey('overlay-main-cell-$i'),
                      label: _cellShortName(c, i),
                      selected: mainIndex == i,
                      onSelected: _busy || !cfg.enabled ? null : () => unawaited(_run(() => c.setOverlayMain(i))),
                    ),
                ],
              ),
            ],
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.sm),
      // Active Auxiliary Slot Editor (Inline chips + toggle + direct pick)
      _card(tokens, [
        Padding(
          padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, AppSpacing.xs),
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              for (var i = 0; i < cfg.slots.length; i++)
                AppChip(
                  key: ValueKey('overlay-select-slot-$i'),
                  label: i18n('multiview_overlay_aux', args: {'index': '${i + 1}'}),
                  selected: _activeSlot == i,
                  onSelected: () => setState(() => _activeSlot = i),
                ),
            ],
          ),
        ),
        SwitchListTile(
          key: ValueKey('overlay-slot-$_activeSlot'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(
            i18n('multiview_overlay_aux', args: {'index': '${_activeSlot + 1}'}),
            style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: tokens.ink),
          ),
          subtitle: Text(
            _anchorName(activeSlot.anchor),
            style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
          ),
          value: activeSlot.enabled,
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
        if (activeSlot.enabled) ...[
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i18n('multiview_overlay_position'),
                  style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
                ),
                const SizedBox(height: AppSpacing.xs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final anchor in MultiviewOverlayAnchor.values)
                      AppChip(
                        key: ValueKey('overlay-slot-$_activeSlot-anchor-${anchor.name}'),
                        label: _anchorName(anchor),
                        selected: activeSlot.anchor == anchor,
                        onSelected: _busy ? null : () => unawaited(_run(() => c.setOverlayAnchor(_activeSlot, anchor))),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        i18n('multiview_overlay_select_cell'),
                        style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
                      ),
                    ),
                    if (widget.canPick && activePlacement != null)
                      TextButton.icon(
                        key: ValueKey('overlay-slot-$_activeSlot-room'),
                        onPressed: _busy ? null : () => _pickRoom(activePlacement.cellIndex),
                        icon: const Icon(AppIcons.changeRoom, size: AppIconSizes.sm),
                        label: Text(i18n('multiview_change_room')),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (var i = 0; i < c.cells.length; i++)
                      if (i != mainIndex)
                        AppChip(
                          key: ValueKey('overlay-slot-$_activeSlot-cell-$i'),
                          label: _cellShortName(c, i),
                          selected: (activePlacement?.cellIndex ?? activeSlot.cellIndex) == i,
                          onSelected: _busy || !cfg.enabled ? null : () => unawaited(_assignSlotCell(_activeSlot, i)),
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ]),
      const SizedBox(height: AppSpacing.sm),
      // Shape Segmented + Size / Radius / Margin Inline Sliders (RM-147)
      _card(tokens, [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                i18n('multiview_overlay_shape'),
                style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
              ),
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<MultiviewOverlayShape>(
                  key: const ValueKey('overlay-style-shape'),
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    shape: const RoundedRectangleBorder(borderRadius: AppRadii.sm),
                    visualDensity: const VisualDensity(horizontal: -2, vertical: -1),
                  ),
                  selected: {style.shape},
                  onSelectionChanged: _busy
                      ? null
                      : (selection) {
                          if (selection.isNotEmpty) {
                            unawaited(_applyStyle((s) => s.copyWith(shape: selection.first)));
                          }
                        },
                  segments: [
                    for (final shape in MultiviewOverlayShape.values)
                      ButtonSegment(
                        value: shape,
                        label: Text(
                          _shapeName(shape),
                          key: ValueKey('overlay-shape-${shape.name}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                i18n('multiview_overlay_size_hint'),
                style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
              ),
            ],
          ),
        ),
        _sliderRow(
          keyName: 'overlay-style-size',
          title: i18n('multiview_overlay_size'),
          value: (style.scale * 100).roundToDouble(),
          min: 10,
          max: 45,
          divisions: 35,
          display: '${(style.scale * 100).round()}%',
          onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(scale: v.round() / 100))),
        ),
        if (style.shape == MultiviewOverlayShape.rounded)
          _sliderRow(
            keyName: 'overlay-style-radius',
            title: i18n('multiview_overlay_radius'),
            value: style.radius,
            min: 0,
            max: 48,
            divisions: 24,
            display: '${style.radius.round()} px',
            onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(radius: v.roundToDouble()))),
          ),
        SwitchListTile(
          key: const ValueKey('overlay-style-inset'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(
            i18n('multiview_overlay_inset'),
            style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
          ),
          value: style.inset,
          onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(inset: v))),
        ),
        if (style.inset)
          _sliderRow(
            keyName: 'overlay-style-margin',
            title: i18n('multiview_overlay_margin'),
            value: style.margin,
            min: 0,
            max: 48,
            divisions: 24,
            display: '${style.margin.round()} px',
            onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(margin: v.roundToDouble()))),
          ),
      ]),
      const SizedBox(height: AppSpacing.sm),
      // Inline Danmaku Scope & Per-Cell Toggles
      _card(tokens, [
        SwitchListTile(
          key: const ValueKey('overlay-danmaku-master'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(i18n('danmaku'), style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: tokens.ink)),
          subtitle: Text(
            i18n('multiview_overlay_danmaku_hint'),
            style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
          ),
          value: c.danmakuEnabled,
          onChanged: (value) => c.setDanmakuEnabled(enabled: value),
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
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: [
                  AppChip(
                    key: const ValueKey('overlay-danmaku-scope-main'),
                    label: i18n('multiview_overlay_danmaku_main'),
                    selected: c.danmakuScope == MultiviewDanmakuScope.selected,
                    onSelected: () => c.setDanmakuScope(MultiviewDanmakuScope.selected),
                  ),
                  AppChip(
                    key: const ValueKey('overlay-danmaku-scope-visible'),
                    label: i18n('multiview_overlay_danmaku_visible'),
                    selected: c.danmakuScope == MultiviewDanmakuScope.all,
                    onSelected: () => c.setDanmakuScope(MultiviewDanmakuScope.all),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (projection != null)
          SwitchListTile(
            key: const ValueKey('overlay-main-danmaku'),
            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            title: Text(
              "${i18n('multiview_overlay_main')} · ${i18n('danmaku')}",
              style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
            ),
            value: c.cells[projection.mainIndex].danmakuEnabled,
            onChanged: (value) => c.setCellDanmakuEnabled(projection.mainIndex, enabled: value),
          ),
        if (activePlacement != null)
          SwitchListTile(
            key: ValueKey('overlay-slot-$_activeSlot-danmaku'),
            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            title: Text(
              "${i18n('multiview_overlay_aux', args: {'index': '${_activeSlot + 1}'})} · ${i18n('danmaku')}",
              style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
            ),
            value: c.cells[activePlacement.cellIndex].danmakuEnabled,
            onChanged: (value) => c.setCellDanmakuEnabled(activePlacement.cellIndex, enabled: value),
          ),
      ]),
    ];
  }

  List<Widget> _buildStyleTab(ThemeData theme, LiveColorTokens tokens) {
    final cfg = c.overlayConfig;
    final slot = cfg.slots[_activeSlot];
    final style = _effectiveStyle;
    final scheme = theme.colorScheme;
    final currentBorderColor = style.borderArgb == null ? scheme.primary : Color(style.borderArgb!);

    return [
      // Style Scope Selector (Shared vs Per-Slot Override — ZERO nested _stylePage dialog)
      _card(tokens, [
        Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: [
              AppChip(
                key: const ValueKey('overlay-scope-shared'),
                label: i18n('multiview_overlay_shared_style'),
                selected: !_editSlotOverride,
                onSelected: () => setState(() => _editSlotOverride = false),
              ),
              AppChip(
                key: const ValueKey('overlay-scope-slot'),
                label:
                    "${i18n('multiview_overlay_aux', args: {'index': '${_activeSlot + 1}'})} · ${i18n('multiview_overlay_custom_style')}",
                selected: _editSlotOverride,
                onSelected: () => setState(() => _editSlotOverride = true),
              ),
            ],
          ),
        ),
        if (_editSlotOverride)
          SwitchListTile(
            key: const ValueKey('overlay-style-override'),
            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            title: Text(
              i18n('multiview_overlay_custom_style'),
              style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
            ),
            subtitle: Text(
              slot.styleOverride == null
                  ? i18n('multiview_overlay_inherit_style')
                  : i18n('multiview_overlay_custom_style'),
              style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
            ),
            value: slot.styleOverride != null,
            onChanged: _busy
                ? null
                : (value) => unawaited(
                    _run(() {
                      final current = c.overlayConfig;
                      return c.setOverlayConfig(
                        current.copyWith(
                          presetId: 'custom',
                          slots: [
                            for (final (i, item) in current.slots.indexed)
                              if (i == _activeSlot)
                                item.copyWith(styleOverride: current.sharedStyle, clearStyle: !value)
                              else
                                item,
                          ],
                        ),
                      );
                    }),
                  ),
          ),
      ]),
      const SizedBox(height: AppSpacing.sm),
      // Inline Border Toggle + Stepper + Shared DanmakuColorPalette (ZERO showNumberDialog/showColorDialog)
      _card(tokens, [
        SwitchListTile(
          key: const ValueKey('overlay-style-border'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(
            i18n('multiview_overlay_border'),
            style: theme.textTheme.bodyMedium?.emphasis.copyWith(color: tokens.ink),
          ),
          value: style.borderEnabled,
          onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(borderEnabled: v))),
        ),
        if (style.borderEnabled) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    i18n('multiview_overlay_border_width'),
                    style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
                  ),
                ),
                _BorderWidthStepper(
                  key: const ValueKey('overlay-style-border-width'),
                  value: style.borderWidth,
                  enabled: !_busy,
                  onChanged: (next) => unawaited(_applyStyle((s) => s.copyWith(borderWidth: next))),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        i18n('multiview_overlay_border_color'),
                        style: theme.textTheme.bodySmall?.emphasis.copyWith(color: tokens.inkSecondary),
                      ),
                    ),
                    AppChip(
                      key: const ValueKey('overlay-style-theme-color'),
                      label: i18n('multiview_overlay_theme_color'),
                      selected: style.borderArgb == null,
                      onSelected: _busy ? null : () => unawaited(_applyStyle((s) => s.copyWith(clearBorderArgb: true))),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                DanmakuColorPalette(
                  current: currentBorderColor,
                  onChanged: (color) {
                    if (!_busy) unawaited(_applyStyle((s) => s.copyWith(borderArgb: color.toARGB32())));
                  },
                ),
              ],
            ),
          ),
        ],
      ]),
      const SizedBox(height: AppSpacing.sm),
      // Opacity Slider + Show Badge Toggle + Compact Danmaku Toggle
      _card(tokens, [
        _sliderRow(
          keyName: 'overlay-style-opacity',
          title: i18n('local_danmaku_opacity'),
          value: (style.opacity * 100).roundToDouble(),
          min: 30,
          max: 100,
          divisions: 14,
          display: '${(style.opacity * 100).round()}%',
          onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(opacity: v.round() / 100))),
        ),
        SwitchListTile(
          key: const ValueKey('overlay-style-show-badge'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(
            '${i18n('multiview_cell_number', args: {'index': '1'})} · ${i18n('multiview_audio_focus_badge')}',
            style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
          ),
          value: style.showBadge,
          onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(showBadge: v))),
        ),
        SwitchListTile(
          key: const ValueKey('overlay-style-compact-danmaku'),
          contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
          title: Text(
            i18n('multiview_overlay_compact_danmaku'),
            style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.ink),
          ),
          value: style.compactDanmaku,
          onChanged: _busy ? null : (v) => unawaited(_applyStyle((s) => s.copyWith(compactDanmaku: v))),
        ),
      ]),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final content = _tab == 0 ? _buildLayoutTab(theme, tokens) : _buildStyleTab(theme, tokens);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showHandle)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: AppSpacing.xxs),
                child: Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.inkSecondary.withValues(alpha: 0.36),
                      borderRadius: AppRadii.pill,
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.xs, AppSpacing.xs, AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          i18n('multiview_overlay'),
                          style: theme.textTheme.titleLarge?.emphasis.copyWith(color: tokens.ink),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          i18n('multiview_overlay_hint'),
                          style: theme.textTheme.bodySmall?.regular.copyWith(color: tokens.inkSecondary),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('overlay-options-close'),
                    tooltip: i18n('close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(AppIcons.close, size: AppIconSizes.md),
                  ),
                ],
              ),
            ),
            // 2-Tab Segmented Switcher (布局与画面 | 外观样式)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.sm),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tokens.surface2,
                  borderRadius: AppRadii.md,
                  border: Border.all(color: tokens.borderSubtle),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Row(
                    children: [
                      Expanded(
                        child: _SheetTabPill(
                          key: const ValueKey('overlay-tab-layout'),
                          label: i18n('tv_multiview_layout'),
                          selected: _tab == 0,
                          onTap: () => setState(() => _tab = 0),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xxs),
                      Expanded(
                        child: _SheetTabPill(
                          key: const ValueKey('overlay-tab-style'),
                          label: i18n('settings_appearance'),
                          selected: _tab == 1,
                          onTap: () => setState(() => _tab = 1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
            Expanded(
              child: ListView(
                key: const ValueKey('overlay-options-scroll'),
                padding: const EdgeInsets.all(AppSpacing.md),
                children: [
                  if (_error case final error?) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          key: const ValueKey('overlay-options-error'),
                          style: theme.textTheme.bodyMedium?.regular.copyWith(color: tokens.error),
                        ),
                      ),
                    ),
                  ],
                  ...content,
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SheetTabPill extends StatelessWidget {
  const new({required this.label, required this.selected, required this.onTap, super.key});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final ink = selected ? InkOnColor.contrastOn(tokens.brand) : tokens.inkSecondary;
    return Material(
      color: selected ? tokens.brand : OnVideoColors.clear,
      borderRadius: AppRadii.sm,
      child: InkWell(
        borderRadius: AppRadii.sm,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: AppSpacing.xxs),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive 9-point anchor preview canvas (Sheet 08 & Sheet 20): draws the
/// real configured main + auxiliary shapes live and lets users move the active
/// auxiliary slot across all 5 legal anchors with one tap.
class _AnchorPreviewCanvas extends StatelessWidget {
  const new({
    required this.controller,
    required this.activeSlot,
    required this.onSelectSlot,
    required this.onSelectAnchor,
  });

  final MultiviewController controller;
  final int activeSlot;
  final ValueChanged<int> onSelectSlot;
  final ValueChanged<MultiviewOverlayAnchor>? onSelectAnchor;

  static const List<(Alignment, MultiviewOverlayAnchor?)> _gridPoints = [
    (Alignment.topLeft, MultiviewOverlayAnchor.topLeft),
    (Alignment.topCenter, null),
    (Alignment.topRight, MultiviewOverlayAnchor.topRight),
    (Alignment.centerLeft, null),
    (Alignment.center, MultiviewOverlayAnchor.center),
    (Alignment.centerRight, null),
    (Alignment.bottomLeft, MultiviewOverlayAnchor.bottomLeft),
    (Alignment.bottomCenter, null),
    (Alignment.bottomRight, MultiviewOverlayAnchor.bottomRight),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final cfg = controller.overlayConfig;
    final mainIndex = controller.overlayProjection?.mainIndex ?? cfg.mainIndex;
    final previewProjection = MultiviewOverlayProjection(
      mainCellId: mainIndex,
      mainIndex: mainIndex,
      auxiliaries: [
        for (final (i, slot) in cfg.slots.indexed)
          if (slot.enabled)
            MultiviewOverlayPlacement(
              slotIndex: i,
              cellId: 100 + i,
              cellIndex: slot.cellIndex ?? (i + 1),
              anchor: slot.anchor,
              style: slot.styleOverride ?? cfg.sharedStyle,
            ),
      ],
      parkedCellIds: const {},
      revision: 0,
    );
    return AspectRatio(
      key: const ValueKey('overlay-anchor-preview'),
      aspectRatio: 16 / 9,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: OnVideoColors.stage,
          ),
          borderRadius: AppRadii.md,
          border: Border.all(color: tokens.borderStrong),
        ),
        child: ClipRRect(
          borderRadius: AppRadii.md,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final rect = Offset.zero & constraints.biggest;
              final geometry = MultiviewOverlayGeometry.of(mainRect: rect, projection: previewProjection);
              final activeAnchor = cfg.slots[activeSlot].anchor;
              final occupiedAnchors = {for (final frame in geometry.auxiliaries) frame.placement.anchor};
              return Stack(
                children: [
                  Positioned(
                    left: AppSpacing.xs,
                    top: AppSpacing.xs,
                    child: DecoratedBox(
                      decoration: const BoxDecoration(color: OnVideoColors.scrim, borderRadius: AppRadii.xs),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text(
                          '${i18n('multiview_overlay_main')} · ${i18n('multiview_cell_number', args: {'index': '${mainIndex + 1}'})}',
                          style: theme.textTheme.bodySmall?.emphasis.copyWith(color: OnVideoColors.foreground),
                        ),
                      ),
                    ),
                  ),
                  // 9-point visual guide dots + 5 interactive anchor targets
                  for (final (alignment, anchor) in _gridPoints)
                    Align(
                      alignment: alignment,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: anchor == null
                            ? const DecoratedBox(
                                decoration: BoxDecoration(shape: BoxShape.circle, color: OnVideoColors.borderSubtle),
                                child: SizedBox.square(dimension: 5),
                              )
                            : Tooltip(
                                message: _anchorName(anchor),
                                child: InkWell(
                                  key: ValueKey('overlay-anchor-${anchor.name}'),
                                  customBorder: const CircleBorder(),
                                  onTap: onSelectAnchor == null ? null : () => onSelectAnchor!(anchor),
                                  child: SizedBox.square(
                                    dimension: 24,
                                    child: occupiedAnchors.contains(anchor)
                                        ? null
                                        : Center(
                                            child: DecoratedBox(
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: activeAnchor == anchor
                                                    ? tokens.brand
                                                    : OnVideoColors.surfaceChip,
                                                border: Border.all(
                                                  color: activeAnchor == anchor
                                                      ? OnVideoColors.foreground
                                                      : OnVideoColors.borderStrong,
                                                  width: activeAnchor == anchor ? 1.5 : 1,
                                                ),
                                              ),
                                              child: SizedBox.square(dimension: activeAnchor == anchor ? 12 : 8),
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  // Live miniature previews of every enabled auxiliary slot
                  for (final frame in geometry.auxiliaries)
                    Positioned.fromRect(
                      rect: frame.rect,
                      child: _PreviewAuxFrame(
                        slotIndex: frame.placement.slotIndex,
                        style: frame.placement.style,
                        selected: frame.placement.slotIndex == activeSlot,
                        onTap: () => onSelectSlot(frame.placement.slotIndex),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _PreviewAuxFrame extends StatelessWidget {
  const new({required this.slotIndex, required this.style, required this.selected, required this.onTap});

  final int slotIndex;
  final MultiviewOverlayStyle style;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final isCircle = style.shape == MultiviewOverlayShape.circle;
    final radius = isCircle
        ? AppRadii.pill
        : style.shape == MultiviewOverlayShape.rounded
        ? BorderRadius.circular(math.min(style.radius, 16))
        : BorderRadius.zero;
    final borderColor = selected
        ? tokens.brand
        : style.borderEnabled
        ? (style.borderArgb == null ? OnVideoColors.foreground : Color(style.borderArgb!))
        : OnVideoColors.borderStrong;
    final borderWidth = selected
        ? 2.0
        : (style.borderEnabled ? math.max<double>(1, style.borderWidth.clamp(1, 3)) : 1.0);
    final Widget box = GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? tokens.brandSoft : OnVideoColors.scrim,
          shape: isCircle ? BoxShape.circle : BoxShape.rectangle,
          borderRadius: isCircle ? null : radius,
          border: Border.all(color: borderColor, width: borderWidth),
        ),
        child: Center(
          child: style.showBadge
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    color: selected ? tokens.brand : OnVideoColors.scrim,
                    borderRadius: AppRadii.pill,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    child: Text(
                      '${slotIndex + 2}',
                      style: theme.textTheme.bodySmall?.emphasis.tabular.copyWith(
                        color: selected ? InkOnColor.contrastOn(tokens.brand) : OnVideoColors.foreground,
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ),
    );
    final opacity = style.opacity.clamp(0.3, 1.0);
    return opacity < 0.999 ? Opacity(opacity: opacity, child: box) : box;
  }
}

class _BorderWidthStepper extends StatelessWidget {
  const new({required this.value, required this.enabled, required this.onChanged, super.key});

  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = LiveColorTokens.of(context);
    final canDec = enabled && value > 0;
    final canInc = enabled && value < 8;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surface,
        borderRadius: AppRadii.sm,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            key: const ValueKey('overlay-border-dec'),
            tooltip: i18n('decrease_value', args: {'label': i18n('multiview_overlay_border_width')}),
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            onPressed: canDec ? () => onChanged(((value - 0.5).clamp(0.0, 8.0) * 2).round() / 2) : null,
            icon: const Icon(AppIcons.decrease),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              '${value.toStringAsFixed(1)} px',
              key: const ValueKey('overlay-border-width-value'),
              style: theme.textTheme.bodyMedium?.emphasis.tabular.copyWith(color: tokens.ink),
            ),
          ),
          IconButton(
            key: const ValueKey('overlay-border-inc'),
            tooltip: i18n('increase_value', args: {'label': i18n('multiview_overlay_border_width')}),
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            onPressed: canInc ? () => onChanged(((value + 0.5).clamp(0.0, 8.0) * 2).round() / 2) : null,
            icon: const Icon(AppIcons.increase),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Android TV D-Pad Overlay Controls (preserved cleanly for Wave 3 TV Suite)
// ============================================================================

Future<T?> _tvChoice<T>(BuildContext context, String title, T current, List<(T, String)> values) => showTvChoice<T>(
  context,
  title: title,
  current: current,
  options: [for (final item in values) TvChoice(value: item.$1, label: item.$2)],
);

class _TvOverlayControls extends StatefulWidget {
  const new({required this.controller, required this.canPick, this.styleSlot});
  final MultiviewController controller;
  final bool canPick;
  final int? styleSlot;
  @override
  State<_TvOverlayControls> createState() => _TvOverlayControlsState();
}

class _TvOverlayControlsState extends State<_TvOverlayControls> {
  MultiviewController get c => widget.controller;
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

  Widget _note(String text, {Key? key}) => TvDialogText(text, key: key);
  Widget _button(String key, String text, VoidCallback? action) =>
      TvButton(key: ValueKey(key), label: text, onTap: action);
  Widget _row(String key, String label, String? description, VoidCallback? action) =>
      TvOptionRow(key: ValueKey(key), label: label, description: description, onTap: action);
  Widget _switch(String key, String label, bool value, ValueChanged<bool>? changed) => Semantics(
    toggled: value,
    child: TvOptionRow(
      key: ValueKey(key),
      label: label,
      current: value,
      onTap: changed == null ? null : () => changed(!value),
    ),
  );

  Future<void> _number(
    String title,
    int current,
    int min,
    int max,
    List<int> presets,
    Future<void> Function(int) set, {
    String suffix = '',
  }) async {
    final value = await showNumberDialog(
      context: context,
      title: title,
      current: current,
      presets: presets.where((v) => v >= min && v <= max).toList(),
      min: min,
      max: max,
      label: (v) => '$v$suffix',
    );
    if (mounted && value != null) await set(value);
  }

  Future<void> _stylePage(int slot) => showTvDialog<void>(
    context,
    builder: (dialog) => TvSettingsStyle(
      child: _TvOverlayControls(controller: c, canPick: false, styleSlot: slot),
    ),
  );

  Future<void> _preset() async {
    final value = await _tvChoice<String>(context, i18n('multiview_overlay_presets'), c.overlayConfig.presetId, [
      for (final id in const ['singleCorner', 'fourCorners', 'fivePoints']) (id, i18n('multiview_overlay_preset_$id')),
    ]);
    if (!mounted || value == null) return;
    final count =
        (value == 'singleCorner'
                ? 1
                : value == 'fourCorners'
                ? 4
                : 5)
            .clamp(0, c.maxOverlayAux);
    await _run(
      () => c.setOverlayConfig(
        c.overlayConfig.copyWith(
          presetId: value,
          sharedStyle: const MultiviewOverlayStyle(),
          slots: [
            for (final (i, slot) in c.overlayConfig.slots.indexed)
              slot.copyWith(enabled: i < count, anchor: _presetAnchors[i], clearStyle: true),
          ],
        ),
      ),
    );
  }

  Future<void> _main() async {
    final value = await _tvChoice<int>(
      context,
      i18n('multiview_overlay_select_main'),
      c.overlayProjection?.mainIndex ?? c.overlayConfig.mainIndex,
      [for (var i = 0; i < c.cells.length; i++) (i, _cellName(c, i))],
    );
    if (mounted && value != null) await _run(() => c.setOverlayMain(value));
  }

  Future<void> _slotCell(int slotIndex) async {
    final cfg = c.overlayConfig;
    final value = await _tvChoice<int>(
      context,
      i18n('multiview_overlay_select_cell'),
      cfg.slots[slotIndex].cellIndex ?? -1,
      [
        for (var i = 0; i < c.cells.length; i++)
          if (i != (c.overlayProjection?.mainIndex ?? cfg.mainIndex)) (i, _cellName(c, i)),
      ],
    );
    if (!mounted || value == null) return;
    await _run(() {
      final current = c.overlayConfig;
      final old = current.slots[slotIndex].cellIndex;
      return c.setOverlayConfig(
        current.copyWith(
          presetId: 'custom',
          slots: [
            for (final (i, slot) in current.slots.indexed)
              if (i == slotIndex)
                slot.copyWith(cellIndex: value)
              else if (slot.cellIndex == value)
                slot.copyWith(cellIndex: old, clearCellIndex: old == null)
              else
                slot,
          ],
        ),
      );
    });
  }

  void _pick(int cellIndex) {
    if (cellIndex < 0 || cellIndex >= c.cells.length) return;
    Navigator.pop(context, c.cells[cellIndex].id);
  }

  Future<void> _danmakuScope() async {
    final value = await _tvChoice<MultiviewDanmakuScope>(context, i18n('multiview_danmaku_scope'), c.danmakuScope, [
      (MultiviewDanmakuScope.selected, i18n('multiview_overlay_danmaku_main')),
      (MultiviewDanmakuScope.all, i18n('multiview_overlay_danmaku_visible')),
    ]);
    if (mounted && value != null) c.setDanmakuScope(value);
  }

  List<Widget> _mainRows() {
    final cfg = c.overlayConfig;
    final projection = c.overlayProjection;
    return [
      _note(i18n('multiview_overlay_hint')),
      _note(i18n('multiview_overlay_limit', args: {'count': '${c.maxOverlayAux}'})),
      _switch(
        'overlay-enabled',
        i18n('multiview_overlay_enabled'),
        cfg.enabled,
        _busy ? null : (value) => unawaited(_run(() => c.setOverlayEnabled(enabled: value))),
      ),
      _row(
        'overlay-presets',
        i18n('multiview_overlay_presets'),
        i18n('multiview_overlay_preset_${cfg.presetId}'),
        _busy ? null : () => unawaited(_preset()),
      ),
      _row(
        'overlay-count',
        i18n('multiview_overlay_count'),
        '${cfg.requestedAuxCount.clamp(0, c.maxOverlayAux)}',
        _busy || c.maxOverlayAux < 1
            ? null
            : () => unawaited(
                _number(
                  i18n('multiview_overlay_count'),
                  cfg.requestedAuxCount.clamp(1, c.maxOverlayAux),
                  1,
                  c.maxOverlayAux,
                  [1, 2, 3, 4, 5],
                  (value) => _run(() => c.setOverlayAuxCount(value)),
                ),
              ),
      ),
      _row(
        'overlay-main',
        i18n('multiview_overlay_select_main'),
        _cellName(c, projection?.mainIndex ?? cfg.mainIndex),
        _busy || !cfg.enabled ? null : () => unawaited(_main()),
      ),
      if (widget.canPick)
        _row(
          'overlay-main-room',
          i18n('multiview_overlay_select_main_room'),
          _cellName(c, projection?.mainIndex ?? cfg.mainIndex),
          _busy || projection == null ? null : () => _pick(projection.mainIndex),
        ),
      _row(
        'overlay-shared-style',
        i18n('multiview_overlay_shared_style'),
        null,
        _busy ? null : () => unawaited(_stylePage(-1)),
      ),
      _switch(
        'overlay-danmaku-master',
        i18n('danmaku'),
        c.danmakuEnabled,
        (value) => c.setDanmakuEnabled(enabled: value),
      ),
      _note(i18n('multiview_overlay_danmaku_hint')),
      _row(
        'overlay-danmaku-scope',
        i18n('multiview_danmaku_scope'),
        i18n(
          c.danmakuScope == MultiviewDanmakuScope.all
              ? 'multiview_overlay_danmaku_visible'
              : 'multiview_overlay_danmaku_main',
        ),
        () => unawaited(_danmakuScope()),
      ),
      if (projection != null)
        _switch(
          'overlay-main-danmaku',
          "${i18n('multiview_overlay_main')} · ${i18n('danmaku')}",
          c.cells[projection.mainIndex].danmakuEnabled,
          (value) => c.setCellDanmakuEnabled(projection.mainIndex, enabled: value),
        ),
      for (final (slotIndex, slot) in cfg.slots.indexed) ..._slotRows(slotIndex, slot),
    ];
  }

  List<Widget> _slotRows(int index, MultiviewOverlaySlot slot) {
    final cfg = c.overlayConfig;
    final placement = c.overlayProjection?.auxiliaries.where((p) => p.slotIndex == index).firstOrNull;
    final label = i18n('multiview_overlay_aux', args: {'index': '${index + 1}'});
    final canEnable = slot.enabled || cfg.requestedAuxCount < c.maxOverlayAux;
    return [
      const Divider(),
      _switch(
        'overlay-slot-$index',
        label,
        slot.enabled,
        _busy || !canEnable
            ? null
            : (value) => unawaited(
                _run(
                  () => c.setOverlayConfig(
                    c.overlayConfig.copyWith(
                      presetId: 'custom',
                      slots: [
                        for (final (i, s) in c.overlayConfig.slots.indexed)
                          if (i == index) s.copyWith(enabled: value) else s,
                      ],
                    ),
                  ),
                ),
              ),
      ),
      if (slot.enabled) ...[
        if (placement == null) _note(i18n('multiview_overlay_limit', args: {'count': '${c.maxOverlayAux}'})),
        _row(
          'overlay-slot-$index-cell',
          i18n('multiview_overlay_select_cell'),
          _cellName(c, placement?.cellIndex ?? slot.cellIndex ?? -1),
          _busy || !cfg.enabled || !slot.enabled ? null : () => unawaited(_slotCell(index)),
        ),
        if (widget.canPick)
          _row(
            'overlay-slot-$index-room',
            i18n('multiview_overlay_select_aux'),
            placement == null ? i18n('multiview_overlay_empty') : _cellName(c, placement.cellIndex),
            _busy || placement == null ? null : () => _pick(placement.cellIndex),
          ),
        _row(
          'overlay-slot-$index-anchor',
          i18n('multiview_overlay_position'),
          _anchorName(slot.anchor),
          _busy
              ? null
              : () async {
                  final anchor = await _tvChoice<MultiviewOverlayAnchor>(
                    context,
                    i18n('multiview_overlay_position'),
                    slot.anchor,
                    [for (final a in MultiviewOverlayAnchor.values) (a, _anchorName(a))],
                  );
                  if (mounted && anchor != null) await _run(() => c.setOverlayAnchor(index, anchor));
                },
        ),
        _row(
          'overlay-slot-$index-style',
          i18n('multiview_overlay_custom_style'),
          slot.styleOverride == null ? i18n('multiview_overlay_inherit_style') : null,
          _busy ? null : () => unawaited(_stylePage(index)),
        ),
        if (placement != null)
          _switch(
            'overlay-slot-$index-danmaku',
            "$label · ${i18n('danmaku')}",
            c.cells[placement.cellIndex].danmakuEnabled,
            (value) => c.setCellDanmakuEnabled(placement.cellIndex, enabled: value),
          ),
      ],
    ];
  }

  MultiviewOverlayStyle get _style {
    final index = widget.styleSlot!;
    return index < 0
        ? c.overlayConfig.sharedStyle
        : c.overlayConfig.slots[index].styleOverride ?? c.overlayConfig.sharedStyle;
  }

  Future<void> _changeStyle(MultiviewOverlayStyle Function(MultiviewOverlayStyle) change) => _run(() {
    final cfg = c.overlayConfig;
    final index = widget.styleSlot!;
    if (index < 0) return c.setOverlayConfig(cfg.copyWith(sharedStyle: change(cfg.sharedStyle), presetId: 'custom'));
    return c.setOverlayConfig(
      cfg.copyWith(
        presetId: 'custom',
        slots: [
          for (final (i, slot) in cfg.slots.indexed)
            if (i == index) slot.copyWith(styleOverride: change(slot.styleOverride ?? cfg.sharedStyle)) else slot,
        ],
      ),
    );
  });

  List<Widget> _styleRows() {
    final style = _style;
    final index = widget.styleSlot!;
    return [
      if (index >= 0)
        _switch(
          'overlay-style-override',
          i18n('multiview_overlay_custom_style'),
          c.overlayConfig.slots[index].styleOverride != null,
          _busy
              ? null
              : (value) => unawaited(
                  _run(() {
                    final cfg = c.overlayConfig;
                    return c.setOverlayConfig(
                      cfg.copyWith(
                        presetId: 'custom',
                        slots: [
                          for (final (i, slot) in cfg.slots.indexed)
                            if (i == index) slot.copyWith(styleOverride: cfg.sharedStyle, clearStyle: !value) else slot,
                        ],
                      ),
                    );
                  }),
                ),
        ),
      _note(i18n('multiview_overlay_size_hint')),
      _row(
        'overlay-style-size',
        i18n('multiview_overlay_size'),
        '${(style.scale * 100).round()}%',
        _busy
            ? null
            : () => unawaited(
                _number(
                  i18n('multiview_overlay_size'),
                  (style.scale * 100).round(),
                  10,
                  45,
                  [15, 20, 28, 35, 45],
                  (value) => _changeStyle((s) => s.copyWith(scale: value / 100)),
                  suffix: '%',
                ),
              ),
      ),
      _row(
        'overlay-style-shape',
        i18n('multiview_overlay_shape'),
        _shapeName(style.shape),
        _busy
            ? null
            : () async {
                final value = await _tvChoice<MultiviewOverlayShape>(
                  context,
                  i18n('multiview_overlay_shape'),
                  style.shape,
                  [for (final s in MultiviewOverlayShape.values) (s, _shapeName(s))],
                );
                if (mounted && value != null) await _changeStyle((s) => s.copyWith(shape: value));
              },
      ),
      if (style.shape == MultiviewOverlayShape.rounded)
        _row(
          'overlay-style-radius',
          i18n('multiview_overlay_radius'),
          '${style.radius.round()}',
          _busy
              ? null
              : () => unawaited(
                  _number(i18n('multiview_overlay_radius'), style.radius.round(), 0, 96, [
                    0,
                    4,
                    8,
                    16,
                    24,
                    48,
                  ], (value) => _changeStyle((s) => s.copyWith(radius: value.toDouble()))),
                ),
        ),
      _switch(
        'overlay-style-inset',
        i18n('multiview_overlay_inset'),
        style.inset,
        _busy ? null : (value) => unawaited(_changeStyle((s) => s.copyWith(inset: value))),
      ),
      if (style.inset)
        _row(
          'overlay-style-margin',
          i18n('multiview_overlay_margin'),
          '${style.margin.round()}',
          _busy
              ? null
              : () => unawaited(
                  _number(i18n('multiview_overlay_margin'), style.margin.round(), 0, 96, [
                    0,
                    4,
                    8,
                    12,
                    16,
                    24,
                    48,
                  ], (value) => _changeStyle((s) => s.copyWith(margin: value.toDouble()))),
                ),
        ),
      _switch(
        'overlay-style-border',
        i18n('multiview_overlay_border'),
        style.borderEnabled,
        _busy ? null : (value) => unawaited(_changeStyle((s) => s.copyWith(borderEnabled: value))),
      ),
      if (style.borderEnabled) ...[
        _row(
          'overlay-style-border-width',
          i18n('multiview_overlay_border_width'),
          '${style.borderWidth.round()}',
          _busy
              ? null
              : () => unawaited(
                  _number(i18n('multiview_overlay_border_width'), style.borderWidth.round(), 0, 8, [
                    0,
                    1,
                    2,
                    3,
                    4,
                    6,
                    8,
                  ], (value) => _changeStyle((s) => s.copyWith(borderWidth: value.toDouble()))),
                ),
        ),
        _row(
          'overlay-style-color',
          i18n('multiview_overlay_border_color'),
          style.borderArgb == null
              ? i18n('multiview_overlay_theme_color')
              : '#${style.borderArgb!.toRadixString(16).padLeft(8, '0')}',
          _busy
              ? null
              : () async {
                  final value = await showColorDialog(
                    context: context,
                    title: i18n('multiview_overlay_border_color'),
                    current: style.borderArgb == null
                        ? Theme.of(context).colorScheme.primary
                        : Color(style.borderArgb!),
                  );
                  if (mounted && value != null) await _changeStyle((s) => s.copyWith(borderArgb: value.toARGB32()));
                },
        ),
        _button(
          'overlay-style-theme-color',
          i18n('multiview_overlay_theme_color'),
          _busy ? null : () => unawaited(_changeStyle((s) => s.copyWith(clearBorderArgb: true))),
        ),
      ],
      _switch(
        'overlay-style-compact-danmaku',
        i18n('multiview_overlay_compact_danmaku'),
        style.compactDanmaku,
        _busy ? null : (value) => unawaited(_changeStyle((s) => s.copyWith(compactDanmaku: value))),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (context, _) {
      final rows = widget.styleSlot == null ? _mainRows() : _styleRows();
      final title = i18n(
        widget.styleSlot == null
            ? 'multiview_overlay'
            : widget.styleSlot! < 0
            ? 'multiview_overlay_shared_style'
            : 'multiview_overlay_custom_style',
      );
      final body = SizedBox(
        height: MediaQuery.sizeOf(context).height * .68,
        child: CustomScrollView(
          key: const ValueKey('overlay-options-scroll'),
          slivers: [
            if (_error != null)
              SliverToBoxAdapter(
                child: Semantics(liveRegion: true, child: _note(_error!, key: const ValueKey('overlay-options-error'))),
              ),
            SliverList.list(children: rows),
          ],
        ),
      );
      final close = _button('overlay-options-close', i18n('close'), () => Navigator.pop(context));
      return TvDialog(key: const ValueKey('overlay-options'), title: title, width: 760, actions: [close], child: body);
    },
  );
}
