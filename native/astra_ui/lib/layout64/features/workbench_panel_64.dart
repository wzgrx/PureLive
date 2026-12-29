import 'package:material_ui/material_ui.dart';

import '../foundation/zone_engine_64.dart';

class EditPanel64 extends StatelessWidget {
  const EditPanel64({
    super.key,
    required this.controller,
  });

  final ZoneLayoutController64 controller;

  ZoneActionSpec64? _specOf(String id) {
    for (final spec in controller.actions) {
      if (spec.id == id) return spec;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.editing) return const SizedBox.shrink();
        final cs = Theme.of(context).colorScheme;
        final snap = controller.active;
        final rawSel = controller.selectedActionId;
        final selId = (rawSel != null && !snap.isHidden(rawSel)) ? rawSel : null;
        final selSpec = selId == null ? null : _specOf(selId);
        final locked = selId != null && snap.isLocked(selId);
        final fixed = selId != null && controller.isSystemFixed(selId);
        final immovable = selId != null && controller.isImmovable(selId);
        final canMove = selId != null && !immovable;
        final canLock = selId != null && !fixed;
        final canRemove = canMove && (selSpec?.removable ?? true);
        final selZoneId = selId == null ? null : snap.zoneOf(selId);
        final selIndex = selId == null ? -1 : snap.indexInZone(selId);
        final selZoneLen = selZoneId == null ? 0 : snap.itemsIn(selZoneId).length;
        final canPrev = canMove && selIndex > 0;
        final canNext = canMove && selIndex >= 0 && selIndex < selZoneLen - 1;
        final targetZoneId =
            selZoneId ?? (controller.zones.isNotEmpty ? controller.zones.first.id : null);
        final compatZones = selId == null
            ? const <ZoneDefinition64>[]
            : controller.zones
                .where((z) => controller.isZoneCompatible(selId, z.id))
                .toList(growable: false);
        final hiddenSpecs = controller.actions
            .where((a) => snap.isHidden(a.id))
            .toList(growable: false);
        final spacing = targetZoneId == null ? 6.0 : snap.spacingOf(targetZoneId);
        final selectedLabel = selSpec == null
            ? '未选组件'
            : '已选:${selSpec.shortLabel}${locked ? '(锁)' : ''}';

        final primaryChips = <Widget>[
          _Chip(
            key: const ValueKey('wb-undo'),
            icon: Icons.undo,
            label: '撤销',
            tooltip: '撤销 (Ctrl+Z)',
            onTap: controller.canUndo ? controller.undo : null,
          ),
          _Chip(
            key: const ValueKey('wb-redo'),
            icon: Icons.redo,
            label: '重做',
            tooltip: '重做 (Ctrl+Y)',
            onTap: controller.canRedo ? controller.redo : null,
          ),
          _Chip(
            key: const ValueKey('wb-reset'),
            icon: Icons.restart_alt,
            label: '重置',
            tooltip: '恢复默认布局',
            onTap: controller.resetAll,
          ),
          _Chip(
            key: const ValueKey('wb-cancel'),
            icon: Icons.close,
            label: '取消',
            tooltip: '取消编辑 (Esc)',
            onTap: controller.cancelEditing,
          ),
          _Chip(
            key: const ValueKey('wb-done'),
            icon: Icons.check,
            label: '完成',
            tooltip: '保存并退出 (Ctrl+Enter)',
            tone: _ChipTone.primary,
            onTap: controller.commitEditing,
          ),
        ];

        final restoreSection = <Widget>[
          const _Tag('隐藏项恢复'),
          if (hiddenSpecs.isEmpty)
            const _Chip(label: '无隐藏', onTap: null)
          else
            for (final spec in hiddenSpecs)
              _Chip(
                key: ValueKey('wb-restore-${spec.id}'),
                icon: Icons.visibility_outlined,
                label: '恢复 ${spec.shortLabel}',
                tone: _ChipTone.secondary,
                onTap: () => controller.restoreAction(spec.id),
              ),
        ];

        final itemOps = <Widget>[
          const _Tag('方向移动'),
          _Chip(
            key: const ValueKey('wb-move-prev'),
            icon: Icons.chevron_left,
            label: '左移',
            tooltip: '向左移动 (←)',
            onTap: selId != null && canPrev
                ? () => controller.moveStep(selId, -1)
                : null,
          ),
          _Chip(
            key: const ValueKey('wb-move-next'),
            icon: Icons.chevron_right,
            label: '右移',
            tooltip: '向右移动 (→)',
            onTap: selId != null && canNext
                ? () => controller.moveStep(selId, 1)
                : null,
          ),
          _Chip(
            key: const ValueKey('wb-lock'),
            icon: locked ? Icons.lock_open : Icons.lock_outline,
            label: locked ? '解锁' : '锁定',
            tooltip: locked ? '解锁位置 (L)' : '锁定位置 (L)',
            active: locked,
            onTap: selId != null && canLock
                ? () => controller.toggleLock(selId)
                : null,
          ),
          _Chip(
            key: const ValueKey('wb-remove'),
            icon: Icons.visibility_off_outlined,
            label: '移除',
            tooltip: '隐藏所选组件 (Delete)',
            tone: _ChipTone.danger,
            onTap: selId != null && canRemove
                ? () => controller.hideAction(selId)
                : null,
          ),
        ];

        final zoneAndGroupOps = <Widget>[
          const _Tag('去兼容区'),
          if (compatZones.isEmpty)
            const _Chip(label: '需选中', onTap: null)
          else
            for (final z in compatZones)
              _Chip(
                key: ValueKey('wb-zone-${z.id}'),
                label: z.title,
                active: z.id == selZoneId,
                onTap: selId != null && canMove && z.id != selZoneId
                    ? () => controller.moveToZone(selId, z.id)
                    : null,
              ),
          const _Sep(),
          const _Tag('分组'),
          for (final slot in ZoneGroupSlot64.values)
            _Chip(
              key: ValueKey('wb-group-${slot.name}'),
              label: slot.label,
              active: selId != null && snap.groupOf(selId) == slot,
              onTap: selId != null && canMove
                  ? () => controller.setActionGroup(selId, slot)
                  : null,
            ),
        ];

        final alignAndSpacingOps = <Widget>[
          if (targetZoneId != null) ...[
            const _Tag('栏对齐'),
            for (final align in ZoneAlignment64.values)
              _Chip(
                key: ValueKey('wb-align-${align.name}'),
                label: align.label,
                active: snap.alignmentOf(targetZoneId) == align,
                onTap: () => controller.setZoneAlignment(targetZoneId, align),
              ),
            const _Sep(),
            const _Tag('间距'),
            _Chip(
              key: const ValueKey('wb-space-dec'),
              icon: Icons.remove,
              semanticLabel: '减小间距',
              tooltip: '减小栏内间距',
              onTap: spacing > 2.0
                  ? () => controller.setZoneSpacing(
                        targetZoneId,
                        (spacing - 2).clamp(2.0, 18.0),
                      )
                  : null,
            ),
            _Tag('${spacing.round()}'),
            _Chip(
              key: const ValueKey('wb-space-inc'),
              icon: Icons.add,
              semanticLabel: '增大间距',
              tooltip: '增大栏内间距',
              onTap: spacing < 18.0
                  ? () => controller.setZoneSpacing(
                        targetZoneId,
                        (spacing + 2).clamp(2.0, 18.0),
                      )
                  : null,
            ),
          ],
        ];

        Widget hStrip(List<Widget> children) => ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 34),
              child: SingleChildScrollView(
                primary: false,
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: children,
                ),
              ),
            );

        return Semantics(
          container: true,
          label: '布局编辑面板',
          child: Material(
            color: cs.surface,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: cs.outlineVariant)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final narrow =
                      constraints.hasBoundedWidth && constraints.maxWidth < 460;
                  return SingleChildScrollView(
                    primary: false,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: narrow
                          ? [
                              Wrap(
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: primaryChips,
                              ),
                              const SizedBox(height: 5),
                              hStrip([
                                _Tag(selectedLabel),
                                const _Sep(),
                                ...itemOps,
                              ]),
                              const SizedBox(height: 5),
                              hStrip(zoneAndGroupOps),
                              if (alignAndSpacingOps.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                hStrip(alignAndSpacingOps),
                              ],
                              const SizedBox(height: 5),
                              hStrip(restoreSection),
                            ]
                          : [
                              hStrip([
                                ...primaryChips,
                                const _Sep(),
                                _Tag(selectedLabel),
                                const _Sep(),
                                ...restoreSection,
                              ]),
                              const SizedBox(height: 6),
                              hStrip([
                                ...itemOps,
                                const _Sep(),
                                ...zoneAndGroupOps,
                                if (alignAndSpacingOps.isNotEmpty) ...[
                                  const _Sep(),
                                  ...alignAndSpacingOps,
                                ],
                              ]),
                            ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

enum _ChipTone { normal, primary, secondary, danger }

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    this.icon,
    this.label,
    this.semanticLabel,
    this.tooltip,
    this.active = false,
    this.tone = _ChipTone.normal,
    this.onTap,
  });

  final IconData? icon;
  final String? label;
  final String? semanticLabel;
  final String? tooltip;
  final bool active;
  final _ChipTone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    final (Color bg, Color fg, Color border) = switch ((tone, active)) {
      (_ChipTone.primary, _) => (cs.primary, cs.onPrimary, cs.primary),
      (_ChipTone.danger, _) =>
        (cs.errorContainer, cs.onErrorContainer, cs.errorContainer),
      (_ChipTone.secondary, _) =>
        (cs.secondaryContainer, cs.onSecondaryContainer, cs.secondaryContainer),
      (_, true) => (cs.primaryContainer, cs.onPrimaryContainer, cs.primary),
      _ => (cs.surface, cs.onSurface, cs.outlineVariant),
    };
    final effectiveLabel = semanticLabel ?? label;
    final body = Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        focusColor: cs.primary.withAlpha(36),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 30, minWidth: 30),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: label == null ? 7 : 9,
              vertical: 5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) Icon(icon, size: 15, color: fg),
                if (icon != null && label != null) const SizedBox(width: 4),
                if (label != null)
                  Text(
                    label!,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.1,
                      fontWeight: active || tone == _ChipTone.primary
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: fg,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    final tagged = Semantics(
      button: true,
      enabled: enabled,
      selected: active,
      label: effectiveLabel,
      child: tooltip != null
          ? Tooltip(message: tooltip!, child: body)
          : body,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: enabled ? tagged : Opacity(opacity: 0.42, child: tagged),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        text,
        maxLines: 1,
        softWrap: false,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _Sep extends StatelessWidget {
  const _Sep();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}
