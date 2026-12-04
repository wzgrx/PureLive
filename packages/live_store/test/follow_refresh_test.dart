import 'dart:io';
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:test/test.dart';

final class _Cipher implements SecretCipher {
  const new();
  @override
  Future<Uint8List> seal(String ref, String plain) async => throw StateError('No secret operation in refresh tests');
  @override
  Future<String> open(String ref, Uint8List sealed) async => throw StateError('No secret operation in refresh tests');
}

void main() {
  test('a backup transfers follows but never reactivates another installation refresh plans', () async {
    final source = await LiveStore.memory(cipher: const _Cipher());
    final restored = await LiveStore.memory(cipher: const _Cipher());
    addTearDown(() async {
      await source.close();
      await restored.close();
    });
    final at = DateTime.utc(2026, 12, 4);
    await source.follows.add(LiveRoom(platform: SiteIds.douyu, roomId: 'local_follow', title: 'Local follow'));
    final view = await source.followRefresh.saveView(
      FollowRefreshView(id: 'local_view', name: 'Local view', query: 'Local'),
    );
    await source.followRefresh.saveJob(
      FollowRefreshJob(
        id: 'local_job',
        name: 'Local plan',
        scope: FollowRefreshScope.view(view.id, view.revision),
        nextAt: at.add(const Duration(minutes: 1)),
        enabled: true,
      ),
      now: at,
    );
    await BackupService(restored).restoreAll(await BackupService(source).exportAll());
    expect((await restored.follows.all()).single.roomId, 'local_follow');
    final imported = await restored.followRefresh.read();
    expect(imported.views, isEmpty);
    expect(imported.jobs, isEmpty);
    expect(await restored.followRefresh.claimDue(at.add(const Duration(minutes: 1)), 'new_installation'), isEmpty);
    expect((await source.followRefresh.read()).jobs.single.enabled, isTrue);
  });

  final sharedCases = <String, Future<void> Function(FollowRefreshStore, FollowRefreshStore, DateTime)>{
    'two connection view deletion ABA': review323DeletedViewAba,
    'two connections claim one occurrence': review323TwoWindowClaim,
    'pause resume fences old owner': review323PauseResumeFence,
    'lease equality does not replay abandoned work': review323LeaseBoundary,
    'duplicate completion cannot replace a result': review323CompletionIdentity,
  };
  for (final entry in sharedCases.entries) {
    test(entry.key, () async {
      final dir = await Directory.systemTemp.createTemp('purelive-follow-refresh-store-');
      final one = await LiveStore.open(dir, cipher: const _Cipher());
      final two = await LiveStore.open(dir, cipher: const _Cipher());
      addTearDown(() async {
        await one.close();
        await two.close();
        await dir.delete(recursive: true);
      });
      await entry.value(one.followRefresh, two.followRefresh, DateTime.utc(2026, 12, 4, 12));
    });
  }
  test('UTC missed one-shots pause while intervals skip old occurrences', () async {
    final store = await LiveStore.memory(cipher: const _Cipher());
    addTearDown(store.close);
    await review323UtcMissedPolicy(store.followRefresh, DateTime.utc(2026, 12, 4, 12));
  });

  test('stale view editor cannot recreate a deleted identity', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-refresh-cas-view-');
    final one = await LiveStore.open(dir, cipher: const _Cipher());
    final two = await LiveStore.open(dir, cipher: const _Cipher());
    addTearDown(() async {
      await one.close();
      await two.close();
      await dir.delete(recursive: true);
    });
    final draft = await one.followRefresh.saveView(FollowRefreshView(id: 'view_cas', name: 'Original', query: 'alpha'));
    await two.followRefresh.removeView(draft.id);
    await expectLater(
      one.followRefresh.saveView(draft.copyWith(query: 'beta')),
      throwsA(isA<FollowRefreshStoreException>().having((e) => e.key, 'key', 'favorite_view_unavailable')),
    );
    expect((await one.followRefresh.read()).views, isEmpty);
  });
  test('stale job editor cannot reverse a peer pause or recreate a deletion', () async {
    final dir = await Directory.systemTemp.createTemp('purelive-refresh-cas-job-');
    final one = await LiveStore.open(dir, cipher: const _Cipher());
    final two = await LiveStore.open(dir, cipher: const _Cipher());
    addTearDown(() async {
      await one.close();
      await two.close();
      await dir.delete(recursive: true);
    });
    final at = DateTime.utc(2026, 12, 4);
    final draft = await one.followRefresh.saveJob(
      FollowRefreshJob(
        id: 'job_cas',
        name: 'Original',
        scope: const FollowRefreshScope.all(),
        nextAt: at.add(const Duration(minutes: 1)),
        enabled: true,
      ),
      now: at,
    );
    await two.followRefresh.setEnabled(draft.id, false, now: at);
    await expectLater(
      one.followRefresh.saveJob(draft.copyWith(enabled: true), now: at),
      throwsA(isA<FollowRefreshStoreException>().having((e) => e.key, 'key', 'favorite_refresh_job_changed')),
    );
    expect((await one.followRefresh.read()).jobs.single.enabled, isFalse);
    await two.followRefresh.removeJob(draft.id);
    await expectLater(one.followRefresh.saveJob(draft, now: at), throwsA(isA<FollowRefreshStoreException>()));
    expect((await one.followRefresh.read()).jobs, isEmpty);
  });
  test('unknown or incomplete refresh scope never becomes all follows', () {
    expect(FollowRefreshScope.fromJson({'kind': 'unknown'}), isNull);
    expect(FollowRefreshScope.fromJson({'kind': 'keys', 'keys': <String>[]}), isNull);
    expect(
      FollowRefreshScope.fromJson({'kind': 'filter', 'tags': <String>[], 'query': '', 'platform': '', 'group': 'all'}),
      isNull,
    );
    expect(FollowRefreshScope.fromJson({'kind': 'view', 'view': 'v', 'viewRevision': 1}), isNull);
    expect(FollowRefreshScope.fromJson({'kind': 'all'})?.kind, 'all');
  });

  test('a deleted saved view cannot ABA-rebind an existing job when a stale editor saves the same id', () async {
    final store = await LiveStore.memory(cipher: const _Cipher());
    addTearDown(store.close);
    final refresh = store.followRefresh;
    final first = await refresh.saveView(FollowRefreshView(id: 'food', name: 'Food', query: 'food'));
    final now = DateTime.utc(2026, 12, 4);
    await refresh.saveJob(
      FollowRefreshJob(
        id: 'job',
        name: 'Food once',
        scope: FollowRefreshScope.view(first.id, first.revision),
        nextAt: now.add(const Duration(minutes: 1)),
        enabled: true,
      ),
      now: now,
    );
    await refresh.removeView(first.id);
    final replacement = await refresh.saveView(FollowRefreshView(id: first.id, name: 'Dance', query: 'dance'));
    final state = await refresh.read();
    expect(state.jobs.single.scope.viewRevision, first.revision);
    expect(replacement.revision, greaterThan(first.revision));
    expect(state.jobs.single.scope.viewRevision, isNot(replacement.revision));
  });
  for (final interrupted in [false, true]) {
    test('a new ${interrupted ? 'interrupted' : 'missed'} occurrence cannot reuse prior refresh counts', () async {
      final store = await LiveStore.memory(cipher: const _Cipher());
      addTearDown(store.close);
      final refresh = store.followRefresh;
      final at = DateTime.utc(2026, 12, 4);
      await refresh.saveJob(
        FollowRefreshJob(
          id: 'counts',
          name: 'Counts',
          scope: const FollowRefreshScope.all(),
          mode: 'interval',
          intervalMinutes: 5,
          nextAt: at.add(const Duration(minutes: 1)),
          enabled: true,
        ),
        now: at,
      );
      final first = (await refresh.claimDue(at.add(const Duration(minutes: 1)), 'owner')).single;
      await refresh.complete({
        first: const FollowRefreshCompletion(result: 'completed', attempted: 2, failed: 1),
      }, at.add(const Duration(minutes: 1)));
      var resume = at.add(const Duration(minutes: 20));
      if (interrupted) {
        final second = (await refresh.claimDue(at.add(const Duration(minutes: 6)), 'owner')).single;
        resume = second.job.leaseUntil!;
      }
      await refresh.reconcileVisible(resume);
      final job = (await refresh.read()).jobs.single;
      expect(job.lastResult, interrupted ? 'interrupted' : 'missed');
      expect(job.lastAttempted, 0);
      expect(job.lastFailed, 0);
      expect(job.lastCountsKnown, !interrupted);
    });
  }
}

Future<void> review323DeletedViewAba(FollowRefreshStore first, FollowRefreshStore second, DateTime clock) async {
  final at = clock.toUtc();
  final original = await first.saveView(FollowRefreshView(id: 'review_view', name: 'Original', query: 'alpha'));
  final job = await first.saveJob(
    FollowRefreshJob(
      id: 'review_view_job',
      name: 'Bound to original definition',
      scope: FollowRefreshScope.view(original.id, original.revision),
      nextAt: at.add(const Duration(minutes: 1)),
      enabled: true,
    ),
    now: at,
  );
  await second.removeView(original.id);
  // An already open editor in the other window submits its old object after
  // deletion. Creation must not resurrect the old generation on the same ID.
  await expectLater(first.saveView(original.copyWith(query: 'stale')), throwsA(isA<FollowRefreshStoreException>()));
  final recreated = await first.saveView(
    FollowRefreshView(id: original.id, name: 'Different definition', query: 'beta'),
  );
  expect(recreated.revision, greaterThan(original.revision));
  expect(
    recreated.revision,
    isNot(job.scope.viewRevision),
    reason: 'A historical task must not silently regain admission to a new definition.',
  );
  expect((await second.read()).jobs.single.scope.viewRevision, original.revision);
}

Future<void> review323TwoWindowClaim(FollowRefreshStore first, FollowRefreshStore second, DateTime clock) async {
  final at = clock.toUtc();
  await first.saveJob(
    FollowRefreshJob(
      id: 'review_claim_job',
      name: 'One occurrence',
      scope: const FollowRefreshScope.all(),
      nextAt: at.add(const Duration(minutes: 1)),
      enabled: true,
    ),
    now: at,
  );
  final due = at.add(const Duration(minutes: 1));
  final claims = await Future.wait([first.claimDue(due, 'review_owner_a'), second.claimDue(due, 'review_owner_b')]);
  expect(
    claims.expand((items) => items),
    hasLength(1),
    reason: 'Two independent SQLite connections must not run the same occurrence.',
  );
  final ticket = claims.expand((items) => items).single;
  expect(await first.isCurrent(ticket, due), isTrue);
  expect(await second.isCurrent(ticket, due), isTrue);
  // If this raises SQLITE_BUSY rather than returning one/zero, preserve that
  // observation and add manager retry evidence; do not relabel it duplicate-safe
  // success without deciding the public Store error contract.
}

Future<void> review323PauseResumeFence(FollowRefreshStore first, FollowRefreshStore second, DateTime clock) async {
  final at = clock.toUtc();
  await first.saveJob(
    FollowRefreshJob(
      id: 'review_fence_job',
      name: 'Interval',
      mode: 'interval',
      intervalMinutes: 5,
      scope: const FollowRefreshScope.all(),
      nextAt: at.add(const Duration(minutes: 1)),
      enabled: true,
    ),
    now: at,
  );
  final due = at.add(const Duration(minutes: 1));
  final old = (await first.claimDue(due, 'review_owner_a')).single;
  await second.setEnabled(old.job.id, false, now: due);
  await second.setEnabled(old.job.id, true, now: due);
  expect(await first.isCurrent(old, due), isFalse);
  expect(await first.renew([old], due), isEmpty);
  expect(await first.complete({old: const FollowRefreshCompletion(result: 'completed')}, due), 0);
  final current = (await second.read()).jobs.single;
  expect(current.enabled, isTrue);
  expect(current.state, 'scheduled');
  expect(current.claimToken, isEmpty);
  final next = (await second.claimDue(due.add(const Duration(minutes: 5)), 'review_owner_b')).single;
  expect(next.job.claimToken, isNot(old.job.claimToken));
  expect(
    await first.complete({
      old: const FollowRefreshCompletion(result: 'completed'),
    }, due.add(const Duration(minutes: 5))),
    0,
  );
  expect(await second.isCurrent(next, due.add(const Duration(minutes: 5))), isTrue);
}

Future<void> review323LeaseBoundary(FollowRefreshStore first, FollowRefreshStore second, DateTime clock) async {
  final at = clock.toUtc();
  await first.saveJob(
    FollowRefreshJob(
      id: 'review_lease_job',
      name: 'Lease boundary',
      scope: const FollowRefreshScope.all(),
      nextAt: at.add(const Duration(minutes: 1)),
      enabled: true,
    ),
    now: at,
  );
  final due = at.add(const Duration(minutes: 1));
  final old = (await first.claimDue(due, 'review_owner_a')).single;
  final expiry = old.job.leaseUntil!;
  expect(await second.isCurrent(old, expiry), isFalse);
  expect(await second.renew([old], expiry), isEmpty);
  expect(await first.complete({old: const FollowRefreshCompletion(result: 'completed')}, expiry), 0);
  expect(
    await second.claimDue(expiry, 'review_owner_b'),
    isEmpty,
    reason: 'An expired in-flight occurrence is not automatically replayed.',
  );
  await second.reconcileVisible(expiry);
  final current = (await first.read()).jobs.single;
  expect(current.enabled, isFalse);
  expect(current.state, 'failed');
  expect(current.lastResult, 'interrupted');
}

Future<void> review323CompletionIdentity(FollowRefreshStore first, FollowRefreshStore second, DateTime clock) async {
  final at = clock.toUtc();
  await first.saveJob(
    FollowRefreshJob(
      id: 'review_complete_job',
      name: 'Complete once',
      scope: const FollowRefreshScope.all(),
      nextAt: at.add(const Duration(minutes: 1)),
      enabled: true,
    ),
    now: at,
  );
  final due = at.add(const Duration(minutes: 1));
  final claim = (await first.claimDue(due, 'review_owner_a')).single;
  expect(await first.complete({claim: const FollowRefreshCompletion(result: 'completed', attempted: 2)}, due), 1);
  expect(
    await second.complete({claim: const FollowRefreshCompletion(result: 'failed', attempted: 9, failed: 9)}, due),
    0,
  );
  final result = (await second.read()).jobs.single;
  expect(result.state, 'completed');
  expect(result.lastAttempted, 2);
  expect(result.lastFailed, 0);
}

Future<void> review323UtcMissedPolicy(FollowRefreshStore first, DateTime clock) async {
  final at = clock.toUtc();
  for (final mode in ['once', 'interval']) {
    await first.saveJob(
      FollowRefreshJob(
        id: 'review_missed_$mode',
        name: mode,
        mode: mode,
        intervalMinutes: 5,
        scope: const FollowRefreshScope.all(),
        nextAt: at.add(const Duration(minutes: 1)),
        enabled: true,
      ),
      now: at,
    );
  }
  final resumed = at.add(const Duration(minutes: 20));
  await first.reconcileVisible(resumed);
  final jobs = (await first.read()).jobs;
  final once = jobs.singleWhere((job) => job.mode == 'once');
  final interval = jobs.singleWhere((job) => job.mode == 'interval');
  expect(once.enabled, isFalse);
  expect(once.state, 'missed');
  expect(interval.enabled, isTrue);
  expect(interval.nextAt, resumed.add(const Duration(minutes: 5)));
  expect(interval.nextAt.isUtc, isTrue);
  expect(await first.claimDue(resumed, 'review_owner_a'), isEmpty);
  expect(await first.setEnabled(once.id, true, now: resumed), isFalse);
}
