import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/predictive_back.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/archive/archive_player_page.dart';
import 'package:pure_live/shared/rooms/archive/huya_archive_controller.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/room/tv_room_picture.dart';

import '../features/live_play/live_play_support.dart';
import '../features/replay/replay_test_support.dart' as replay;
import '../support.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(pumpEventQueue);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

TvLivePlayPageState _state(WidgetTester tester) => tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage));

// Drive both real store work and fake-zone continuations without firing the scrub deadline.
Future<void> _pumpUntil(WidgetTester tester, bool Function() ready) async {
  for (var i = 0; i < 16 && !ready(); i++) {
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
  }
  expect(ready(), isTrue);
}

Future<void> _positions(WidgetTester tester, FakeEngine engine, List<int> samples) async {
  for (final seconds in samples) {
    engine.emit(EnginePosition(Duration(seconds: seconds)));
    await tester.pump();
  }
}

Future<void> _holdRight(WidgetTester tester, Future<void> Function() whileHeld) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
  try {
    await tester.pump();
    expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
    await whileHeld();
  } finally {
    await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
  }
}

Future<void> _openTools(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
  await _settle(tester);
  expect(find.byKey(const ValueKey('tv-room-settings')), findsOneWidget);
  expect(find.text(i18n('record')), findsNothing);
  await tester.tap(find.text(i18n('live_play_room_tools')));
  await _settle(tester);
}

Future<void> _selectSecondPart(WidgetTester tester) async {
  final controller = _state(tester).controller!;
  await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
  await _settle(tester);
  await tester.tap(find.byKey(const ValueKey('tv-replay-part-BV1234567890:200')));
  await _pumpUntil(tester, () => !controller.archiveChanging && controller.archive?.video?.id == 'BV1234567890:200');
}

Future<({AppServices services, List<FakeEngine> engines, replay.FakeBiliReplay biliReplay, GoRouter router})>
_pumpArchiveRoute(
  WidgetTester tester, {
  String uiMode = 'tv',
  bool television = false,
  bool tvNativeSurfaceView = false,
  bool persistProgress = true,
  bool muted = false,
  LiveRoom? room,
  ValueChanged<Future<void>>? onRetire,
  void Function(String id, int? part, Duration position)? onProgress,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  const backChannel = MethodChannel('pure_live/predictive_back');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(backChannel, (_) async => null);
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(backChannel, null));
  tester.view
    ..physicalSize = uiMode == 'tv' ? const Size(1280, 720) : const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(testServices))!;
  final strings = (await tester.runAsync(loadStrings))!;
  await tester.runAsync(() async {
    await services.store.settings.set(Settings.uiMode, uiMode);
    await services.store.settings.set(Settings.tvNativeSurfaceView, tvNativeSurfaceView);
    await services.store.settings.set(Settings.globalVolumeMute, muted);
  });
  final engines = <FakeEngine>[];
  final biliReplay = replay.FakeBiliReplay();
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            key: const ValueKey('open-archive'),
            onPressed: () => context.push('/archive'),
            child: const Text('Open Archive'),
          ),
        ),
      ),
      GoRoute(
        path: '/archive',
        builder: (_, _) => ArchivePlayerPage(
          videoId: replay.archive.bvid,
          bilibiliVideo: replay.archive,
          room: room,
          onRetire: onRetire,
          onProgress: onProgress,
        ),
      ),
    ],
  );
  final previousToast = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() async {
    AppNavigator.toast = previousToast;
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    await tester.pump(const Duration(seconds: 4));
    router.dispose();
    await tester.runAsync(services.close);
  });

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        televisionDeviceProvider.overrideWithValue(television),
        bilibiliReplayProvider.overrideWithValue(biliReplay),
        if (!persistProgress)
          bilibiliReplayProgressProvider.overrideWithValue(
            HuyaArchiveProgress(read: () async => null, write: (_) async {}),
          ),
        sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => FakeSite(room ?? liveRoom())})),
        danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
        playbackSessionFactoryProvider.overrideWithValue(({config}) {
          final engine = FakeEngine();
          engines.add(engine);
          return fakeSession(engine);
        }),
      ],
      child: LiveUiScope(
        config: LiveUiConfig(strings: strings.ui),
        child: MaterialApp.router(
          theme: const LiveTheme().dark,
          routerConfig: router,
          builder: uiMode == 'tv'
              ? (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
                  child: child!,
                )
              : null,
        ),
      ),
    ),
  );
  await _settle(tester);
  await tester.tap(find.byKey(const ValueKey('open-archive')));
  await _settle(tester);
  if (uiMode == 'tv') await _pumpUntil(tester, () => !_state(tester).controller!.archiveChanging);
  return (services: services, engines: engines, biliReplay: biliReplay, router: router);
}

void main() {
  setUp(RoomBackChannel.instance.reset);
  tearDown(RoomBackChannel.instance.reset);

  testWidgets(
    'ArchivePlayerPage routes to TvLivePlayPage on TV with transparent SurfaceView, onRetire and onProgress',
    (tester) async {
      Future<void>? retiredFuture;
      (String, int?, Duration)? reported;
      final env = await _pumpArchiveRoute(
        tester,
        onRetire: (future) => retiredFuture = future,
        onProgress: (id, part, position) => reported = (id, part, position),
      );

      expect(find.byType(TvLivePlayPage), findsOneWidget);
      expect(find.byType(LivePlayPage), findsNothing);
      expect(env.engines.single.opens.single.onDemand, isTrue);
      expect(retiredFuture, isNotNull);
      expect(RoomBackChannel.instance.held, isTrue);

      final engine = env.engines.single;
      await _positions(tester, engine, [90, 2, 7]);

      AndroidSurfaceViewOverlay.acquire();
      addTearDown(AndroidSurfaceViewOverlay.release);
      await tester.pump();
      final scaffold = tester.widget<Scaffold>(
        find.descendant(of: find.byType(TvLivePlayPage), matching: find.byType(Scaffold)),
      );
      expect(scaffold.backgroundColor, OnVideoColors.clear);

      final release = Completer<void>();
      addTearDown(() {
        if (!release.isCompleted) release.complete();
      });
      engine.onDispose = () => release.future;
      var retired = false;
      unawaited(retiredFuture!.then<void>((_) => retired = true));
      env.router.pop();
      await _settle(tester);
      await _pumpUntil(tester, () => engine.disposed);
      expect(retired, isFalse);
      expect(RoomBackChannel.instance.held, isFalse);
      release.complete();
      await _pumpUntil(tester, () => retired);
      expect(reported, (replay.archive.bvid, 1, const Duration(seconds: 95)));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('ArchivePlayerPage keeps LivePlayPage in phone mode', (tester) async {
    await _pumpArchiveRoute(tester, uiMode: 'phone');
    expect(find.byType(LivePlayPage), findsOneWidget);
    expect(find.byType(TvLivePlayPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('decoder, mirror and embedded playback each reopen the selected part once', (tester) async {
    final env = await _pumpArchiveRoute(tester, television: true, tvNativeSurfaceView: true, room: liveRoom());
    final state = _state(tester);
    expect(env.engines.single.opens.single.onDemand, isTrue);
    expect(env.biliReplay.requests, 1);
    await _selectSecondPart(tester);
    await _positions(tester, env.engines.last, [72, 2, 5]);
    expect(state.controller!.archivePosition, const Duration(seconds: 75));
    expect(await state.controller!.archive!.setRate(2), isTrue);
    await state.controller!.session.pause();
    final requests = env.biliReplay.requests;

    Future<void> checkReopen(int count) async {
      await _pumpUntil(tester, () => env.engines.length == count + 1 && state.controller!.archive?.rate == 2);
      expect(env.engines.last.opens.single.start, const Duration(seconds: 75));
      expect(env.engines.last.openVolumes.single, 0);
      expect(state.controller!.session.state.status, PlaybackStatus.paused);
      expect(state.controller!.archive!.video!.id, 'BV1234567890:200');
      expect(env.biliReplay.requests, requests + count);
      await _positions(tester, env.engines.last, [75]);
    }

    state.toggleTemporarySoftwareDecode();
    await checkReopen(1);
    expect(state.temporarySoftwareDecode, isTrue);
    state.toggleTemporarySoftwareDecode();
    await checkReopen(2);
    expect(state.sessionConfig!.useAndroidSurfaceView, isTrue);
    await tester.runAsync(() => env.services.store.settings.set(Settings.videoMirror, true));
    await checkReopen(3);
    expect(state.sessionConfig!.useAndroidSurfaceView, isFalse);
    await tester.runAsync(() => env.services.store.settings.set(Settings.standaloneMpvWindow, true));
    tester.widget<TvRoomPicture>(find.byType(TvRoomPicture)).onSwitchEmbedded();
    await checkReopen(4);
    expect(env.services.store.settings.get(Settings.standaloneMpvWindow), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two immediate decoder changes keep part two and its position without saved progress', (tester) async {
    final env = await _pumpArchiveRoute(tester, persistProgress: false, muted: true);
    expect(env.engines.single.openVolumes.single, 0);
    final state = _state(tester);
    await _selectSecondPart(tester);
    await _positions(tester, env.engines.single, [87]);
    final requests = env.biliReplay.requests;
    state
      ..toggleTemporarySoftwareDecode()
      ..toggleTemporarySoftwareDecode();
    await _pumpUntil(tester, () => !state.controller!.archiveChanging && env.engines.last.opens.isNotEmpty);
    expect(state.controller!.archive!.video!.id, 'BV1234567890:200');
    expect(env.engines.last.opens.single.start, const Duration(seconds: 87));
    expect(env.engines.last.openVolumes.single, 0);
    expect(env.biliReplay.requests, requests + 1);
  });

  testWidgets('refresh after a PTS reset reopens at the protected position exactly once', (tester) async {
    final env = await _pumpArchiveRoute(tester);
    final engine = env.engines.single;
    final controller = _state(tester).controller!;
    await _positions(tester, engine, [120, 2, 5]);
    expect(controller.archivePosition, const Duration(seconds: 123));
    await _openTools(tester);
    await tester.tap(find.byKey(const ValueKey('tv-room-tools-refresh')));
    await _pumpUntil(tester, () => !controller.archiveChanging && engine.opens.length >= 2);
    expect(engine.opens, hasLength(2));
    expect(engine.opens.last.start, const Duration(seconds: 123));
    expect(controller.archivePosition, const Duration(seconds: 123));
  });

  testWidgets('±10s buttons and hold-scrub stay anchored to HLS PTS-reset protected archivePosition', (tester) async {
    final env = await _pumpArchiveRoute(tester);
    final engine = env.engines.single;
    final controller = _state(tester).controller!;

    // Continuous playback reaches 120s, then raw HLS PTS resets backward to 2s -> 5s.
    await _positions(tester, engine, [120, 2, 5]);
    expect(controller.archivePosition, const Duration(seconds: 123));

    // +10s button seeks relative to protected 123s (133s), never raw 5s (15s).
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await _settle(tester);
    expect(tester.widget<Text>(find.byKey(const ValueKey('tv-replay-clock'))).data, '2:03');
    await tester.tap(find.byKey(const ValueKey('tv-replay-forward')));
    await _settle(tester);
    expect(engine.seeks.last, const Duration(seconds: 133));

    // Acknowledge 133s, close controls, trigger a second PTS reset (1s -> 3s => protected 135s), then scrub.
    await _positions(tester, engine, [133]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _settle(tester);
    await _positions(tester, engine, [1, 3]);
    expect(controller.archivePosition, const Duration(seconds: 135));

    await _holdRight(tester, () async {});
    await _settle(tester);
    expect(engine.seeks.last, const Duration(seconds: 145));
    expect(tester.takeException(), isNull);
  });

  testWidgets('unmounting mid-scrub cancels the timer and preserves the parent Back handler', (tester) async {
    const backChannel = MethodChannel('pure_live/predictive_back');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(backChannel, (_) async => null);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(backChannel, null));
    final parent = Object();
    await RoomBackChannel.instance.hold(parent, () async {});
    final env = await _pumpArchiveRoute(tester);
    final engine = env.engines.single;
    await _positions(tester, engine, [60]);
    final seeksBefore = engine.seeks.length;
    await _holdRight(tester, () => tester.pumpWidget(const SizedBox.shrink()));
    await tester.pump(const Duration(seconds: 3));
    expect(engine.seeks.length, seeksBefore);
    expect(RoomBackChannel.instance.held, isTrue);
    await RoomBackChannel.instance.release(parent);
    expect(RoomBackChannel.instance.held, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving archive during a scrub cancels the preview and never reports live progress', (tester) async {
    final reports = <Duration>[];
    final env = await _pumpArchiveRoute(tester, room: liveRoom(), onProgress: (_, _, at) => reports.add(at));
    final engine = env.engines.single;
    final controller = _state(tester).controller!;
    await _positions(tester, engine, [60]);
    final seeksBefore = engine.seeks.length;
    await _holdRight(tester, () async {
      unawaited(controller.leaveArchive());
      await tester.pump();
      expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsNothing);
      await _pumpUntil(tester, () => !controller.isArchive && !engine.opens.last.onDemand);
    });
    await tester.pump(const Duration(seconds: 3));
    expect(engine.seeks.length, seeksBefore);
    env.router.pop();
    await _settle(tester);
    await _pumpUntil(tester, () => controller.isDisposed);
    expect(reports, const [Duration(seconds: 60)]);
  });

  testWidgets('archive settings hide record tab and return to live on the same playback session', (tester) async {
    final env = await _pumpArchiveRoute(tester, room: liveRoom());
    final engine = env.engines.single;
    final controller = _state(tester).controller!;
    final session = controller.session;

    expect(await controller.archive!.setRate(2), isTrue);
    await _openTools(tester);
    expect(find.byKey(const ValueKey('tv-room-tools-return-live')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('tv-room-tools-return-live')));
    await _pumpUntil(tester, () => !controller.isArchive && !engine.opens.last.onDemand);
    expect(controller.session, same(session));
    expect(engine.rates.last, 1);
    expect(engine.opens.last.onDemand, isFalse);
    expect(tester.takeException(), isNull);
  });
}
