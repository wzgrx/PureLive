import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kMiddleMouseButton;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/room_layout.dart';
import 'package:pure_live/features/live_play/player/player_view.dart';
import 'package:pure_live/platform/screen_orientation.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_observer.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/foreground_room_open.dart';
import 'package:pure_live/shared/rooms/playback_interruption.dart';
import 'package:pure_live/shared/rooms/room_navigation.dart';

import '../../support.dart';
import 'live_play_support.dart';

class _Site extends FakeSite {
  new() : super(liveRoom());
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async => LiveRoom(
    platform: id,
    roomId: roomId,
    nick: 'Room $roomId',
    liveStatus: LiveStatus.live,
    danmakuData: 'fixture-$roomId',
  );
}

void main() {
  testWidgets('same-path interrupting room retires native media and system UI before restoring original fullscreen', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    await tester.runAsync(loadStrings);
    await tester.runAsync(() => services.store.settings.set(Settings.useHardStopOnExit, true));
    final orientations = <List<Object?>>[];
    const system = MethodChannel('pure_live/system_access');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setPreferredOrientations') {
          orientations.add((call.arguments! as List).cast<Object?>());
        }
        return null;
      })
      ..setMockMethodCallHandler(system, (call) async => call.method != 'autoRotate');
    final engines = <FakeEngine>[];
    final childDisposing = Completer<void>();
    final finishChild = Completer<void>();
    final router = GoRouter(
      initialLocation: RoutePath.kLivePlay,
      observers: [liveRouteObserver],
      routes: [
        GoRoute(
          path: RoutePath.kLivePlay,
          pageBuilder: (context, state) {
            final argument = state.extra ?? LiveRoom(platform: SiteIds.bilibili, roomId: '6');
            return MaterialPage<void>(
              key: state.pageKey,
              name: RoutePath.kLivePlay,
              arguments: argument,
              child: LivePlayPage(route: RouteArgs(RoutePath.kLivePlay, arguments: argument)),
            );
          },
        ),
      ],
    );
    AppNavigator.router = router;
    final opener = ForegroundRoomOpener(
      registry: PlaybackInterruptionRegistry.instance,
      currentPage: () => liveRouteObserver.topPageRoute,
      foreground: () => true,
      canOpen: () => liveRouteObserver.openPopups.value == 0,
      navigate: navigateRoomWithRetirement,
    );
    liveRouteObserver.topPage.addListener(opener.conditionsChanged);
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    addTearDown(() async {
      if (!finishChild.isCompleted) finishChild.complete();
      liveRouteObserver.topPage.removeListener(opener.conditionsChanged);
      final disposing = opener.dispose();
      await settle();
      await tester.runAsync(() => disposing.timeout(const Duration(seconds: 5)));
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
      router.dispose();
      AppNavigator.router = null;
      await tester.runAsync(() => services.close().timeout(const Duration(seconds: 5)));
      await tester.runAsync(() => ScreenOrientation.free().timeout(const Duration(seconds: 5)));
      await tester.pump(const Duration(seconds: 4));
      DesktopWindow.fullScreen.value = false;
      messenger
        ..setMockMethodCallHandler(SystemChannels.platform, null)
        ..setMockMethodCallHandler(system, null);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: _Site.new})),
          danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) {
            final engine = FakeEngine();
            if (engines.length == 1) {
              engine.onDispose = () async {
                childDisposing.complete();
                await finishChild.future;
              };
            }
            engines.add(engine);
            return fakeSession(engine);
          }),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle();
    final original = tester.widget<RoomPlayer>(find.byType(RoomPlayer)).controller;
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await tester.tapAt(
        tester.getCenter(find.byType(RoomPlayer)),
        buttons: kMiddleMouseButton,
        kind: PointerDeviceKind.mouse,
      );
    } else {
      await tester.tap(find.byKey(const ValueKey('live-play-fullscreen')));
    }
    await settle();
    expect(tester.widget<RoomPlayer>(find.byType(RoomPlayer)).display, RoomDisplay.fullscreen);
    final opening = opener.open(LiveRoom(platform: SiteIds.bilibili, roomId: '99'));
    await settle();
    await tester.runAsync(() => opening.timeout(const Duration(seconds: 5)));
    expect(original.interruptionHeld, isTrue);
    expect(engines, hasLength(2));
    expect(engines.first.opens, hasLength(1));
    if (defaultTargetPlatform == TargetPlatform.windows) {
      await tester.tapAt(
        tester.getCenter(find.byType(RoomPlayer)),
        buttons: kMiddleMouseButton,
        kind: PointerDeviceKind.mouse,
      );
    } else {
      await tester.tap(find.byKey(const ValueKey('live-play-fullscreen')));
    }
    await settle();
    router.pop();
    await settle();
    await tester.runAsync(() => childDisposing.future.timeout(const Duration(seconds: 5)));
    expect(original.interruptionHeld, isTrue);
    expect(engines.first.opens, hasLength(1));
    finishChild.complete();
    await settle();
    expect(original.interruptionHeld, isFalse);
    expect(engines.first.opens, hasLength(2));
    expect(tester.widget<RoomPlayer>(find.byType(RoomPlayer)).controller, same(original));
    expect(tester.widget<RoomPlayer>(find.byType(RoomPlayer)).display, RoomDisplay.fullscreen);
    if (defaultTargetPlatform == TargetPlatform.windows) {
      expect(DesktopWindow.fullScreen.value, isTrue);
    } else {
      expect(orientations.last, contains('DeviceOrientation.landscapeLeft'));
      await tester.pump(const Duration(seconds: 4));
      expect(orientations.last, contains('DeviceOrientation.landscapeLeft'));
    }
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows, TargetPlatform.android}));
}
