import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import '../room64/plan.dart';

enum DropIntent64 {
  insertBefore,
  insertAfter,
  swap,
  emptyLane,
  remove,
  fieldOption,
}

/// Global bounds at drag start, before any preview translations.
class SlotSnapshot64 {
  const SlotSnapshot64({
    required this.id,
    required this.zone,
    required this.rect,
    this.rowIndex = 0,
    this.anchorGroup,
    this.isOverflow = false,
    this.pinned = false,
  });

  final String id;
  final int zone;
  final Rect rect;
  final int rowIndex;
  final int? anchorGroup;
  final bool isOverflow;
  final bool pinned;

  bool get _isTool =>
      !isOverflow && id != '+' && !DropGeometry64.fieldZones.containsKey(id);
}

class LaneSnapshot64 {
  const LaneSnapshot64({
    required this.zone,
    required this.bounds,
    this.align = 0,
    this.dualRow = false,
    this.safeGap = 0.0,
    this.slots = const [],
  });

  final int zone;
  final Rect bounds;
  final int align;
  final bool dualRow;
  final double safeGap;
  final List<SlotSnapshot64> slots;
}

class RoomDropSnapshot64 {
  const RoomDropSnapshot64({
    required this.lanes,
    required this.viewportWidth,
    this.archiveRestricted = false,
    this.revision = 0,
  });

  final List<LaneSnapshot64> lanes;
  final double viewportWidth;
  final bool archiveRestricted;
  final int revision;

  LaneSnapshot64? laneFor(int zone) {
    for (final lane in lanes) {
      if (lane.zone == zone) return lane;
    }
    return null;
  }

  SlotSnapshot64? slotFor(String id) {
    for (final lane in lanes) {
      for (final slot in lane.slots) {
        if (slot.id == id) return slot;
      }
    }
    return null;
  }
}

class DropTarget64 {
  const DropTarget64({
    required this.zone,
    this.dest,
    required this.side,
    this.group,
    required this.intent,
    this.rowIndex = 0,
  });

  final int zone;
  final String? dest;
  final int side;
  final int? group;
  final DropIntent64 intent;
  final int rowIndex;

  @override
  bool operator ==(Object other) =>
      other is DropTarget64 &&
      zone == other.zone &&
      dest == other.dest &&
      side == other.side &&
      group == other.group &&
      intent == other.intent &&
      rowIndex == other.rowIndex;

  @override
  int get hashCode => Object.hash(zone, dest, side, group, intent, rowIndex);
}

class DropResolution64 {
  const DropResolution64({
    this.target,
    this.nextPlan,
    this.siblingOffsets = const {},
    this.canCommit = false,
    this.changed = false,
    this.pointer,
  });

  final DropTarget64? target;
  final RoomPlan? nextPlan;
  final Map<String, double> siblingOffsets;
  final bool canCommit;
  final bool changed;
  final Offset? pointer;
}

abstract final class DropGeometry64 {
  static const fieldZones = <String, int>{
    'send': 6,
    'tabs': 4,
    'heading': 1,
    'fields': 5,
  };
  static const fieldOptionKeys = <String, String>{
    'send': 'left',
    'tabs': 'reverse',
    'heading': 'hostFirst',
    'fields': 'nameFirst',
  };

  static bool canAccept(
    RoomPlan plan,
    RoomDropSnapshot64 snapshot,
    String dragId,
    int zone, {
    String? dest,
  }) {
    if (plan.pins.contains(dragId) || dest == '+') return false;
    if (snapshot.archiveRestricted && zone != 0 && zone != 2 && zone != 3) {
      return false;
    }
    if (fieldZones.containsKey(dragId)) return fieldZones[dragId] == zone;
    if (fieldZones.containsKey(dest)) return false;
    if (zone == 0) return !RoomPlan.required.contains(dragId);
    return plan.accepts(dragId, zone);
  }

  static int _group(int side) => side < 0 ? 0 : (side > 0 ? 2 : 1);

  static RoomPlan? applyTarget(
    RoomPlan plan,
    String dragId,
    DropTarget64 target,
  ) {
    final zone = target.zone;
    final side = target.side;
    final key = fieldOptionKeys[dragId];
    if (key != null) {
      if (fieldZones[dragId] != zone || plan.pins.contains(dragId)) return null;
      final next = plan.clone();
      next.options[key] = side == 0
          ? (plan.flag(key) ? 0 : 1)
          : (side < 0 ? 1 : 0);
      return next.valid ? next : null;
    }

    final group = target.group ?? _group(side);
    final next = plan.move(
      dragId,
      zone,
      target: target.dest,
      side: side,
      group: target.dest == null ? group : null,
    );
    if (next == null) return null;
    if (target.dest == null) {
      if (dragId == 'follow' && zone == 1) {
        next.options['followLeft'] = side < 0 ? 1 : 0;
      }
      if (zone == 2 || zone == 3) {
        final align = plan.alignKey(zone);
        if (plan.getValue(align) == 4) {
          next.groups[dragId] = group;
        } else if (next.rows[zone].length == 1) {
          next.options[align] = side < 0 ? 0 : (side > 0 ? 1 : 2);
        }
      }
    }
    return next.valid ? next : null;
  }

  static bool plansEqual(RoomPlan a, RoomPlan b) {
    bool sameMap(Map<String, int> x, Map<String, int> y) =>
        x.length == y.length && x.keys.every((k) => x[k] == y[k]);

    if (a.rows.length != b.rows.length ||
        a.pins.length != b.pins.length ||
        !a.pins.containsAll(b.pins) ||
        !sameMap(a.options, b.options) ||
        !sameMap(a.groups, b.groups)) {
      return false;
    }
    for (var i = 0; i < a.rows.length; i++) {
      final x = a.rows[i], y = b.rows[i];
      if (x.length != y.length) return false;
      for (var j = 0; j < x.length; j++) {
        if (x[j] != y[j]) return false;
      }
    }
    return true;
  }

  static int sideForRect(
    Rect rect,
    double pointerX, {
    int? previousSide,
    double hysteresisPx = 0.0,
  }) {
    final width = rect.width;
    if (!width.isFinite || width <= 1e-6) return 0;
    final f = (pointerX - rect.left) / width;
    if (previousSide == null || hysteresisPx <= 0) {
      return f < .23 ? -1 : (f > .77 ? 1 : 0);
    }
    final margin = math.min(hysteresisPx, width * .20);
    final x = pointerX - rect.left;
    final left = width * .23, right = width * .77;
    if (previousSide == -1 && x < left + margin) return -1;
    if (previousSide == 1 && x > right - margin) return 1;
    if (x <= left - margin) return -1;
    if (x >= right + margin) return 1;
    return 0;
  }

  static DropResolution64 resolve({
    required RoomPlan plan,
    required RoomDropSnapshot64 snapshot,
    required String dragId,
    required Offset pointer,
    DropResolution64? previous,
    double hysteresisPx = 8.0,
  }) {
    for (final lane in snapshot.lanes) {
      if (!lane.bounds.contains(pointer) ||
          !canAccept(plan, snapshot, dragId, lane.zone)) {
        continue;
      }
      final prior = previous?.target;
      final target = _target(
        lane,
        snapshot,
        dragId,
        pointer,
        prior?.zone == lane.zone ? prior : null,
        hysteresisPx,
      );
      final next = applyTarget(plan, dragId, target);
      if (next == null) {
        return DropResolution64(pointer: pointer, target: target);
      }
      final changed = !plansEqual(plan, next);
      final displace = changed && lane.zone != 0 && !fieldZones.containsKey(dragId);
      return DropResolution64(
        pointer: pointer,
        target: target,
        nextPlan: next,
        canCommit: true,
        changed: changed,
        siblingOffsets: displace
            ? _offsets(lane, snapshot, dragId, target, plan, next)
            : const {},
      );
    }
    return DropResolution64(pointer: pointer);
  }

  static DropTarget64 _target(
    LaneSnapshot64 lane,
    RoomDropSnapshot64 snapshot,
    String dragId,
    Offset pointer,
    DropTarget64? prior,
    double hysteresisPx,
  ) {
    final zone = lane.zone;
    if (zone == 0) {
      return const DropTarget64(zone: 0, side: 0, intent: DropIntent64.remove);
    }
    if (fieldZones.containsKey(dragId)) {
      final field = snapshot.slotFor(dragId);
      final width = snapshot.viewportWidth;
      final side = dragId == 'send'
          ? (width > 0 ? (pointer.dx < width / 2 ? -1 : 1) : 0)
          : sideForRect(
              field?.rect ?? lane.bounds,
              pointer.dx,
              previousSide: prior?.side,
              hysteresisPx: hysteresisPx,
            );
      return DropTarget64(
        zone: zone,
        side: side,
        intent: DropIntent64.fieldOption,
      );
    }

    var row = 0;
    var y = pointer.dy;
    if (lane.dualRow) {
      final top = lane.slots.where((s) => s.rowIndex == 0).firstOrNull;
      final bottom = lane.slots.where((s) => s.rowIndex == 1).firstOrNull;
      final split = top != null && bottom != null
          ? (top.rect.center.dy + bottom.rect.center.dy) / 2
          : lane.bounds.center.dy;
      row = y < split ? 0 : 1;
      if (prior != null &&
          prior.rowIndex != row &&
          (y - split).abs() < hysteresisPx) {
        row = prior.rowIndex;
        // Keep horizontal hit testing in the previous band during the crossing.
        y = row == 0 ? split - 1e-6 : split;
      }
    }
    final previous = prior?.rowIndex == row ? prior : null;
    final margin = math.max(12.0, lane.safeGap);
    SlotSnapshot64? winner, previousSlot;
    var best = double.infinity;
    var near = false;
    var directHit = false;
    for (final slot in lane.slots) {
      if (!slot._isTool || slot.rowIndex != row) continue;
      final rect = slot.rect;
      final contains = rect.contains(pointer);
      if (slot.id == dragId) {
        if (!contains) continue;
        winner = slot;
        near = true;
        break;
      }
      if (slot.id == previous?.dest) previousSlot = slot;
      if (y < rect.top || y >= rect.bottom) continue;
      if (pointer.dx >= rect.left - margin &&
          pointer.dx <= rect.right + margin) {
        near = true;
      }
      final distance = (pointer - rect.center).distanceSquared;
      if ((contains && !directHit) || (contains == directHit && distance < best)) {
        winner = slot;
        best = distance;
        directHit = contains;
      }
    }
    if (!near) winner = null;
    if (winner != null &&
        winner.id != dragId &&
        previousSlot != null &&
        winner != previousSlot &&
        hysteresisPx > 0) {
      final rect = winner.rect;
      final oldCenter = previousSlot.rect.center;
      final inset = rect.center.dx > oldCenter.dx
          ? pointer.dx - rect.left
          : rect.right - pointer.dx;
      final inside = rect.contains(pointer) && inset >= hysteresisPx / 2;
      final previousDistance = (pointer - oldCenter).distance;
      if (!inside && math.sqrt(best) + hysteresisPx > previousDistance) {
        winner = previousSlot;
      }
    }

    final side = sideForRect(
      winner?.rect ?? lane.bounds,
      pointer.dx,
      previousSide: previous?.dest == winner?.id ? previous?.side : null,
      hysteresisPx: hysteresisPx,
    );
    if (winner == null) {
      return DropTarget64(
        zone: zone,
        side: side,
        group: _group(side),
        intent: DropIntent64.emptyLane,
        rowIndex: row,
      );
    }
    return DropTarget64(
      zone: zone,
      dest: winner.id,
      side: side,
      group: winner.anchorGroup,
      intent: switch (side) {
        -1 => DropIntent64.insertBefore,
        1 => DropIntent64.insertAfter,
        _ => DropIntent64.swap,
      },
      rowIndex: row,
    );
  }

  static Map<String, double> _offsets(
    LaneSnapshot64 lane,
    RoomDropSnapshot64 snapshot,
    String dragId,
    DropTarget64 target,
    RoomPlan plan,
    RoomPlan next,
  ) {
    final grouped = lane.align == 4;
    final group = target.group ?? next.anchor(dragId);
    final row = [
      for (final slot in lane.slots)
        if (slot._isTool &&
            slot.rowIndex == target.rowIndex &&
            (!grouped || (slot.anchorGroup ?? plan.anchor(slot.id)) == group))
          slot,
    ]..sort((a, b) => a.rect.left.compareTo(b.rect.left));
    if (row.isEmpty) return const {};

    final offsets = <String, double>{};
    void shift(SlotSnapshot64 slot, double dx) {
      final rect = slot.rect;
      if (slot.id == dragId || !dx.isFinite) return;
      if (rect.width <= lane.bounds.width) {
        dx = dx.clamp(
          lane.bounds.left - rect.left,
          lane.bounds.right - rect.right,
        ).toDouble();
      }
      if (dx.isFinite && dx.abs() >= .01) offsets[slot.id] = dx;
    }

    final width = snapshot.slotFor(dragId)?.rect.width ?? 48.0;
    final oldIndex = row.indexWhere((slot) => slot.id == dragId);
    if (target.intent == DropIntent64.swap) {
      if (oldIndex < 0) return const {};
      final destIndex = row.indexWhere((slot) => slot.id == target.dest);
      if (destIndex < 0) return const {};
      final drag = row[oldIndex].rect;
      final dest = row[destIndex];
      final delta = dest.rect.width - width;
      final right = oldIndex < destIndex;
      // Preserve the outside edges of the swapped span for unequal widths.
      shift(dest, right ? drag.left - dest.rect.left : drag.right - dest.rect.right);
      for (var i = math.min(oldIndex, destIndex) + 1;
          i < math.max(oldIndex, destIndex);
          i++) {
        shift(row[i], right ? delta : -delta);
      }
      return Map.unmodifiable(offsets);
    }

    // Project the persistent order onto just this visible row and anchor.
    final order = next.rows[lane.zone];
    final at = order.indexOf(dragId);
    final newIndex = row.where((s) {
      final idx = order.indexOf(s.id);
      return idx >= 0 && idx < at;
    }).length;
    if (oldIndex >= 0) {
      if (oldIndex == newIndex) return const {};
      final direction = oldIndex < newIndex ? 1 : -1;
      final left = math.min(oldIndex, oldIndex + direction);
      final a = row[left], b = row[left + 1];
      final gap = math.max(
        b.rect.left - a.rect.right,
        a.id == 'tune' && b.id == 'quality' ? lane.safeGap : 0.0,
      );
      for (var i = oldIndex; i != newIndex;) {
        i += direction;
        shift(row[i], -direction * (width + gap));
      }
    } else {
      final align = grouped ? const [0, 2, 1][group] : lane.align;
      final needsGap = (dragId == 'quality' && newIndex > 0 &&
              row[newIndex - 1].id == 'tune') ||
          (dragId == 'tune' && newIndex < row.length &&
              row[newIndex].id == 'quality');
      final space = width + (needsGap ? lane.safeGap : 0.0);
      for (var i = 0; i < row.length; i++) {
        final before = i < newIndex;
        final dx = switch (align) {
          0 => before ? 0.0 : space,
          1 => before ? -space : 0.0,
          _ => before ? -space / 2 : space / 2,
        };
        shift(row[i], dx);
      }
    }
    return Map.unmodifiable(offsets);
  }
}
