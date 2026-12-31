import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';

/// Drains loopback I/O and fake-zone microtasks while advancing widget frames.
/// Elapsed time is only a failure bound, never a signal that work finished.
Future<void> pumpUntilReady(WidgetTester tester, bool Function() ready) async {
  final clock = Stopwatch()..start();
  await tester.pump();
  while (!ready()) {
    if (clock.elapsed > const Duration(seconds: 10)) fail('TV follow condition was never reached');
    await tester.runAsync(pumpEventQueue);
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Waits for a controller notification without blocking the fake event loop.
Future<void> waitForChange(WidgetTester tester, Listenable source, bool Function() ready) async {
  final done = Completer<void>();
  void check() {
    if (!done.isCompleted && ready()) done.complete();
  }

  source.addListener(check);
  try {
    check();
    await pumpUntilReady(tester, () => done.isCompleted);
    await tester.pump();
  } finally {
    source.removeListener(check);
  }
}

/// Observes the committed membership inside `runAsync` so Drift stream
/// cancellation never blocks the fake-async test zone.
Future<void> waitForMembership(WidgetTester tester, LiveStore store, LiveRoom room, {required bool expected}) async {
  await tester.pump();
  if (await tester.runAsync(() => store.follows.contains(room)) == expected) {
    await tester.pump();
    return;
  }
  await tester.runAsync(
    () => store.follows.watchContains(room).firstWhere((v) => v == expected).timeout(const Duration(seconds: 5)),
  );
  await tester.pump();
}
