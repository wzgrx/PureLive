import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';

void main() {
  test('a replacement child extends one chain without resuming original media early', () async {
    final registry = PlaybackInterruptionRegistry();
    final events = <String>[];
    final original = Object();
    registry.register(
      resource: original,
      owner: Object(),
      suspend: () async {
        events.add('hold-original');
        Future<void> restore(bool resume) async => events.add('original:$resume');
        return restore;
      },
    );
    final lease = await registry.acquire();
    final child = Object();
    final removeChild = registry.register(
      resource: child,
      owner: Object(),
      suspend: () async {
        events.add('hold-child');
        Future<void> restore(bool resume) async => events.add('child:$resume');
        return restore;
      },
    );
    expect(await registry.acquire(extending: lease), same(lease));
    expect(events, ['hold-original', 'hold-child']);
    removeChild();
    await lease.release();
    await lease.release();
    expect(events, ['hold-original', 'hold-child', 'original:true']);
  });
  test('resource replacement and stale cleanup cannot resume or unregister the new owner', () async {
    final registry = PlaybackInterruptionRegistry();
    final resource = Object();
    var oldResumed = 0;
    var newHeld = 0;
    final removeOld = registry.register(
      resource: resource,
      owner: Object(),
      suspend: () async => (bool resume) async {
        oldResumed++;
      },
    );
    final lease = await registry.acquire();
    registry.register(
      resource: resource,
      owner: Object(),
      suspend: () async {
        newHeld++;
        return null;
      },
    );
    removeOld();
    await lease.release();
    expect(oldResumed, 0);
    await registry.acquire();
    expect(newHeld, 1);
  });
  test('failed extension rolls back its new owners while the original chain remains held', () async {
    final registry = PlaybackInterruptionRegistry();
    final events = <String>[];
    registry.register(
      resource: Object(),
      owner: Object(),
      suspend: () async {
        events.add('hold-original');
        Future<void> restore(bool resume) async => events.add('original:$resume');
        return restore;
      },
    );
    final lease = await registry.acquire();
    registry
      ..register(
        resource: Object(),
        owner: Object(),
        suspend: () async {
          events.add('hold-child');
          Future<void> restore(bool resume) async => events.add('child:$resume');
          return restore;
        },
      )
      ..register(
        resource: Object(),
        owner: Object(),
        suspend: () async => throw StateError('synthetic barrier failure'),
      );
    await expectLater(registry.acquire(extending: lease), throwsStateError);
    expect(events, ['hold-original', 'hold-child', 'child:true']);
    await lease.release(resume: false);
    expect(events.last, 'original:false');
  });
  test('acquire waits for an actual owner barrier and serializes a concurrent release', () async {
    final registry = PlaybackInterruptionRegistry();
    final held = Completer<PlaybackInterruptionRestore?>();
    var restored = 0;
    registry.register(resource: Object(), owner: Object(), suspend: () => held.future);
    final acquiring = registry.acquire();
    var acquired = false;
    unawaited(acquiring.then((_) => acquired = true));
    await pumpEventQueue();
    expect(acquired, isFalse);
    held.complete((bool resume) async {
      restored++;
    });
    final lease = await acquiring;
    await Future.wait([lease.release(), lease.release()]);
    expect(restored, 1);
  });
}
