import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../foundation/web_bridge_64.dart';
import '../foundation/zone_engine_64.dart';
import 'workbench_panel_64.dart';

class Part64 {
  const Part64(this.id, this.label, this.zone, this.child, {this.allow, this.fixed = false, this.removable = true});
  final String id, label, zone;
  final Widget child;
  final Set<String>? allow;
  final bool fixed, removable;
}

class Workbench64 extends StatefulWidget {
  const Workbench64({
    super.key,
    required this.surface,
    required this.zones,
    required this.parts,
    required this.builder,
    this.store,
    this.compactHost = false,
  });
  final String surface;
  final Map<String, String> zones;
  final List<Part64> parts;
  final Widget Function(Widget Function(String) lane) builder;
  final ZonePersistenceStore64? store;
  final bool compactHost;

  @override
  State<Workbench64> createState() => _Workbench64State();
}

class _Workbench64State extends State<Workbench64> {
  ZonePersistenceStore64? _fallbackStore;
  late ZoneLayoutController64 _ctrl;
  late String _schema;
  Map<String, Part64> _parts = const {};
  final Map<String, GlobalKey> _keys = {};
  ZoneDropTarget64? _hover;
  String? _hoverItem;
  ScrollableState? _autoScrollable;
  EdgeDraggingAutoScroller? _autoScroller;

  ZonePersistenceStore64 get _resolvedStore =>
      widget.store ?? (_fallbackStore ??= createPlatformZoneStore64());

  @override
  void initState() {
    super.initState();
    _parts = {for (final p in widget.parts) p.id: p};
    _schema = _schemaOf(widget);
    _ctrl = _makeController();
  }

  @override
  void didUpdateWidget(covariant Workbench64 oldWidget) {
    super.didUpdateWidget(oldWidget);
    _parts = {for (final p in widget.parts) p.id: p};
    final next = _schemaOf(widget);
    final storeChanged = oldWidget.store != widget.store;
    if (next == _schema && !storeChanged) return;
    final wasEditing =
        _ctrl.editing && oldWidget.surface == widget.surface && !storeChanged;
    final prevSel = _ctrl.selectedActionId;
    _stopAutoScroll();
    _ctrl.dispose();
    _schema = next;
    _hover = null;
    _hoverItem = null;
    _keys.removeWhere((k, _) => !_parts.containsKey(k));
    _ctrl = _makeController();
    if (wasEditing) _ctrl.beginEditing(focusActionId: _parts.containsKey(prevSel) ? prevSel : null);
  }

  @override
  void dispose() {
    _stopAutoScroll();
    _ctrl.dispose();
    super.dispose();
  }

  String _schemaOf(Workbench64 w) {
    final z = w.zones.entries.map((e) => '${e.key}=${e.value}').join(';');
    final p = w.parts.map((e) {
      final a = e.allow == null ? '' : (e.allow!.toList()..sort()).join(',');
      return '${e.id}:${e.label}:${e.zone}:$a:${e.fixed}:${e.removable}';
    }).join(';');
    return '${w.surface}|$z|$p';
  }

  ZoneLayoutController64 _makeController() {
    var i = 1;
    final zDefs = [for (final e in widget.zones.entries) ZoneDefinition64(id: e.key, indexNumber: i++, title: e.value, purpose: e.value)];
    final all = widget.zones.keys.toSet();
    final seen = <String>{};
    final specs = <ZoneActionSpec64>[];
    final defZ = {for (final z in all) z: <String>[]};
    final defG = <String, ZoneGroupSlot64>{};
    for (final p in widget.parts) {
      if (!seen.add(p.id)) continue;
      final raw = p.allow == null ? all : p.allow!.where(all.contains).toSet();
      final compat = raw.isEmpty ? all : raw;
      final dz = compat.contains(p.zone) ? p.zone : (compat.isEmpty ? p.zone : compat.first);
      specs.add(ZoneActionSpec64(id: p.id, label: p.label, shortLabel: p.label, icon: Icons.widgets_outlined, compatibleZones: compat, defaultZone: dz, systemFixed:p.fixed, removable:p.removable && !p.fixed));
      defZ.putIfAbsent(dz, () => <String>[]).add(p.id);
      defG[p.id] = ZoneGroupSlot64.left;
    }
    return ZoneLayoutController64(
      surfaceId: widget.surface,
      zones: zDefs,
      actions: specs,
      store: _resolvedStore,
      factoryDefault: ZoneLayoutSnapshot64(
        surfaceId: widget.surface,
        zones: {for (final e in defZ.entries) e.key: List.unmodifiable(e.value)},
        groups: defG,
        alignments: {for (final z in zDefs) z.id: z.defaultAlignment},
        lockedActions: const {},
        hiddenActions: const {},
        zoneSpacing: {for (final z in zDefs) z.id: 6.0},
      ),
    );
  }

  void _setHover(ZoneDropTarget64? t) {
    if (_hover == t) return;
    setState(() => _hover = t);
    _ctrl.updateHoverTarget(t);
  }

  void _beginAutoScroll(BuildContext ctx) {
    _stopAutoScroll();
    if (!ctx.mounted) return;
    final scrollable = Scrollable.maybeOf(ctx, axis: Axis.vertical);
    if (scrollable == null) return;
    _autoScrollable = scrollable;
    _autoScroller = EdgeDraggingAutoScroller(scrollable, velocityScalar: 25);
  }

  void _updateAutoScroll(Offset globalPosition) {
    final scroller = _autoScroller;
    final scrollable = _autoScrollable;
    if (scroller == null || scrollable == null) return;
    if (!scrollable.mounted) {
      _stopAutoScroll();
      return;
    }
    final pos = scrollable.position;
    if (!pos.hasContentDimensions || !pos.hasViewportDimension) {
      scroller.stopAutoScroll();
      return;
    }
    final ro = scrollable.context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) {
      scroller.stopAutoScroll();
      return;
    }
    final bounds = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
    final p = globalPosition;
    if (bounds.isEmpty || p.dx < bounds.left || p.dx > bounds.right || p.dy < bounds.top || p.dy > bounds.bottom) {
      scroller.stopAutoScroll();
      return;
    }
    final h = bounds.height * 0.4 < 40.0 ? bounds.height * 0.4 : 40.0;
    final w = bounds.width < 1.0 ? bounds.width : 1.0;
    scroller.startAutoScrollIfNecessary(Rect.fromCenter(center: globalPosition, width: w, height: h));
  }

  void _stopAutoScroll() {
    _autoScroller?.stopAutoScroll();
    _autoScroller = null;
    _autoScrollable = null;
  }

  void _clearDrag() {
    _stopAutoScroll();
    _hoverItem = null;
    if (!mounted) return;
    _setHover(null);
    if (_ctrl.draggingActionId != null) _ctrl.cancelDrag();
  }

  void _drop(String id, ZoneDropTarget64 t) {
    _stopAutoScroll();
    _hoverItem = null;
    _setHover(null);
    _ctrl.applyDrop(id, t);
  }

  double _ratioX(BuildContext ctx, Offset g) {
    final box = ctx.findRenderObject() as RenderBox?;
    return (box == null || !box.hasSize || box.size.width <= 0) ? 0.5 : (box.globalToLocal(g).dx / box.size.width).clamp(0.0, 1.0);
  }

  DropOp64 _itemOp(BuildContext ctx, Offset g) {
    final r = _ratioX(ctx, g);
    return r < 0.23 ? DropOp64.insertBefore : (r > 0.77 ? DropOp64.insertAfter : DropOp64.swap);
  }

  ZoneGroupSlot64? _laneGroup(BuildContext ctx, Offset g, ZoneAlignment64 a) {
    if (a != ZoneAlignment64.split) return null;
    final r = _ratioX(ctx, g);
    return r < 0.33 ? ZoneGroupSlot64.left : (r > 0.67 ? ZoneGroupSlot64.right : ZoneGroupSlot64.center);
  }

  bool _canHandleEditKeys(BuildContext ctx) =>
      mounted &&
      ctx.mounted &&
      TickerMode.valuesOf(ctx).enabled &&
      (ModalRoute.of(ctx)?.isCurrent ?? true) &&
      _ctrl.editing;

  String? _visibleSelectedId() {
    final id = _ctrl.selectedActionId;
    if (id == null || !_parts.containsKey(id) || _ctrl.active.isHidden(id)) {
      return null;
    }
    return id;
  }

  void _moveSelectedAcrossZones(int delta) {
    final selId = _visibleSelectedId();
    if (selId == null || _ctrl.isImmovable(selId)) return;
    final compat = [
      for (final z in _ctrl.zones)
        if (_ctrl.isZoneCompatible(selId, z.id)) z.id,
    ];
    if (compat.length < 2) return;
    final curZone = _ctrl.active.zoneOf(selId);
    final idx = curZone == null ? -1 : compat.indexOf(curZone);
    final nextIdx = idx < 0 ? 0 : idx + delta;
    if (nextIdx >= 0 && nextIdx < compat.length && compat[nextIdx] != curZone) {
      _ctrl.moveToZone(selId, compat[nextIdx]);
    }
  }

  Map<ShortcutActivator, VoidCallback> _editShortcutBindings(BuildContext ctx) {
    void guard(VoidCallback action) {
      if (_canHandleEditKeys(ctx)) action();
    }

    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false): () =>
          guard(_ctrl.cancelEditing),
      const SingleActivator(LogicalKeyboardKey.enter, control: true, includeRepeats: false): () =>
          guard(_ctrl.commitEditing),
      const SingleActivator(LogicalKeyboardKey.enter, meta: true, includeRepeats: false): () =>
          guard(_ctrl.commitEditing),
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true, includeRepeats: false): () =>
          guard(() {
            if (_ctrl.canUndo) _ctrl.undo();
          }),
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, includeRepeats: false): () =>
          guard(() {
            if (_ctrl.canUndo) _ctrl.undo();
          }),
      const SingleActivator(LogicalKeyboardKey.keyY, control: true, includeRepeats: false): () =>
          guard(() {
            if (_ctrl.canRedo) _ctrl.redo();
          }),
      const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true, includeRepeats: false): () =>
          guard(() {
            if (_ctrl.canRedo) _ctrl.redo();
          }),
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true, includeRepeats: false): () =>
          guard(() {
            if (_ctrl.canRedo) _ctrl.redo();
          }),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => guard(() {
            final selId = _visibleSelectedId();
            if (selId != null && !_ctrl.isImmovable(selId)) {
              _ctrl.moveStep(selId, -1);
            }
          }),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => guard(() {
            final selId = _visibleSelectedId();
            if (selId != null && !_ctrl.isImmovable(selId)) {
              _ctrl.moveStep(selId, 1);
            }
          }),
      const SingleActivator(LogicalKeyboardKey.arrowUp, includeRepeats: false): () =>
          guard(() => _moveSelectedAcrossZones(-1)),
      const SingleActivator(LogicalKeyboardKey.arrowDown, includeRepeats: false): () =>
          guard(() => _moveSelectedAcrossZones(1)),
      const SingleActivator(LogicalKeyboardKey.keyL, includeRepeats: false): () => guard(() {
            final selId = _visibleSelectedId();
            if (selId != null && !_ctrl.isSystemFixed(selId)) {
              _ctrl.toggleLock(selId);
            }
          }),
      const SingleActivator(LogicalKeyboardKey.delete, includeRepeats: false): () => guard(() {
            final selId = _visibleSelectedId();
            if (selId != null && !_ctrl.isImmovable(selId)) {
              _ctrl.hideAction(selId);
            }
          }),
    };
  }

  @override
  Widget build(BuildContext context) {
    final maxH = ((MediaQuery.maybeSizeOf(context)?.height ?? 720.0) * 0.36).clamp(150.0, 300.0);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (event) {
        if (_autoScroller != null) _updateAutoScroll(event.position);
      },
      onPointerUp: (_) {
        if (_autoScroller != null) _stopAutoScroll();
      },
      onPointerCancel: (_) {
        if (_autoScroller != null) _stopAutoScroll();
      },
      child: Material(
        type: widget.compactHost ? MaterialType.transparency : MaterialType.canvas,
        color: widget.compactHost ? null : Theme.of(context).scaffoldBackgroundColor,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (builderContext, _) {
            final tickerEnabled = TickerMode.valuesOf(builderContext).enabled;
            final routeCurrent = ModalRoute.of(builderContext)?.isCurrent ?? true;
            final canEscape = tickerEnabled && routeCurrent && _ctrl.editing;
            return PopScope(
              canPop: !tickerEnabled || !_ctrl.editing,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop && tickerEnabled && _ctrl.editing) {
                  _ctrl.cancelEditing();
                }
              },
              child: CallbackShortcuts(
                bindings: canEscape
                    ? _editShortcutBindings(builderContext)
                    : const <ShortcutActivator, VoidCallback>{},
                child: Focus(
                  canRequestFocus: canEscape,
                  skipTraversal: true,
                  includeSemantics: false,
                  child: Builder(
                    builder: (focusContext) {
                      final focusNode = Focus.maybeOf(focusContext);
                      if (canEscape && !_editEscapeArmed) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (!mounted || !_editEscapeArmed) return;
                          if (focusNode != null &&
                              focusNode.context != null &&
                              focusNode.canRequestFocus &&
                              !focusNode.hasFocus) {
                            focusNode.requestFocus();
                          }
                        });
                      }
                      _editEscapeArmed = canEscape;
                      final content = widget.builder(_buildLane);
                      final panel = _ctrl.editing
                          ? ConstrainedBox(
                              constraints: BoxConstraints(maxHeight: maxH),
                              child: EditPanel64(controller: _ctrl),
                            )
                          : null;
                      if (widget.compactHost) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            content,
                            if (panel != null) panel,
                          ],
                        );
                      }
                      return Column(
                        children: [
                          Expanded(child: content),
                          if (panel != null) panel,
                        ],
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  bool _editEscapeArmed = false;

  BoxDecoration? _laneDropAccent(
    ColorScheme cs,
    bool compat,
    bool hovered,
    ZoneDropTarget64? hover,
    ZoneAlignment64 align,
  ) {
    if (!compat || !hovered || hover?.op != DropOp64.appendToZone) return null;
    final side = BorderSide(color: cs.primary, width: 2.5);
    if (align == ZoneAlignment64.split) {
      return switch (hover?.targetGroup) {
        ZoneGroupSlot64.left => BoxDecoration(border: Border(left: side)),
        ZoneGroupSlot64.right => BoxDecoration(border: Border(right: side)),
        ZoneGroupSlot64.center => BoxDecoration(border: Border(bottom: side)),
        null => BoxDecoration(border: Border(right: side)),
      };
    }
    return BoxDecoration(border: Border(right: side));
  }

  Widget _buildLane(String zoneId) {
    final snap = _ctrl.active;
    final cs = Theme.of(context).colorScheme;
    final editing = _ctrl.editing;
    final dragId = _ctrl.draggingActionId;
    final compat = dragId != null && _ctrl.isZoneCompatible(dragId, zoneId);
    final hovered = _hover?.zoneId == zoneId;
    final isFirst = widget.zones.isNotEmpty && widget.zones.keys.first == zoneId;
    final align = snap.alignmentOf(zoneId);
    final ids = [for (final id in snap.itemsIn(zoneId)) if (_parts.containsKey(id) && !snap.isHidden(id)) id];
    final chrome = editing || dragId != null;
    final zoneTitle = widget.zones[zoneId] ?? zoneId;

    return Builder(
      key: ValueKey('wb-lane-$zoneId'),
      builder: (lCtx) => DragTarget<String>(
        onWillAcceptWithDetails: (d) => _ctrl.isZoneCompatible(d.data, zoneId),
        onMove: (d) {
          if (_hoverItem == null) {
            _setHover(ZoneDropTarget64(zoneId: zoneId, op: DropOp64.appendToZone, targetGroup: _laneGroup(lCtx, d.offset, align)));
          }
        },
        onLeave: (_) {
          if (_hover?.zoneId == zoneId && _hover?.op == DropOp64.appendToZone) _setHover(null);
        },
        onAcceptWithDetails: (d) => _drop(d.data, ZoneDropTarget64(zoneId: zoneId, op: DropOp64.appendToZone, targetGroup: _laneGroup(lCtx, d.offset, align))),
        builder: (_, __, ___) {
          final content = _buildLaneContent(zoneId, ids, snap, cs, compat: compat, hovered: hovered);
          final laneBox = Container(
            width: double.infinity,
            constraints: BoxConstraints(minHeight: chrome && ids.isEmpty ? 38 : 0),
            padding: chrome ? const EdgeInsets.symmetric(horizontal: 4, vertical: 3) : EdgeInsets.zero,
            decoration: chrome
                ? BoxDecoration(
                    color: compat
                        ? cs.primary.withAlpha(hovered ? 32 : 14)
                        : (editing ? cs.surfaceContainerHighest.withAlpha(24) : Colors.transparent),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: compat
                          ? cs.primary.withAlpha(hovered ? 220 : 120)
                          : (dragId != null
                              ? cs.outlineVariant.withAlpha(70)
                              : cs.outlineVariant.withAlpha(110)),
                      width: compat && hovered ? 1.5 : 1,
                    ),
                  )
                : null,
            foregroundDecoration: _laneDropAccent(cs, compat, hovered, _hover, align),
            child: Material(
              type: MaterialType.transparency,
              textStyle: DefaultTextStyle.of(lCtx).style,
              child: isFirst
                  ? Row(children: [Expanded(child: content), const SizedBox(width: 4), _buildEditBtn(cs)])
                  : content,
            ),
          );
          return chrome
              ? Semantics(
                  container: true,
                  label: '$zoneTitle 分区，共 ${ids.length} 项',
                  child: laneBox,
                )
              : laneBox;
        },
      ),
    );
  }

  Widget _buildEditBtn(ColorScheme cs) {
    final editing = _ctrl.editing;
    final hidden = _ctrl.active.hiddenActions.length;
    final tip = editing
        ? '完成布局编辑'
        : (hidden > 0 ? '编辑布局（已隐藏 $hidden 项）' : '编辑布局');
    return Semantics(
      button: true,
      toggled: editing,
      label: tip,
      child: Tooltip(
        message: tip,
        child: InkWell(
          key: const ValueKey('wb-edit'),
          borderRadius: BorderRadius.circular(6),
          focusColor: cs.primary.withAlpha(40),
          onTap: editing ? _ctrl.commitEditing : () => _ctrl.beginEditing(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 30, minHeight: 28),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: editing ? cs.primary : cs.surfaceContainerHighest.withAlpha(140),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(editing ? Icons.check_rounded : Icons.tune_rounded, size: 14, color: editing ? cs.onPrimary : cs.onSurfaceVariant),
                if (!editing && hidden > 0) ...[
                  const SizedBox(width: 2),
                  Text('$hidden', style: TextStyle(fontSize: 10, color: cs.primary, fontWeight: FontWeight.w600)),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLaneContent(
    String zoneId,
    List<String> ids,
    ZoneLayoutSnapshot64 snap,
    ColorScheme cs, {
    required bool compat,
    required bool hovered,
  }) {
    if (ids.isEmpty) {
      if (!_ctrl.editing && _ctrl.draggingActionId == null) return const SizedBox(width: double.infinity);
      final title = widget.zones[zoneId] ?? zoneId;
      final group = _hover?.zoneId == zoneId ? _hover?.targetGroup : null;
      final hint = (compat && hovered)
          ? '松手放入「$title」${group != null ? ' · ${group.label}' : ''}'
          : '$title（可拖入）';
      return SizedBox(
        width: double.infinity,
        child: Center(
          child: Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: compat && hovered ? FontWeight.w600 : FontWeight.w400,
              color: compat && hovered ? cs.primary : cs.onSurfaceVariant.withAlpha(160),
            ),
          ),
        ),
      );
    }
    final gap = snap.spacingOf(zoneId).clamp(0.0, 24.0);
    final align = snap.alignmentOf(zoneId);
    Widget wrap(List<String> list, WrapAlignment wa) => Wrap(
          alignment: wa,
          spacing: gap,
          runSpacing: gap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [for (final id in list) _buildItem(zoneId, id, snap, cs)],
        );
    return LayoutBuilder(builder: (_, c) {
      final bounded = c.hasBoundedWidth;
      Widget fit(Widget child) => bounded ? SizedBox(width: double.infinity, child: child) : child;
      if (align != ZoneAlignment64.split) {
        final wa = {
          ZoneAlignment64.left: WrapAlignment.start,
          ZoneAlignment64.center: WrapAlignment.center,
          ZoneAlignment64.right: WrapAlignment.end,
          ZoneAlignment64.spread: WrapAlignment.spaceBetween,
        }[align]!;
        return fit(wrap(ids, wa));
      }
      final l = [for (final id in ids) if (snap.groupOf(id) == ZoneGroupSlot64.left) id];
      final m = [for (final id in ids) if (snap.groupOf(id) == ZoneGroupSlot64.center) id];
      final r = [for (final id in ids) if (snap.groupOf(id) == ZoneGroupSlot64.right) id];
      final cols = <(List<String>, WrapAlignment)>[
        if (l.isNotEmpty) (l, WrapAlignment.start),
        if (m.isNotEmpty) (m, WrapAlignment.center),
        if (r.isNotEmpty) (r, WrapAlignment.end),
      ];
      if (!bounded || c.maxWidth < 320 || (cols.length == 3 && c.maxWidth < 360)) {
        return fit(wrap([...l, ...m, ...r], WrapAlignment.start));
      }
      if (cols.length == 1) return fit(wrap(cols[0].$1, cols[0].$2));
      return Row(children: [
        for (var i = 0; i < cols.length; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(flex: cols[i].$1.length, child: wrap(cols[i].$1, cols[i].$2)),
        ],
      ]);
    });
  }

  String _dragFeedbackText(Part64 part) {
    final h = _ctrl.hoverTarget;
    if (h == null) return part.label;
    final anchor = h.anchorActionId;
    if (h.op == DropOp64.swap && anchor != null && _ctrl.isImmovable(anchor)) {
      return '${part.label} · 已锁定';
    }
    return switch (h.op) {
      DropOp64.insertBefore => '${part.label} · 前插',
      DropOp64.insertAfter => '${part.label} · 后插',
      DropOp64.swap => '${part.label} · 互换',
      DropOp64.appendToZone =>
        '${part.label} · ${h.targetGroup?.label ?? '放入'}',
    };
  }

  Widget _buildItem(String zoneId, String id, ZoneLayoutSnapshot64 snap, ColorScheme cs) {
    final part = _parts[id]!;
    final editing = _ctrl.editing;
    final selected = editing && _ctrl.selectedActionId == id;
    final locked = _ctrl.isImmovable(id, snap);
    final op = (_hover?.zoneId == zoneId && _hover?.anchorActionId == id) ? _hover!.op : null;
    final slotKey = _keys.putIfAbsent(id, () => GlobalKey(debugLabel: 'wb-slot-$id'));
    final overlay = switch (op) {
      DropOp64.insertBefore => BoxDecoration(
          color: cs.primary.withAlpha(14),
          border: Border(left: BorderSide(color: cs.primary, width: 3)),
        ),
      DropOp64.insertAfter => BoxDecoration(
          color: cs.primary.withAlpha(14),
          border: Border(right: BorderSide(color: cs.primary, width: 3)),
        ),
      DropOp64.swap => locked
          ? BoxDecoration(
              color: cs.error.withAlpha(24),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.error, width: 1.5),
            )
          : BoxDecoration(
              color: cs.primary.withAlpha(36),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: cs.primary, width: 2),
            ),
      _ => selected
          ? BoxDecoration(color: cs.primary.withAlpha(20), borderRadius: BorderRadius.circular(8), border: Border.all(color: cs.primary, width: 1.5))
          : (editing ? BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: locked ? cs.tertiary.withAlpha(180) : cs.outlineVariant.withAlpha(140))) : null),
    };

    return Builder(
      key: ValueKey('wb-item-$id'),
      builder: (iCtx) => DragTarget<String>(
        onWillAcceptWithDetails: (d) => d.data != id && _ctrl.isZoneCompatible(d.data, zoneId),
        onMove: (d) {
          _hoverItem = id;
          _setHover(ZoneDropTarget64(zoneId: zoneId, op: _itemOp(iCtx, d.offset), anchorActionId: id, targetGroup: snap.groupOf(id)));
        },
        onLeave: (_) {
          if (_hoverItem == id) _hoverItem = null;
          if (_hover?.anchorActionId == id) _setHover(null);
        },
        onAcceptWithDetails: (d) => _drop(d.data, ZoneDropTarget64(zoneId: zoneId, op: _itemOp(iCtx, d.offset), anchorActionId: id, targetGroup: snap.groupOf(id))),
        builder: (_, __, ___) => LongPressDraggable<String>(
          data: id,
          delay: const Duration(milliseconds: 240),
          maxSimultaneousDrags: locked ? 0 : 1,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          onDragStarted: () {
            if (!_ctrl.editing) _ctrl.beginEditing(focusActionId: id);
            _ctrl.startDrag(id);
            _beginAutoScroll(iCtx);
          },
          onDraggableCanceled: (_, __) => _clearDrag(),
          onDragCompleted: _clearDrag,
          onDragEnd: (_) => _clearDrag(),
          feedback: FractionalTranslation(
            translation: const Offset(-0.5, -0.8),
            child: AnimatedBuilder(
              animation: _ctrl,
              builder: (_, __) => Material(
                elevation: 6,
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Text(
                    _dragFeedbackText(part),
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: cs.onPrimaryContainer),
                  ),
                ),
              ),
            ),
          ),
          child: Opacity(
            opacity: _ctrl.draggingActionId == id ? 0.32 : 1.0,
            child: CallbackShortcuts(
              bindings: editing
                  ? <ShortcutActivator, VoidCallback>{
                      const SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false): () =>
                          _ctrl.selectAction(id),
                      const SingleActivator(LogicalKeyboardKey.space, includeRepeats: false): () =>
                          _ctrl.selectAction(id),
                    }
                  : const <ShortcutActivator, VoidCallback>{},
              child: Focus(
                canRequestFocus: editing,
                skipTraversal: !editing,
                includeSemantics: false,
                child: Builder(
                  builder: (itemFocusCtx) {
                    final focused = editing && (Focus.maybeOf(itemFocusCtx)?.hasPrimaryFocus ?? false);
                    final dec = focused && op == null
                        ? BoxDecoration(
                            color: cs.primary.withAlpha(selected ? 26 : 12),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: cs.primary, width: 2),
                          )
                        : overlay;
                    final body = Container(
                      foregroundDecoration: dec,
                      child: GestureDetector(
                        behavior: editing ? HitTestBehavior.opaque : HitTestBehavior.translucent,
                        onTap: editing ? () => _ctrl.selectAction(id) : null,
                        child: AbsorbPointer(absorbing: editing, child: KeyedSubtree(key: slotKey, child: part.child)),
                      ),
                    );
                    if (!editing) return body;
                    return Semantics(
                      container: true,
                      button: true,
                      selected: selected,
                      label: '${part.label}${locked ? '，已锁定' : ''}',
                      hint: part.fixed ? '固定操作' : locked ? '已锁定，点按选中可解锁' : '点按选中，方向键或长按移动',
                      onTap: () => _ctrl.selectAction(id),
                      child: body,
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
