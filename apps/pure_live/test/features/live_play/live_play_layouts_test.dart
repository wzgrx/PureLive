// The room's three arrangements of one control layer (docs/A-界面设计/A07-直播间界面/A07.2-竖屏流和竖屏全屏,
// U.2c, U.2d): landscape fullscreen, the wide room and portrait streams; the
// order, icons, places and states the confirmed designs fix.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/desktop/desktop_window.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/room_menu_button.dart';
import 'package:pure_live/features/live_play/buttons/stream_menu.dart';
import 'package:pure_live/features/live_play/layout/room_info_bar.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/features/live_play/logic/background_playback.dart';
import 'package:pure_live/features/live_play/logic/room_layout.dart';
import 'package:pure_live/features/live_play/logic/room_orientation.dart';
import 'package:pure_live/features/live_play/player/bar_parts.dart';
import 'package:pure_live/features/live_play/player/player_controls.dart';
import 'package:pure_live/features/live_play/player/player_view.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/portrait_chat_overlay.dart';
import 'package:pure_live/shared/danmaku/styled_danmaku_overlay.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import 'live_play_support.dart';
import 'no_images.dart';

final class _Room {
  new(this.services, this.engine, this.danmaku, this.orientations);

  final AppServices services;
  final FakeEngine engine;
  final FakeDanmaku danmaku;

  /// Orientations the page asked the system for, in order.
  final List<Object?> orientations;
}

Future<_Room> _pump(
  WidgetTester tester, {
  double width = 393,
  double height = 852,
  TargetPlatform platform = TargetPlatform.android,
  bool portrait = false,
  bool autoRotate = false,
  Map<Setting<Object>, Object> settings = const {},
  LiveRoom? detail,
  BaseCacheManager? images,
}) async {
  // Reset by [_close]: the test must end with it unset.
  debugDefaultTargetPlatformOverride = platform;
  tester.view
    ..physicalSize = Size(width, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await prepareQaFonts(tester);
  RoomOrientationChoice.clearSession();
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(loadStrings);
  for (final MapEntry(:key, :value) in settings.entries) {
    await tester.runAsync(() => services.store.settings.set(key, value));
  }
  final orientations = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemChrome.setPreferredOrientations') orientations.add(call.arguments);
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
  const systemAccess = MethodChannel('pure_live/system_access');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(systemAccess, (call) async {
    if (call.method == 'sensorLandscape') orientations.add(call.method);
    return call.method != 'autoRotate' || autoRotate;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(systemAccess, null));
  final engine = FakeEngine();
  final danmaku = FakeDanmaku();
  final previous = AppNavigator.toast;
  AppNavigator.toast = (_) {};
  addTearDown(() => AppNavigator.toast = previous);
  final site = FakeSite(detail ?? liveRoom(startedAt: DateTime.now().subtract(const Duration(minutes: 30))));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
        danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: () => danmaku})),
        playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(engine)),
      ],
      child: MaterialApp(
        theme: const LiveTheme().light,
        // With [images], pictures ask that cache (and get none).
        builder: images == null
            ? null
            : (context, child) => LiveUiScope(
                config: LiveUiConfig(imageCacheManager: images),
                child: child!,
              ),
        home: LivePlayPage(
          route: RouteArgs(
            RoutePath.kLivePlay,
            arguments: LiveRoom(platform: SiteIds.bilibili, roomId: '6', nick: '主播'),
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
  if (portrait) {
    engine.emit(const EngineVideoSize(720, 1280));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return _Room(services, engine, danmaku, orientations);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

Future<void> _close(WidgetTester tester, _Room room) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pump(const Duration(seconds: 5));
  await tester.runAsync(room.services.close);
  debugDefaultTargetPlatformOverride = null;
}

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Shows the controls again (they hide after 4 s of quiet).
Future<void> _wake(WidgetTester tester) async {
  final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await gesture.addPointer(location: tester.getCenter(find.byType(RoomPlayer)));
  await gesture.moveBy(const Offset(4, 4));
  await tester.pump(const Duration(seconds: 1));
  await gesture.removePointer();
}

/// The keys of [keys] found under [scope], left to right.
List<String> _order(WidgetTester tester, Finder scope, List<String> keys) => [
  for (final key in keys)
    if (find.descendant(of: scope, matching: find.byKey(ValueKey(key))).evaluate().isNotEmpty) key,
]..sort((a, b) => tester.getCenter(find.byKey(ValueKey(a))).dx.compareTo(tester.getCenter(find.byKey(ValueKey(b))).dx));

Finder _key(String key) => find.byKey(ValueKey(key));

Finder _in(String key, Finder finder) => find.descendant(of: _key(key), matching: finder);

const _topKeys = [
  'live-play-back',
  'live-play-battery',
  'live-play-video-title',
  'live-play-switch-room',
  'live-play-audio-only',
  'live-play-cast',
  'live-play-pip',
  'live-play-record',
  'live-play-menu',
];

const _bottomKeys = [
  'live-play-pause',
  'live-play-refresh',
  'live-play-video-follow',
  'live-play-danmaku-toggle',
  'live-play-danmaku-settings',
  'local-composer-video',
  'local-composer-star',
  'live-play-quality',
  'live-play-line',
  'live-play-orientation',
  'live-play-portrait-mode',
  'live-play-video-fit',
  'live-play-volume',
  'live-play-chat-column',
  'live-play-window-fullscreen',
  'live-play-fullscreen',
];

void main() {
  testWidgets('issue 193: upward chat is opt-in portrait fullscreen and never reopens playback or chat', (
    tester,
  ) async {
    final room = await _pump(tester, portrait: true, settings: {Settings.portraitFullscreenDanmakuLayout: 'stacked'});
    expect(find.byType(PortraitChatOverlay), findsNothing);
    await _tap(tester, 'live-play-fullscreen');
    expect(find.byType(PortraitChatOverlay), findsOneWidget);
    final controller = tester.widget<RoomPlayer>(find.byType(RoomPlayer)).controller;
    final chat = controller.danmaku as FakeDanmaku;
    for (var n = 0; n < 4; n++) {
      chat.chat('竖屏全屏上滚弹幕 $n', user: '观众$n', id: 'portrait:$n');
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('竖屏全屏上滚弹幕 3', findRichText: true), findsOneWidget);
    // Let the entry hint retire, then reveal controls for a clean UI review.
    await tester.pump(const Duration(seconds: 3));
    await tester.tapAt(tester.getCenter(find.byType(RoomPlayer)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await captureQaFrame(tester, 'issue193-portrait-fullscreen');
    await tester.runAsync(() => room.services.store.settings.set(Settings.portraitFullscreenDanmakuLayout, 'rolling'));
    for (var n = 0; n < 10 && find.byType(PortraitChatOverlay).evaluate().isNotEmpty; n++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byType(PortraitChatOverlay), findsNothing);
    expect(chat.connects, hasLength(1));
    expect(room.engine.opens, hasLength(1));
    await _tap(tester, 'live-play-fullscreen');
    await tester.runAsync(() => room.services.store.settings.set(Settings.portraitFullscreenDanmakuLayout, 'stacked'));
    for (var n = 0; n < 3; n++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(find.byType(PortraitChatOverlay), findsNothing);
    await _close(tester, room);
  });

  group('U.2c landscape fullscreen', () {
    testWidgets('phone: the bars in order with their icons; the lock at the right; the composer in the middle', (
      tester,
    ) async {
      final room = await _pump(tester, width: 852, height: 393);
      await _tap(tester, 'live-play-fullscreen');
      final top = _key('live-play-top-bar');
      // Sheet 22 / RM-019: cap phone landscape-FS top-right to <=4 high-freq
      // icons (Cast moves to RoomMenuPanel below 1024 px).
      expect(_order(tester, top, _topKeys), [
        'live-play-back',
        'live-play-video-title',
        'live-play-switch-room',
        'live-play-audio-only',
        'live-play-menu',
      ]);
      expect(_in('live-play-back', find.byIcon(AppIcons.back)), findsOneWidget);
      expect(_in('live-play-switch-room', find.byIcon(AppIcons.switchRoom)), findsOneWidget);
      // Change 5: no dark disc behind switch room.
      expect(tester.widget(_key('live-play-switch-room')), isA<VideoIconButton>());
      expect(_in('live-play-menu', find.byIcon(AppIcons.roomMenu)), findsOneWidget);
      expect(tester.widget<Text>(_key('live-play-clock')).data, matches(RegExp(r'^\d\d:\d\d$')));
      expect(
        _in('live-play-top-bar', _key('live-play-clock')),
        findsOneWidget,
        reason: 'compact fullscreen status shares the battery row',
      );

      final bottom = _key('live-play-bottom-bar');
      // Sheet 22 / RM-022: merged quality·line pill, Orientation & VideoFit
      // folded into RoomMenuPanel, ExitFS pinned right.
      expect(_order(tester, bottom, _bottomKeys), [
        'live-play-pause',
        'live-play-refresh',
        'live-play-video-follow',
        'live-play-danmaku-toggle',
        'live-play-danmaku-settings',
        'local-composer-video',
        'live-play-quality',
        'live-play-fullscreen',
      ]);
      expect(_in('live-play-fullscreen', find.byIcon(AppIcons.exitFullscreen)), findsOneWidget);
      // Change 6: follow is the unified FollowPill on video.
      expect(_in('live-play-video-follow', find.text('关注')), findsOneWidget);
      expect(tester.getSize(_in('live-play-video-follow', find.byType(DecoratedBox)).first).height, 32);
      // U.2k's composer in the middle, at most 360 wide.
      expect(tester.getSize(_key('local-composer-video')).width, lessThanOrEqualTo(420));
      // Change 7: 60 % black at the edges.
      final shade = tester.widget<DecoratedBox>(_key('live-play-bottom-shade'));
      expect(((shade.decoration as BoxDecoration).gradient! as LinearGradient).colors.first, OnVideoColors.scrim);
      // The lock at the right, in the middle (3.x `LockButton`).
      final lock = tester.getCenter(_key('live-play-lock'));
      expect(lock.dy, closeTo(393 / 2, 1));
      expect(lock.dx, greaterThan(852 - 80));
      expect(tester.getSize(_key('live-play-lock')).width, 50);
      final clockPosition = tester.getTopLeft(_key('live-play-clock'));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(
        _key('live-play-clock'),
        findsOneWidget,
        reason: 'hiding controls must not duplicate or remove the fullscreen clock',
      );
      expect(tester.getTopLeft(_key('live-play-clock')).dx, closeTo(clockPosition.dx, 1));
      expect(tester.getTopLeft(_key('live-play-clock')).dy, closeTo(clockPosition.dy, 1));
      await _close(tester, room);
    });

    testWidgets('narrow (<640): the composer folds into its icon and ExitFS stays pinned on-screen', (tester) async {
      final room = await _pump(tester, width: 600, height: 340);
      await _tap(tester, 'live-play-fullscreen');
      expect(_order(tester, _key('live-play-bottom-bar'), _bottomKeys), [
        'live-play-pause',
        'live-play-refresh',
        'live-play-video-follow',
        'live-play-danmaku-toggle',
        'live-play-danmaku-settings',
        'local-composer-star',
        'live-play-quality',
        'live-play-fullscreen',
      ]);
      // RM-022: ExitFS never scrolls off-screen below 640 px.
      expect(tester.getRect(_key('live-play-fullscreen')).right, lessThanOrEqualTo(600));
      // A08.13: the button opens the composer; the star is the style's.
      expect(_in('local-composer-star', find.byIcon(AppIcons.localCompose)), findsOneWidget);
      expect(_in('local-composer-star', find.byIcon(AppIcons.localStyle)), findsNothing);
      // The star opens the field above the bar (U.2k c14).
      await _tap(tester, 'local-composer-star');
      expect(_key('local-composer-row'), findsOneWidget);
      expect(tester.getRect(_key('local-composer-row')).bottom, lessThan(tester.getRect(_key('live-play-pause')).top));
      await _close(tester, room);
    });

    testWidgets('local interaction off: no composer, the buttons keep their places', (tester) async {
      final room = await _pump(tester, width: 852, height: 393, settings: {Settings.localInteractionEnabled: false});
      await _tap(tester, 'live-play-fullscreen');
      expect(_key('local-composer-video'), findsNothing);
      expect(_key('local-composer-star'), findsNothing);
      expect(_order(tester, _key('live-play-bottom-bar'), _bottomKeys), hasLength(7));
      await _close(tester, room);
    });

    testWidgets('lock: bars stop, left:16 locked status + unlock auto-fade; unlock brings bars back', (tester) async {
      final room = await _pump(tester, width: 852, height: 393);
      await _tap(tester, 'live-play-fullscreen');
      await _tap(tester, 'live-play-lock');
      expect(_key('live-play-bottom-bar'), findsNothing);
      expect(_key('live-play-top-bar'), findsNothing);
      // RM-018: clean left:16 locked status appears alongside unlock and auto-fades.
      expect(_key('live-play-locked-status'), findsOneWidget);
      expect(tester.getRect(_key('live-play-locked-status')).left, closeTo(16, 1));
      expect(_in('live-play-unlock', find.byIcon(AppIcons.locked)), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      final statusOpacity = find.ancestor(of: _key('live-play-locked-status'), matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(statusOpacity).opacity, 0);
      await _wake(tester);
      await _tap(tester, 'live-play-unlock');
      expect(_key('live-play-bottom-bar'), findsOneWidget);
      expect(_in('live-play-lock', find.byIcon(AppIcons.unlocked)), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('desktop fullscreen: the pointer hides with the controls and comes back on the next move', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
      await _tap(tester, 'live-play-fullscreen');
      Finder hiddenPointer() => find.descendant(
        of: find.byType(RoomPlayer),
        matching: find.byWidgetPredicate((w) => w is MouseRegion && w.cursor == SystemMouseCursors.none),
      );
      expect(hiddenPointer(), findsNothing, reason: 'the controls show, so the pointer does');
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(hiddenPointer(), findsOneWidget, reason: 'hidden controls leave the pointer hidden too');
      await _wake(tester);
      expect(hiddenPointer(), findsNothing, reason: 'a mouse move brings the controls and the pointer back');
      await _close(tester, room);
    });

    testWidgets("A18.2 c8: a Mac's full screen space and the room's full screen are one", (tester) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.macOS);
      addTearDown(() => DesktopWindow.fullScreen.value = false);
      await _tap(tester, 'live-play-fullscreen');
      expect(_key('live-play-desktop-split'), findsNothing);
      // Left with the green button or the system's Esc: the room leaves too.
      DesktopWindow.fullScreen.value = false;
      await tester.pump(const Duration(seconds: 1));
      expect(_key('live-play-desktop-split'), findsOneWidget);
      // The green button in the room: the picture fills the screen.
      DesktopWindow.fullScreen.value = true;
      await tester.pump(const Duration(seconds: 1));
      expect(_key('live-play-desktop-split'), findsNothing);
      DesktopWindow.fullScreen.value = false;
      await tester.pump(const Duration(seconds: 1));
      await _close(tester, room);
    });

    testWidgets('Windows: the clock, no orientation; the volume before leaving', (tester) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
      await _tap(tester, 'live-play-fullscreen');
      expect(_order(tester, _key('live-play-top-bar'), _topKeys), [
        'live-play-back',
        'live-play-video-title',
        'live-play-switch-room',
        'live-play-audio-only',
        'live-play-menu',
      ], reason: 'no desktop mini window in tests (U.2j shows it where there is one)');
      expect(_order(tester, _key('live-play-bottom-bar'), _bottomKeys), [
        'live-play-pause',
        'live-play-refresh',
        'live-play-video-follow',
        'live-play-danmaku-toggle',
        'live-play-danmaku-settings',
        'local-composer-video',
        'live-play-quality',
        'live-play-volume',
        'live-play-fullscreen',
      ]);
      // Esc leaves the fullscreen.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      expect(_key('live-play-desktop-split'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('the battery shows its level, nothing without a battery', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Row(
            children: [
              PlayerBattery(read: _seventySix),
              PlayerBattery(read: _none),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.text('76%'), findsOneWidget);
      expect(_key('live-play-battery'), findsOneWidget);
      // B09 c5 (audit B-18): at least 11 (it was 9).
      expect(tester.widget<Text>(find.text('76%')).style!.fontSize, greaterThanOrEqualTo(11));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('O05.3 leaving the landscape fullscreen turns the phone upright', () {
    const sideways = ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight'];
    const upright = ['DeviceOrientation.portraitUp'];

    Future<void> doubleTap(WidgetTester tester) async {
      final picture = tester.getRect(find.byType(LiveVideoView));
      final at = Offset(picture.left + 60, picture.center.dy);
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tapAt(at);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('auto-rotate off: the button and double tap, out by Back and double tap', (tester) async {
      final room = await _pump(tester);
      await _tap(tester, 'live-play-fullscreen');
      tester.view.physicalSize = const Size(852, 393);
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(room.orientations, [sideways, 'sensorLandscape', upright], reason: 'upright first');
      tester.view.physicalSize = const Size(393, 852);
      await tester.pump(const Duration(seconds: 4));
      expect(room.orientations.last, isEmpty, reason: 'then free again');

      room.orientations.clear();
      await doubleTap(tester);
      expect(find.byType(AppBar), findsNothing, reason: 'fullscreen');
      tester.view.physicalSize = const Size(852, 393);
      await tester.pump(const Duration(seconds: 1));
      await doubleTap(tester);
      expect(find.byType(AppBar), findsOneWidget, reason: 'back from the fullscreen');
      expect(room.orientations, [sideways, 'sensorLandscape', upright]);
      tester.view.physicalSize = const Size(393, 852);
      await tester.pump(const Duration(seconds: 4));
      expect(room.orientations, [sideways, 'sensorLandscape', upright, <Object?>[]]);
      await _close(tester, room);
    });

    testWidgets('auto-rotate on: let go at once, following the phone', (tester) async {
      final room = await _pump(tester, autoRotate: true);
      await _tap(tester, 'live-play-fullscreen');
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(room.orientations, [sideways, 'sensorLandscape', <Object?>[]]);
      await _close(tester, room);
    });

    testWidgets('issue #5: a tablet held sideways goes back sideways, never upright', (tester) async {
      final room = await _pump(tester, width: 1280, height: 800);
      await _tap(tester, 'live-play-fullscreen');
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(room.orientations, [sideways, 'sensorLandscape', sideways, 'sensorLandscape']);
      await tester.pump(const Duration(seconds: 4));
      expect(room.orientations.last, isEmpty, reason: 'then free');
      expect(room.orientations, isNot(contains(upright)));
      await _close(tester, room);
    });

    testWidgets('the room closed while in the fullscreen: upright, then free', (tester) async {
      final room = await _pump(tester);
      await _tap(tester, 'live-play-fullscreen');
      await _close(tester, room);
      expect(room.orientations, [sideways, 'sensorLandscape', upright, <Object?>[]]);
    });
  });

  testWidgets('Sheet 13 / RM-010: portrait room hosts unified quality·line pill on video bar (no RoomInfoBar)', (
    tester,
  ) async {
    final room = await _pump(tester);
    final bar = _key('live-play-bottom-bar');
    expect(find.byType(RoomInfoBar), findsNothing, reason: 'RM-010: redundant 48 px info bar retired');
    expect(find.descendant(of: bar, matching: _key('live-play-quality')), findsOneWidget);
    expect(find.descendant(of: bar, matching: _key('live-play-line')), findsNothing);
    expect(_key('live-play-quality'), findsOneWidget, reason: 'one merged host only');
    await _close(tester, room);
  });

  testWidgets('Sheet 13 narrow (320 px): merged pill degrades to quality-only without clipping play/refresh/FS', (
    tester,
  ) async {
    final room = await _pump(tester, width: 320, height: 700);
    final picker = _key('live-play-quality');
    expect(picker, findsOneWidget);
    // <350 px degrades to quality-only ('原画') so primary controls never clip.
    expect(_in('live-play-quality', find.text('原画')), findsOneWidget);
    await tester.ensureVisible(picker);
    await tester.pump();
    final pause = tester.getRect(_key('live-play-pause'));
    final refresh = tester.getRect(_key('live-play-refresh'));
    final fs = tester.getRect(_key('live-play-fullscreen'));
    expect(pause.left, greaterThanOrEqualTo(0));
    expect(refresh.left, greaterThanOrEqualTo(pause.right - 0.1));
    expect(fs.right, lessThanOrEqualTo(320));
    expect(_key('live-play-pause').hitTestable(), findsOneWidget);
    expect(_key('live-play-refresh').hitTestable(), findsOneWidget);
    expect(picker.hitTestable(), findsOneWidget);
    await tester.tap(picker);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> && key.value.startsWith('live-play-line-item');
      }).hitTestable(),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
    await captureQaFrame(tester, 'pr220-phone-narrow-line');
    await _close(tester, room);
  });

  group('U.2d wide room', () {
    testWidgets('Sheet 07 / RM-005..007: iPad landscape flush dark stage, zero white footer, single canonical header', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1180, height: 820, platform: TargetPlatform.iOS);
      final chat = tester.getRect(_key('live-play-chat-box'));
      expect(_key('live-play-wide-footer'), findsNothing, reason: 'RM-005: white wide footer retired');
      expect(_key('live-play-chat-handle'), findsNothing, reason: 'RM-006: no duplicate floating tab while chat open');
      expect(find.descendant(of: find.byType(AppBar), matching: _key('live-play-info')), findsOneWidget);
      expect(find.descendant(of: _key('live-play-chat-box'), matching: find.byType(StreamPickers)), findsNothing);
      expect(find.descendant(of: _key('live-play-bottom-bar'), matching: find.byType(StreamPickers)), findsOneWidget);
      expect(tester.getRect(find.byType(RoomPlayer)).right, closeTo(chat.left, 0.5));
      expect(
        tester.getRect(find.byType(RoomPlayer)).bottom,
        closeTo(tester.getRect(_key('live-play-desktop-split')).bottom, 0.5),
      );
      await captureQaFrame(tester, 'issue180-ipad-landscape');
      await _close(tester, room);
    });

    testWidgets('Sheet 07: wide short player stays flush to window bottom with pickers in dark video bar', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1600, height: 500, platform: TargetPlatform.windows);
      final chat = tester.getRect(_key('live-play-chat-box'));
      expect(_key('live-play-wide-footer'), findsNothing);
      expect(_key('live-play-chat-handle'), findsNothing);
      expect(tester.getRect(find.byType(RoomPlayer)).right, closeTo(chat.left, 0.5));
      expect(
        tester.getRect(find.byType(RoomPlayer)).bottom,
        closeTo(tester.getRect(_key('live-play-desktop-split')).bottom, 0.5),
      );
      expect(find.descendant(of: _key('live-play-bottom-bar'), matching: find.byType(StreamPickers)), findsOneWidget);
      await captureQaFrame(tester, 'issue180-wide-short');
      await _close(tester, room);
    });

    testWidgets('Sheet 07: legacy livePlayWideFooter preference stays backward-compatible without restoring footer', (
      tester,
    ) async {
      final room = await _pump(
        tester,
        width: 1280,
        height: 800,
        platform: TargetPlatform.windows,
        settings: {Settings.livePlayWideFooter: true, Settings.livePlayChatCollapsed: true},
      );
      expect(_key('live-play-wide-footer'), findsNothing);
      expect(tester.getSize(_key('live-play-chat-box')).width, 0);
      expect(find.descendant(of: _key('live-play-bottom-bar'), matching: _key('live-play-quality')), findsOneWidget);
      await tester.runAsync(() => room.services.store.settings.set(Settings.livePlayWideFooter, false));
      await _settle(tester);
      expect(_key('live-play-wide-footer'), findsNothing);
      expect(find.descendant(of: _key('live-play-bottom-bar'), matching: _key('live-play-quality')), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('Sheet 13: desktop wide opt-in split setting toggles 1 pill <-> 2 pills live without reopening', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
      final bar = _key('live-play-bottom-bar');
      // Default: merged single pill.
      expect(find.descendant(of: bar, matching: _key('live-play-quality')), findsOneWidget);
      expect(find.descendant(of: bar, matching: _key('live-play-line')), findsNothing);
      // Enable desktop split: renders two separate 8 px pills [原画 ▾] [线路1 ▾].
      await tester.runAsync(() => room.services.store.settings.set(Settings.livePlayDesktopSplitPickers, true));
      await _settle(tester);
      expect(find.descendant(of: bar, matching: _key('live-play-quality')), findsOneWidget);
      expect(find.descendant(of: bar, matching: _key('live-play-line')), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('840 and wider: chat column (34 %, 300-400), flush stage, canonical header, and Windows bar', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
      expect(_key('live-play-desktop-split'), findsOneWidget);
      expect(tester.getSize(_key('live-play-chat-box')).width, 400);
      expect(find.descendant(of: find.byType(AppBar), matching: _key('live-play-info')), findsOneWidget);
      final frame = tester.getSize(_key('live-play-video-frame'));
      final chat = tester.getRect(_key('live-play-chat-box'));
      expect(_key('live-play-chat-handle'), findsNothing, reason: 'RM-006: only revealed when collapsed');
      expect(frame.width, closeTo(chat.left, 0.5));
      expect(_key('live-play-wide-footer'), findsNothing);
      expect(_order(tester, _key('live-play-bottom-bar'), _bottomKeys), [
        'live-play-pause',
        'live-play-refresh',
        'live-play-danmaku-toggle',
        'live-play-danmaku-settings',
        'live-play-quality',
        'live-play-volume',
        'live-play-chat-column',
        'live-play-window-fullscreen',
        'live-play-fullscreen',
      ]);
      expect(_in('live-play-chat-column', find.byIcon(AppIcons.chatColumn)), findsOneWidget);
      expect(_in('live-play-window-fullscreen', find.byIcon(AppIcons.windowFullscreen)), findsOneWidget);
      expect(tester.widget<VideoIconButton>(_key('live-play-window-fullscreen')).tooltip, '窗口内全屏（隐藏顶栏和聊天栏）');
      expect(find.descendant(of: find.byType(AppBar), matching: _key('live-play-follow')), findsOneWidget);
      await _close(tester, room);

      final tablet = await _pump(tester, width: 1280, height: 800);
      expect(_order(tester, _key('live-play-bottom-bar'), _bottomKeys), [
        'live-play-pause',
        'live-play-refresh',
        'live-play-danmaku-toggle',
        'live-play-danmaku-settings',
        'live-play-quality',
        'live-play-orientation',
        'live-play-chat-column',
        'live-play-fullscreen',
      ]);
      await _close(tester, tablet);
    });

    testWidgets('600-839 is the phone stack (change 2, H1)', (tester) async {
      final room = await _pump(tester, width: 720, height: 1000);
      expect(_key('live-play-portrait-stack'), findsOneWidget);
      expect(_key('live-play-desktop-split'), findsNothing);
      expect(tester.getSize(_key('live-play-video-box')).width, 720);
      await _close(tester, room);
    });

    testWidgets('fold the chat from the bar; minimal expand handle reveals only when collapsed and is remembered', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
      expect(_key('live-play-chat-handle'), findsNothing, reason: 'RM-006: no floating tab while chat is open');
      await _tap(tester, 'live-play-chat-column');
      expect(room.services.store.settings.get(Settings.livePlayChatCollapsed), isTrue);
      expect(tester.getSize(_key('live-play-chat-box')).width, 0);
      expect(tester.widget<VideoIconButton>(_key('live-play-chat-column')).tooltip, '展开聊天栏');
      expect(_in('live-play-chat-handle', find.byIcon(AppIcons.chatColumnUnfold)), findsOneWidget);
      // The header stays (W7: only the chat folds).
      expect(find.byType(AppBar), findsOneWidget);
      // Change 8: a panel comes in from the right, 360 wide when collapsed.
      await _tap(tester, 'live-play-danmaku-settings');
      final panel = tester.getRect(_key('live-play-side-panel'));
      expect(panel.width, 360);
      expect(panel.right, 1280);
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      await _wake(tester);
      await _tap(tester, 'live-play-chat-handle');
      expect(room.services.store.settings.get(Settings.livePlayChatCollapsed), isFalse);
      expect(_key('live-play-chat-handle'), findsNothing);
      await _close(tester, room);

      final next = await _pump(
        tester,
        width: 1280,
        height: 800,
        platform: TargetPlatform.windows,
        settings: {Settings.livePlayChatCollapsed: true},
      );
      expect(tester.getSize(_key('live-play-chat-box')).width, 0, reason: 'remembered');
      await _close(tester, next);
    });

    testWidgets('B09 c5: collapsed edge expand handle shows and hides with the controls at the right edge', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, settings: {Settings.livePlayChatCollapsed: true});
      Finder layer() => find.ancestor(of: _key('live-play-chat-handle'), matching: find.byType(AnimatedOpacity));
      expect(find.descendant(of: find.byType(RoomPlayer), matching: _key('live-play-chat-handle')), findsOneWidget);
      expect(tester.widget<AnimatedOpacity>(layer()).opacity, 1);
      final handle = tester.getRect(_key('live-play-chat-handle'));
      expect(handle.right, closeTo(tester.getRect(find.byType(RoomPlayer)).right, 0.5));
      expect(handle.center.dy, closeTo(tester.getRect(find.byType(RoomPlayer)).center.dy, 0.5));
      await tester.pump(const Duration(seconds: 5));
      expect(tester.widget<AnimatedOpacity>(layer()).opacity, 0);
      expect(
        find.ancestor(
          of: _key('live-play-chat-handle'),
          matching: find.byWidgetPredicate((w) => w is IgnorePointer && w.ignoring),
        ),
        findsOneWidget,
        reason: 'hidden, it takes nothing',
      );
      // A tap brings it with the controls; tapping expands the chat.
      await tester.tapAt(tester.getRect(find.byType(RoomPlayer)).center);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await _tap(tester, 'live-play-chat-handle');
      expect(room.services.store.settings.get(Settings.livePlayChatCollapsed), isFalse);
      await _close(tester, room);
    });

    testWidgets('in-window fullscreen (desktops): no app bar or chat, the landscape bars; Esc leaves it', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.linux);
      await _tap(tester, 'live-play-window-fullscreen');
      expect(find.byType(AppBar), findsNothing);
      expect(find.text('弹幕列表'), findsNothing);
      expect(_key('live-play-clock'), findsOneWidget);
      expect(_in('live-play-window-fullscreen', find.byIcon(AppIcons.windowFullscreenExit)), findsOneWidget);
      expect(_key('live-play-fullscreen'), findsNothing, reason: '3.x: leave it first');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AppBar), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('under 480 high (a phone held sideways): the picture and the chat list (A07.17 c2)', (tester) async {
      final room = await _pump(tester, width: 740, height: 360);
      expect(_key('live-play-phone-landscape'), findsOneWidget, reason: 'not the phone stack at 740');
      expect(_key('live-play-desktop-split'), findsNothing, reason: 'not the tablet split either');
      expect(tester.getSize(_key('live-play-landscape-chat')).width, phoneLandscapeChatWidth);
      expect(find.byType(AppBar), findsOneWidget);
      await _close(tester, room);
    });
  });

  group('U.2b portrait streams', () {
    testWidgets('the picture fills the room under a three-stop panel; its handle and 横屏全屏; controls above it', (
      tester,
    ) async {
      final room = await _pump(tester, portrait: true);
      expect(_key('live-play-portrait-panel'), findsOneWidget);
      // 852 - the app bar 56 = 796; "均衡" starts at the middle stop (44 %).
      final sheet = tester.getRect(_key('live-play-portrait-sheet'));
      expect(sheet.height, closeTo(796 * 0.44, 0.5));
      expect(tester.getSize(find.byType(RoomPlayer)).height, 796, reason: 'the picture fills the area');
      expect(find.text('下滑进入竖屏全屏'), findsOneWidget);
      expect(_in('portrait-landscape-fullscreen', find.text('横屏全屏')), findsOneWidget);
      expect(
        tester.getCenter(_key('portrait-landscape-fullscreen')).dx,
        greaterThan(tester.getCenter(_key('live-play-portrait-enter-hint')).dx),
        reason: 'change 3: at the right of the handle row',
      );
      expect(
        (tester.getCenter(_key('portrait-landscape-fullscreen')).dy -
                tester.getCenter(_key('live-play-portrait-enter-hint')).dy)
            .abs(),
        lessThan(2),
      );
      // Change 2: the bottom bar sits on the panel's upper edge.
      expect(tester.getRect(_key('live-play-bottom-bar')).bottom, closeTo(sheet.top, 1));
      expect(_order(tester, _key('live-play-bottom-bar'), _bottomKeys), [
        'live-play-pause',
        'live-play-refresh',
        'live-play-danmaku-toggle',
        'live-play-danmaku-settings',
        'live-play-quality',
        'live-play-fullscreen',
      ]);
      // Canonical header owns live-play-info; the panel holds tabs + chat.
      expect(find.descendant(of: find.byType(AppBar), matching: _key('live-play-info')), findsOneWidget);
      expect(find.descendant(of: _key('live-play-portrait-sheet'), matching: find.text('弹幕列表')), findsOneWidget);
      await _close(tester, room);

      final immersive = await _pump(tester, portrait: true, settings: {Settings.portraitLayoutMode: 'immersive'});
      expect(
        tester.getSize(_key('live-play-portrait-sheet')).height,
        portraitPanelLeast,
        reason: '"沉浸": the lowest; the local composer is a star on the chat (A07.17 c3)',
      );
      await _close(tester, immersive);
    });

    testWidgets('drag the handle: the nearest stop; the controls move once let go; past the lowest: fullscreen', (
      tester,
    ) async {
      final room = await _pump(tester, portrait: true);
      final before = tester.getRect(_key('live-play-bottom-bar')).bottom;
      final drag = await tester.startGesture(tester.getCenter(_key('live-play-portrait-handle')));
      // The first move takes the drag (A03.3: no jump of the slop).
      await drag.moveBy(const Offset(0, -20));
      await drag.moveBy(const Offset(0, -60));
      await drag.moveBy(const Offset(0, -60));
      await tester.pump();
      expect(tester.getRect(_key('live-play-bottom-bar')).bottom, before, reason: 'not while dragging');
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final stops = portraitPanelStops(796, 'balanced');
      expect(tester.getSize(_key('live-play-portrait-sheet')).height, closeTo(stops.maximum, 0.5));
      expect(tester.getRect(_key('live-play-bottom-bar')).bottom, closeTo(852 - stops.maximum, 1));

      // Down past the lowest stop: the portrait fullscreen (appendix A 5).
      await tester.drag(_key('live-play-portrait-handle'), const Offset(0, 700));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(AppBar), findsNothing);
      expect(_key('live-play-bottom-first-row'), findsOneWidget);
      expect(room.orientations.last, ['DeviceOrientation.portraitUp']);
      await _close(tester, room);
    });

    testWidgets('A03.3 c3: dragging the panel for 2 s rebuilds no RoomPlayer; it moves once let go', (tester) async {
      final room = await _pump(tester, portrait: true);
      final player = tester.widget<RoomPlayer>(find.byType(RoomPlayer));
      var rebuilt = 0;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        if (element.widget is RoomPlayer) rebuilt++;
      };
      try {
        final drag = await tester.startGesture(tester.getCenter(_key('live-play-portrait-handle')));
        var time = Duration.zero;
        // 240 frames at 120 Hz, up and down.
        for (var i = 0; i < 240; i++) {
          time += const Duration(microseconds: 8333);
          await drag.moveBy(Offset(0, i.isEven ? -6 : 4), timeStamp: time);
          await tester.pump(const Duration(microseconds: 8333));
        }
        expect(tester.getSize(_key('live-play-portrait-sheet')).height, greaterThan(796 * 0.44 + 100));
        expect(rebuilt, 0);
        expect(tester.widget<RoomPlayer>(find.byType(RoomPlayer)), same(player));
        await drag.up(timeStamp: time);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(rebuilt, greaterThan(0), reason: 'the controls move above the stop it settled at');
      expect(
        tester.widget<RoomPlayer>(find.byType(RoomPlayer)).overlayBottom,
        portraitPanelStops(796, 'balanced').maximum,
      );
      await _close(tester, room);
    });

    testWidgets('B09 c4, c5: the stop is kept through the fullscreen; the handle reads 最低, 中间, 最高', (tester) async {
      final semantics = tester.ensureSemantics();
      final room = await _pump(tester, portrait: true);
      final stops = portraitPanelStops(796, 'balanced');
      SemanticsNode handle() => tester.getSemantics(find.bySemanticsLabel('弹幕面板高度'));
      // Audit B-17: the stop's name, not "350 px".
      expect(handle().value, '中间');
      expect(handle().increasedValue, '最高');
      expect(handle().decreasedValue, '最低');
      await tester.drag(_key('live-play-portrait-handle'), const Offset(0, -300));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(_key('live-play-portrait-sheet')).height, closeTo(stops.maximum, 0.5));
      expect(handle().value, '最高');
      expect(handle().decreasedValue, '中间');

      // Audit B-12: into the portrait fullscreen and back, at the same stop.
      await _tap(tester, 'live-play-fullscreen');
      expect(_key('live-play-portrait-panel'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(tester.getSize(_key('live-play-portrait-sheet')).height, closeTo(stops.maximum, 0.5));
      expect(tester.getRect(_key('live-play-bottom-bar')).bottom, closeTo(852 - stops.maximum, 1));
      semantics.dispose();
      await _close(tester, room);
    });

    testWidgets('portrait fullscreen: single top & bottom rows; hint auto-dismisses once; swipe & Back restore', (
      tester,
    ) async {
      final room = await _pump(tester, portrait: true);
      // Change 5: the fullscreen button of a portrait room is portrait fullscreen.
      await _tap(tester, 'live-play-fullscreen');
      expect(_key('live-play-portrait-hint'), findsOneWidget);
      final top = _key('live-play-top-bar');
      // Single clean Portrait-FS top row: OS status bar owns time (no duplicate
      // PlayerClock), compact FollowPill, PiP (when supported), and Menu.
      expect(_key('live-play-top-second-row'), findsNothing);
      expect(_key('live-play-bottom-second-row'), findsNothing);
      expect(find.descendant(of: top, matching: _key('live-play-clock')), findsNothing);
      expect(_order(tester, top, _topKeys), ['live-play-back', 'live-play-video-title', 'live-play-menu']);
      expect(find.descendant(of: top, matching: _key('live-play-video-follow')), findsOneWidget);
      final bottom = _key('live-play-bottom-first-row');
      // Plan A Zero-Scroll Portrait-FS row: Pause pinned left, Danmaku toggle
      // (long-press → Danmaku Settings), local composer, compact StreamPickers,
      // and PortraitModeButton + ExitFS locked outside scroll on the right.
      expect(_order(tester, bottom, _bottomKeys), [
        'live-play-pause',
        'live-play-danmaku-toggle',
        'local-composer-star',
        'live-play-quality',
        'live-play-portrait-mode',
        'live-play-fullscreen',
      ]);
      expect(_key('live-play-danmaku-settings'), findsNothing);
      final bottomScroll = tester.state<ScrollableState>(
        find.descendant(of: bottom, matching: find.byType(Scrollable)),
      );
      expect(bottomScroll.position.maxScrollExtent, 0, reason: 'Plan A zero-scroll on 393 dp');
      expect(_in('live-play-portrait-mode', find.byIcon(AppIcons.aspectRatio)), findsOneWidget);
      expect(_in('live-play-fullscreen', find.byIcon(AppIcons.exitFullscreen)), findsOneWidget);
      expect(_key('live-play-lock'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 1));
      final hint = find.ancestor(of: _key('live-play-portrait-hint'), matching: find.byType(AnimatedOpacity));
      expect(tester.widget<AnimatedOpacity>(hint).opacity, 0, reason: 'fades after three seconds');

      // An upward swipe on the bottom bars brings the panel back.
      await _wake(tester);
      await tester.dragFrom(tester.getCenter(_key('live-play-pause')), const Offset(0, -120));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_key('live-play-portrait-panel'), findsOneWidget);

      await _tap(tester, 'live-play-fullscreen');
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(_key('live-play-portrait-panel'), findsOneWidget, reason: 'Back leaves the fullscreen first');
      await _close(tester, room);
    });

    testWidgets("A07.15 c2: an upward swipe from the system's gesture area still restores the panel", (tester) async {
      final room = await _pump(tester, portrait: true);
      await _tap(tester, 'live-play-fullscreen');
      tester.view.systemGestureInsets = const FakeViewPadding(bottom: 32);
      addTearDown(tester.view.resetSystemGestureInsets);
      // The controls hide after 4 s: the swipe lands on the picture.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(_key('live-play-portrait-panel'), findsNothing);
      await tester.dragFrom(const Offset(196, 852 - 10), const Offset(0, -120));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_key('live-play-portrait-panel'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('B09 c3: 360/320/300/280 wide, 1.3x text: zero overflow; Plan A pins PortraitModeButton & ExitFS', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      for (final width in [360.0, 320.0, 300.0, 280.0]) {
        final room = await _pump(tester, width: width, height: 640, portrait: true);
        await _tap(tester, 'live-play-fullscreen');
        expect(tester.takeException(), isNull, reason: '$width');
        final row = _key('live-play-bottom-first-row');
        expect(row, findsOneWidget);
        // Pause stays pinned left; PortraitModeButton and ExitFS stay pinned right on screen WITHOUT scrolling!
        final pause = tester.getRect(_key('live-play-pause'));
        final portraitMode = tester.getRect(_key('live-play-portrait-mode'));
        final exit = tester.getRect(_key('live-play-fullscreen'));
        expect(pause.left, greaterThanOrEqualTo(0), reason: '$width');
        expect(portraitMode.right, lessThanOrEqualTo(exit.left + 1), reason: '$width');
        expect(portraitMode.left, greaterThanOrEqualTo(0), reason: '$width');
        expect(exit.right, lessThanOrEqualTo(width), reason: '$width');
        expect(tester.getRect(row).right, lessThanOrEqualTo(width), reason: '$width');
        final scroll = find.descendant(of: row, matching: find.byType(Scrollable));
        expect(scroll, findsOneWidget, reason: '$width');
        final bottom = tester.state<ScrollableState>(scroll);
        if (width >= 360) {
          expect(bottom.position.maxScrollExtent, 0, reason: 'Plan A zero-scroll at $width');
        }
        await _close(tester, room);
      }
    });

    testWidgets('picture mode: the 画面比例 icon uses compact choices and applies immediately', (tester) async {
      final room = await _pump(tester, portrait: true);
      await _tap(tester, 'live-play-fullscreen');
      expect(tester.widget<IconButton>(_key('live-play-portrait-mode')).color, OnVideoColors.foreground);
      await _tap(tester, 'live-play-portrait-mode');
      expect(_key('small-menu-title'), findsNothing);
      for (final line in ['完整保留直播内容，空白区域保持纯色', '铺满整个屏幕，可能裁掉左右部分内容']) {
        expect(find.text(line), findsNothing);
      }
      expect(find.descendant(of: _key('portrait-mode-1'), matching: find.byIcon(AppIcons.selected)), findsOneWidget);
      final hold = await tester.startGesture(tester.getCenter(_key('portrait-mode-0')));
      await tester.pump(const Duration(seconds: 1));
      await hold.up();
      await tester.pump();
      expect(find.text('完整保留直播内容，空白区域保持纯色'), findsOneWidget);
      expect(room.services.store.settings.get(Settings.portraitFullscreenDisplayMode), 'ambient');
      // The picture is not dimmed (a menu, not a dialog).
      expect(
        find.byType(ModalBarrier).evaluate().every((barrier) {
          final color = (barrier.widget as ModalBarrier).color;
          return color == null || color.a == 0;
        }),
        isTrue,
      );
      await tester.tap(_key('portrait-mode-3'));
      await _settle(tester);
      expect(room.services.store.settings.get(Settings.portraitFullscreenDisplayMode), 'cover');
      expect(_key('live-play-picture-cover'), findsOneWidget);
      expect(tester.widget<IconButton>(_key('live-play-portrait-mode')).color, OnVideoColors.active);
      await _close(tester, room);
    });

    testWidgets('orientation: compact rows and a tick like quality selection; remember applies when switched', (
      tester,
    ) async {
      final room = await _pump(tester, portrait: true);
      await _tap(tester, 'live-play-menu');
      await _tap(tester, 'room-menu-orientation');
      // U.2n c6: next to the button like the picture mode, not a dialog.
      expect(find.byType(Dialog), findsNothing);
      expect(_key('small-menu-title'), findsNothing);
      expect(find.text('自动识别'), findsOneWidget);
      expect(find.text('强制竖屏'), findsOneWidget);
      expect(find.text('强制横屏'), findsOneWidget);
      expect(find.text('记住本直播间'), findsOneWidget);
      expect(find.text('按画面的实际尺寸判断是竖屏还是横屏直播'), findsNothing);
      expect(find.descendant(of: _key('room-orientation-0'), matching: find.byIcon(AppIcons.selected)), findsOneWidget);
      await tester.tap(_key('room-orientation-remember'));
      await _settle(tester);
      expect(room.services.store.settings.get(Settings.rememberPortraitRoomOverride), isFalse, reason: 'at once');
      expect(_key('room-orientation-0'), findsOneWidget, reason: 'the switch leaves the menu open');
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_key('room-orientation-0'), findsNothing, reason: 'Back closes it');
      await _close(tester, room);
    });

    testWidgets('横屏全屏: once sideways with the ambient sides; leaving turns the phone back upright', (tester) async {
      final room = await _pump(tester, portrait: true);
      await _tap(tester, 'portrait-landscape-fullscreen');
      expect(room.orientations.reversed.take(2), [
        'sensorLandscape',
        ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight'],
      ], reason: 'turning over with the phone even while auto-rotate is off (issue #36)');
      tester.view.physicalSize = const Size(852, 393);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(_key('ambient-backdrop'), findsOneWidget);
      expect(_key('live-play-clock'), findsOneWidget);
      expect(_key('live-play-bottom-first-row'), findsNothing, reason: 'the landscape bars');
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(room.orientations.last, ['DeviceOrientation.portraitUp'], reason: 'appendix A 11');
      await tester.pump(const Duration(seconds: 4));
      expect(room.orientations.last, isEmpty, reason: 'then free again');
      await _close(tester, room);
    });

    testWidgets('wide: a portrait stream takes the full height flush to window bottom (zero white footer)', (
      tester,
    ) async {
      final room = await _pump(tester, width: 1280, height: 800, portrait: true, platform: TargetPlatform.windows);
      expect(_key('live-play-video-frame'), findsNothing);
      expect(_key('live-play-wide-footer'), findsNothing);
      final player = tester.getRect(find.byType(RoomPlayer));
      expect(player.height, 744);
      expect(_key('ambient-backdrop'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('wide A07.44: a portrait stream with the footer off takes the whole height', (tester) async {
      final room = await _pump(
        tester,
        width: 1280,
        height: 800,
        portrait: true,
        platform: TargetPlatform.windows,
        settings: {Settings.livePlayWideFooter: false},
      );
      expect(_key('live-play-video-frame'), findsNothing);
      expect(_key('live-play-wide-footer'), findsNothing);
      expect(tester.getRect(find.byType(RoomPlayer)).height, 744, reason: 'the bar took 24 of it');
      expect(_key('ambient-backdrop'), findsOneWidget);
      await _close(tester, room);
    });

    group("A07.16 JD Live: the play answer's blurred frame behind the stream", () {
      /// JD Live's play answer (fixtures/jdlive/S02-play-live): a blurred
      /// frame as the background and no card cover (upgrade 28-3).
      JdLiveRoom play() =>
          JdLiveApi.play(File('../../fixtures/jdlive/S02-play-live/body.json').readAsStringSync(), liveId: '48378944');

      LiveRoom detail({String cover = '', Object? data}) =>
          liveRoom(startedAt: DateTime.now().subtract(const Duration(minutes: 30))).copyWith(cover: cover, data: data);

      String backdrop(WidgetTester tester) => tester.widget<LiveNetworkImage>(_key('ambient-backdrop-cover')).url;

      test('the sample has a blurred frame and no card cover', () {
        expect(play().background, startsWith('https://m.360buyimg.com/'));
        expect(play().cover, isEmpty);
      });

      testWidgets('portrait fullscreen, no cover (not seen as a card): the blurred frame', (tester) async {
        final jd = play();
        final room = await _pump(
          tester,
          portrait: true,
          detail: detail(data: jd),
          images: NoImages(),
        );
        await _tap(tester, 'live-play-fullscreen');
        expect(backdrop(tester), jd.background);
        await _close(tester, room);
      });

      testWidgets('with a card cover too, the blurred frame first (X2)', (tester) async {
        final jd = play();
        final room = await _pump(
          tester,
          width: 1280,
          height: 800,
          portrait: true,
          platform: TargetPlatform.windows,
          images: NoImages(),
          detail: detail(cover: 'https://example.com/card.jpg', data: jd),
        );
        expect(backdrop(tester), jd.background);
        await _close(tester, room);
      });

      testWidgets('landscape fullscreen: the same frame at the sides', (tester) async {
        final jd = play();
        final room = await _pump(
          tester,
          portrait: true,
          detail: detail(data: jd),
          images: NoImages(),
        );
        await _tap(tester, 'portrait-landscape-fullscreen');
        tester.view.physicalSize = const Size(852, 393);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(backdrop(tester), jd.background);
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(seconds: 4));
        await _close(tester, room);
      });

      testWidgets('another room (no JD play answer): its cover, as before', (tester) async {
        final room = await _pump(
          tester,
          portrait: true,
          images: NoImages(),
          detail: detail(cover: 'https://example.com/card.jpg'),
        );
        await _tap(tester, 'live-play-fullscreen');
        expect(backdrop(tester), 'https://example.com/card.jpg');
        await _close(tester, room);
      });
    });

    testWidgets('"兼容 16:9": the 16:9 stack, and still the portrait fullscreen (change 5)', (tester) async {
      final room = await _pump(tester, portrait: true, settings: {Settings.portraitLayoutMode: 'compatibility'});
      expect(_key('live-play-portrait-stack'), findsOneWidget);
      await _tap(tester, 'live-play-fullscreen');
      expect(_key('live-play-bottom-first-row'), findsOneWidget);
      expect(_key('live-play-portrait-mode'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('desktop, narrow: a grip and "全屏"; no portrait fullscreen', (tester) async {
      final room = await _pump(tester, width: 500, portrait: true, platform: TargetPlatform.windows);
      expect(_key('live-play-portrait-grip'), findsOneWidget);
      expect(find.text('下滑进入竖屏全屏'), findsNothing);
      expect(_in('portrait-landscape-fullscreen', find.text('全屏')), findsOneWidget);
      await _tap(tester, 'portrait-landscape-fullscreen');
      expect(_key('live-play-bottom-first-row'), findsNothing);
      expect(_key('live-play-clock'), findsOneWidget);
      await _close(tester, room);
    });

    testWidgets('panels in the portrait fullscreen rise from the bottom (via long-press Danmaku or RoomMenuPanel)', (
      tester,
    ) async {
      final room = await _pump(tester, portrait: true);
      await _tap(tester, 'live-play-fullscreen');
      // Long-press Danmaku toggle opens 3-Tab Danmaku Settings rising from bottom.
      await tester.longPress(_key('live-play-danmaku-toggle'));
      await _settle(tester);
      expect(_key('live-play-danmaku-panel'), findsOneWidget);
      final panel = tester.getRect(_key('live-play-bottom-panel'));
      expect(panel.bottom, 852);
      expect(panel.width, 393);
      await _close(tester, room);
    });
  });

  testWidgets('appendix A 1: a tap hides playing controls on phones; desktops only show them', (tester) async {
    final room = await _pump(tester);
    Finder controls() => find.ancestor(of: _key('live-play-fullscreen'), matching: find.byType(AnimatedOpacity));
    expect(tester.widget<AnimatedOpacity>(controls()).opacity, 1);
    await tester.tap(find.byType(LiveVideoView));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<AnimatedOpacity>(controls()).opacity, 0);
    await _close(tester, room);

    final desktop = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
    await tester.tap(find.byType(LiveVideoView));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<AnimatedOpacity>(controls()).opacity, 1);
    await _close(tester, desktop);
  });

  testWidgets('B09 c1: a tap acts at once; a second one takes it back and toggles the fullscreen', (tester) async {
    // Audit B-8: the picture's double tap held every tap back by its
    // timeout (about 300 ms) before the controls showed.
    final room = await _pump(tester);
    Finder controls() => find.ancestor(of: _key('live-play-fullscreen'), matching: find.byType(AnimatedOpacity));
    double shown() => tester.widget<AnimatedOpacity>(controls()).opacity;
    await tester.pump(const Duration(seconds: 5));
    expect(shown(), 0);
    final picture = tester.getRect(find.byType(LiveVideoView));
    final at = Offset(picture.left + 60, picture.center.dy);
    await tester.tapAt(at);
    await tester.pump();
    expect(shown(), 1, reason: 'at once, not after the double tap timeout');
    await tester.pump(const Duration(seconds: 1));
    await tester.tapAt(at);
    await tester.pump();
    expect(shown(), 0, reason: 'a later tap is a tap of its own');
    expect(find.byType(AppBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));

    // A double tap: the first tap shows the controls at once, the second
    // takes that back and enters the fullscreen (appendix A 3).
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 100));
    expect(shown(), 1);
    await tester.tapAt(at + const Offset(8, 4));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppBar), findsNothing, reason: 'fullscreen');
    // And out again the same way.
    tester.view.physicalSize = const Size(852, 393);
    await tester.pump(const Duration(seconds: 1));
    final full = tester.getRect(find.byType(LiveVideoView));
    final there = Offset(full.left + 120, full.center.dy);
    await tester.tapAt(there);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(there);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppBar), findsOneWidget, reason: 'back from the fullscreen');
    await _close(tester, room);
  });

  testWidgets('B09 c1: a double tap where a button appears does not press it', (tester) async {
    // The first tap shows the bars at once; the second must still be the
    // double tap, not a tap on the pause button that just appeared there.
    final room = await _pump(tester);
    final session = tester.widget<RoomPlayer>(find.byType(RoomPlayer)).controller.session;
    room.engine.emit(const EngineVideoSize(1920, 1080));
    await tester.pump(const Duration(seconds: 5));
    final status = session.state.status;
    final at = tester.getCenter(_key('live-play-pause'));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(session.state.status, status, reason: 'not paused');
    expect(find.byType(AppBar), findsNothing, reason: 'the double tap entered the fullscreen');
    // A moment later the bars take taps again.
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    final pause = tester.getCenter(_key('live-play-pause'));
    await tester.tapAt(pause);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(session.state.status, PlaybackStatus.paused);
    await _close(tester, room);
  });

  testWidgets('B09 c1: locked, taps only show or hide the unlock button; no double tap', (tester) async {
    final room = await _pump(tester, width: 852, height: 393);
    await _tap(tester, 'live-play-fullscreen');
    await _tap(tester, 'live-play-lock');
    final picture = tester.getRect(find.byType(LiveVideoView));
    final at = Offset(picture.left + 120, picture.center.dy);
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tapAt(at);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppBar), findsNothing, reason: 'still in the fullscreen');
    expect(_key('live-play-unlock'), findsOneWidget);
    await _close(tester, room);
  });

  testWidgets('B09 c2: the unified top-left badge stack clears a cut-out on the left in landscape', (tester) async {
    final room = await _pump(tester, width: 852, height: 393);
    tester.view.padding = const FakeViewPadding(left: 40);
    await _tap(tester, 'live-play-fullscreen');
    await tester.pump(const Duration(seconds: 5));
    final stack = find.ancestor(of: _key('live-play-top-left-badges'), matching: find.byType(Positioned)).first;
    expect(tester.widget<Positioned>(stack).left, 16 + 40);
    await _close(tester, room);
  });

  testWidgets('paused: a tap on the picture only shows the controls; the play mark resumes', (tester) async {
    // 2026-10-02 (user): a stray tap no longer starts a paused stream, and the
    // mark in the middle shows what a tap does (play), not the paused state.
    // B02 c1, c2: paused, the controls stay; the mark sits on a 64 disc of
    // 45 % black and turns while the stream comes back.
    final room = await _pump(tester);
    final session = tester.widget<RoomPlayer>(find.byType(RoomPlayer)).controller.session;
    Finder controls() => find.ancestor(of: _key('live-play-fullscreen'), matching: find.byType(AnimatedOpacity));
    double shown() => tester.widget<AnimatedOpacity>(controls()).opacity;
    room.engine.emit(const EngineVideoSize(1920, 1080));
    await tester.runAsync(session.togglePlayPause);
    await tester.pump();
    expect(session.state.status, PlaybackStatus.paused);
    expect(find.descendant(of: _key('picture-paused-play'), matching: find.byIcon(AppIcons.play)), findsOneWidget);
    expect(tester.getSize(_key('picture-paused-play')), const Size(64, 64));
    final disc = tester.widget<IconButton>(
      find.descendant(of: _key('picture-paused-play'), matching: find.byType(IconButton)),
    );
    expect(disc.style!.backgroundColor!.resolve({}), OnVideoColors.button);

    // c1: the controls do not hide by themselves while paused.
    await tester.pump(const Duration(seconds: 10));
    expect(shown(), 1);
    // A tap on the picture hides or shows them; it never resumes, and the
    // mark stays.
    final picture = tester.getRect(find.byType(LiveVideoView));
    final away = Offset(picture.left + 40, picture.center.dy);
    await tester.tapAt(away);
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), 0);
    expect(session.state.status, PlaybackStatus.paused, reason: 'a tap elsewhere does not resume');
    expect(_key('picture-paused-play'), findsOneWidget);
    await tester.tapAt(away);
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), 1);
    await tester.pump(const Duration(seconds: 10));
    expect(shown(), 1);

    await tester.tap(_key('picture-paused-play'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
    expect(session.state.status, isNot(PlaybackStatus.paused));
    // The picture waits for data: the same disc turns, nothing says
    // "正在重连" (B02 c4).
    room.engine.emit(const EngineBuffering(buffering: true));
    await tester.pump();
    expect(_in('picture-buffering', find.byKey(const ValueKey('video-centre-busy'))), findsOneWidget);
    expect(find.textContaining('正在重连'), findsNothing);
    room.engine.emit(const EngineBuffering(buffering: false));
    await tester.pump();
    expect(_key('picture-buffering'), findsNothing);
    // Playing again, the controls hide after the quiet as before.
    await tester.pump(const Duration(seconds: 5));
    expect(shown(), 0);
    await _close(tester, room);
  });

  testWidgets('B02 c1: a pause from elsewhere (the notification, a headset) brings the controls and keeps them', (
    tester,
  ) async {
    final room = await _pump(tester);
    final session = tester.widget<RoomPlayer>(find.byType(RoomPlayer)).controller.session;
    Finder controls() => find.ancestor(of: _key('live-play-fullscreen'), matching: find.byType(AnimatedOpacity));
    await tester.pump(const Duration(seconds: 5));
    expect(tester.widget<AnimatedOpacity>(controls()).opacity, 0);
    await tester.runAsync(session.pause);
    await tester.pump();
    expect(tester.widget<AnimatedOpacity>(controls()).opacity, 1);
    await tester.pump(const Duration(seconds: 10));
    expect(tester.widget<AnimatedOpacity>(controls()).opacity, 1);
    await _close(tester, room);
  });

  testWidgets('the room menu on each platform: 4-group order; cast only on Android; new window only on Windows', (
    tester,
  ) async {
    const group0 = ['room-menu-videoFit', 'room-menu-volume', 'room-menu-timer'];
    const group1 = ['room-menu-switchRoom'];
    const local = ['room-menu-localInteraction'];
    const passOn = ['room-menu-streamLink', 'room-menu-playbackInfo', 'room-menu-share', 'room-menu-external'];
    const cases = <(TargetPlatform, Size, List<String>)>[
      (TargetPlatform.android, Size(393, 852), [...group0, ...group1, 'room-menu-cast', ...passOn, ...local]),
      (TargetPlatform.iOS, Size(393, 852), [...group0, ...group1, ...passOn, ...local]),
      (TargetPlatform.windows, Size(1280, 800), [...group0, ...group1, ...passOn, 'room-menu-newWindow', ...local]),
      (TargetPlatform.linux, Size(1280, 800), [...group0, ...group1, ...passOn, ...local]),
      (TargetPlatform.macOS, Size(1280, 800), [...group0, ...group1, ...passOn, ...local]),
    ];
    const all = [...group0, ...group1, 'room-menu-cast', ...passOn, 'room-menu-newWindow', ...local];
    List<String> menu() => [
      for (final key in all)
        if (_key(key).evaluate().isNotEmpty) key,
    ]..sort((a, b) => tester.getCenter(_key(a)).dy.compareTo(tester.getCenter(_key(b)).dy));

    addTearDown(() => DesktopWindow.newWindowLauncher = null);
    for (final (platform, size, expected) in cases) {
      DesktopWindow.newWindowLauncher = platform == TargetPlatform.windows ? ({room}) async {} : null;
      final room = await _pump(tester, width: size.width, height: size.height, platform: platform);
      await _tap(tester, 'live-play-menu');
      expect(menu(), expected, reason: '$platform');
      if (castSupported(platform)) {
        expect(_in('room-menu-cast', find.byIcon(AppIcons.cast)), findsOneWidget);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 1));
      await _tap(tester, 'live-play-fullscreen');
      final wideBarCast = castSupported(platform) && size.width >= 1024;
      expect(_key('live-play-cast'), wideBarCast ? findsOneWidget : findsNothing, reason: '$platform');
      await tester.tap(find.descendant(of: _key('live-play-top-bar'), matching: _key('live-play-menu')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final landscape = size.width > size.height;
      final onBars = {if (landscape) 'room-menu-switchRoom', if (wideBarCast) 'room-menu-cast'};
      expect(menu(), [
        for (final key in expected)
          if (!onBars.contains(key)) key,
      ], reason: '$platform fullscreen');
      await _close(tester, room);
    }
  });

  group('layout logic', () {
    test('the size classes: wide from 840, the phone below, a short window sideways', () {
      expect(roomPageLayout(width: 1280, height: 800, portraitPanel: false), RoomPageLayout.wide);
      expect(roomPageLayout(width: 840, height: 800, portraitPanel: true), RoomPageLayout.wide);
      expect(roomPageLayout(width: 839, height: 1000, portraitPanel: false), RoomPageLayout.phone);
      expect(roomPageLayout(width: 393, height: 852, portraitPanel: true), RoomPageLayout.portraitPanel);
      expect(roomPageLayout(width: 852, height: 393, portraitPanel: false), RoomPageLayout.landscape);
      expect(
        roomPageLayout(width: 852, height: 393, portraitPanel: false, mobile: false),
        RoomPageLayout.wide,
        reason: 'a short desktop window keeps the split (A07.17)',
      );
      expect(roomPageLayout(width: 360, height: 400, portraitPanel: false), RoomPageLayout.phone);
      expect(roomPageLayout(width: 560, height: 400, portraitPanel: false), RoomPageLayout.phone);
      expect(
        controlsArrangement(
          display: RoomDisplay.fullscreen,
          page: RoomPageLayout.phone,
          width: 393,
          height: 852,
          mobile: true,
        ),
        ControlsArrangement.portraitFullscreen,
      );
      expect(
        controlsArrangement(
          display: RoomDisplay.fullscreen,
          page: RoomPageLayout.phone,
          width: 393,
          height: 852,
          mobile: false,
        ),
        ControlsArrangement.landscape,
      );
      expect(
        controlsArrangement(
          display: RoomDisplay.inline,
          page: RoomPageLayout.wide,
          width: 1280,
          height: 800,
          mobile: false,
        ),
        ControlsArrangement.inline,
      );
      expect(chatColumnWidth(1280), 400);
      expect(chatColumnWidth(840), 300);
      expect(chatColumnWidth(1000), 340);
    });

    test('the panel stops (250 / 44 % / 68 %) and its gestures; the portrait fullscreen rules', () {
      final stops = portraitPanelStops(740, 'balanced');
      expect(stops.minimum, 250);
      expect(stops.middle, closeTo(325.6, 0.01));
      expect(stops.maximum, closeTo(503.2, 0.01));
      expect(stops.initial, stops.middle);
      expect(portraitPanelStops(740, 'immersive').initial, 250);
      expect(portraitPanelStops(300, 'balanced').maximum, 250, reason: 'at least the lowest');
      expect(nearestStop(400, [250, 326, 503]), 326);
      expect(panelDragEntersFullscreen(dismissed: 72, panelHeight: 200, velocity: 0), isTrue);
      expect(panelDragEntersFullscreen(dismissed: 71, panelHeight: 200, velocity: 0), isFalse);
      expect(panelDragEntersFullscreen(dismissed: 30, panelHeight: 400, velocity: 950), isTrue);
      expect(swipeRestoresPanel(upward: 64, velocity: 0), isTrue);
      expect(swipeRestoresPanel(upward: 30, velocity: -900), isTrue);
      expect(swipeRestoresPanel(upward: 30, velocity: -100), isFalse);
      expect(balancedScale(width: 405, height: 750, aspectRatio: 9 / 16), closeTo(9 / 16 / (405 / 750), 0.001));
      expect(balancedScale(width: 393, height: 852, aspectRatio: 9 / 16), 1.08, reason: 'at most 8 %');
      expect(PortraitDisplayMode.of('nope'), PortraitDisplayMode.ambient);
      expect(FullscreenOrientation.of('landscape'), FullscreenOrientation.landscape);
      expect(
        portraitPanelEligible(
          portraitStream: true,
          adaptation: true,
          adaptiveHeight: true,
          layoutMode: 'compatibility',
        ),
        isFalse,
      );
      expect(portraitFullscreenEligible(mobile: true, portraitStream: true, adaptation: true), isTrue);
      expect(portraitFullscreenEligible(mobile: false, portraitStream: true, adaptation: true), isFalse);
      expect(
        portraitFullscreenEligible(mobile: true, portraitStream: true, adaptation: true, policy: 'landscape'),
        isFalse,
      );
    });
  });

  group('Douyin Portrait-FS & Deep Live Room Audit', () {
    testWidgets('Portrait-FS top bar restores PiP beside Menu, drops duplicate clock, keeps <360dp follow compact', (
      tester,
    ) async {
      PictureInPicture.debugAndroid = true;
      addTearDown(() => PictureInPicture.debugAndroid = null);
      for (final width in [320.0, 360.0, 393.0]) {
        final room = await _pump(tester, width: width, height: 760, portrait: true);
        await _tap(tester, 'live-play-fullscreen');
        final top = _key('live-play-top-bar');
        expect(
          find.descendant(of: top, matching: _key('live-play-clock')),
          findsNothing,
          reason: '$width',
        );
        expect(_order(tester, top, _topKeys), [
          'live-play-back',
          'live-play-video-title',
          'live-play-pip',
          'live-play-menu',
        ], reason: '$width');
        // Follow stays icon-only circle; title never clips or overflows.
        expect(find.descendant(of: top, matching: _key('live-play-video-follow')), findsOneWidget);
        expect(find.descendant(of: _key('live-play-video-follow'), matching: find.text('关注')), findsNothing);
        expect(
          tester.getRect(_key('live-play-pip')).right,
          lessThanOrEqualTo(tester.getRect(_key('live-play-menu')).left + 1),
        );
        expect(tester.getRect(_key('live-play-menu')).right, lessThanOrEqualTo(width));
        expect(tester.takeException(), isNull, reason: '$width');
        await _close(tester, room);
      }
    });

    testWidgets(
      'Portrait-FS Plan A bottom bar: zero-scroll, compact stream pill, Forced-Dark PortraitModeButton, full RoomMenu reachability',
      (tester) async {
        final room = await _pump(tester, width: 360, height: 780, portrait: true);
        await _tap(tester, 'live-play-fullscreen');
        final bottom = _key('live-play-bottom-first-row');
        final scroll = tester.state<ScrollableState>(find.descendant(of: bottom, matching: find.byType(Scrollable)));
        expect(scroll.position.maxScrollExtent, 0, reason: 'Plan A zero scroll on 360 dp');
        // Compact stream pill shows short quality label (no line suffix) while tapping opens full chooser.
        expect(find.descendant(of: _key('live-play-quality'), matching: find.text('原画')), findsOneWidget);
        await _tap(tester, 'live-play-quality');
        expect(_key('room-quality-line-panel'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        // PortraitModeButton popup menu renders Forced-Dark even in Light app theme.
        await _tap(tester, 'live-play-portrait-mode');
        expect(Theme.of(tester.element(_key('portrait-mode-0'))).brightness, Brightness.dark);
        await tester.binding.handlePopRoute();
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        // RoomMenuPanel exposes AudioOnly, Refresh, DanmakuSettings, SwitchRoom, Cast so nothing is unreachable!
        await _tap(tester, 'live-play-menu');
        expect(_key('room-menu-audioOnly'), findsOneWidget);
        expect(_key('room-menu-refresh'), findsOneWidget);
        expect(_key('room-menu-danmakuSettings'), findsOneWidget);
        expect(_key('room-menu-switchRoom'), findsOneWidget);
        expect(_key('room-menu-cast'), findsOneWidget);
        expect(_key('room-menu-pip'), findsNothing, reason: 'PiP is already on Portrait-FS top bar');
        // Tapping DanmakuSettings inside RoomMenuPanel opens 3-Tab Danmaku Settings drawer.
        await tester.ensureVisible(_key('room-menu-danmakuSettings'));
        await tester.pump();
        await _tap(tester, 'room-menu-danmakuSettings');
        expect(_key('live-play-danmaku-panel'), findsOneWidget);
        await _close(tester, room);
      },
    );

    testWidgets(
      'Mobile Landscape-FS keeps PiP OFF top bar yet reachable inside RoomMenuPanel without duplicating Record',
      (tester) async {
        PictureInPicture.debugAndroid = true;
        addTearDown(() => PictureInPicture.debugAndroid = null);
        final room = await _pump(tester, width: 852, height: 393);
        await _tap(tester, 'live-play-fullscreen');
        expect(_key('live-play-pip'), findsNothing, reason: 'PiP must stay off mobile Landscape-FS top bar');
        expect(_key('live-play-cast'), findsNothing);
        await _tap(tester, 'live-play-menu');
        expect(_key('room-menu-pip'), findsOneWidget, reason: 'PiP is cleanly reachable in RoomMenuPanel');
        expect(_key('room-menu-cast'), findsOneWidget);
        expect(_key('room-menu-record'), findsNothing, reason: 'Record is already on Landscape-FS top bar');
        expect(_key('room-menu-audioOnly'), findsNothing, reason: 'AudioOnly is on Landscape-FS top bar');
        await _close(tester, room);
      },
    );

    testWidgets(
      'Issue #366: toggling playback controls never pushes flying danmaku downward; 320/360dp bottom bar never clips StreamPickers',
      (tester) async {
        for (final width in [320.0, 360.0]) {
          final room = await _pump(tester, width: width, height: 780);
          final overlay = tester.widget<StyledDanmakuOverlay>(find.byType(StyledDanmakuOverlay));
          expect(
            overlay.topClearance,
            0,
            reason: 'Showing controls must keep flying danmaku topClearance anchored at 0 (#366)',
          );
          final badges = tester.getRect(_key('live-play-top-right-badges'));
          final topBar = tester.getRect(_key('live-play-top-bar'));
          expect(badges.top, greaterThanOrEqualTo(topBar.top + controlBarHeight - 0.5));
          // StreamPickers & Fullscreen stay on-screen at both 320dp and 360dp.
          final quality = tester.getRect(_key('live-play-quality'));
          final fs = tester.getRect(_key('live-play-fullscreen'));
          expect(quality.left, greaterThanOrEqualTo(0), reason: '$width');
          expect(quality.right, lessThanOrEqualTo(fs.left + 1), reason: '$width');
          expect(fs.right, lessThanOrEqualTo(width), reason: '$width');
          if (width >= 360) {
            final scroll = tester.state<ScrollableState>(
              find.descendant(of: _key('live-play-bottom-bar'), matching: find.byType(Scrollable)),
            );
            expect(scroll.position.maxScrollExtent, 0, reason: '360dp inline bottom bar fits without scroll');
          }
          // When controls hide, topClearance remains identically 0 (zero vertical jump).
          await tester.tap(find.byType(LiveVideoView), warnIfMissed: false);
          await tester.pump(const Duration(seconds: 1));
          expect(tester.widget<StyledDanmakuOverlay>(find.byType(StyledDanmakuOverlay)).topClearance, 0);
          await _close(tester, room);
        }

        // Windows desktop inline + fullscreen: clicking to reveal controls keeps danmaku lane y invariant.
        final desktop = await _pump(tester, width: 1280, height: 800, platform: TargetPlatform.windows);
        await tester.pump(const Duration(seconds: 5));
        await tester.pump();
        final danmakuState = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
        const beforeMsg = LiveMessage(
          type: .chat,
          userName: 'u1',
          message: 'before-controls',
          color: LiveMessageColor.white,
        );
        desktop.danmaku.emit(const DanmakuReceived(beforeMsg));
        await tester.pump(const Duration(milliseconds: 80));
        final yBefore = danmakuState.rectOf(beforeMsg)!.top;

        // Click video to reveal playback controls — topClearance stays 0, existing
        // flying danmaku does not jump, and after lane 0 clears the next message
        // enters the exact same top lane (y == yBefore) while controls are visible.
        await tester.tap(find.byType(LiveVideoView), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 350));
        expect(tester.widget<StyledDanmakuOverlay>(find.byType(StyledDanmakuOverlay)).topClearance, 0);
        expect(danmakuState.rectOf(beforeMsg)!.top, closeTo(yBefore, 0.5));
        await tester.pump(const Duration(seconds: 9));
        await tester.tap(find.byType(LiveVideoView), warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 250));
        expect(tester.widget<StyledDanmakuOverlay>(find.byType(StyledDanmakuOverlay)).topClearance, 0);
        const afterMsg = LiveMessage(
          type: .chat,
          userName: 'u2',
          message: 'with-controls',
          color: LiveMessageColor.white,
        );
        desktop.danmaku.emit(const DanmakuReceived(afterMsg));
        await tester.pump(const Duration(milliseconds: 80));
        expect(danmakuState.rectOf(afterMsg)!.top, closeTo(yBefore, 0.5));
        await _close(tester, desktop);
      },
    );

    testWidgets('Narrow Landscape-FS (<640dp) pins StreamPickers right beside ExitFS outside scroll', (tester) async {
      final room = await _pump(tester, width: 600, height: 340);
      await _tap(tester, 'live-play-fullscreen');
      tester.view.physicalSize = const Size(420, 340);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final quality = tester.getRect(_key('live-play-quality'));
      final exit = tester.getRect(_key('live-play-fullscreen'));
      expect(quality.left, greaterThanOrEqualTo(0));
      expect(quality.right, lessThanOrEqualTo(exit.left + 1));
      expect(exit.right, lessThanOrEqualTo(420));
      expect(tester.takeException(), isNull);
      await _close(tester, room);
    });
  });
}

Future<int?> _seventySix() async => 76;

Future<int?> _none() async => null;
