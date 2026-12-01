import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/src/rewind_budget.dart';

void main() {
  test('counts actual file bytes and stops further disk writes near the target without reopening', () async {
    var bytes = 32 * 1024 * 1024;
    final writes = <bool>[];
    final budget = RewindDiskBudget(
      read: () async => '$bytes',
      setDisk: (value) async => writes.add(value),
      limitBytes: 256 * 1024 * 1024,
    )..start();
    addTearDown(budget.reset);
    await budget.sample();
    expect(budget.bytes, bytes);
    expect(budget.mode, RewindStorageMode.disk);
    expect(writes, isEmpty);
    bytes = 250 * 1024 * 1024;
    await budget.sample();
    expect(budget.mode, RewindStorageMode.limited);
    expect(writes, [false]);
    await budget.sample();
    expect(writes, [false]);
  });

  test('stopped or replaced media cannot be modified by a late cache query', () async {
    final result = Completer<String>();
    final writes = <bool>[];
    final budget = RewindDiskBudget(
      read: () => result.future,
      setDisk: (value) async => writes.add(value),
      limitBytes: 256 * 1024 * 1024,
    )..start();
    addTearDown(budget.reset);
    final sample = budget.sample();
    budget.start();
    result.complete('${1024 * 1024 * 1024}');
    await sample;
    expect(budget.mode, RewindStorageMode.disk);
    expect(budget.bytes, 0);
    expect(writes, isEmpty);
  });

  test('missing native disk allocation is diagnosed instead of reporting a fictitious empty cache', () async {
    final writes = <bool>[];
    final budget = RewindDiskBudget(
      read: () async => 'unavailable',
      setDisk: (value) async => writes.add(value),
      limitBytes: 256 * 1024 * 1024,
    )..start();
    addTearDown(budget.reset);
    await budget.sample();
    await budget.sample();
    expect(budget.mode, RewindStorageMode.disk);
    await budget.sample();
    expect(budget.mode, RewindStorageMode.unavailable);
    expect(writes, [false]);
  });

  test('a failed native write guard never reports success', () async {
    final budget = RewindDiskBudget(
      read: () async => '${1024 * 1024 * 1024}',
      setDisk: (_) async => throw StateError('native unavailable'),
      limitBytes: 256 * 1024 * 1024,
    )..start();
    addTearDown(budget.reset);
    await budget.sample();
    expect(budget.mode, RewindStorageMode.unavailable);
  });

  test('paused media still has one-second storage accounting; reset cancels it', () {
    fakeAsync((async) {
      var reads = 0;
      final budget = RewindDiskBudget(
        read: () async {
          reads++;
          return '1024';
        },
        setDisk: (_) async {},
        limitBytes: 256 * 1024 * 1024,
      )..start();
      async.elapse(const Duration(seconds: 3));
      expect(reads, 3);
      budget.reset();
      async.elapse(const Duration(seconds: 5));
      expect(reads, 3);
      expect(async.periodicTimerCount, 0);
    });
  });
  test('a hung native query has a deadline and cannot leave unlimited disk writes unobserved', () {
    fakeAsync((async) {
      var reads = 0;
      final writes = <bool>[];
      final budget = RewindDiskBudget(
        read: () {
          reads++;
          return Completer<String>().future;
        },
        setDisk: (value) async => writes.add(value),
        limitBytes: 256 * 1024 * 1024,
      )..start();
      async.elapse(const Duration(seconds: 15));
      expect(reads, 3);
      expect(budget.mode, RewindStorageMode.unavailable);
      expect(writes, [false]);
      budget.reset();
      expect(async.periodicTimerCount, 0);
    });
  });
}
