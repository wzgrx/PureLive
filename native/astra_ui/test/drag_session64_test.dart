import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/src/layout64/drag_session64.dart';
import 'package:purelive_astra_ui/src/room64/plan.dart';

void main() {
  late DragSession64 session;
  late RoomPlan plan;

  setUp(() {
    session = DragSession64();
    plan = RoomPlan.standard();
  });

  DragSessionSnapshot64? begin() =>
      session.begin(dragId: 'pip', revision: 7, pins: plan.pins);

  DragCommitResult64 commit(
    int id, {
    int revision = 7,
    RoomPlan? Function(RoomPlan)? resolve,
    bool Function(RoomPlan)? persist,
  }) => session.commit(
    sessionId: id,
    currentRevision: revision,
    currentPlan: plan,
    swapTargetId: 'listen',
    resolveNextPlan: resolve ?? (p) => p.move('pip', 2, target: 'listen'),
    onPersist: persist,
  );

  test('only accepted begins count, pins are frozen and reset keeps IDs', () {
    expect(session.state, DragSessionState64.idle);
    plan.pins.add('pip');
    expect(begin(), isNull);
    plan.pins.clear();
    final first = begin()!;
    expect(first.sessionId, 1);
    expect(session.isActive, isTrue);
    expect(begin(), isNull);
    plan.pins.add('full');
    expect(first.startPins, isEmpty);
    expect(() => first.startPins.add('play'), throwsUnsupportedError);
    session.reset();
    expect(session.state, DragSessionState64.idle);
    expect(session.current, isNull);
    expect(begin()!.sessionId, 2);
    session.cancel(1);
    expect(session.recordMove(1, Offset.zero), isFalse);
    expect(commit(1).outcome, DragCommitOutcome64.ignoredInactive);
    expect(session.finish(1).ignored, isTrue);
    expect(session.isActive, isTrue);
  });

  test('only a stationary, unconsumed drag opens the editor once', () {
    final id = begin()!.sessionId;
    expect(session.finish(id).shouldOpenEditor, isTrue);
    expect(session.state, DragSessionState64.cancelled);
    expect(session.finish(id).ignored, isTrue);
    final next = begin()!.sessionId;
    expect(session.recordMove(next, const Offset(5, 8)), isTrue);
    expect(session.current!.lastPointer, const Offset(5, 8));
    final end = session.finish(next);
    expect(end.moved, isTrue);
    expect(end.consumed, isFalse);
    expect(end.shouldOpenEditor, isFalse);
  });

  test('unchanged drop consumes the press without persistence', () {
    final id = begin()!.sessionId;
    final result = commit(
      id,
      resolve: (p) => p.clone(),
      persist: (_) => fail('unexpected write'),
    );
    expect(result.outcome, DragCommitOutcome64.unchanged);
    expect(result.consumed, isTrue);
    expect(result.mutated, isFalse);
    expect(session.state, DragSessionState64.committed);
    expect(session.finish(id).shouldOpenEditor, isFalse);
  });

  test('a successful drop persists once and survives drag end', () {
    final id = begin()!.sessionId;
    session.recordMove(id, Offset.zero);
    RoomPlan? saved;
    final result = commit(id, persist: (p) {
      saved = p;
      return true;
    });
    expect(result.applied, isTrue);
    expect(result.nextPlan, same(saved));
    expect(saved!.rows[2], ['pip', 'listen']);
    expect(commit(id).outcome, DragCommitOutcome64.ignoredInactive);
    final end = session.finish(id);
    expect(end.ignored, isFalse);
    expect(end.shouldOpenEditor, isFalse);
    expect(end.moved && end.consumed && end.mutated, isTrue);
  });

  test('revision and both pins are checked before resolution', () {
    RoomPlan? unexpected(RoomPlan _) => fail('unexpected resolution');
    final stale = commit(begin()!.sessionId, revision: 8, resolve: unexpected);
    expect(stale.outcome, DragCommitOutcome64.rejectedStaleRevision);
    expect(stale.consumed, isFalse);
    for (final key in ['pip', 'listen']) {
      final id = begin()!.sessionId;
      plan.pins.add(key);
      expect(commit(id, resolve: unexpected).outcome,
          DragCommitOutcome64.rejectedPinned);
      expect(session.state, DragSessionState64.cancelled);
      plan.pins.clear();
    }
  });

  test('null and invalid results cancel a consumed drop', () {
    for (final next in [null, plan.clone()..rows[3].clear()]) {
      final result = commit(begin()!.sessionId, resolve: (_) => next);
      expect(result.outcome, DragCommitOutcome64.rejectedInvalidPlan);
      expect(result.consumed, isTrue);
      expect(result.mutated, isFalse);
      expect(session.state, DragSessionState64.cancelled);
    }
  });

  test('failed and throwing writes leave the original plan intact', () {
    for (final throws in [false, true]) {
      final id = begin()!.sessionId;
      final result = commit(id, persist: (_) {
        if (throws) throw StateError('write failed');
        return false;
      });
      expect(result.outcome, DragCommitOutcome64.rejectedPersistFailed);
      expect(result.consumed, isTrue);
      expect(result.mutated, isFalse);
      expect(plan.rows[2], ['listen', 'pip']);
      expect(session.finish(id).ignored, isTrue);
    }
  });

  test('cancel ignores late events', () {
    final id = begin()!.sessionId;
    session.cancel();
    expect(session.recordMove(id, Offset.zero), isFalse);
    expect(commit(id).outcome, DragCommitOutcome64.ignoredInactive);
    expect(session.finish(id).ignored, isTrue);
    expect(session.state, DragSessionState64.cancelled);
  });
}
