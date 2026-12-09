import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/platform/overlay_window.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive_playback.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';

import '../../support.dart';
import 'live_play_support.dart';

final class _TrackedTimer implements Timer {
  new(this.duration, {required this.periodic});

  final Duration duration;
  final bool periodic;
  bool _active = true;
  final int _ticks = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _ticks;

  @override
  void cancel() => _active = false;
}

final class _FakeArchiveVideo implements ArchiveVideo {
  const new();

  @override
  String get id => 'vod-1';

  @override
  String get title => 'Archive Replay';

  @override
  Duration get duration => const Duration(minutes: 10);
}

final class _FakeArchiveQuality implements ArchiveQuality {
  const new();

  @override
  String get id => '1080';

  @override
  String get label => '1080P';

  @override
  bool get playable => true;
}

final class _FakeArchiveController extends ArchivePlaybackController {
  new(this.session);

  @override
  final PlaybackSession session;

  final _messages = StreamController<LiveMessage>.broadcast(sync: true);
  final _retractions = StreamController<LiveRetraction>.broadcast(sync: true);

  bool get attachedListeners => hasListeners;

  @override
  Future<void> get retirement => Future.value();

  @override
  ArchiveVideo? get video => const _FakeArchiveVideo();

  @override
  Duration get position => Duration.zero;

  @override
  List<ArchiveQuality> get qualities => const [_FakeArchiveQuality()];

  @override
  String? get qualityId => '1080';

  @override
  bool get busy => false;

  @override
  Object? get error => null;

  @override
  bool get supportsDanmaku => true;

  @override
  Stream<LiveMessage> get messages => _messages.stream;

  @override
  Stream<LiveRetraction> get retractions => _retractions.stream;

  @override
  Future<void> open(String id, {Duration? start}) async {
    notifyListeners();
  }

  @override
  Future<void> selectQuality(String id) async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> record() async {}

  @override
  void dispose() {
    unawaited(_messages.close());
    unawaited(_retractions.close());
    super.dispose();
  }
}

ArchiveSelection _archiveSelection(LiveRoom room) => ArchiveSelection(
  recording: const ArchiveRecording(
    PublicWebVideo(
      site: SiteIds.bilibili,
      id: 'vod-1',
      title: 'Archive Replay',
      author: 'Host',
      duration: Duration(minutes: 10),
    ),
    title: 'Archive Replay',
    cover: '',
    date: null,
    duration: Duration(minutes: 10),
  ),
  room: room,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadStrings);

  test('armRefresh unifies start, load, playArchive and leaveArchive without leaking timers', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final session = fakeSession(FakeEngine());
    final periodicTimers = <_TrackedTimer>[];
    LiveRoomController? controller;
    try {
      await runZoned(
        () async {
          final createdArchives = <_FakeArchiveController>[];
          controller = LiveRoomController(
            room: liveRoom(),
            site: FakeSite(liveRoom()),
            session: session,
            danmaku: FakeDanmaku(),
            danmakuSupported: true,
            store: store,
            archiveFactory: (_) {
              final archive = _FakeArchiveController(session);
              createdArchives.add(archive);
              return archive;
            },
          );
          final room = controller!;
          await room.start();
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));

          await room.load();
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));
          expect(periodicTimers, hasLength(1));

          await room.playArchive(_archiveSelection(room.room));
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);
          expect(createdArchives.last.attachedListeners, isTrue);

          await room.leaveArchive();
          expect(createdArchives.last.attachedListeners, isFalse);
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));
          expect(periodicTimers, hasLength(2));

          await room.playArchive(_archiveSelection(room.room));
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);

          await room.leaveArchive();
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));
          expect(periodicTimers, hasLength(3));

          room.dispose();
          controller = null;
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            if (period == const Duration(seconds: 60)) {
              final timer = _TrackedTimer(period, periodic: true);
              periodicTimers.add(timer);
              return timer;
            }
            return parent.createPeriodicTimer(zone, period, callback);
          },
        ),
      );
    } finally {
      controller?.dispose();
      await session.dispose();
      await store.close();
    }
  });

  test('start is idempotent and early dispose before reloadFilter finishes never arms refresh', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final session = fakeSession(FakeEngine());
    final danmaku = FakeDanmaku();
    final periodicTimers = <_TrackedTimer>[];
    LiveRoomController? controller;
    try {
      await runZoned(
        () async {
          controller = LiveRoomController(
            room: liveRoom(),
            site: FakeSite(liveRoom()),
            session: session,
            danmaku: danmaku,
            danmakuSupported: true,
            store: store,
          );
          final room = controller!;
          await Future.wait([room.start(), room.start()]);
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));

          danmaku.emit(
            const DanmakuReceived(
              LiveMessage(
                type: LiveMessageType.chat,
                userName: 'Alice',
                message: 'hello once',
                color: LiveMessageColor.white,
              ),
            ),
          );
          expect(room.chat.lines.where((line) => line.text == 'hello once'), hasLength(1));

          room.dispose();
          controller = null;
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);

          // Start and immediately dispose while _reloadFilter() is still pending.
          final early = LiveRoomController(
            room: liveRoom(),
            site: FakeSite(liveRoom()),
            session: session,
            danmaku: FakeDanmaku(),
            danmakuSupported: false,
            store: store,
          );
          final starting = early.start();
          early.dispose();
          await starting;
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            if (period == const Duration(seconds: 60)) {
              final timer = _TrackedTimer(period, periodic: true);
              periodicTimers.add(timer);
              return timer;
            }
            return parent.createPeriodicTimer(zone, period, callback);
          },
        ),
      );
    } finally {
      controller?.dispose();
      await session.dispose();
      await store.close();
    }
  });

  test('dispose cancels all room timers and drops stream subscriptions cleanly', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final session = fakeSession(FakeEngine());
    final danmaku = FakeDanmaku();
    final now = DateTime(2026, 12, 9, 12);
    final trackedTimers = <_TrackedTimer>[];
    LiveRoomController? controller;
    try {
      await runZoned(
        () async {
          controller = LiveRoomController(
            room: liveRoom(),
            site: FakeSite(liveRoom())
              ..superChats = [
                LiveSuperChatMessage(
                  userName: 'Donor',
                  face: '',
                  message: 'Thanks!',
                  price: 30,
                  startTime: now,
                  endTime: now.add(const Duration(seconds: 120)),
                  backgroundColor: '#123456',
                  backgroundBottomColor: '#654321',
                ),
              ],
            session: session,
            danmaku: danmaku,
            danmakuSupported: true,
            store: store,
            now: () => now,
          );
          final room = controller!;
          await room.start();
          room.setSleepTimer(enabled: true, minutes: 5);
          for (var i = 0; i < LiveRoomController.maskedChatsForExpiredLogin; i++) {
            danmaku.emit(
              DanmakuReceived(
                LiveMessage(
                  type: LiveMessageType.chat,
                  userName: '观***',
                  message: 'masked $i',
                  color: LiveMessageColor.white,
                ),
              ),
            );
          }
          expect(trackedTimers.where((timer) => timer.isActive), isNotEmpty);

          room.dispose();
          controller = null;
          expect(trackedTimers.where((timer) => timer.isActive), isEmpty);

          // Post-dispose events must be ignored without throwing.
          danmaku.emit(
            const DanmakuReceived(
              LiveMessage(
                type: LiveMessageType.chat,
                userName: 'Bob',
                message: 'after dispose',
                color: LiveMessageColor.white,
              ),
            ),
          );
          await store.settings.set(Settings.showChatGifts, false);
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            if (period == const Duration(seconds: 60)) {
              final timer = _TrackedTimer(period, periodic: true);
              trackedTimers.add(timer);
              return timer;
            }
            return parent.createPeriodicTimer(zone, period, callback);
          },
          createTimer: (self, parent, zone, duration, callback) {
            if (duration == const Duration(seconds: 8) ||
                duration == const Duration(minutes: 5) ||
                duration >= const Duration(seconds: 120)) {
              final timer = _TrackedTimer(duration, periodic: false);
              trackedTimers.add(timer);
              return timer;
            }
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
    } finally {
      controller?.dispose();
      await session.dispose();
      await store.close();
    }
  });

  test('interruption suspend cancels refresh timer and restore re-arms exactly one', () async {
    final store = await LiveStore.memory(cipher: FakeCipher());
    final session = fakeSession(FakeEngine());
    final registry = PlaybackInterruptionRegistry();
    final periodicTimers = <_TrackedTimer>[];
    LiveRoomController? controller;
    try {
      await runZoned(
        () async {
          controller = LiveRoomController(
            room: liveRoom(),
            site: FakeSite(liveRoom()),
            session: session,
            danmaku: FakeDanmaku(),
            danmakuSupported: true,
            store: store,
            interruptions: registry,
          );
          final room = controller!;
          await room.start();
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));

          final lease = await registry.acquire();
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);

          await lease.release();
          expect(periodicTimers.where((timer) => timer.isActive), hasLength(1));

          room.dispose();
          controller = null;
          expect(periodicTimers.where((timer) => timer.isActive), isEmpty);
        },
        zoneSpecification: ZoneSpecification(
          createPeriodicTimer: (self, parent, zone, period, callback) {
            if (period == const Duration(seconds: 60)) {
              final timer = _TrackedTimer(period, periodic: true);
              periodicTimers.add(timer);
              return timer;
            }
            return parent.createPeriodicTimer(zone, period, callback);
          },
        ),
      );
    } finally {
      controller?.dispose();
      await session.dispose();
      await store.close();
    }
  });

  testWidgets('LivePlayPage toggles layout state via _mutate and tears down subscriptions on dispose', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(() async {
      await services.store.settings.set(Settings.useHardStopOnExit, true);
      await services.store.settings.set(Settings.floatPlay, false);
    });
    final site = FakeSite(liveRoom());
    final danmaku = FakeDanmaku();
    final engine = FakeEngine();
    final session = fakeSession(engine);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
          danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: () => danmaku})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) => session),
        ],
        child: MaterialApp(
          theme: const LiveTheme().light,
          home: LivePlayPage(
            route: RouteArgs(
              RoutePath.kLivePlay,
              arguments: LiveRoom(platform: SiteIds.bilibili, roomId: '6', nick: 'Host'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('live-play-desktop-split')), findsOneWidget);

    // Unmount and verify clean retirement without leaked listeners/subscriptions.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    // Trigger global notifiers the page listened to; stale listeners would throw on unmounted ref/context.
    await tester.pumpWidget(MaterialApp(navigatorObservers: [liveRouteObserver], home: const SizedBox.shrink()));
    DesktopWindow.fullScreen.value = !DesktopWindow.fullScreen.value;
    DesktopWindow.fullScreen.value = !DesktopWindow.fullScreen.value;
    OverlayWindow.active.value = !OverlayWindow.active.value;
    OverlayWindow.active.value = !OverlayWindow.active.value;
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(engine.disposed, isTrue);
    await tester.runAsync(services.close);
  });
}
