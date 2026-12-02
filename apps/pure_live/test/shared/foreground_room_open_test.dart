import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';

final room = LiveRoom(platform: 'bilibili', roomId: '1');

final class Harness {
  final registry = PlaybackInterruptionRegistry();
  final origin = Object();
  late Object page = origin;
  bool foreground = true;
  bool modal = false;
  final events = <String>[];
  final children = <({Object page, Completer<void> retired, void Function() remove})>[];
  late final opener = ForegroundRoomOpener(
    registry: registry,
    currentPage: () => page,
    foreground: () => foreground,
    canOpen: () => !modal,
    navigate: (room, {required replace, required appointment}) {
      events.add('navigate:$replace');
      if (replace) {
        children.last.remove();
        children.last.retired.complete();
      }
      final next = Object();
      page = next;
      final retired = Completer<void>();
      final remove = owner('child${children.length}');
      children.add((page: next, retired: retired, remove: remove));
      return (applied: Future<void>.value(), retired: retired.future);
    },
  );
  void Function() owner(String name, {Future<void>? barrier}) {
    var held = false;
    return registry.register(
      resource: Object(),
      owner: Object(),
      suspend: () async {
        if (held) return null;
        held = true;
        events.add('hold:$name');
        await barrier;
        Future<void> restore(bool resume) async {
          held = false;
          events.add('restore:$name:$resume');
        }

        return restore;
      },
    );
  }

  Future<void> settle() async {
    await pumpEventQueue();
  }
}

void main() {
  test('replacing a child never restores original media until latest child retires', () async {
    final h = Harness()..owner('original');
    await h.opener.open(room);
    await h.opener.open(room);
    await h.settle();
    expect(h.events, ['hold:original', 'navigate:false', 'hold:child0', 'navigate:true']);
    final child = h.children.last;
    h.page = h.origin;
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events.where((e) => e.startsWith('restore')), isEmpty);
    child.remove();
    child.retired.complete();
    await h.settle();
    expect(h.events.last, 'restore:original:true');
    await h.opener.dispose();
  });
  test('a modal appearing during native stop rolls back only candidate and defers navigation', () async {
    final h = Harness();
    final barrier = Completer<void>();
    h.owner('original', barrier: barrier.future);
    final open = h.opener.open(room);
    final expectation = expectLater(open, throwsA(isA<RoomOpenDeferred>()));
    await h.settle();
    h.modal = true;
    barrier.complete();
    await expectation;
    expect(h.events, ['hold:original']);
    h.modal = false;
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events, ['hold:original', 'restore:original:true']);
    await h.opener.dispose();
  });
  test('Back in the background waits for foreground and modal dismissal', () async {
    final h = Harness()..owner('original');
    await h.opener.open(room);
    h.foreground = false;
    h.page = h.origin;
    h.children.last.remove();
    h.children.last.retired.complete();
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events.last, 'navigate:false');
    h
      ..foreground = true
      ..modal = true;
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events.last, 'navigate:false');
    h.modal = false;
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events.last, 'restore:original:true');
    await h.opener.dispose();
  });
  test('a third page relinquishes original hold without reopening its media', () async {
    final h = Harness()..owner('original');
    await h.opener.open(room);
    h.page = Object();
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events.last, 'restore:original:false');
    await h.opener.dispose();
  });
  test('failed second acquire preserves original child and chain', () async {
    final h = Harness()..owner('original');
    await h.opener.open(room);
    final remove = h.registry.register(
      resource: Object(),
      owner: Object(),
      suspend: () async => throw StateError('barrier'),
    );
    await expectLater(h.opener.open(room), throwsStateError);
    remove();
    expect(h.events, ['hold:original', 'navigate:false', 'hold:child0', 'restore:child0:true']);
    h.page = h.origin;
    h.children.last.remove();
    h.children.last.retired.complete();
    await h.settle();
    expect(h.events.last, 'restore:original:true');
    await h.opener.dispose();
  });
  test('disposing while an acquire is pending cannot navigate or reopen media', () async {
    final h = Harness();
    final barrier = Completer<void>();
    h.owner('original', barrier: barrier.future);
    final open = h.opener.open(room);
    final expectation = expectLater(open, throwsA(isA<RoomOpenDeferred>()));
    await h.settle();
    final disposing = h.opener.dispose();
    barrier.complete();
    await expectation;
    await disposing;
    expect(h.events, ['hold:original', 'restore:original:false']);
  });
  test('revoking a claimed preset while native stop is pending prevents navigation', () async {
    final h = Harness();
    final barrier = Completer<void>();
    h.owner('original', barrier: barrier.future);
    var expected = true;
    final opening = h.opener.open(room, stillExpected: () async => expected);
    final rejecting = expectLater(opening, throwsA(isA<RoomOpenDeferred>()));
    await h.settle();
    expected = false;
    barrier.complete();
    await rejecting;
    expect(h.events, ['hold:original', 'restore:original:true']);
    await h.opener.dispose();
  });
  test('cancelling during background holds old media until the original foreground page is safe', () async {
    final h = Harness();
    final barrier = Completer<void>();
    h.owner('original', barrier: barrier.future);
    final opening = h.opener.open(room);
    final rejecting = expectLater(opening, throwsA(isA<RoomOpenDeferred>()));
    await h.settle();
    h.foreground = false;
    barrier.complete();
    await rejecting;
    expect(h.events, ['hold:original']);
    h.foreground = true;
    h.opener.conditionsChanged();
    await h.settle();
    expect(h.events, ['hold:original', 'restore:original:true']);
    await h.opener.dispose();
  });
}
