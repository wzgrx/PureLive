// Final suite: explicit Windows seam for host-independent FFI tests.
import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:pure_live/app/desktop/app_window_api.dart';

final class _Window extends native.Window {
  new(this.windowId) : super.borrowed(0);
  final int windowId;
  final values = <bool>[];
  final phases = <SchedulerPhase>[];
  bool fullscreen = false;
  bool acceptClose = true;
  Error? closeFailure;
  int released = 0;
  int closes = 0;
  int depth = 0;
  int maxDepth = 0;
  Error? failNext;
  void Function(bool)? onSet;
  @override
  native.WindowId get id => windowId;
  @override
  bool get isMaximized => false;
  @override
  bool get isFullScreen => fullscreen;
  @override
  set isFullScreen(bool value) {
    depth++;
    if (depth > maxDepth) maxDepth = depth;
    try {
      values.add(value);
      phases.add(SchedulerBinding.instance.schedulerPhase);
      final failure = failNext;
      failNext = null;
      if (failure != null) throw failure;
      onSet?.call(value);
      fullscreen = value;
    } finally {
      depth--;
    }
  }

  @override
  bool close() {
    closes++;
    final failure = closeFailure;
    if (failure != null) throw failure;
    return acceptClose;
  }

  @override
  void dispose() {
    released++;
  }
}

final class _Harness {
  new() {
    host = AppWindowApi(
      resolve: () => window,
      listen: (callback) {
        deliver = callback;
        return 1;
      },
      unlisten: (_) {},
      deferNativeFullscreen: true,
      nextFullscreenEvent: () {
        final gate = Completer<void>();
        turns.add(gate);
        return gate.future;
      },
    );
  }
  _Window window = _Window(42);
  late final AppWindowApi host;
  late FutureOr<void> Function(native.WindowEvent) deliver;
  final turns = <Completer<void>>[];
  Future<void> release(WidgetTester tester, int index) async {
    turns[index].complete();
    await tester.pump();
  }
}

void main() {
  testWidgets('native fullscreen waits beyond post-frame and microtasks for an event turn', (tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final window = _Window(42);
    final host = AppWindowApi(resolve: () => window, listen: (_) => 1, unlisten: (_) {}, deferNativeFullscreen: true);
    await host.ensureInitialized();
    Future<void>? request;
    bool? microtaskSawNative;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      request = host.setFullScreen(true);
      scheduleMicrotask(() => microtaskSawNative = window.values.isNotEmpty);
    });
    SchedulerBinding.instance.scheduleFrame();
    await tester.pump();
    debugPrint(
      'FULLSCREEN_PHASE native=${window.phases.map((p) => p.name).toList()} microtaskSawNative=$microtaskSawNative',
    );
    expect(microtaskSawNative, isFalse, reason: 'Native fullscreen ran before the next event turn');
    expect(window.values, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    await request!;
    expect(window.values, [true]);
    expect(window.phases, [SchedulerPhase.idle]);
  });

  testWidgets('rapid enter-exit requests apply FIFO and settle independently', (tester) async {
    final h = _Harness();
    await h.host.ensureInitialized();
    final a = h.host.setFullScreen(true);
    final b = h.host.setFullScreen(false);
    final c = h.host.setFullScreen(true);
    await tester.pump();
    expect(h.turns, hasLength(1));
    expect(h.window.values, isEmpty);
    await h.release(tester, 0);
    expect(h.window.values, [true]);
    expect(h.turns, hasLength(2));
    await h.release(tester, 1);
    expect(h.window.values, [true, false]);
    await h.release(tester, 2);
    await Future.wait([a, b, c]);
    expect(h.window.values, [true, false, true]);
    expect(h.window.fullscreen, isTrue);
    expect(h.window.maxDepth, 1);
  });

  testWidgets('a native callback queues a later exit behind the active setter', (tester) async {
    final h = _Harness();
    await h.host.ensureInitialized();
    Future<void>? exit;
    h.window.onSet = (value) {
      if (value) exit = h.host.setFullScreen(false);
    };
    final enter = h.host.setFullScreen(true);
    await tester.pump();
    await h.release(tester, 0);
    expect(h.window.values, [true]);
    expect(h.turns, hasLength(2));
    await h.release(tester, 1);
    await Future.wait([enter, exit!]);
    expect(h.window.values, [true, false]);
    expect(h.window.maxDepth, 1);
  });

  testWidgets('the original native error reaches its caller without poisoning later requests', (tester) async {
    final h = _Harness();
    await h.host.ensureInitialized();
    final error = StateError('generated-native-failure');
    h.window.failNext = error;
    final first = h.host.setFullScreen(true);
    final failure = expectLater(first, throwsA(same(error)));
    final next = h.host.setFullScreen(false);
    await tester.pump();
    await h.release(tester, 0);
    await failure;
    expect(h.turns, hasLength(2));
    await h.release(tester, 1);
    await next;
    expect(h.window.values, [true, false]);
    expect(h.window.fullscreen, isFalse);
  });

  testWidgets('a retired native window never receives delayed work and a new owner bypasses its old tail', (
    tester,
  ) async {
    final h = _Harness();
    await h.host.ensureInitialized();
    final old = h.window;
    final pending = h.host.setFullScreen(true);
    final retired = expectLater(pending, throwsA(isA<StateError>()));
    await tester.pump();
    await h.deliver(const native.WindowClosedEvent(windowId: 42));
    expect(old.released, 1);
    h.window = _Window(43);
    await h.host.ensureInitialized();
    final current = h.host.setFullScreen(false);
    await tester.pump();
    expect(h.turns, hasLength(2), reason: 'The new owner must not wait for the retired gate');
    await h.release(tester, 1);
    await current;
    expect(h.window.values, [false]);
    await h.release(tester, 0);
    await retired;
    expect(old.values, isEmpty);
    expect(h.window.values, [false]);
  });

  testWidgets('an explicit destroy retires old queued intent even when native close is refused', (tester) async {
    final h = _Harness();
    await h.host.ensureInitialized();
    h.window.acceptClose = false;
    final pending = h.host.setFullScreen(true);
    final retired = expectLater(pending, throwsA(isA<StateError>()));
    await tester.pump();
    await expectLater(h.host.destroy(), throwsA(isA<StateError>()));
    expect(h.window.closes, 1);
    expect(h.window.released, 0);
    final fresh = h.host.setFullScreen(false);
    await tester.pump();
    await h.release(tester, 1);
    await fresh;
    await h.release(tester, 0);
    await retired;
    expect(h.window.values, [false], reason: 'Refused close does not resurrect intent older than the destroy command');
  });

  testWidgets('a throwing native close preserves its error and retires older fullscreen intent', (tester) async {
    final h = _Harness();
    await h.host.ensureInitialized();
    final closeError = StateError('generated-close-failure');
    h.window.closeFailure = closeError;
    final pending = h.host.setFullScreen(true);
    final retired = expectLater(pending, throwsA(isA<StateError>()));
    await tester.pump();
    await expectLater(h.host.destroy(), throwsA(same(closeError)));
    expect(h.window.released, 0);
    final fresh = h.host.setFullScreen(false);
    await tester.pump();
    await h.release(tester, 1);
    await fresh;
    await h.release(tester, 0);
    await retired;
    expect(h.window.values, [false]);
  });

  testWidgets('non-Windows native timing is unchanged by the Windows queue', (tester) async {
    final window = _Window(42);
    var scheduled = 0;
    final host = AppWindowApi(
      resolve: () => window,
      listen: (_) => 1,
      unlisten: (_) {},
      deferNativeFullscreen: false,
      nextFullscreenEvent: () async {
        scheduled++;
      },
    );
    await host.ensureInitialized();
    final done = host.setFullScreen(true);
    expect(window.values, [true]);
    expect(scheduled, 0);
    await done;
  });
}
