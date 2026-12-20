import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Meter implements TranslationDailyLedger {
  int total = 0, writes = 0, reads = 0;
  bool unavailable = false;

  @override
  ({int total, bool applied}) adjustTranslationUsage(
    int day, int delta, {int exclusiveLimit = 0}
  ) {
    if (unavailable) throw StateError('storage offline');
    if (delta == 0) {
      reads++;
    } else {
      writes++;
    }
    if (delta > 0 && exclusiveLimit > 0 && total + delta >= exclusiveLimit) {
      return (total: total, applied: false);
    }
    total += delta;
    return (total: total, applied: true);
  }
}

void main() {
  late DateTime now;
  setUp(() => now = DateTime(2026, 12, 20, 23, 59));
  TranslationBudgetGuard budget(TranslationDailyLedger ledger) =>
      TranslationBudgetGuard(ledger: ledger, calendarClock: () => now);
  bool reserve(TranslationBudgetGuard guard, double amount) =>
      guard.tryReserve(sessionBudgetCents: 0, dailyBudgetCents: 10, estimatedCents: amount);

  test('reopen preserves live and recording spend plus unconfirmed requests', () async {
    final dir = await Directory.systemTemp.createTemp('astra-usage-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/usage.sqlite';
    final first = RoomStore.open(path);
    try {
      final live = budget(first);
      final job = live.recordingJob();
      expect(reserve(live, 4), isTrue);
      live.settleUsage(costCents: 3.25, reservedCents: 4, isServerConfirmed: true);
      expect(job.tryReserve(3, dailyBudgetCents: 10), isTrue);
      job.settleUsage(costCents: 2.5, reservedCents: 3, isServerConfirmed: false);
      expect(reserve(live, 2), isTrue);
    } finally {
      first.close();
    }
    final second = RoomStore.open(path);
    addTearDown(second.close);
    final reopened = budget(second);
    expect(reopened.dailyCostCents, 7.75);
    expect(reopened.serverUsageAvailable, isFalse);
    expect(reopened.sessionCostCents, 0);
    expect(reserve(reopened, 2.25), isFalse);
    expect(reserve(reopened, 2), isTrue);
  });

  test('two hosts cannot independently reserve the same remaining capacity', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final a = budget(db), b = budget(db);
    expect(b.dailyCostCents, 0);
    expect(reserve(a, 7), isTrue);
    expect(b.recordingJob().tryReserve(3, dailyBudgetCents: 10), isFalse);
    expect(reserve(b, 2), isTrue);
    a.settleUsage(costCents: 4, reservedCents: 7, isServerConfirmed: true);
    b.settleUsage(costCents: 1, reservedCents: 2, isServerConfirmed: false);
    expect(budget(db).dailyCostCents, 5);
  });

  test('pending audio crosses midnight once and reported usage resets', () {
    final db = RoomStore.open(':memory:');
    addTearDown(db.close);
    final live = budget(db);
    expect(reserve(live, 5), isTrue);
    live.settleUsage(costCents: 5, isServerConfirmed: true, reservedCents: 5);
    final job = live.recordingJob();
    expect(job.tryReserve(4, dailyBudgetCents: 10), isTrue);
    now = now.add(const Duration(minutes: 2));
    expect(live.serverUsageAvailable, isFalse);
    expect(live.dailyCostCents, 0);
    expect(reserve(live, 6), isFalse);
    expect(db.adjustTranslationUsage(20261220, 0).total, 5000000);
    expect(db.adjustTranslationUsage(20261221, 0).total, 4000000);
    job.settleUsage(costCents: 3, isServerConfirmed: false, reservedCents: 4);
    expect(budget(db).dailyCostCents, 3);
    expect(live.sessionCostCents, 5);
  });

  test('the idle path does not read usage and audio packets share a block', () {
    final meter = _Meter();
    final live = budget(meter);
    expect(live.visibleDailyCostCents, 0);
    expect(meter.reads, 0);
    for (var i = 0; i < 90; i++) {
      expect(reserve(live, .001), isTrue);
    }
    expect(meter.writes, 1);
    expect(meter.total, 100000);
    live.settleUsage(costCents: .08, reservedCents: .09, isServerConfirmed: false);
    expect(meter.total, closeTo(80000, 1));
  });

  test('a failed write suspends new requests until the actual spend is stored', () {
    final meter = _Meter();
    final live = budget(meter);
    expect(reserve(live, 2), isTrue);
    meter.unavailable = true;
    live.settleUsage(costCents: 4, reservedCents: 2, isServerConfirmed: false);
    expect(live.storageError, isTrue);
    expect(reserve(live, 1), isFalse);
    expect(live.recordingJob().tryReserve(1, dailyBudgetCents: 10), isFalse);
    meter.unavailable = false;
    live.refreshLedger();
    expect(live.storageError, isFalse);
    expect(budget(meter).dailyCostCents, 4);
    expect(reserve(live, 5), isTrue);
  });
}
