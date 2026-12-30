import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:pure_live/features/live_play/logic/background_playback.dart';
import 'package:pure_live/features/live_play/logic/reconnect_watch.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/features/live_play/logic/room_runtime.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

import '../../support.dart';
import '../live_play/live_play_support.dart';

final class _Room extends Fake implements TranslationRoomBinding {
  new({this.isPlaybackPaused = false});
  @override
  final bool isPlaybackPaused;
  @override
  final LiveRoom room = liveRoom();
  @override
  SubtitleTrackSource? get translationSubtitleSource => null;
  @override
  Object? get translationMediaInput => null;
  @override
  Stream<Object?> get translationMediaInputChanges => const Stream.empty();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TranslationHost host;
  late ValueNotifier<bool> visible;

  setUp(() async {
    visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    host = TranslationHost(
      store: await LiveStore.memory(cipher: FakeCipher()),
      isExternalMiniWindowVisible: () => visible.value,
      externalMiniWindowListenables: [visible],
    );
    addTearDown(() => (host..dispose()).store.close());
    await host.ready;
  });

  test('RoomRuntime retains the room across RoomPlayer disposal and reopening', () async {
    final (room, runtime, player) = (_Room(), Object(), Object());
    await host.attachRoom(room, owner: runtime);
    final epochs = (host.roomAttachEpoch, host.providerConfigEpoch);
    for (var visit = 0; visit < 2; visit++) {
      await host.attachRoom(room, owner: player);
      await host.detachRoom(room, owner: player);
      expect(host.attachedRoom, same(room));
      expect((host.roomAttachEpoch, host.providerConfigEpoch), epochs);
    }
    await host.detachRoom(room, owner: runtime);
    expect(host.attachedRoom, isNull);
  });

  const paused = TranslationStateReason.userPaused;
  Future<void> enable() =>
      host.updatePreferences(host.preferences.copyWith(enabled: true, mode: TranslationMode.cloudByok));

  test('runtime leases restore playback after a paused takeover and release while inactive', () async {
    final (a, b, runtimeA, runtimeB, playerA) = (_Room(), _Room(isPlaybackPaused: true), Object(), Object(), Object());
    await enable();
    await host.attachRoom(a, owner: runtimeA);
    await host.attachRoom(b, owner: runtimeB);
    expect(host.snapshot.reason, paused);
    await host.detachRoom(b, owner: runtimeB);
    expect(host.attachedRoom, same(a));
    expect(host.snapshot.reason, isNot(paused));
    await host.detachRoom(a, owner: runtimeA);
    expect(host.attachedRoom, isNull);

    await host.attachRoom(a, owner: runtimeA);
    await host.attachRoom(b, owner: runtimeB);
    await host.attachRoom(a, owner: playerA);
    await host.detachRoom(a, owner: playerA);
    expect(host.attachedRoom, same(a));
    await host.detachRoom(b, owner: runtimeB);
    expect(host.attachedRoom, same(a));
    await host.detachRoom(a, owner: runtimeA);
    expect(host.attachedRoom, isNull);
    await host.attachRoom(b);
    await host.detachRoom(b);
    expect(host.attachedRoom, isNull);
  });

  test('stale pauses and detaches leave the current room in control', () async {
    final (a, b) = (_Room(), _Room());
    await enable();
    await host.attachRoom(a);
    for (final (old, current) in [(a, b), (b, a)]) {
      await Future.wait([host.attachRoom(current), host.setPlaybackPaused(paused: true, room: old)]);
      expect(host.snapshot.reason, isNot(paused));
      await host.setPlaybackPaused(paused: true, room: current);
      expect(host.snapshot.reason, paused);
      await host.detachRoom(old);
      expect(host.attachedRoom, same(current));
    }
  });

  test('RoomRuntime tracks playback without a mounted player and releases translation on disposal', () async {
    final session = fakeSession(FakeEngine());
    final controller = LiveRoomController(
      room: liveRoom(),
      site: FakeSite(liveRoom()),
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: false,
      store: host.store,
    );
    await enable();
    await controller.start();
    final runtime = RoomRuntime(
      controller: controller,
      session: session,
      reconnect: ReconnectWatch(session.states),
      background: RoomBackgroundPolicy(controller: controller, settings: host.store.settings),
      orientation: RoomOrientationChoice(settings: host.store.settings, room: controller.room),
      translationHost: host,
    );
    addTearDown(runtime.dispose);
    await host.syncRoomInput();
    for (final (change, expected) in [(session.pause, equals(paused)), (session.resume, isNot(paused))]) {
      await change();
      await host.syncRoomInput();
      expect(host.snapshot.reason, expected);
    }
    await runtime.dispose();
    await host.syncRoomInput();
    expect(host.attachedRoom, isNull);
  });

  test('pause suspends translation only after the external window closes', () async {
    await host.setEnabled(enabled: true);
    host.didChangeAppLifecycleState(AppLifecycleState.paused);
    await host.syncRoomInput();
    expect(host.needsObservableRelay, isTrue);
    visible.value = false;
    await host.syncRoomInput();
    expect(host.needsObservableRelay, isFalse);
    host.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await host.syncRoomInput();
    expect(host.needsObservableRelay, isTrue);
  });
}
