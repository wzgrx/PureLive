import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  testWidgets(
    'Settings stays visible while the phone menu scrolls at large type',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 540);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final calls = <String>[];
      await t.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.dark),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 540),
                textScaler: TextScaler.linear(2),
              ),
              child: AstraHomeMenu(
                actions: {
                  for (final action in HomeCommand.values)
                    action: action == HomeCommand.unfollow
                        ? null
                        : () => calls.add(action.name),
                },
                settings: () => calls.add('settings'),
                dismiss: () => calls.add('dismiss'),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final settings = find.byKey(const ValueKey('home-settings'));
      final top = t.getRect(settings);
      final close = t.getRect(find.byKey(const ValueKey('home-dismiss')));
      expect(close.right, greaterThanOrEqualTo(312));
      expect(top.right, lessThanOrEqualTo(close.left));
      expect(settings.hitTestable(), findsOneWidget);
      expect(top.shortestSide, greaterThanOrEqualTo(44));
      await t.ensureVisible(find.text('我的数据'));
      await t.pumpAndSettle();
      expect(t.getRect(settings), top);
      await t.tap(find.text('批量取消关注'));
      await t.tap(find.text('我的数据'));
      await t.tap(settings);
      expect(calls, ['data', 'settings']);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Studio uses the production menu and opens Settings without scrolling',
    (t) async {
      String? page;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ShelvesPanel(
              target: 'ui.home.actions',
              onBack: () {},
              onOpen: (id) => page = id,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(AstraHomeMenu), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('home-settings')));
      await t.pumpAndSettle();
      expect(page, 'route.Settings');
    },
  );
}
