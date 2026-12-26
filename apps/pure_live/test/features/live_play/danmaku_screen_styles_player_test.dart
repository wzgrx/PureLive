import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/live_play_page.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/danmaku/danmaku_overlay.dart';
import 'package:pure_live/shared/danmaku/portrait_chat_overlay.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import 'live_play_support.dart';

Future<void> _turn(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('fullscreen reader and real long-press menu reuse one room; only the menu holds every style', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareQaFonts(tester);
    final services = (await tester.runAsync(testServices))!;
    final strings = (await tester.runAsync(loadStrings))!;
    if (Platform.environment['PURELIVE_QA_DIR']?.isNotEmpty ?? false) {
      await tester.runAsync(() => services.store.settings.set(Settings.danmakuFontFamilyName, 'Roboto'));
    }
    await tester.runAsync(() async {
      await services.store.settings.set(Settings.danmakuListEnabled, true);
      await services.store.settings.set(Settings.danmakuTopEnabled, true);
      await services.store.settings.set(Settings.danmakuBottomEnabled, true);
      await services.store.settings.set(Settings.danmakuFixedSeconds, 15);
      await services.store.settings.set(Settings.enableDanmakuLongPressInteraction, true);
    });
    final room = liveRoom();
    final chat = FakeDanmaku();
    final engine = FakeEngine();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => FakeSite(room)})),
          danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: () => chat})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(engine)),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: const LiveTheme().dark,
            home: LivePlayPage(route: RouteArgs('/style-player-test', arguments: room)),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _turn(tester);
      await tester.pump(const Duration(seconds: 5));
      await tester.runAsync(services.close);
    });
    await _turn(tester);
    await _turn(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final reader = find.byKey(const ValueKey('fullscreen-chat-list'));
    expect(reader.hitTestable(), findsOneWidget);
    chat.chat('完整列表里的同房消息', id: 'reader-before-open');
    await _turn(tester);
    await tester.tap(reader);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('fullscreen-chat-panel')), findsOneWidget);
    final panel = find.byKey(const ValueKey('fullscreen-chat-panel'));
    expect(find.descendant(of: panel, matching: find.byKey(const ValueKey('live-play-chat'))), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.textContaining('完整列表里的同房消息')), findsOneWidget);
    await captureQaFrame(tester, 'fullscreen-complete-list');
    await tester.tap(find.byKey(const ValueKey('room-panel-close')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    chat.chat('菜单触发目标', id: 'target');
    await _turn(tester);
    final list = find.byType(PortraitChatOverlay);
    final body = find.descendant(of: list, matching: find.textContaining('菜单触发目标', findRichText: true));
    expect(body, findsOneWidget);
    final press = await tester.startGesture(tester.getCenter(body));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('live-play-message-sheet')), findsOneWidget);
    await press.up();
    await tester.pump();
    expect(tester.widget<DanmakuOverlay>(find.byType(DanmakuOverlay)).held, isTrue);
    expect(tester.widget<PortraitChatOverlay>(list).held, isTrue);
    final state = tester.state<DanmakuOverlayState>(find.byType(DanmakuOverlay));
    final before = state.debugFlying.map((item) => item.$2).toList();
    expect(before, isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(state.debugFlying.map((item) => item.$2).toList(), before);
    chat.chat('菜单期间不进入画面', id: 'held');
    await tester.pump();
    expect(find.descendant(of: list, matching: find.textContaining('菜单期间不进入画面', findRichText: true)), findsNothing);
    await tester.tap(find.byKey(const ValueKey('room-panel-close')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<DanmakuOverlay>(find.byType(DanmakuOverlay)).held, isFalse);
    expect(tester.widget<PortraitChatOverlay>(list).held, isFalse);
    chat.chat('菜单关闭后恢复', id: 'resumed');
    await tester.pump();
    expect(find.descendant(of: list, matching: find.textContaining('菜单关闭后恢复', findRichText: true)), findsOneWidget);
    expect(chat.connects, hasLength(1));
    expect(engine.opens, hasLength(1));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
