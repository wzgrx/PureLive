import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/live_play/danmaku/chat_list.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/player/player_view.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/archive/archive_player_page.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import '../douyu_vod/vod_support.dart';
import '../live_play/live_play_support.dart';
import 'replay_test_support.dart' as replay;

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(pumpEventQueue);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

Future<FakeEngine> page(
  WidgetTester tester, {
  bool landscape = false,
  bool returnReplay = false,
  bool remote = false,
  bool webOrigin = false,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view
    ..physicalSize = landscape ? const Size(852, 393) : const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  final services = (await tester.runAsync(testServices))!;
  addTearDown(() => tester.runAsync(services.close));
  await tester.runAsync(loadStrings);
  await prepareQaFonts(tester);
  if (remote) await tester.runAsync(() => services.store.settings.set(Settings.uiMode, 'tv'));
  final engine = FakeEngine();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => webOrigin
            ? Scaffold(
                body: TextButton(
                  onPressed: () => context.push('/native-archive'),
                  child: const Text('Generated webpage'),
                ),
              )
            : LivePlayPage(
                route: RouteArgs(
                  RoutePath.kLivePlay,
                  arguments: LiveRoom(platform: SiteIds.bilibili, roomId: '6', nick: '测试主播'),
                ),
              ),
      ),
      GoRoute(
        path: '/native-archive',
        builder: (_, _) => ArchivePlayerPage(videoId: replay.archive.bvid, bilibiliVideo: replay.archive),
      ),
      GoRoute(
        path: RoutePath.kReplayArchives,
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => context.pop(
              returnReplay
                  ? ArchiveSelection(
                      recording: const ArchiveRecording(
                        replay.archive,
                        title: 'Replay',
                        cover: '',
                        date: null,
                        duration: Duration(hours: 5),
                      ),
                      room: liveRoom(),
                    )
                  : null,
            ),
            child: const Text('回放目录测试页'),
          ),
        ),
      ),
    ],
  );
  AppNavigator.router = router;
  addTearDown(() {
    AppNavigator.router = null;
    router.dispose();
  });
  final previous = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = previous);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        bilibiliReplayProvider.overrideWithValue(replay.FakeBiliReplay()),
        sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => FakeSite(liveRoom())})),
        danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
        playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(engine)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: remote
            ? (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
                child: child!,
              )
            : null,
      ),
    ),
  );
  await settle(tester);
  if (webOrigin) {
    await tester.tap(find.text('Generated webpage'));
    await settle(tester);
  }
  return engine;
}

Future<void> openCatalogEntry(WidgetTester tester) async {
  final entry = find.byKey(const ValueKey('room-replay-entry'));
  if (entry.evaluate().isEmpty) {
    // #314 moved mobile portrait's replay action into the same details panel.
    await tester.tap(find.byKey(const ValueKey('live-play-info')));
    await settle(tester);
  }
  await tester.tap(entry);
  await settle(tester);
}

bool _focusWithin(String key) {
  var found = false;
  FocusManager.instance.primaryFocus?.context?.visitAncestorElements((element) {
    found = element.widget.key == ValueKey(key);
    return !found;
  });
  return found;
}

void main() {
  testWidgets('issue338 remote hold shows the true preview and seeks only on release', (tester) async {
    final engine = await page(tester, remote: true, webOrigin: true);
    tester.view.physicalSize = const Size(960, 540);
    await settle(tester);
    final controller = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage)).controller!;
    await controller.seekArchive(const Duration(seconds: 60));
    await settle(tester);
    await tester.pump(const Duration(seconds: 5));
    final count = engine.seeks.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('tv-replay-seek-overlay')), findsOneWidget);
    expect(engine.seeks.length, count, reason: 'A held remote previews without decoding on every repeat');
    await captureQaFrame(tester, 'issue338-held-preview');
    for (var i = 0; i < 7; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(engine.seeks.length, count);
    final target = tester.widget<Text>(find.byKey(const ValueKey('archive-preview-clock'))).data;
    expect(target, '3:00', reason: 'Four 10s steps and four 20s steps from the 1:00 anchor');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(engine.seeks.length, count + 1);
    expect(engine.seeks.last, const Duration(minutes: 3));
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsNothing);
    final committed = engine.seeks.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'pure_live/predictive_back',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('backInvoked')),
      (_) {},
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await settle(tester);
    expect(engine.seeks.length, committed, reason: 'Back cancels preview without a delayed or release seek');
    expect(tester.getRect(find.byType(LiveVideoView)).size, const Size(960, 540));
    expect(controller.isArchive, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('switching parts cancels an active TV scrub before the fallback timer can commit', (tester) async {
    final engine = await page(tester, remote: true, webOrigin: true);
    tester.view.physicalSize = const Size(960, 540);
    await settle(tester);
    final controller = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage)).controller!;
    final next = controller.archive!.segments.last.id;
    final initialSeeks = engine.seeks.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    try {
      await tester.pump();
      expect(find.byKey(const ValueKey('tv-replay-seek-overlay')), findsOneWidget);
      unawaited(controller.openArchivePart(next));
      await tester.pump();
      expect(find.byKey(const ValueKey('tv-replay-seek-overlay')), findsNothing);
      await settle(tester);
      expect(controller.archive!.video!.id, next);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    }
    await settle(tester);
    expect(engine.seeks.length, initialSeeks);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('issue338 OK enters existing bottom controls and arrows navigate without seeking', (tester) async {
    final strategy = FocusManager.instance.highlightStrategy;
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
    addTearDown(() => FocusManager.instance.highlightStrategy = strategy);
    final engine = await page(tester, remote: true, webOrigin: true);
    tester.view.physicalSize = const Size(960, 540);
    await settle(tester);
    final controller = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage)).controller!;
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(controller.session.state.status, PlaybackStatus.paused);
    final focused = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvButton>();
    expect(focused?.key, const ValueKey('tv-replay-play'));
    await captureQaFrame(tester, 'issue338-bottom-control-focus');
    final count = engine.seeks.length;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(engine.seeks.length, count);
    final next = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvButton>();
    expect(next?.key, isNot(const ValueKey('tv-replay-play')));
    expect(next, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv room keys');
    expect(tester.getRect(find.byType(LiveVideoView)).size, const Size(960, 540));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'pure_live/predictive_back',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('backInvoked')),
      (_) {},
    );
    await settle(tester);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv room keys');
    expect(tester.getRect(find.byType(LiveVideoView)).size, const Size(960, 540));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('issue338 remote controls reach quality and rate dialogs on TV shell', (tester) async {
    final engine = await page(tester, remote: true, webOrigin: true);
    tester.view.physicalSize = const Size(960, 540);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    final seeks = engine.seeks.length;
    for (var i = 0; i < 10 && !_focusWithin('tv-replay-quality'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(
      _focusWithin('tv-replay-quality'),
      isTrue,
      reason: 'Remote must reach the real rendition picker; focus=${FocusManager.instance.primaryFocus?.debugLabel}',
    );
    expect(engine.seeks.length, seeks);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(TvDialog), findsOneWidget);
    await captureQaFrame(tester, 'issue338-remote-quality-menu');
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'pure_live/predictive_back',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('backInvoked')),
      (_) {},
    );
    await settle(tester);
    expect(find.byType(TvDialog), findsNothing);
    expect(_focusWithin('tv-replay-quality'), isTrue);
    for (var i = 0; i < 10 && !_focusWithin('tv-replay-rate'); i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
    }
    expect(_focusWithin('tv-replay-rate'), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(find.byType(TvDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(TvDialog), findsNothing);
    expect(tester.getRect(find.byType(LiveVideoView)).size, const Size(960, 540));
    expect(engine.seeks.length, seeks);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  for (final back in ['escape', 'remote', 'native']) {
    testWidgets('issue338 $back Back closes episodes before fullscreen above a webpage origin', (tester) async {
      await page(tester, remote: true, webOrigin: true);
      tester.view.physicalSize = const Size(960, 540);
      await settle(tester);
      final controller = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage)).controller!;
      final session = controller.session;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester);
      expect(find.byKey(const ValueKey('tv-replay-episodes-panel')), findsOneWidget);
      if (back == 'native') await captureQaFrame(tester, 'issue338-episodes-before-native-back');
      if (back == 'native') {
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'pure_live/predictive_back',
          const StandardMethodCodec().encodeMethodCall(const MethodCall('backInvoked')),
          (_) {},
        );
      } else if (back == 'remote') {
        // A known physical carrier tests Flutter's logical GoBack handler;
        // Android's real native Back channel is exercised separately.
        await tester.sendKeyEvent(LogicalKeyboardKey.goBack, physicalKey: PhysicalKeyboardKey.escape);
      } else {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      }
      await settle(tester);
      expect(find.byKey(const ValueKey('tv-replay-episodes-panel')), findsNothing);
      expect(controller.isArchive, isTrue);
      expect(controller.session, same(session));
      expect(tester.getRect(find.byType(LiveVideoView)).size, const Size(960, 540));
      expect(find.text('Generated webpage'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      await tester.pump(const Duration(seconds: 4));
    });
  }

  testWidgets('issue311 actual room picture seeks through the shared player gesture stack', (tester) async {
    final engine = await page(tester, returnReplay: true);
    final controller = tester.widget<ChatList>(find.byType(ChatList).first).controller;
    final session = controller.session;
    await openCatalogEntry(tester);
    await tester.tap(find.text('回放目录测试页'));
    await settle(tester);
    expect(controller.isArchive, isTrue);
    tester.view.physicalSize = const Size(852, 393);
    await settle(tester);
    final opens = engine.opens.length;
    final seeks = engine.seeks.length;
    final picture = tester.getRect(find.byType(RoomPlayer));
    final start = Offset(picture.left + picture.width * .35, picture.top + picture.height * .4);
    final drag = await tester.startGesture(start);
    await drag.moveBy(Offset(picture.width * .15, 2));
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
    expect(engine.seeks.length, seeks);
    await drag.up();
    await tester.pump();
    expect(engine.seeks.length, seeks + 1);
    expect(controller.session, same(session));
    expect(engine.opens.length, opens);
    final cancel = await tester.startGesture(start);
    await cancel.moveBy(Offset(-picture.width * .1, 2));
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
    await cancel.cancel();
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsNothing);
    expect(engine.seeks.length, seeks + 1);
    expect(controller.session, same(session));
    expect(engine.opens.length, opens);
    // A genuine two-touch zoom must cancel rather than commit replay scrubbing.
    engine.emit(const EngineVideoSize(1280, 720));
    await settle(tester);
    final center = tester.getCenter(find.byType(RoomPlayer));
    final one = await tester.startGesture(center - const Offset(35, 0), pointer: 71);
    final two = await tester.startGesture(center + const Offset(35, 0), pointer: 72);
    try {
      await one.moveBy(const Offset(-35, 0));
      await two.moveBy(const Offset(35, 0));
      await tester.pump();
    } finally {
      await one.up();
      await two.up();
    }
    await settle(tester);
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsNothing);
    expect(engine.seeks.length, seeks + 1, reason: 'pinch cannot finish an old or new one-finger seek');
    expect(controller.session, same(session));
    expect(engine.opens.length, opens);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('issue242: TV replay remote seeks, pauses and selects a segment on the same player', (tester) async {
    final engine = await page(tester, returnReplay: true, remote: true);
    final controller = tester.widget<ChatList>(find.byType(ChatList).first).controller;
    final session = controller.session;
    await openCatalogEntry(tester);
    await tester.tap(find.text('回放目录测试页'));
    await settle(tester);
    final archive = controller.archive!;
    final picture = tester.getRect(find.byType(RoomPlayer));
    expect(picture.width, closeTo(tester.view.physicalSize.width, 1), reason: 'issue284 TV replay enters fullscreen');
    expect(picture.height, closeTo(tester.view.physicalSize.height, 1));
    await controller.seekArchive(const Duration(seconds: 60));
    tester.view.physicalSize = const Size(960, 540);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(engine.seeks.last, const Duration(seconds: 70));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await settle(tester);
    expect(engine.seeks.last, const Duration(seconds: 60));
    final volume = session.state.volume;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);
    expect(find.byKey(const ValueKey('archive-catalog-panel')), findsOneWidget);
    expect(session.state.volume, volume);
    final last = archive.segments.last.id;
    final part = find.byKey(ValueKey('archive-part-$last'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(archive.video!.id, last);
    expect(find.byKey(const ValueKey('archive-catalog-panel')), findsNothing);
    expect(controller.session, same(session));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    expect(session.state.status, PlaybackStatus.paused);
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await settle(tester);
    expect(find.byKey(const ValueKey('archive-catalog-panel')), findsOneWidget);
    expect(tester.widget<ListTile>(part).selected, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byKey(const ValueKey('archive-catalog-panel')), findsNothing);
    expect(controller.isArchive, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('catalog selection enters replay in place and returns to live on the original session', (tester) async {
    final engine = await page(tester, returnReplay: true);
    final controller = tester.widget<ChatList>(find.byType(ChatList).first).controller;
    final session = controller.session;
    await openCatalogEntry(tester);
    await tester.tap(find.text('回放目录测试页'));
    await settle(tester);
    expect(controller.isArchive, isTrue);
    expect(controller.session, same(session));
    expect(engine.opens, hasLength(2));
    expect(engine.opens.last.onDemand, isTrue);
    await tester.ensureVisible(find.byKey(const ValueKey('archive-return-live')));
    await tester.tap(find.byKey(const ValueKey('archive-return-live')));
    await settle(tester);
    expect(controller.isArchive, isFalse);
    expect(controller.session, same(session));
    expect(engine.opens.last.onDemand, isFalse);
    expect(engine.rates.last, 1);
    expect(find.byKey(const ValueKey('room-replay-entry')), findsOneWidget);
    expect(find.byKey(const ValueKey('archive-rate')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets(
    'title entry pauses live while browsing and restores the original playback intent without reopening media',
    (tester) async {
      final engine = await page(tester);
      final controller = tester.widget<ChatList>(find.byType(ChatList).first).controller;
      expect(controller.session.state.status, PlaybackStatus.playing);
      await openCatalogEntry(tester);
      expect(find.text('回放目录测试页'), findsOneWidget);
      expect(controller.session.state.status, PlaybackStatus.paused);
      await tester.tap(find.text('回放目录测试页'));
      await settle(tester);
      expect(controller.session.state.status, PlaybackStatus.playing);
      expect(engine.opens, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      debugDefaultTargetPlatformOverride = null;
    },
  );
  testWidgets('a fullscreen menu may unmount while pause is pending; the stable navigator still opens the archive', (
    tester,
  ) async {
    final engine = await page(tester, landscape: true);
    await tester.tap(find.byKey(const ValueKey('live-play-fullscreen')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('live-play-menu')));
    await tester.pumpAndSettle();
    final pause = Completer<void>();
    engine.onPause = () => pause.future;
    await tester.tap(find.byKey(const ValueKey('room-menu-replayArchive')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-menu-panel')), findsNothing);
    expect(find.text('回放目录测试页'), findsNothing);
    pause.complete();
    await settle(tester);
    expect(find.text('回放目录测试页'), findsOneWidget);
    engine.onPause = null;
    await tester.tap(find.text('回放目录测试页'));
    await settle(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('issue338 Douyu ArchivePlayerPage TV remote scrubs, focuses single-part episodes and rate panel', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    await tester.runAsync(loadStrings);
    await prepareQaFonts(tester);
    await tester.runAsync(() => services.store.settings.set(Settings.uiMode, 'tv'));

    final engine = FakeEngine();
    final baseDouyu = FakeVodSource(testSigner());
    const douyuPrimary = DouyuVodVideo(
      id: 'Replay0000000001',
      title: '第一场录像',
      authorId: 'Author0001',
      authorName: '测试主播',
      duration: Duration(hours: 2),
    );
    const douyuSecondary = DouyuVodVideo(
      id: 'Replay0000000002',
      title: '第二场录像',
      authorId: 'Author0001',
      authorName: '测试主播',
      duration: Duration(hours: 1),
    );
    final douyu = _SinglePartDouyuSource(baseDouyu, douyuPrimary, douyuSecondary);
    final recordings = [
      ArchiveRecording(
        douyuPrimary,
        title: douyuPrimary.title,
        cover: '',
        date: douyuPrimary.publishedAt,
        duration: douyuPrimary.duration,
      ),
      ArchiveRecording(
        douyuSecondary,
        title: douyuSecondary.title,
        cover: '',
        date: douyuSecondary.publishedAt,
        duration: douyuSecondary.duration,
      ),
    ];
    final previousToast = AppNavigator.toast;
    AppNavigator.toast = (_) {};
    addTearDown(() => AppNavigator.toast = previousToast);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          douyuVodProvider.overrideWithValue(douyu),
          sitesProvider.overrideWithValue(
            SiteRegistry({SiteIds.douyu: () => FakeSite(liveRoom(platform: SiteIds.douyu))}),
          ),
          danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.douyu: FakeDanmaku.new})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(engine)),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
            child: child!,
          ),
          home: ArchivePlayerPage(videoId: douyuPrimary.id, recordings: recordings),
        ),
      ),
    );
    await settle(tester);

    final controller = tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage)).controller!;
    expect(controller.isArchive, isTrue);
    final archive = controller.archive!;
    expect(archive.duration, douyuPrimary.duration);

    // High-speed seek clamps to video.duration even when engine reports zero duration.
    expect(await archive.setRate(2), isTrue);
    await controller.seekArchive(const Duration(hours: 9));
    await settle(tester);
    expect(engine.seeks.last, douyuPrimary.duration);

    await controller.seekArchive(const Duration(seconds: 60));
    await settle(tester);
    final seeksBefore = engine.seeks.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
    }
    expect(engine.seeks.length, seeksBefore);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    await settle(tester);
    expect(engine.seeks.length, seeksBefore + 1);
    expect(engine.seeks.last, greaterThan(const Duration(seconds: 100)));

    // Opening episodes panel on a single-part Douyu recording focuses a row and Back closes panel first.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await settle(tester);
    expect(find.byKey(const ValueKey('tv-replay-episodes-panel')), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvOptionRow>(), isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byKey(const ValueKey('tv-replay-episodes-panel')), findsNothing);
    expect(tester.getRect(find.byType(LiveVideoView)).size, const Size(960, 540));

    // Opening rate dialog from TV controls exposes speed choices and Escape dismisses it.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await settle(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('tv-replay-rate')));
    await tester.tap(find.byKey(const ValueKey('tv-replay-rate')));
    await settle(tester);
    expect(find.byType(TvDialog), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(TvDialog), findsNothing);

    // A held direction from the first recording must never seek the next one.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    final count = engine.seeks.length;
    final opens = engine.opens.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
    try {
      await tester.pump();
      expect(find.byKey(const ValueKey('tv-replay-seek-overlay')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await settle(tester);
      await tester.tap(find.byKey(ValueKey('tv-replay-recording-${douyuSecondary.id}')));
      await settle(tester);
    } finally {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
    }
    await settle(tester);
    expect(controller.archiveSelection!.recording.id, douyuSecondary.id);
    expect(controller.archive!.video!.id, douyuSecondary.id);
    expect(controller.archivePosition, Duration.zero);
    expect(engine.opens, hasLength(opens + 1));
    expect(engine.seeks, hasLength(count));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'tv room keys');

    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
    await tester.pump(const Duration(seconds: 4));
  });
}

final class _SinglePartDouyuSource implements DouyuVodSource {
  new(this._base, this._first, this._second);

  final FakeVodSource _base;
  final DouyuVodVideo _first;
  final DouyuVodVideo _second;

  @override
  Future<DouyuVodPage> home({CancelToken? cancel}) => _base.home(cancel: cancel);

  @override
  Future<DouyuVodPage> search(
    String keyword, {
    bool replay = true,
    int page = 1,
    int limit = 20,
    CancelToken? cancel,
  }) => _base.search(keyword, replay: replay, page: page, limit: limit, cancel: cancel);

  @override
  Future<DouyuVodPage> author(String id, {bool replay = true, int page = 1, int limit = 10, CancelToken? cancel}) =>
      _base.author(id, replay: replay, page: page, limit: limit, cancel: cancel);

  @override
  Future<DouyuVodDetail> detail(String id, {CancelToken? cancel}) async =>
      DouyuVodDetail(video: id == _first.id ? _first : _second, signer: _base.signer);

  @override
  Future<List<DouyuVodVideo>> replaySegments(DouyuVodVideo video, {CancelToken? cancel}) async => [video];

  @override
  Future<List<DouyuVodQuality>> qualities(DouyuVodDetail detail, {CancelToken? cancel}) =>
      _base.qualities(detail, cancel: cancel);

  @override
  Future<DouyuVodDanmakuChunk> danmaku(String id, Duration start, {CancelToken? cancel}) =>
      _base.danmaku(id, start, cancel: cancel);
}
