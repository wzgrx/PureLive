import 'dart:ui' show Offset;

import '../room64/plan.dart';
import 'drop_geometry64.dart';

enum DragSessionState64 { idle, active, committed, cancelled }

enum DragCommitOutcome64 {
  applied,
  unchanged,
  rejectedStaleRevision,
  rejectedPinned,
  rejectedInvalidPlan,
  rejectedPersistFailed,
  ignoredInactive,
}

class DragSessionSnapshot64 {
  const DragSessionSnapshot64({
    required this.sessionId,
    required this.dragId,
    required this.startRevision,
    required this.startPins,
    this.state = DragSessionState64.active,
    this.moved = false,
    this.consumed = false,
    this.mutated = false,
    this.lastPointer,
  });

  final int sessionId;
  final String dragId;
  final int startRevision;
  final Set<String> startPins;
  final DragSessionState64 state;
  final bool moved;
  final bool consumed;
  final bool mutated;
  final Offset? lastPointer;

  DragSessionSnapshot64 _update({
    DragSessionState64? state,
    Offset? pointer,
    bool consumed = false,
    bool mutated = false,
  }) => DragSessionSnapshot64(
    sessionId: sessionId,
    dragId: dragId,
    startRevision: startRevision,
    startPins: startPins,
    state: state ?? this.state,
    moved: moved || pointer != null,
    consumed: consumed,
    mutated: mutated,
    lastPointer: pointer ?? lastPointer,
  );
}

class DragCommitResult64 {
  const DragCommitResult64({
    required this.outcome,
    required this.sessionId,
    this.nextPlan,
    this.moved = false,
    this.consumed = false,
    this.mutated = false,
  });

  final DragCommitOutcome64 outcome;
  final int sessionId;
  final RoomPlan? nextPlan;
  final bool moved;
  final bool consumed;
  final bool mutated;

  bool get applied => outcome == DragCommitOutcome64.applied;
}

class DragEndResult64 {
  const DragEndResult64({
    required this.sessionId,
    required this.ignored,
    required this.shouldOpenEditor,
    required this.moved,
    required this.consumed,
    required this.mutated,
  });

  final int sessionId;
  final bool ignored;
  final bool shouldOpenEditor;
  final bool moved;
  final bool consumed;
  final bool mutated;
}

class DragSession64 {
  int _nextSessionId = 1;
  DragSessionSnapshot64? _current;

  DragSessionSnapshot64? get current => _current;
  DragSessionState64 get state => _current?.state ?? DragSessionState64.idle;
  bool get isActive => state == DragSessionState64.active;

  DragSessionSnapshot64? begin({
    required String dragId,
    required int revision,
    required Set<String> pins,
  }) {
    if (isActive || pins.contains(dragId)) return null;
    return _current = DragSessionSnapshot64(
      sessionId: _nextSessionId++,
      dragId: dragId,
      startRevision: revision,
      startPins: Set.unmodifiable(pins),
    );
  }

  bool recordMove(int sessionId, Offset pointer) {
    final drag = _current;
    if (drag == null || drag.sessionId != sessionId || !isActive) return false;
    _current = drag._update(pointer: pointer);
    return true;
  }

  DragCommitResult64 commit({
    required int sessionId,
    required int currentRevision,
    required RoomPlan currentPlan,
    required RoomPlan? Function(RoomPlan plan) resolveNextPlan,
    String? swapTargetId,
    bool Function(RoomPlan next)? onPersist,
  }) {
    final drag = _current;
    if (drag == null || drag.sessionId != sessionId || !isActive) {
      return DragCommitResult64(
        outcome: DragCommitOutcome64.ignoredInactive,
        sessionId: sessionId,
      );
    }

    var consumed = false;
    DragCommitResult64 complete(DragCommitOutcome64 outcome, [RoomPlan? next]) {
      final applied = outcome == DragCommitOutcome64.applied;
      final committed = applied || outcome == DragCommitOutcome64.unchanged;
      _current = drag._update(
        state: committed
            ? DragSessionState64.committed
            : DragSessionState64.cancelled,
        consumed: consumed,
        mutated: applied,
      );
      return DragCommitResult64(
        outcome: outcome,
        sessionId: sessionId,
        nextPlan: next,
        moved: drag.moved,
        consumed: consumed,
        mutated: applied,
      );
    }

    if (currentRevision != drag.startRevision) {
      return complete(DragCommitOutcome64.rejectedStaleRevision);
    }
    if (currentPlan.pins.contains(drag.dragId) ||
        (swapTargetId != null && currentPlan.pins.contains(swapTargetId))) {
      return complete(DragCommitOutcome64.rejectedPinned);
    }

    final next = resolveNextPlan(currentPlan);
    consumed = true;
    if (next == null || !next.valid) {
      return complete(DragCommitOutcome64.rejectedInvalidPlan);
    }
    if (DropGeometry64.plansEqual(currentPlan, next)) {
      return complete(DragCommitOutcome64.unchanged, next);
    }
    if (onPersist != null) {
      bool saved;
      try {
        saved = onPersist(next);
      } catch (_) {
        saved = false;
      }
      if (!saved) return complete(DragCommitOutcome64.rejectedPersistFailed);
    }
    return complete(DragCommitOutcome64.applied, next);
  }

  void cancel([int? sessionId]) {
    if (!isActive || (sessionId != null && _current!.sessionId != sessionId)) {
      return;
    }
    _current = _current!._update(state: DragSessionState64.cancelled);
  }

  DragEndResult64 finish(int sessionId) {
    final drag = _current?.sessionId == sessionId ? _current : null;
    final ignored = drag == null || drag.state == DragSessionState64.cancelled;
    final stationary = drag != null &&
        drag.state == DragSessionState64.active &&
        !drag.moved &&
        !drag.consumed;
    cancel(sessionId);
    return DragEndResult64(
      sessionId: sessionId,
      ignored: ignored,
      shouldOpenEditor: stationary,
      moved: drag?.moved ?? false,
      consumed: drag?.consumed ?? false,
      mutated: drag?.mutated ?? false,
    );
  }

  void reset() => _current = null;
}
