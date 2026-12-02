import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:pure_live/features/live_play/danmaku/chat_feed.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';

import '../../support.dart';
import 'live_play_support.dart';

final class _PresenceTimer implements Timer {
  new(this.callback);
  final void Function() callback;
  bool _active = true;
  int _ticks = 0;
  @override
  bool get isActive => _active;
  @override
  int get tick => _ticks;
  @override
  void cancel() => _active = false;
  void fire() {
    if (!_active) return;
    _active = false;
    _ticks++;
    callback();
  }
}

LiveMessage _notice(String text, {bool presence = false}) => LiveMessage(
  type: LiveMessageType.notice,
  userName: '',
  message: text,
  color: LiveMessageColor.white,
  data: presence ? LiveNoticeKind.presence : null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadStrings);

  test('presence expiry invalidates evicted snapshots and cancels with its room', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final danmaku = FakeDanmaku();
    final session = fakeSession(FakeEngine());
    final timers = <_PresenceTimer>[];
    LiveRoomController? room;
    try {
      await runZoned(
        () async {
          room = LiveRoomController(
            room: liveRoom(),
            site: FakeSite(liveRoom()),
            session: session,
            danmaku: danmaku,
            danmakuSupported: true,
            store: store,
            refreshInterval: Duration.zero,
          );
          final current = room!;
          await current.start();
          await pumpEventQueue();
          danmaku.emit(DanmakuReceived(_notice('Generated presence A', presence: true)));
          final held = current.chat.lines.singleWhere((line) => line.text == 'Generated presence A');
          final removals = current.chat.removals;
          expect(timers, hasLength(1));
          expect(held.removed, isFalse);
          for (var i = 0; i <= current.chat.capacity; i++) {
            current.chat.add(ChatLine.system('generated $i'));
          }
          expect(current.chat.lines, isNot(contains(held)));
          for (var i = 0; i < 65; i++) {
            current.chat.removeWhere((_) => false);
          }
          expect(current.chat.removalsSince(removals), isNull);
          danmaku.emit(DanmakuReceived(_notice('Generated permanent notice')));
          final permanent = current.chat.lines.singleWhere((line) => line.text == 'Generated permanent notice');
          expect(timers, hasLength(1), reason: 'ordinary notices do not acquire an expiry');
          timers.single.fire();
          expect(held.removed, isTrue, reason: 'a hidden snapshot must not resurrect an expired evicted notice');
          expect(permanent.removed, isFalse);
          danmaku.emit(DanmakuReceived(_notice('Generated presence B', presence: true)));
          expect(timers, hasLength(2));
          expect(timers.last.isActive, isTrue);
          current.dispose();
          room = null;
          expect(timers.last.isActive, isFalse, reason: 'leaving a room releases its pending expiry');
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, delay, callback) {
            if (delay == const Duration(seconds: 6)) {
              final timer = _PresenceTimer(() => zone.runGuarded(callback));
              timers.add(timer);
              return timer;
            }
            return parent.createTimer(zone, delay, callback);
          },
        ),
      );
    } finally {
      room?.dispose();
      await session.dispose();
      await store.close();
    }
  });
}
