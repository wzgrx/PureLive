import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_refresh_schedule_manager.dart';
import 'package:pure_live/features/favorite/favorite_refresh_scope.dart';
import 'package:pure_live/features/favorite/follow_refresher.dart';

final class _Cipher implements SecretCipher {
  const new();
  @override
  Future<Uint8List> seal(String ref, String plain) async => throw StateError('No credentials in plan tests');
  @override
  Future<String> open(String ref, Uint8List sealed) async => throw StateError('No credentials in plan tests');
}

LiveRoom _room(String id, {String? nick}) =>
    LiveRoom(platform: SiteIds.douyu, roomId: id, nick: nick ?? 'Room $id', liveStatus: LiveStatus.live);

final class _Driver {
  int calls = 0;
  bool busyFirst = false;
  Completer<void>? beforeStart;
  final entered = Completer<void>();
  final List<Set<String>> attempts = [];
  Future<FollowRefreshOutcome> call(
    Iterable<LiveRoom> rooms, {
    bool Function()? cancelled,
    Future<void>? whenCancelled,
    bool Function(String)? admit,
    Future<bool> Function()? canStart,
  }) async {
    calls++;
    if (!entered.isCompleted) entered.complete();
    if (busyFirst && calls == 1) return const FollowRefreshOutcome(busy: true);
    final gate = beforeStart;
    if (gate != null && !gate.isCompleted) {
      final allowed = await Future.any([
        gate.future.then((_) => true),
        if (whenCancelled != null) whenCancelled.then((_) => false),
      ]);
      if (!allowed) return const FollowRefreshOutcome(cancelled: true, persisted: false);
    }
    if (cancelled?.call() ?? false) return const FollowRefreshOutcome(cancelled: true, persisted: false);
    if (canStart != null && !await canStart()) return const FollowRefreshOutcome(cancelled: true, persisted: false);
    final keys = rooms.where((room) => admit?.call(room.identityKey) ?? true).map((room) => room.identityKey).toSet();
    attempts.add(keys);
    return FollowRefreshOutcome(attemptedKeys: keys);
  }
}

final class _Harness {
  new(this.store, this.driver, this.manager, this.now);
  final LiveStore store;
  final _Driver driver;
  final FavoriteRefreshScheduleManager manager;
  final DateTime Function() now;
  Future<FollowRefreshJob> plan(String id, FollowRefreshScope scope, {int seconds = 2, DateTime? at}) =>
      store.followRefresh.saveJob(
        FollowRefreshJob(
          id: id,
          name: id,
          scope: scope,
          enabled: true,
          nextAt: at ?? now().add(Duration(seconds: seconds)),
        ),
        now: now(),
      );
  Future<FollowRefreshJob> state(String id, bool Function(FollowRefreshJob) accepts) async {
    final snapshot = await store.followRefresh
        .watch()
        .firstWhere((s) => s.jobs.any((j) => j.id == id && accepts(j)))
        .timeout(const Duration(seconds: 10));
    return snapshot.jobs.singleWhere((j) => j.id == id);
  }
}

Future<_Harness> _setup({DateTime Function()? now, ScheduledFollowRefresh? refresh}) async {
  final clock = now ?? () => DateTime.now().toUtc();
  final store = await LiveStore.memory(cipher: const _Cipher());
  for (var id = 1; id <= 3; id++) {
    await store.follows.add(_room('$id'));
  }
  final driver = _Driver();
  final manager = FavoriteRefreshScheduleManager(store: store, refresh: refresh ?? driver.call, now: clock);
  addTearDown(() async {
    manager.dispose();
    final gate = driver.beforeStart;
    if (gate != null && !gate.isCompleted) gate.complete();
    await store.close();
  });
  return _Harness(store, driver, manager, clock);
}

void main() {
  for (final futurePlan in [false, true]) {
    test('idle scheduler with futurePlan=$futurePlan does not invalidate metadata watchers without a change', () async {
      final h = await _setup();
      if (futurePlan) await h.plan('future-only', const FollowRefreshScope.all(), seconds: 3600);
      // Drain notifications belonging to the explicit test seed before observing.
      await Future<void>.delayed(const Duration(seconds: 1));
      var observations = 0;
      final first = Completer<void>();
      final observer = h.store.database.watch({StoreTables.meta}, () async => ++observations).listen((_) {
        if (!first.isCompleted) first.complete();
      });
      addTearDown(observer.cancel);
      await first.future;
      h.manager
        ..start()
        ..setVisible(true);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(observations, 1, reason: 'empty/future-only startup is read-only, not an unrelated metadata change');
      expect(h.driver.calls, 0);
    });
  }

  test('dispose cancels network and leaves a bounded lease for unknown interrupted recovery, never replay', () async {
    var offset = Duration.zero;
    DateTime now() => DateTime.now().toUtc().add(offset);
    final h = await _setup(now: now);
    h.driver.beforeStart = Completer<void>();
    await h.plan('disposed-plan', FollowRefreshScope.keys(['douyu:1']));
    h.manager
      ..start()
      ..setVisible(true);
    await h.driver.entered.future.timeout(const Duration(seconds: 6));
    h.manager.dispose();
    await Future<void>.value();
    final retained = (await h.store.followRefresh.read()).jobs.single;
    expect(
      retained.state,
      'waiting',
      reason: 'dispose deliberately does not race an asynchronous write against DB close',
    );
    expect(h.driver.attempts, isEmpty);
    offset = const Duration(minutes: 3);
    final nextDriver = _Driver();
    final reopened = FavoriteRefreshScheduleManager(store: h.store, refresh: nextDriver.call, now: now);
    addTearDown(reopened.dispose);
    reopened
      ..start()
      ..setVisible(true);
    final recovered = await h.state('disposed-plan', (job) => job.lastResult == 'interrupted');
    expect(recovered.enabled, isFalse);
    expect(recovered.lastCountsKnown, isFalse);
    expect(recovered.state, isNot('completed'));
    expect(nextDriver.calls, 0);
    expect(h.driver.attempts, isEmpty);
  });

  test('a stale reconciliation cannot erase a later visibility epoch and replay a missed deadline', () async {
    var offset = Duration.zero;
    DateTime now() => DateTime.now().toUtc().add(offset);
    final h = await _setup(now: now);
    await h.plan('reconcile-race', const FollowRefreshScope.all(), seconds: 10);
    final writerEntered = Completer<void>();
    final releaseWriter = Completer<void>();
    final writer = h.store.database.write({StoreTables.meta}, () async {
      writerEntered.complete();
      await releaseWriter.future;
    });
    await writerEntered.future;
    h.manager
      ..start()
      ..setVisible(true);
    await Future<void>.value();
    h.manager.setVisible(false);
    offset = const Duration(seconds: 20);
    h.manager.setVisible(true);
    releaseWriter.complete();
    await writer;
    final result = await h.state('reconcile-race', (j) => {'missed', 'completed'}.contains(j.state));
    expect(result.state, 'missed', reason: 'the old awaited tick must not consume the new re-entry reconciliation');
    expect(h.driver.calls, 0);
  });

  test('a busy result from an older visibility epoch cannot leave the missed occurrence queued', () async {
    var offset = Duration.zero;
    DateTime now() => DateTime.now().toUtc().add(offset);
    final firstEntered = Completer<void>();
    final busyResult = Completer<FollowRefreshOutcome>();
    final retried = Completer<void>();
    var calls = 0;
    final h = await _setup(
      now: now,
      refresh: (rooms, {cancelled, whenCancelled, admit, canStart}) {
        calls++;
        if (calls == 1) {
          firstEntered.complete();
        } else if (!retried.isCompleted) {
          retried.complete();
        }
        return busyResult.future;
      },
    );
    await h.plan('busy-visibility', FollowRefreshScope.keys(['douyu:1']));
    h.manager
      ..start()
      ..setVisible(true);
    await firstEntered.future.timeout(const Duration(seconds: 6));
    h.manager.setVisible(false);
    offset = const Duration(seconds: 20);
    h.manager.setVisible(true);
    busyResult.complete(const FollowRefreshOutcome(busy: true));
    final decision = await Future.any([
      h.state('busy-visibility', (j) => j.state == 'missed').then((_) => 'missed', onError: (_) => 'closed'),
      retried.future.then((_) => 'retried'),
    ]).timeout(const Duration(seconds: 6));
    expect(decision, 'missed', reason: 'queue pressure must not resurrect an occurrence across hiding and re-entry');
    expect(calls, 1);
  });

  test('an enabled plan uses the real bounded controller without enabling the legacy global timer', () async {
    final store = await LiveStore.memory(cipher: const _Cipher());
    final site = _Site();
    for (var id = 1; id <= 3; id++) {
      await store.follows.add(_room('$id'));
    }
    final controller = FavoriteController(
      store: store,
      refresher: FollowRefresher(sites: SiteRegistry({SiteIds.douyu: () => site})),
    )..start();
    await controller.firstCheck;
    site.requests.clear();
    final manager = FavoriteRefreshScheduleManager(
      store: store,
      refresh: (rooms, {cancelled, whenCancelled, admit, canStart}) => controller.refreshExact(
        rooms,
        cancelled: cancelled,
        whenCancelled: whenCancelled,
        admit: admit,
        canStart: canStart,
        bypassCooldown: false,
      ),
    );
    addTearDown(() async {
      manager.dispose();
      controller.dispose();
      await store.close();
    });
    await store.followRefresh.saveJob(
      FollowRefreshJob(
        id: 'real-controller',
        name: 'real controller',
        scope: FollowRefreshScope.keys(['douyu:1', 'douyu:2']),
        enabled: true,
        nextAt: DateTime.now().toUtc().add(const Duration(seconds: 2)),
      ),
    );
    manager
      ..start()
      ..setVisible(true);
    final done = await store.followRefresh
        .watch()
        .firstWhere((s) => s.jobs.any((j) => j.state == 'completed'))
        .timeout(const Duration(seconds: 10));
    expect(done.jobs.single.lastAttempted, 2);
    expect(site.requests.toSet(), {'1', '2'});
    expect(site.requests.length, 2);
    expect((await store.follows.all()).where((r) => r.nick.startsWith('Updated')).length, 3);
    expect(store.settings.get(Settings.autoRefreshFavorite), isFalse);
  });

  test('due plans share one union pass and keep exact per-plan counts', () async {
    final h = await _setup();
    final due = h.now().add(const Duration(seconds: 2));
    await h.plan('plan-one', FollowRefreshScope.keys([_room('1').identityKey, _room('2').identityKey]), at: due);
    await h.plan('plan-two', FollowRefreshScope.keys([_room('2').identityKey, _room('3').identityKey]), at: due);
    h.manager
      ..start()
      ..setLifecycleState(AppLifecycleState.resumed);
    final first = await h.state('plan-one', (j) => j.state == 'completed');
    final second = await h.state('plan-two', (j) => j.state == 'completed');
    expect(h.driver.attempts, [
      <String>{'douyu:1', 'douyu:2', 'douyu:3'},
    ]);
    expect((first.lastAttempted, second.lastAttempted), (2, 2));
    expect((first.enabled, second.enabled), (false, false));
    expect(first.lastCountsKnown && second.lastCountsKnown, isTrue);
    expect(h.store.settings.get(Settings.autoRefreshFavorite), isFalse);
  });

  test('hidden hosts do not wake; re-entry pauses missed one-shots', () async {
    final h = await _setup();
    await h.plan('missed-plan', const FollowRefreshScope.all(), seconds: 1);
    h.manager
      ..start()
      ..setLifecycleState(AppLifecycleState.hidden);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(h.driver.calls, 0);
    h.manager.setLifecycleState(AppLifecycleState.resumed);
    final job = await h.state('missed-plan', (j) => j.state == 'missed');
    expect(job.enabled, isFalse);
    expect(h.driver.calls, 0);
  });

  test('inactive visible desktop hosts still dispatch enabled plans', () async {
    final h = await _setup();
    await h.plan('inactive-plan', FollowRefreshScope.keys(['douyu:2']));
    h.manager
      ..start()
      ..setLifecycleState(AppLifecycleState.inactive);
    final job = await h.state('inactive-plan', (j) => j.state == 'completed');
    expect(job.lastAttempted, 1);
    expect(h.driver.attempts, [
      <String>{'douyu:2'},
    ]);
  });

  test('queue admission refusal keeps the occurrence waiting instead of consuming it', () async {
    final h = await _setup();
    h.driver.busyFirst = true;
    await h.plan('busy-plan', FollowRefreshScope.keys(['douyu:1']));
    h.manager
      ..start()
      ..setVisible(true);
    await h.driver.entered.future.timeout(const Duration(seconds: 6));
    final waiting = (await h.store.followRefresh.read()).jobs.single;
    expect(waiting.state, 'waiting');
    expect(waiting.lastResult, isEmpty);
    final done = await h.state('busy-plan', (j) => j.state == 'completed');
    expect(done.lastAttempted, 1);
    expect(h.driver.calls, 2);
    expect(h.driver.attempts, [
      <String>{'douyu:1'},
    ]);
  });

  test('waiting claims renew leases without inventing a completion', () async {
    var offset = Duration.zero;
    DateTime now() => DateTime.now().toUtc().add(offset);
    final h = await _setup(now: now);
    h.driver.beforeStart = Completer<void>();
    await h.plan('lease-plan', FollowRefreshScope.keys(['douyu:1']));
    h.manager
      ..start()
      ..setVisible(true);
    await h.driver.entered.future.timeout(const Duration(seconds: 6));
    final initial = (await h.store.followRefresh.read()).jobs.single;
    offset = const Duration(minutes: 1);
    h.manager.setVisible(true);
    final renewed = await h.state('lease-plan', (j) => j.leaseUntil?.isAfter(initial.leaseUntil!) == true);
    expect(renewed.state, 'waiting');
    expect(renewed.lastResult, isEmpty);
    h.driver.beforeStart!.complete();
    expect((await h.state('lease-plan', (j) => j.state == 'completed')).lastAttempted, 1);
    expect(h.driver.attempts.length, 1);
  });

  test('deleted view while queued is skipped and never broadens to all follows', () async {
    final h = await _setup();
    final view = await h.store.followRefresh.saveView(
      FollowRefreshView(id: 'named-view', name: 'Only one', query: 'Room 1'),
    );
    await h.plan('view-plan', FollowRefreshScope.view(view.id, view.revision));
    h.driver.beforeStart = Completer<void>();
    h.manager
      ..start()
      ..setVisible(true);
    await h.driver.entered.future.timeout(const Duration(seconds: 6));
    await h.store.followRefresh.removeView(view.id);
    final job = await h.state('view-plan', (j) => j.state == 'skipped');
    expect(job.enabled, isFalse);
    expect(h.driver.attempts, isEmpty);
    expect(job.lastCountsKnown, isFalse);
  });

  test('expanded scope during a queue wait is replanned before any network request', () async {
    final h = await _setup();
    final tag = (await h.store.tags.add('selected'))!;
    await h.store.tags.setTagsOf(_room('1'), [tag.id]);
    await h.plan('growing-plan', FollowRefreshScope.filter(tags: [tag.id]));
    h.driver.beforeStart = Completer<void>();
    h.manager
      ..start()
      ..setVisible(true);
    await h.driver.entered.future.timeout(const Duration(seconds: 6));
    await h.store.tags.setTagsOf(_room('2'), [tag.id]);
    h.driver.beforeStart!.complete();
    final job = await h.state('growing-plan', (j) => j.state == 'completed');
    expect(job.lastAttempted, 2);
    expect(h.driver.attempts, [
      <String>{'douyu:1', 'douyu:2'},
    ]);
    expect(h.driver.calls, 2);
  });

  test('failure to persist completion retries the write and never replays the network', () async {
    final h = await _setup();
    await h.store.database.run('''
CREATE TRIGGER block_completion BEFORE INSERT ON meta
      WHEN NEW.key LIKE 'favoriteRefresh.v1.job.%' AND instr(NEW.value, '"lastResult":"completed"') > 0
      BEGIN SELECT RAISE(FAIL, 'SYNTHETIC_COMPLETION_WRITE'); END''');
    await h.plan('write-plan', FollowRefreshScope.keys(['douyu:3']));
    h.manager
      ..start()
      ..setVisible(true);
    await h.driver.entered.future.timeout(const Duration(seconds: 6));
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(h.driver.attempts.length, 1);
    expect((await h.store.followRefresh.read()).jobs.single.state, isNot('completed'));
    await h.store.database.run('DROP TRIGGER block_completion');
    expect((await h.state('write-plan', (j) => j.state == 'completed')).lastAttempted, 1);
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(h.driver.calls, 1);
  });
}

final class _Site extends LiveSite {
  @override
  String get id => SiteIds.douyu;
  @override
  String get name => 'Plan fixture';
  final List<String> requests = [];
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async {
    requests.add(roomId);
    return _room(roomId, nick: 'Updated $roomId');
  }
}
