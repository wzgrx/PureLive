import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/settings/settings_catalog.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/tv/settings/tv_settings_style.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../../support.dart';

class _Site extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => 'Fixture';
  int categoryCalls = 0;
  @override
  Future<List<LiveCategory>> getCategories(int page, int pageSize) async {
    categoryCalls++;
    return [
      LiveCategory(
        id: 'games',
        name: 'Games',
        children: const [LiveArea(areaId: 'game', areaName: 'Fixture area')],
      ),
    ];
  }
}

void main() {
  setUpAll(loadStrings);
  for (final tv in [false, true]) {
    testWidgets('fallback settings cancel atomically and use the ${tv ? 'native TV' : 'ordinary'} option presenter', (
      tester,
    ) async {
      final services = (await tester.runAsync(testServices))!;
      final site = _Site();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(services.close);
      });
      final entry = settingsCatalog.singleWhere((e) => e.id == 'auto_switch_fallback');
      final look = const LiveTheme().dark;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
          ],
          child: MaterialApp(
            theme: look,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  final tile = entry.build(context, entry);
                  return tv
                      ? TvTheme(
                          palette: TvPalette.of(look.colorScheme),
                          child: TvSettingsStyle(child: tile),
                        )
                      : tile;
                },
              ),
            ),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(entry.rowKey));
      await tester.pumpAndSettle();
      if (tv) {
        expect(find.byType(TvDialog), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tap(find.text(i18n('room_switch_saved')).hitTestable());
      }
      await settle();
      expect(services.store.settings.get(Settings.autoSwitchFallback)['mode'], 'queue');
      await tester.tap(find.byKey(entry.rowKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text(i18n('auto_switch_fallback_popular')).hitTestable());
      await tester.pumpAndSettle();
      if (tv) {
        await tester.tap(find.byKey(const ValueKey('tv-choice-close')));
      } else {
        await tester.tap(find.text(i18n('cancel')).hitTestable());
      }
      await settle();
      expect(services.store.settings.get(Settings.autoSwitchFallback)['mode'], 'queue');
      await tester.tap(find.byKey(entry.rowKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text(i18n('auto_switch_fallback_category')).hitTestable());
      await settle();
      await tester.tap(find.text('哔哩哔哩').hitTestable());
      await settle();
      await tester.tap(find.text('Games').hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fixture area').hitTestable());
      await settle();
      final stored = services.store.settings.get(Settings.autoSwitchFallback);
      expect(stored['mode'], 'category');
      expect(stored['platform'], SiteIds.bilibili);
      expect((stored['area']! as Map)['platform'], SiteIds.bilibili);
      expect(site.categoryCalls, 1);
      expect(tester.takeException(), isNull);
    });
  }
}
