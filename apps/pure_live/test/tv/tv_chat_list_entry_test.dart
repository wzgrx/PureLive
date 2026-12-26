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
import 'package:pure_live/features/live_play/danmaku/chat_panel.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../features/live_play/live_play_support.dart';
import '../qa_capture.dart';
import '../support.dart';

Future<void> _turn(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('TV complete-list entry uses the same room feed, scrolls by Dpad and restores its entry focus at 2x', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await prepareQaFonts(tester);
    final services = (await tester.runAsync(testServices))!;
    final strings = (await tester.runAsync(loadStrings))!;
    if (Platform.environment['PURELIVE_QA_DIR']?.isNotEmpty ?? false) {
      await tester.runAsync(() => services.store.settings.set(Settings.danmakuFontFamilyName, 'Roboto'));
    }
    await tester.runAsync(() => services.store.settings.set(Settings.danmakuListEnabled, true));
    final room = liveRoom();
    final site = FakeSite(room);
    final chat = FakeDanmaku();
    final engine = FakeEngine();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
          danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: () => chat})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(engine)),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: const LiveTheme().dark,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2), navigationMode: NavigationMode.directional),
              child: child!,
            ),
            home: TvTheme(
              palette: TvPalette.of(const LiveTheme().dark.colorScheme),
              child: TvLivePlayPage(
                route: RouteArgs('/tv-list-test', arguments: LiveRoomArgs(room: room)),
              ),
            ),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await _turn(tester);
      await tester.pump(const Duration(seconds: 6));
      await tester.runAsync(services.close);
    });
    await _turn(tester);
    await _turn(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    // Open "更多设置" from the streamlined 6-pill TVRoomControls bar into Tools tab.
    final more = find.byKey(const ValueKey('tv-room-more'));
    expect(more, findsOneWidget);
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    final entry = find.byKey(const ValueKey('tv-room-chat-list'));
    expect(entry, findsOneWidget);
    final row = tester.widget<TvOptionRow>(entry);
    for (var step = 0; step < 8 && !row.focusNode!.hasFocus; step++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(row.focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('tv-complete-chat-panel')), findsOneWidget);
    expect(
      find.byType(ChatPanel),
      findsNothing,
      reason: 'TV uses native Forced-Dark TvChatPanel, not mobile ChatPanel',
    );
    for (var index = 0; index < 120; index++) {
      chat.chat('同房完整列表消息$index', id: '$index');
    }
    await _turn(tester);
    await tester.pump(const Duration(seconds: 1));
    final list = find.byKey(const ValueKey('live-play-chat'));
    expect(list, findsOneWidget);
    final scroll = tester.state<ScrollableState>(find.descendant(of: list, matching: find.byType(Scrollable)).first);
    expect(scroll.position.maxScrollExtent, greaterThan(120));
    final before = scroll.position.pixels;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(scroll.position.pixels, greaterThan(before));
    expect(chat.connects, hasLength(1), reason: 'opening a reader must not create another connection');
    await captureQaFrame(tester, 'tv-complete-list-2x');
    expect(engine.opens, hasLength(1));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.byKey(const ValueKey('tv-complete-chat-panel')), findsNothing);
    expect(tester.widget<TvOptionRow>(find.byKey(const ValueKey('tv-room-chat-list'))).focusNode!.hasFocus, isTrue);
    expect(engine.opens, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
