import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Physical anchor group inside a horizontal zone lane (Blueprint B07).
enum ZoneGroupSlot64 {
  left('靠左'),
  center('居中'),
  right('靠右');

  const ZoneGroupSlot64(this.label);
  final String label;
}

/// Overall alignment strategy of a zone lane.
enum ZoneAlignment64 {
  split('左右分组'),
  left('整体靠左'),
  center('整体居中'),
  right('整体靠右'),
  spread('均匀分布');

  const ZoneAlignment64(this.label);
  final String label;
}

/// Drop operation derived from aiming ratio (Blueprint B06: 23% / 54% / 23%).
enum DropOp64 {
  insertBefore,
  swap,
  insertAfter,
  appendToZone,
}

@immutable
class ZoneDefinition64 {
  const ZoneDefinition64({
    required this.id,
    required this.indexNumber,
    required this.title,
    required this.purpose,
    this.acceptsTools = true,
    this.defaultAlignment = ZoneAlignment64.split,
  });

  final String id;
  final int indexNumber;
  final String title;
  final String purpose;
  final bool acceptsTools;
  final ZoneAlignment64 defaultAlignment;
}

@immutable
class ZoneActionSpec64 {
  const ZoneActionSpec64({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.icon,
    this.activeIcon,
    required this.compatibleZones,
    required this.defaultZone,
    this.defaultGroup = ZoneGroupSlot64.left,
    this.removable = true,
    this.systemFixed = false,
    this.priority = 50,
    this.defaultVisible = true,
  });

  final String id;
  final String label;
  final String shortLabel;
  final IconData icon;
  final IconData? activeIcon;
  final Set<String> compatibleZones;
  final String defaultZone;
  final ZoneGroupSlot64 defaultGroup;
  final bool removable;
  /// System-fixed items (e.g. Back / Close / Permission confirmation) cannot be
  /// moved, hidden, or unlocked by user layout customization. Distinct from
  /// user-toggled `lockedActions` (Review Item 4).
  final bool systemFixed;
  final int priority;
  final bool defaultVisible;
}

@immutable
class ZoneDropTarget64 {
  const ZoneDropTarget64({
    required this.zoneId,
    required this.op,
    this.anchorActionId,
    this.targetGroup,
  });

  final String zoneId;
  final DropOp64 op;
  final String? anchorActionId;
  final ZoneGroupSlot64? targetGroup;

  @override
  bool operator ==(Object other) =>
      other is ZoneDropTarget64 &&
      zoneId == other.zoneId &&
      op == other.op &&
      anchorActionId == other.anchorActionId &&
      targetGroup == other.targetGroup;

  @override
  int get hashCode => Object.hash(zoneId, op, anchorActionId, targetGroup);
}

@immutable
class ZoneMoveResult64 {
  const ZoneMoveResult64({
    required this.applied,
    required this.message,
    this.canUndo = false,
  });

  final bool applied;
  final String message;
  final bool canUndo;
}

/// Immutable, validated snapshot of a page's zone customization state.
/// Position (`zones`), grouping (`groups`), alignment (`alignments`),
/// spacing (`zoneSpacing`), user locks (`lockedActions`), visibility (`hiddenActions`),
/// and per-zone display preferences (`zoneOptions`) are persisted independently.
@immutable
class ZoneLayoutSnapshot64 {
  const ZoneLayoutSnapshot64({
    required this.surfaceId,
    required this.zones,
    required this.groups,
    required this.alignments,
    required this.lockedActions,
    required this.hiddenActions,
    required this.zoneSpacing,
    this.zoneOptions = const {},
  });

  final String surfaceId;
  final Map<String, List<String>> zones;
  final Map<String, ZoneGroupSlot64> groups;
  final Map<String, ZoneAlignment64> alignments;
  final Set<String> lockedActions;
  final Set<String> hiddenActions;
  final Map<String, double> zoneSpacing;
  final Map<String, String> zoneOptions;

  List<String> itemsIn(String zoneId) =>
      List<String>.unmodifiable(zones[zoneId] ?? const []);

  ZoneGroupSlot64 groupOf(String actionId,
          [ZoneGroupSlot64 fallback = ZoneGroupSlot64.left]) =>
      groups[actionId] ?? fallback;

  ZoneAlignment64 alignmentOf(String zoneId,
          [ZoneAlignment64 fallback = ZoneAlignment64.split]) =>
      alignments[zoneId] ?? fallback;

  double spacingOf(String zoneId) => zoneSpacing[zoneId] ?? 6.0;

  String optionOf(String key, [String fallback = '']) =>
      zoneOptions[key] ?? fallback;

  bool isUserLocked(String actionId) => lockedActions.contains(actionId);
  bool isLocked(String actionId) => lockedActions.contains(actionId);
  bool isHidden(String actionId) => hiddenActions.contains(actionId);

  String? zoneOf(String actionId) {
    for (final entry in zones.entries) {
      if (entry.value.contains(actionId)) return entry.key;
    }
    return null;
  }

  int indexInZone(String actionId) {
    final z = zoneOf(actionId);
    if (z == null) return -1;
    return zones[z]!.indexOf(actionId);
  }

  ZoneLayoutSnapshot64 copyWith({
    Map<String, List<String>>? zones,
    Map<String, ZoneGroupSlot64>? groups,
    Map<String, ZoneAlignment64>? alignments,
    Set<String>? lockedActions,
    Set<String>? hiddenActions,
    Map<String, double>? zoneSpacing,
    Map<String, String>? zoneOptions,
  }) {
    return ZoneLayoutSnapshot64(
      surfaceId: surfaceId,
      zones: zones ??
          {for (final e in this.zones.entries) e.key: List<String>.of(e.value)},
      groups: groups ?? Map<String, ZoneGroupSlot64>.of(this.groups),
      alignments: alignments ?? Map<String, ZoneAlignment64>.of(this.alignments),
      lockedActions: lockedActions ?? Set<String>.of(this.lockedActions),
      hiddenActions: hiddenActions ?? Set<String>.of(this.hiddenActions),
      zoneSpacing: zoneSpacing ?? Map<String, double>.of(this.zoneSpacing),
      zoneOptions: zoneOptions ?? Map<String, String>.of(this.zoneOptions),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'schema': 'purelive/layout-6.4-neon',
        'version': 2,
        'surface': surfaceId,
        'zones': {
          for (final e in zones.entries) e.key: List<String>.of(e.value),
        },
        'groups': {for (final e in groups.entries) e.key: e.value.name},
        'alignments': {for (final e in alignments.entries) e.key: e.value.name},
        'locked': lockedActions.toList()..sort(),
        'hidden': hiddenActions.toList()..sort(),
        'spacing': {for (final e in zoneSpacing.entries) e.key: e.value},
        if (zoneOptions.isNotEmpty) 'options': Map<String, String>.of(zoneOptions),
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  @override
  bool operator ==(Object other) {
    if (other is! ZoneLayoutSnapshot64 || surfaceId != other.surfaceId) {
      return false;
    }
    if (zones.length != other.zones.length) return false;
    for (final k in zones.keys) {
      if (!listEquals(zones[k], other.zones[k])) return false;
    }
    return mapEquals(groups, other.groups) &&
        mapEquals(alignments, other.alignments) &&
        setEquals(lockedActions, other.lockedActions) &&
        setEquals(hiddenActions, other.hiddenActions) &&
        mapEquals(zoneSpacing, other.zoneSpacing) &&
        mapEquals(zoneOptions, other.zoneOptions);
  }

  @override
  int get hashCode => Object.hash(
        surfaceId,
        zones.length,
        groups.length,
        lockedActions.length,
        hiddenActions.length,
        zoneOptions.length,
      );
}

abstract interface class ZonePersistenceStore64 {
  String? read(String surfaceId);
  /// Returns `true` when persisted cleanly, `false` if storage failed.
  bool write(String surfaceId, String jsonPayload);
  void clear(String surfaceId);
}
enum _DraftPushResult64 { applied, unchanged, persistFailed }
class MemoryZonePersistenceStore64 implements ZonePersistenceStore64 {
  MemoryZonePersistenceStore64({this.simulateWriteFailure = false});

  final bool simulateWriteFailure;
  final Map<String, String> _data = {};

  @override
  String? read(String surfaceId) => _data[surfaceId];

  @override
  bool write(String surfaceId, String jsonPayload) {
    if (simulateWriteFailure) return false;
    _data[surfaceId] = jsonPayload;
    return true;
  }

  @override
  void clear(String surfaceId) {
    _data.remove(surfaceId);
  }
}

final MemoryZonePersistenceStore64 defaultZoneStore64 =
    MemoryZonePersistenceStore64();

/// Universal ZONES.md + NF-Slot controller (hardened per Review Item 4).
///
/// Guarantees:
/// - Pre-mutation validation: self-drops, stale anchors, and no-op moves NEVER
///   mutate layout or push empty undo entries.
/// - Strict lock invariance: neither `applyDrop`, `moveStep`, `moveToZone`, nor
///   `swapLanes` may ever alter any user-locked or system-fixed item's zone,
///   index, or group!
class ZoneLayoutController64 extends ChangeNotifier {
  ZoneLayoutController64({
    required this.surfaceId,
    required List<ZoneDefinition64> zones,
    required List<ZoneActionSpec64> actions,
    required ZoneLayoutSnapshot64 factoryDefault,
    this.store,
  })  : zones = List.unmodifiable(zones),
        actions = List.unmodifiable(actions),
        _zoneMap = {for (final z in zones) z.id: z},
        _actionMap = {for (final a in actions) a.id: a},
        _factoryDefault = factoryDefault {
    _committed = _loadInitial() ?? factoryDefault;
    _draft = _committed;
  }

  final String surfaceId;
  final List<ZoneDefinition64> zones;
  final List<ZoneActionSpec64> actions;
  final Map<String, ZoneDefinition64> _zoneMap;
  final Map<String, ZoneActionSpec64> _actionMap;
  final ZoneLayoutSnapshot64 _factoryDefault;
  final ZonePersistenceStore64? store;

  late ZoneLayoutSnapshot64 _committed;
  late ZoneLayoutSnapshot64 _draft;
  bool _editing = false;
  String? _selectedActionId;
  String? _draggingActionId;
  ZoneDropTarget64? _hoverTarget;
  final List<ZoneLayoutSnapshot64> _undoStack = [];
  final List<ZoneLayoutSnapshot64> _redoStack = [];

  ZoneLayoutSnapshot64 get active => _editing ? _draft : _committed;
  ZoneLayoutSnapshot64 get committed => _committed;
  ZoneLayoutSnapshot64 get factoryDefault => _factoryDefault;
  bool get editing => _editing;
  String? get selectedActionId => _selectedActionId;
  String? get draggingActionId => _draggingActionId;
  ZoneDropTarget64? get hoverTarget => _hoverTarget;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  bool get hasUnsavedChanges => _editing && _draft != _committed;

  ZoneActionSpec64? actionById(String id) => _actionMap[id];
  ZoneDefinition64? zoneById(String id) => _zoneMap[id];

  bool isSystemFixed(String actionId) => _actionMap[actionId]?.systemFixed ?? false;
  bool isImmovable(String actionId, [ZoneLayoutSnapshot64? snap]) {
    final s = snap ?? active;
    return isSystemFixed(actionId) || s.isUserLocked(actionId);
  }

  bool isZoneCompatible(String actionId, String zoneId) {
    final spec = _actionMap[actionId];
    final zone = _zoneMap[zoneId];
    if (spec == null || zone == null || !zone.acceptsTools || spec.systemFixed) {
      return false;
    }
    return spec.compatibleZones.contains(zoneId);
  }

  static DropOp64 aimFromRatio(double ratio) {
    if (ratio < 0.23) return DropOp64.insertBefore;
    if (ratio > 0.77) return DropOp64.insertAfter;
    return DropOp64.swap;
  }

  /// Verifies that every user-locked and system-fixed item keeps the exact same
  /// zone, index, and group between [before] and [after].
  String? _lockedViolation(
    ZoneLayoutSnapshot64 before,
    ZoneLayoutSnapshot64 after,
  ) {
    for (final spec in actions) {
      if (!isImmovable(spec.id, before)) continue;
      final zBefore = before.zoneOf(spec.id);
      final zAfter = after.zoneOf(spec.id);
      final iBefore = before.indexInZone(spec.id);
      final iAfter = after.indexInZone(spec.id);
      final gBefore = before.groupOf(spec.id, spec.defaultGroup);
      final gAfter = after.groupOf(spec.id, spec.defaultGroup);
      if (zBefore != zAfter || iBefore != iAfter || gBefore != gAfter) {
        return spec.label;
      }
    }
    return null;
  }

  void beginEditing({String? focusActionId}) {
    if (!_editing) {
      _editing = true;
      _draft = _committed;
      _undoStack.clear();
      _redoStack.clear();
    }
    if (focusActionId != null && _actionMap.containsKey(focusActionId)) {
      _selectedActionId = focusActionId;
    }
    notifyListeners();
  }

  void selectAction(String? actionId) {
    if (actionId != null && !_actionMap.containsKey(actionId)) return;
    _selectedActionId = actionId;
    notifyListeners();
  }

  void startDrag(String actionId) {
    final spec = _actionMap[actionId];
    if (spec == null || isImmovable(actionId)) return;
    if (!_editing) {
      _editing = true;
      _draft = _committed;
    }
    _selectedActionId = actionId;
    _draggingActionId = actionId;
    _hoverTarget = null;
    notifyListeners();
  }

  void updateHoverTarget(ZoneDropTarget64? target) {
    if (_hoverTarget == target) return;
    _hoverTarget = target;
    notifyListeners();
  }

  void cancelDrag() {
    if (_draggingActionId == null && _hoverTarget == null) return;
    _draggingActionId = null;
    _hoverTarget = null;
    notifyListeners();
  }

  void cancelEditing() {
    _editing = false;
    _draft = _committed;
    _selectedActionId = null;
    _draggingActionId = null;
    _hoverTarget = null;
    _undoStack.clear();
    _redoStack.clear();
    notifyListeners();
  }

  ZoneMoveResult64 commitEditing() {
    if (_editing) {
      final prev = _committed;
      final ok = _persist(_draft);
      if (!ok) {
        _committed = prev;
        notifyListeners();
        return const ZoneMoveResult64(
          applied: false,
          message: '本地存储写入失败，布局尚未保存',
        );
      }
      _committed = _draft;
      _editing = false;
      _selectedActionId = null;
      _draggingActionId = null;
      _hoverTarget = null;
      notifyListeners();
      return const ZoneMoveResult64(applied: true, message: '已保存布局');
    }
    return const ZoneMoveResult64(applied: true, message: '无待保存更改');
  }

  _DraftPushResult64 _pushDraftResult(
    ZoneLayoutSnapshot64 next, {
    bool autoCommitIfIdle = true,
  }) {
    final base = _editing ? _draft : _committed;
    if (next == base) return _DraftPushResult64.unchanged;
    if (!_editing && autoCommitIfIdle && !_persist(next)) {
      return _DraftPushResult64.persistFailed;
    }
    _undoStack.add(base);
    if (_undoStack.length > 40) _undoStack.removeAt(0);
    _redoStack.clear();
    if (_editing) {
      _draft = next;
    } else if (autoCommitIfIdle) {
      _committed = next;
      _draft = next;
    }
    notifyListeners();
    return _DraftPushResult64.applied;
  }

  bool _pushDraft(ZoneLayoutSnapshot64 next, {bool autoCommitIfIdle = true}) {
    return _pushDraftResult(next, autoCommitIfIdle: autoCommitIfIdle) ==
        _DraftPushResult64.applied;
  }

  /// Hardened drag-drop protocol (Review Item 4):
  /// - Validates source, target zone, self-drop, stale anchor, and locked items
  ///   STRICTLY BEFORE mutating any list.
  /// - Never degrades a locked swap into an insertion that shifts the locked item!
  ZoneMoveResult64 applyDrop(String actionId, ZoneDropTarget64 target) {
    _draggingActionId = null;
    _hoverTarget = null;

    final spec = _actionMap[actionId];
    final targetZone = _zoneMap[target.zoneId];
    if (spec == null || targetZone == null || !targetZone.acceptsTools) {
      notifyListeners();
      return const ZoneMoveResult64(applied: false, message: '该区域不接受工具按钮');
    }

    final current = active;
    if (spec.systemFixed) {
      notifyListeners();
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」为系统固定安全位，不可移动',
      );
    }
    if (current.isUserLocked(actionId)) {
      notifyListeners();
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」已锁定位置，解锁后可移动',
      );
    }
    if (!spec.compatibleZones.contains(target.zoneId)) {
      notifyListeners();
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」与「${targetZone.title}」不兼容',
      );
    }

    // 1. Self-drop check BEFORE any mutation!
    if (target.anchorActionId == actionId) {
      notifyListeners();
      return const ZoneMoveResult64(applied: false, message: '位置未变化');
    }

    // 2. Stale/missing anchor validation BEFORE any mutation!
    final existingTargetList = current.itemsIn(target.zoneId);
    if (target.op != DropOp64.appendToZone) {
      if (target.anchorActionId == null ||
          !existingTargetList.contains(target.anchorActionId)) {
        notifyListeners();
        return const ZoneMoveResult64(applied: false, message: '目标锚点已失效，未修改布局');
      }
    }

    final sourceZoneId = current.zoneOf(actionId);
    final nextZones = {
      for (final e in current.zones.entries) e.key: List<String>.of(e.value),
    };
    nextZones.putIfAbsent(target.zoneId, () => <String>[]);
    final nextGroups = Map<String, ZoneGroupSlot64>.of(current.groups);
    final nextHidden = Set<String>.of(current.hiddenActions)..remove(actionId);

    // 3. Swap operation (strictly rejects locked anchor — NEVER degrades to shifting it!).
    if (target.op == DropOp64.swap && target.anchorActionId != null) {
      final anchorId = target.anchorActionId!;
      final anchorSpec = _actionMap[anchorId];
      if (anchorSpec == null) {
        notifyListeners();
        return const ZoneMoveResult64(applied: false, message: '目标控件不存在');
      }
      if (isImmovable(anchorId, current)) {
        notifyListeners();
        return ZoneMoveResult64(
          applied: false,
          message: '「${anchorSpec.label}」位置已锁定，无法与其互换',
        );
      }
      if (sourceZoneId != null && anchorSpec.compatibleZones.contains(sourceZoneId)) {
        final srcList = nextZones[sourceZoneId]!;
        final dstList = nextZones[target.zoneId]!;
        final srcIdx = srcList.indexOf(actionId);
        final dstIdx = dstList.indexOf(anchorId);
        if (srcIdx >= 0 && dstIdx >= 0) {
          if (sourceZoneId == target.zoneId) {
            srcList[srcIdx] = anchorId;
            srcList[dstIdx] = actionId;
          } else {
            srcList[srcIdx] = anchorId;
            dstList[dstIdx] = actionId;
          }
          final srcGroup = nextGroups[actionId] ?? spec.defaultGroup;
          final dstGroup = nextGroups[anchorId] ?? anchorSpec.defaultGroup;
          nextGroups[actionId] = dstGroup;
          nextGroups[anchorId] = srcGroup;
          final candidate = current.copyWith(
            zones: nextZones,
            groups: nextGroups,
            hiddenActions: nextHidden,
          );
          final violation = _lockedViolation(current, candidate);
          if (violation != null) {
            notifyListeners();
            return ZoneMoveResult64(
              applied: false,
              message: '移动会影响已锁定控件「$violation」，已取消',
            );
          }
          final pushStatus = _pushDraftResult(candidate);
          if (pushStatus == _DraftPushResult64.persistFailed) {
            return const ZoneMoveResult64(
              applied: false,
              message: '本地存储写入失败，布局未保存',
            );
          }
          if (pushStatus == _DraftPushResult64.unchanged) {
            notifyListeners();
            return const ZoneMoveResult64(applied: false, message: '位置未变化');
          }
          return ZoneMoveResult64(
            applied: true,
            canUndo: true,
            message: '已将「${spec.label}」与「${anchorSpec.label}」互换位置',
          );
        }
      }
      // Unidirectional compatibility (anchor cannot move back to sourceZoneId):
      // attempt insertBefore only if it does NOT disturb any locked item!
    }

    // 4. InsertBefore / InsertAfter / AppendToZone
    if (sourceZoneId != null) {
      nextZones[sourceZoneId]?.remove(actionId);
    }
    final dstList = nextZones[target.zoneId]!;
    int insertIdx = dstList.length;
    if (target.anchorActionId != null) {
      final anchorIdx = dstList.indexOf(target.anchorActionId!);
      if (anchorIdx < 0) {
        notifyListeners();
        return const ZoneMoveResult64(applied: false, message: '目标锚点已失效');
      }
      insertIdx = target.op == DropOp64.insertAfter ? anchorIdx + 1 : anchorIdx;
    }
    insertIdx = insertIdx.clamp(0, dstList.length);
    dstList.insert(insertIdx, actionId);

    if (target.targetGroup != null) {
      nextGroups[actionId] = target.targetGroup!;
    } else if (target.anchorActionId != null &&
        nextGroups.containsKey(target.anchorActionId)) {
      nextGroups[actionId] = nextGroups[target.anchorActionId]!;
    }

    final candidate = current.copyWith(
      zones: nextZones,
      groups: nextGroups,
      hiddenActions: nextHidden,
    );

    // Reject if ANY locked/system-fixed item's zone, index, or group changed!
    final violation = _lockedViolation(current, candidate);
    if (violation != null) {
      notifyListeners();
      return ZoneMoveResult64(
        applied: false,
        message: '无法移动：会改变已锁定项「$violation」的位置',
      );
    }

    final pushStatus = _pushDraftResult(candidate);
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，布局未保存',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      notifyListeners();
      return const ZoneMoveResult64(applied: false, message: '位置未变化');
    }

    // Report accurate 1-based ordinal within the item's own group so
    // status tabs never count fixed left buttons like `menu` (P1-C fix!).
    final itemGroup = nextGroups[actionId] ?? spec.defaultGroup;
    final sameGroupList = [
      for (final id in dstList)
        if ((nextGroups[id] ?? _actionMap[id]?.defaultGroup) == itemGroup) id,
    ];
    final sameGroupPos = sameGroupList.indexOf(actionId);
    final displayOrdinal = (sameGroupPos >= 0 ? sameGroupPos : insertIdx) + 1;

    return ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已将「${spec.label}」移至${targetZone.title}第 $displayOrdinal 项',
    );
  }

  /// Step reorder within current lane (strictly consistent with drag lock rules!).
  /// If an adjacent slot is locked, searches for the nearest unlocked slot in
  /// direction [delta] to swap with so the locked item stays at its exact index!
  ZoneMoveResult64 moveStep(String actionId, int delta) {
    final spec = _actionMap[actionId];
    if (spec == null) {
      return const ZoneMoveResult64(applied: false, message: '未找到目标控件');
    }
    final current = active;
    if (isImmovable(actionId, current)) {
      return ZoneMoveResult64(
        applied: false,
        message: spec.systemFixed
            ? '「${spec.label}」为系统固定位'
            : '「${spec.label}」已锁定位置',
      );
    }
    final zoneId = current.zoneOf(actionId);
    if (zoneId == null) {
      return const ZoneMoveResult64(applied: false, message: '该按钮当前已隐藏');
    }
    final list = List<String>.of(current.itemsIn(zoneId));
    final idx = list.indexOf(actionId);
    if (idx < 0 || delta == 0) {
      return const ZoneMoveResult64(applied: false, message: '位置未变化');
    }
    final step = delta > 0 ? 1 : -1;
    final adjacentIdx = idx + step;
    if (adjacentIdx < 0 || adjacentIdx >= list.length) {
      return const ZoneMoveResult64(applied: false, message: '已到达当前栏边界');
    }

    if (isImmovable(list[adjacentIdx], current)) {
      // Cannot shift locked neighbor! Only allow jumping by swapping with an
      // unlocked slot beyond the locked neighbor if one exists? No: per Review Item 4,
      // trying to push A past locked B must be rejected consistently with drag!
      final lockedLabel = _actionMap[list[adjacentIdx]]?.label ?? list[adjacentIdx];
      return ZoneMoveResult64(
        applied: false,
        message: '相邻项「$lockedLabel」已锁定，无法跨过或挪动其位置',
      );
    }

    // Direct swap with adjacent unlocked neighbor preserves all other indices.
    final swapped = list[adjacentIdx];
    list[adjacentIdx] = actionId;
    list[idx] = swapped;
    final nextZones = {
      for (final e in current.zones.entries) e.key: List<String>.of(e.value),
    };
    nextZones[zoneId] = list;
    final candidate = current.copyWith(zones: nextZones);
    final violation = _lockedViolation(current, candidate);
    if (violation != null) {
      return ZoneMoveResult64(
        applied: false,
        message: '无法移动：会影响已锁定项「$violation」',
      );
    }
    final pushStatus = _pushDraftResult(candidate);
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，布局未保存',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      return const ZoneMoveResult64(applied: false, message: '位置未变化');
    }
    return ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已将「${spec.label}」调整至第 ${adjacentIdx + 1} 项',
    );
  }

  /// Direct cross-zone move respecting lock invariance.
  ZoneMoveResult64 moveToZone(
    String actionId,
    String targetZoneId, {
    int? index,
    ZoneGroupSlot64? group,
  }) {
    final spec = _actionMap[actionId];
    final targetZone = _zoneMap[targetZoneId];
    if (spec == null || targetZone == null || !targetZone.acceptsTools) {
      return const ZoneMoveResult64(applied: false, message: '目标区域不可用');
    }
    final current = active;
    if (isImmovable(actionId, current)) {
      return ZoneMoveResult64(
        applied: false,
        message: spec.systemFixed
            ? '「${spec.label}」为系统固定位'
            : '「${spec.label}」已锁定位置',
      );
    }
    if (!spec.compatibleZones.contains(targetZoneId)) {
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」不支持移入「${targetZone.title}」',
      );
    }
    final nextZones = {
      for (final e in current.zones.entries) e.key: List<String>.of(e.value),
    };
    for (final list in nextZones.values) {
      list.remove(actionId);
    }
    final dst = nextZones.putIfAbsent(targetZoneId, () => <String>[]);
    final insertAt = (index ?? dst.length).clamp(0, dst.length);
    dst.insert(insertAt, actionId);
    final nextGroups = Map<String, ZoneGroupSlot64>.of(current.groups);
    if (group != null) nextGroups[actionId] = group;
    final nextHidden = Set<String>.of(current.hiddenActions)..remove(actionId);

    final candidate = current.copyWith(
      zones: nextZones,
      groups: nextGroups,
      hiddenActions: nextHidden,
    );
    final violation = _lockedViolation(current, candidate);
    if (violation != null) {
      return ZoneMoveResult64(
        applied: false,
        message: '无法移入：会改变已锁定项「$violation」的位置',
      );
    }
    final pushStatus = _pushDraftResult(candidate);
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，布局未保存',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      return const ZoneMoveResult64(applied: false, message: '位置未变化');
    }
    return ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已将「${spec.label}」移至${targetZone.title}',
    );
  }

  /// Explicit whole-lane swap between two compatible lanes.
  /// Locked/system-fixed items remain pinned at their exact indices.
  ZoneMoveResult64 swapLanes(String zoneA, String zoneB) {
    final current = active;
    final listA = current.itemsIn(zoneA);
    final listB = current.itemsIn(zoneB);

    final pinnedA = <int, String>{};
    final moveToB = <String>[];
    for (int i = 0; i < listA.length; i++) {
      final id = listA[i];
      final spec = _actionMap[id];
      if (spec != null &&
          !isImmovable(id, current) &&
          spec.compatibleZones.contains(zoneB)) {
        moveToB.add(id);
      } else {
        pinnedA[i] = id;
      }
    }

    final pinnedB = <int, String>{};
    final moveToA = <String>[];
    for (int i = 0; i < listB.length; i++) {
      final id = listB[i];
      final spec = _actionMap[id];
      if (spec != null &&
          !isImmovable(id, current) &&
          spec.compatibleZones.contains(zoneA)) {
        moveToA.add(id);
      } else {
        pinnedB[i] = id;
      }
    }

    if (moveToA.isEmpty && moveToB.isEmpty) {
      return const ZoneMoveResult64(applied: false, message: '无可互换的未锁定按钮');
    }

    List<String> rebuildWithPins(Map<int, String> pins, List<String> incoming) {
      final total = pins.length + incoming.length;
      final out = List<String?>.filled(total, null);
      for (final e in pins.entries) {
        if (e.key < total) out[e.key] = e.value;
      }
      var cursor = 0;
      for (int i = 0; i < total; i++) {
        if (out[i] == null && cursor < incoming.length) {
          out[i] = incoming[cursor++];
        }
      }
      return [
        for (final v in out)
          if (v != null) v,
        for (final e in pins.entries)
          if (e.key >= total) e.value,
        for (; cursor < incoming.length; cursor++) incoming[cursor],
      ];
    }

    final nextZones = {
      for (final e in current.zones.entries) e.key: List<String>.of(e.value),
    };
    nextZones[zoneA] = rebuildWithPins(pinnedA, moveToA);
    nextZones[zoneB] = rebuildWithPins(pinnedB, moveToB);

    final candidate = current.copyWith(zones: nextZones);
    final violation = _lockedViolation(current, candidate);
    if (violation != null) {
      return ZoneMoveResult64(
        applied: false,
        message: '整排互换会改变已锁定项「$violation」的索引，请先解锁',
      );
    }
    final pushStatus = _pushDraftResult(candidate);
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，布局未保存',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      return const ZoneMoveResult64(applied: false, message: '布局未变化');
    }
    return const ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已整排互换兼容工具',
    );
  }

  void setActionGroup(String actionId, ZoneGroupSlot64 group) {
    final current = active;
    if (isImmovable(actionId, current)) return;
    final nextGroups = Map<String, ZoneGroupSlot64>.of(current.groups)
      ..[actionId] = group;
    _pushDraft(current.copyWith(groups: nextGroups));
  }

  void setZoneAlignment(String zoneId, ZoneAlignment64 alignment) {
    final current = active;
    final nextAlign = Map<String, ZoneAlignment64>.of(current.alignments)
      ..[zoneId] = alignment;
    _pushDraft(current.copyWith(alignments: nextAlign));
  }

  void setZoneSpacing(String zoneId, double spacing) {
    final current = active;
    final nextSpacing = Map<String, double>.of(current.zoneSpacing)
      ..[zoneId] = spacing.clamp(2.0, 18.0);
    _pushDraft(current.copyWith(zoneSpacing: nextSpacing));
  }

  void setZoneOption(String key, String value) {
    final current = active;
    final nextOptions = Map<String, String>.of(current.zoneOptions)
      ..[key] = value;
    _pushDraft(current.copyWith(zoneOptions: nextOptions));
  }

  ZoneMoveResult64 toggleLock(String actionId) {
    final spec = _actionMap[actionId];
    if (spec == null) {
      return const ZoneMoveResult64(applied: false, message: '未找到控件');
    }
    if (spec.systemFixed) {
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」为系统固定安全位，无需手动锁定',
      );
    }
    final current = active;
    final nextLocked = Set<String>.of(current.lockedActions);
    final locked = nextLocked.add(actionId);
    if (!locked) nextLocked.remove(actionId);
    final pushStatus = _pushDraftResult(
      current.copyWith(lockedActions: nextLocked),
    );
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，锁定状态未保存',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      return const ZoneMoveResult64(applied: false, message: '状态未变化');
    }
    return ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: locked
          ? '已锁定「${spec.label}」位置（不影响正常点击）'
          : '已解锁「${spec.label}」位置',
    );
  }

  ZoneMoveResult64 hideAction(String actionId) {
    final spec = _actionMap[actionId];
    if (spec == null) {
      return const ZoneMoveResult64(applied: false, message: '未找到控件');
    }
    if (!spec.removable || spec.systemFixed) {
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」为核心保底操作，不可移除',
      );
    }
    final current = active;
    if (current.isUserLocked(actionId)) {
      return ZoneMoveResult64(
        applied: false,
        message: '「${spec.label}」已锁定，解锁后可移除',
      );
    }
    final nextZones = {
      for (final e in current.zones.entries)
        e.key: List<String>.of(e.value)..remove(actionId),
    };
    final nextHidden = Set<String>.of(current.hiddenActions)..add(actionId);
    final candidate =
        current.copyWith(zones: nextZones, hiddenActions: nextHidden);
    final violation = _lockedViolation(current, candidate);
    if (violation != null) {
      return ZoneMoveResult64(
        applied: false,
        message: '移除会改变已锁定项「$violation」的位置，请先解锁',
      );
    }
    final pushStatus = _pushDraftResult(candidate);
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，布局未保存',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      return const ZoneMoveResult64(applied: false, message: '状态未变化');
    }
    return ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已移除「${spec.label}」',
    );
  }

  ZoneMoveResult64 restoreAction(String actionId, {String? zoneId}) {
    final spec = _actionMap[actionId];
    if (spec == null) {
      return const ZoneMoveResult64(applied: false, message: '未找到控件');
    }
    final dstZone =
        (zoneId != null && spec.compatibleZones.contains(zoneId))
            ? zoneId
            : spec.defaultZone;
    return moveToZone(actionId, dstZone, group: spec.defaultGroup);
  }

  ZoneMoveResult64 undo() {
    if (_undoStack.isEmpty) {
      return const ZoneMoveResult64(applied: false, message: '没有可撤销的修改');
    }
    final current = active;
    final previous = _undoStack.last;
    if (!_editing && !_persist(previous)) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，未能撤销布局调整',
      );
    }
    _undoStack.removeLast();
    _redoStack.add(current);
    if (_editing) {
      _draft = previous;
    } else {
      _committed = previous;
      _draft = previous;
    }
    notifyListeners();
    return const ZoneMoveResult64(applied: true, message: '已撤销上一步布局调整');
  }

  ZoneMoveResult64 redo() {
    if (_redoStack.isEmpty) {
      return const ZoneMoveResult64(applied: false, message: '没有可重做的修改');
    }
    final current = active;
    final next = _redoStack.last;
    if (!_editing && !_persist(next)) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，未能重做布局调整',
      );
    }
    _redoStack.removeLast();
    _undoStack.add(current);
    if (_editing) {
      _draft = next;
    } else {
      _committed = next;
      _draft = next;
    }
    notifyListeners();
    return const ZoneMoveResult64(applied: true, message: '已重做布局调整');
  }

  ZoneMoveResult64 resetAll() {
    if (active == _factoryDefault) {
      return const ZoneMoveResult64(applied: false, message: '已是出厂默认布局');
    }
    final pushStatus = _pushDraftResult(_factoryDefault);
    if (pushStatus == _DraftPushResult64.persistFailed) {
      return const ZoneMoveResult64(
        applied: false,
        message: '本地存储写入失败，未能恢复默认布局',
      );
    }
    if (pushStatus == _DraftPushResult64.unchanged) {
      return const ZoneMoveResult64(applied: false, message: '已是出厂默认布局');
    }
    return const ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已恢复出厂默认布局',
    );
  }

  String exportJson() => active.toPrettyJson();

  ZoneMoveResult64 importJson(String rawJson, {bool commitImmediately = false}) {
    final ZoneLayoutSnapshot64 parsed;
    try {
      parsed = _parseAndValidateJson(rawJson);
    } on FormatException catch (e) {
      return ZoneMoveResult64(applied: false, message: '导入失败：${e.message}');
    }
    if (commitImmediately) {
      if (!_persist(parsed)) {
        return const ZoneMoveResult64(
          applied: false,
          message: '本地存储写入失败，未能保存导入布局',
        );
      }
      if (parsed != _committed) {
        _undoStack.add(_committed);
        if (_undoStack.length > 40) _undoStack.removeAt(0);
        _redoStack.clear();
      }
      _committed = parsed;
      _draft = parsed;
      notifyListeners();
      return const ZoneMoveResult64(
        applied: true,
        canUndo: true,
        message: '已导入并持久化布局配置',
      );
    }
    if (!_editing) {
      _editing = true;
      _draft = _committed;
    }
    _pushDraft(parsed, autoCommitIfIdle: false);
    return const ZoneMoveResult64(
      applied: true,
      canUndo: true,
      message: '已载入预览草稿（未覆盖正式布局）',
    );
  }

  ZoneLayoutSnapshot64 _parseAndValidateJson(String rawJson) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on FormatException {
      throw const FormatException('JSON 语法无效');
    }
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('根节点必须为对象');
    }
    if (decoded['schema'] != 'purelive/layout-6.4-neon') {
      throw const FormatException('不支持的布局协议标识');
    }
    if (decoded['surface'] != surfaceId) {
      throw FormatException('页面标识不匹配（期望 $surfaceId）');
    }
    final rawZones = decoded['zones'];
    if (rawZones is! Map<String, Object?>) {
      throw const FormatException('缺少 zones 字段');
    }

    final seen = <String>{};
    final nextZones = <String, List<String>>{
      for (final z in zones) z.id: <String>[],
    };

    for (final entry in rawZones.entries) {
      final zone = _zoneMap[entry.key];
      if (zone == null || !zone.acceptsTools) continue;
      final list = entry.value;
      if (list is! List<Object?>) {
        throw FormatException('区域 ${entry.key} 列表格式错误');
      }
      for (final rawId in list) {
        if (rawId is! String) continue;
        final spec = _actionMap[rawId];
        if (spec == null) continue;
        if (!spec.compatibleZones.contains(zone.id)) {
          throw FormatException('控件 $rawId 不允许放置在 ${zone.title}');
        }
        if (!seen.add(rawId)) {
          throw FormatException('控件 $rawId 重复出现');
        }
        nextZones[zone.id]!.add(rawId);
      }
    }

    for (final spec in actions) {
      if (!spec.removable && !seen.contains(spec.id)) {
        nextZones[spec.defaultZone]!.add(spec.id);
        seen.add(spec.id);
      }
    }

    final nextHidden = <String>{
      for (final spec in actions)
        if (!seen.contains(spec.id)) spec.id,
    };

    final nextGroups = Map<String, ZoneGroupSlot64>.of(_factoryDefault.groups);
    final rawGroups = decoded['groups'];
    if (rawGroups is Map<String, Object?>) {
      for (final e in rawGroups.entries) {
        if (!_actionMap.containsKey(e.key)) continue;
        final slot = ZoneGroupSlot64.values.asNameMap()[e.value];
        if (slot != null) nextGroups[e.key] = slot;
      }
    }

    final nextAlign = Map<String, ZoneAlignment64>.of(_factoryDefault.alignments);
    final rawAlign = decoded['alignments'];
    if (rawAlign is Map<String, Object?>) {
      for (final e in rawAlign.entries) {
        if (!_zoneMap.containsKey(e.key)) continue;
        final align = ZoneAlignment64.values.asNameMap()[e.value];
        if (align != null) nextAlign[e.key] = align;
      }
    }

    final nextLocked = <String>{};
    final rawLocked = decoded['locked'];
    if (rawLocked is List<Object?>) {
      for (final item in rawLocked) {
        if (item is String &&
            _actionMap.containsKey(item) &&
            !isSystemFixed(item)) {
          nextLocked.add(item);
        }
      }
    }

    final nextSpacing = Map<String, double>.of(_factoryDefault.zoneSpacing);
    final rawSpacing = decoded['spacing'];
    if (rawSpacing is Map<String, Object?>) {
      for (final e in rawSpacing.entries) {
        if (!_zoneMap.containsKey(e.key)) continue;
        final v = e.value;
        if (v is num && v.isFinite) {
          nextSpacing[e.key] = v.toDouble().clamp(2.0, 18.0);
        }
      }
    }

    final nextOptions = Map<String, String>.of(_factoryDefault.zoneOptions);
    final rawOptions = decoded['options'];
    if (rawOptions is Map<String, Object?>) {
      for (final e in rawOptions.entries) {
        if (e.value is String && e.key.length <= 64 && (e.value as String).length <= 64) {
          nextOptions[e.key] = e.value as String;
        }
      }
    }

    return ZoneLayoutSnapshot64(
      surfaceId: surfaceId,
      zones: nextZones,
      groups: nextGroups,
      alignments: nextAlign,
      lockedActions: nextLocked,
      hiddenActions: nextHidden,
      zoneSpacing: nextSpacing,
      zoneOptions: nextOptions,
    );
  }

  ZoneLayoutSnapshot64? _loadInitial() {
    final raw = store?.read(surfaceId);
    if (raw == null || raw.isEmpty) return null;
    try {
      return _parseAndValidateJson(raw);
    } on FormatException {
      return null;
    }
  }

  bool _persist(ZoneLayoutSnapshot64 snapshot) {
    final s = store;
    if (s == null) return true;
    try {
      return s.write(surfaceId, snapshot.toPrettyJson());
    } catch (_) {
      return false;
    }
  }
}
