import 'dart:async';

import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/multiview/logic/multiview_controller.dart';
import 'package:pure_live/features/multiview/logic/multiview_overlay.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/settings/value_dialogs.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

/// Live geometry controls over the existing sole playback owner. A source
/// picker starts only after this dialog's surfaces and popup have retired.
Future<void> showMultiviewOverlayControls(
  BuildContext context,
  MultiviewController controller, {
  bool nativeTv = false,
  Future<void> Function(int cellIndex)? onPick,
}) async {
  ModalRoute<dynamic>? ownRoute;
  Widget build(BuildContext dialog) {
    ownRoute = ModalRoute.of(dialog);
    final child = _OverlayControls(controller: controller, tv: nativeTv, canPick: onPick != null);
    return nativeTv ? TvSettingsStyle(child: child) : child;
  }

  final picked = nativeTv
      ? await showTvDialog<int>(context, builder: build)
      : await showAppDialog<int>(context: context, builder: build);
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

Future<T?> _choice<T>(BuildContext context, bool tv, String title, T current, List<(T, String)> values) => tv
    ? showTvChoice<T>(
        context,
        title: title,
        current: current,
        options: [for (final item in values) TvChoice(value: item.$1, label: item.$2)],
      )
    : showAppOptionDialog<T>(
        context: context,
        title: title,
        selected: current,
        options: [for (final item in values) AppDialogOption(value: item.$1, label: item.$2)],
      );

class _OverlayControls extends StatefulWidget {
  const new({required this.controller, required this.tv, required this.canPick, this.styleSlot});
  final MultiviewController controller;
  final bool tv;
  final bool canPick;

  /// Null is the main configuration page; -1 edits shared style.
  final int? styleSlot;
  @override
  State<_OverlayControls> createState() => _OverlayControlsState();
}

class _OverlayControlsState extends State<_OverlayControls> {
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

  Widget _note(String text, {Key? key}) => widget.tv ? TvDialogText(text, key: key) : Text(text, key: key);
  Widget _button(String key, String text, VoidCallback? action) => widget.tv
      ? TvButton(key: ValueKey(key), label: text, onTap: action)
      : TextButton(key: ValueKey(key), onPressed: action, child: Text(text));
  Widget _row(String key, String label, String? description, VoidCallback? action) => widget.tv
      ? TvOptionRow(key: ValueKey(key), label: label, description: description, onTap: action)
      : ListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          subtitle: description == null ? null : Text(description),
          trailing: const Icon(AppIcons.navigate),
          onTap: action,
        );
  Widget _switch(String key, String label, bool value, ValueChanged<bool>? changed) => widget.tv
      ? Semantics(
          toggled: value,
          child: TvOptionRow(
            key: ValueKey(key),
            label: label,
            current: value,
            onTap: changed == null ? null : () => changed(!value),
          ),
        )
      : SwitchListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: value,
          onChanged: changed,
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

  Future<void> _stylePage(int slot) async {
    Widget build(BuildContext dialog) {
      final body = _OverlayControls(controller: c, tv: widget.tv, canPick: false, styleSlot: slot);
      return widget.tv ? TvSettingsStyle(child: body) : body;
    }

    if (widget.tv) {
      await showTvDialog<void>(context, builder: build);
    } else {
      await showAppDialog<void>(context: context, builder: build);
    }
  }

  Future<void> _preset() async {
    final value = await _choice<String>(
      context,
      widget.tv,
      i18n('multiview_overlay_presets'),
      c.overlayConfig.presetId,
      [
        for (final id in ['singleCorner', 'fourCorners', 'fivePoints']) (id, i18n('multiview_overlay_preset_$id')),
      ],
    );
    if (!mounted || value == null) return;
    final count =
        (value == 'singleCorner'
                ? 1
                : value == 'fourCorners'
                ? 4
                : 5)
            .clamp(0, c.maxOverlayAux);
    const anchors = [
      MultiviewOverlayAnchor.topRight,
      MultiviewOverlayAnchor.bottomRight,
      MultiviewOverlayAnchor.topLeft,
      MultiviewOverlayAnchor.bottomLeft,
      MultiviewOverlayAnchor.center,
    ];
    await _run(
      () => c.setOverlayConfig(
        c.overlayConfig.copyWith(
          presetId: value,
          sharedStyle: const MultiviewOverlayStyle(),
          slots: [
            for (final (i, slot) in c.overlayConfig.slots.indexed)
              slot.copyWith(enabled: i < count, anchor: anchors[i], clearStyle: true),
          ],
        ),
      ),
    );
  }

  Future<void> _main() async {
    final value = await _choice<int>(
      context,
      widget.tv,
      i18n('multiview_overlay_select_main'),
      c.overlayProjection?.mainIndex ?? c.overlayConfig.mainIndex,
      [for (var i = 0; i < c.cells.length; i++) (i, _cellName(c, i))],
    );
    if (mounted && value != null) await _run(() => c.setOverlayMain(value));
  }

  Future<void> _slotCell(int slotIndex) async {
    final cfg = c.overlayConfig;
    final value = await _choice<int>(
      context,
      widget.tv,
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

  Future<void> _danmakuScope() async {
    final value = await _choice<MultiviewDanmakuScope>(
      context,
      widget.tv,
      i18n('multiview_danmaku_scope'),
      c.danmakuScope,
      [
        (MultiviewDanmakuScope.selected, i18n('multiview_overlay_danmaku_main')),
        (MultiviewDanmakuScope.all, i18n('multiview_overlay_danmaku_visible')),
      ],
    );
    if (mounted && value != null) c.setDanmakuScope(value);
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
                  final anchor = await _choice<MultiviewOverlayAnchor>(
                    context,
                    widget.tv,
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
                final value = await _choice<MultiviewOverlayShape>(
                  context,
                  widget.tv,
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
      return widget.tv
          ? TvDialog(key: const ValueKey('overlay-options'), title: title, width: 760, actions: [close], child: body)
          : AppDialog(
              key: const ValueKey('overlay-options'),
              title: title,
              wide: true,
              scrollable: false,
              actions: [close],
              content: body,
            );
    },
  );
}
