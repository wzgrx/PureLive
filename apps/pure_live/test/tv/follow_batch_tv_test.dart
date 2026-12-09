import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/follow_batch_page.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';

import '../qa_capture.dart';
import '../support.dart';

final class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Offline fixture';
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.runAsync(() async {
    await tester.sendKeyEvent(key);
    await tester.pump();
    await Future<void>.delayed(const Duration(seconds: 1));
    await tester.pump();
  });
  await tester.pumpAndSettle();
}

String? get _room =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvRoomRow>()?.room.roomId;

void main() {
  testWidgets('issue321 native TV source follows select invert and confirm using the Dpad', (tester) async {
    tester.view
      ..physicalSize = const Size(960, 540)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    final strings = (await tester.runAsync(loadStrings))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final source = [
      for (final id in ['101', '102']) LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: '课程 $id'),
    ];
    final look = const LiveTheme().dark;
    await prepareQaFonts(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: _Site.new})),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: look,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: TvTheme(
                palette: TvPalette.of(look.colorScheme),
                child: TvSettingsStyle(child: child!),
              ),
            ),
            home: Scaffold(body: FollowBatchButton(rooms: () => source, nativeTv: true)),
          ),
        ),
      ),
    );
    Focus.of(tester.element(find.text(i18n('follow_batch_title')))).requestFocus();
    await tester.pump();
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(_room, '101');
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(_room, '102');
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'batch select all');
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.arrowUp);
    for (var i = 0; i < 3 && _room != '101'; i++) {
      await _key(tester, LogicalKeyboardKey.arrowUp);
    }
    expect(_room, '101');
    await _key(tester, LogicalKeyboardKey.enter);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'batch select all');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'batch confirm');
    await captureQaFrame(tester, 'issue321-tv-native-source-confirm');
    await _key(tester, LogicalKeyboardKey.enter);
    final followed = (await tester.runAsync(services.store.follows.all))!;
    expect(followed.map((r) => r.roomId), ['101']);
    expect(tester.takeException(), isNull);
  });
}
