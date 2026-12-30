import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/studio64.dart';
import 'package:purelive_studio64_v2/atlas.dart';

void main() {
  testWidgets(
    'Settings 6.4 full P0/P1/P2 remediation holds end-to-end across platforms',
    (t) async {
      final book = (await t.runAsync(() => Atlas64.load()))!;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final image = MemoryImage(File('samples/brand.png').readAsBytesSync());
      final actions = <String>[];

      Future<void> open(
        String key, {
        StudioVisit64? visit,
      }) async {
        final spec = book.keys[key]!;
        t.view.physicalSize = Size(spec.width, spec.height);
        await t.pumpWidget(
          MaterialApp(
            home: SurfaceFrame64(
              key: ValueKey((key, visit.hashCode, actions.length)),
              spec: spec,
              visit: visit,
              reduce: true,
              image: (_) => image,
              onAction: actions.add,
            ),
          ),
        );
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(t.takeException(), isNull, reason: key);
      }

      // 1. Desktop route.Settings hides Android-only dynamic_color and surfaces
      //    real translation.settings + proxy.hub + pinned_settings shortcuts.
      await open('route.Settings--windows');
      expect(
        find.byKey(const ValueKey('settings-option-setting.dynamic_color')),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('settings-category-danmaku')));
      await t.pumpAndSettle();
      final subRow = find.byKey(
        const ValueKey('settings-option-translation.settings'),
      );
      await t.scrollUntilVisible(
        subRow,
        280,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(subRow);
      await t.pumpAndSettle();
      expect(actions.last, 'translation.settings');

      await t.tap(find.byKey(const ValueKey('settings-category-general')));
      await t.pumpAndSettle();
      final proxyRow = find.byKey(const ValueKey('settings-option-proxy.hub'));
      await t.scrollUntilVisible(
        proxyRow,
        280,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(proxyRow);
      await t.pumpAndSettle();
      expect(actions.last, 'proxy.hub');

      // 2. Desktop category.general hides mobile refresh_rate.
      await open('category.general--windows');
      expect(
        find.byKey(const ValueKey('category-item-setting.refresh_rate')),
        findsNothing,
      );

      // 3. Mobile category.danmaku renders _moreSettings64 & v6.1.1 PiP extras.
      await open('category.danmaku--android');
      Finder categoryBodyScroll() => find
          .descendant(
            of: find.byKey(const ValueKey('category-body')),
            matching: find.byType(Scrollable),
          )
          .first;
      final pipCaptions = find.byKey(
        const ValueKey('category-extra-setting.pip_captions'),
      );
      await t.scrollUntilVisible(
        pipCaptions,
        320,
        scrollable: categoryBodyScroll(),
        maxScrolls: 30,
      );
      expect(pipCaptions, findsOneWidget);
      expect(
        find.byKey(const ValueKey('category-extra-setting.pip_danmaku_translate')),
        findsOneWidget,
      );
      final mobileTranslation = find.byKey(
        const ValueKey('category-more-translation.settings'),
      );
      await t.scrollUntilVisible(
        mobileTranslation,
        320,
        scrollable: categoryBodyScroll(),
        maxScrolls: 30,
      );
      await t.tap(mobileTranslation);
      await t.pumpAndSettle();
      expect(actions.last, 'translation.settings');

      // 4. Mobile category.general renders proxy.hub shortcut.
      await open('category.general--android');
      final mobileProxy = find.byKey(const ValueKey('category-more-proxy.hub'));
      await t.scrollUntilVisible(
        mobileProxy,
        320,
        scrollable: categoryBodyScroll(),
        maxScrolls: 30,
      );
      await t.tap(mobileProxy);
      await t.pumpAndSettle();
      expect(actions.last, 'proxy.hub');

      // 5. Cross-page session state persistence across category -> route.Settings.
      final session = StudioVisit64();
      await open('category.appearance--android', visit: session);
      final pureBlackRow = find.byKey(
        const ValueKey('category-item-setting.pure_black'),
      );
      final pureBlackSwitch = find.descendant(
        of: pureBlackRow,
        matching: find.byType(Switch),
      );
      expect(t.widget<Switch>(pureBlackSwitch).value, isFalse);
      await t.tap(pureBlackSwitch);
      await t.pumpAndSettle();
      expect(t.widget<Switch>(pureBlackSwitch).value, isTrue);

      await open('route.Settings--windows', visit: StudioVisit64(parent: session));
      final widePureBlack = find.descendant(
        of: find.byKey(const ValueKey('settings-option-setting.pure_black')),
        matching: find.byType(Switch),
      );
      expect(t.widget<Switch>(widePureBlack).value, isTrue);

      // 6. Mobile value-choice picker is horizontally centered (not right-shifted).
      await open('ui.settings.value-choice--android');
      final panelRect = t.getRect(find.byType(SurfacePanel64).first);
      final leftMargin = panelRect.left;
      final rightMargin = 393.0 - panelRect.right;
      expect((leftMargin - rightMargin).abs(), lessThan(4.0));

      // 7. Slider units rendered on typography & background subpages.
      await open('ui.settings.typography--android');
      expect(find.text('20sp'), findsOneWidget);
      await open('ui.settings.background--android');
      expect(find.text('70%'), findsOneWidget);

      // 8. TV Settings exposes proxy.tv and tv.issue362_caption_focus + summary.
      await open('ui.tv.settings--tv');
      expect(find.text('代理与 VPN'), findsOneWidget);
      expect(find.text('实时字幕翻译'), findsOneWidget);
      expect(find.text('3 项入口'), findsOneWidget);
      Future<void> tapTv(String text) async {
        await t.tap(
          find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first,
        );
        await t.pumpAndSettle();
      }

      await tapTv('代理与 VPN');
      await tapTv('代理订阅与分流 (sing-box)');
      expect(actions.last, 'proxy.tv');

      await tapTv('实时字幕翻译');
      await tapTv('电视实时字幕焦点设置');
      expect(actions.last, 'tv.issue362_caption_focus');

      // 9. Bidirectional PiP slider sync & single-item reset across ui.settings.pip
      //    and setting.pip_opacity detail page.
      final pipSession = StudioVisit64();
      await open('ui.settings.pip--android', visit: pipSession);
      expect(find.text('90%'), findsOneWidget);
      expect(find.text('90px/s'), findsOneWidget);
      expect(find.text('12sp'), findsOneWidget);
      expect(find.text('6dp'), findsOneWidget);
      final opacitySlider = find.byType(Slider).first;
      await t.tapAt(t.getCenter(opacitySlider));
      await t.pumpAndSettle();
      final updatedOpacity = t.widget<Slider>(opacitySlider).value.round();
      expect(updatedOpacity, isNot(90));

      await open('setting.pip_opacity--android', visit: StudioVisit64(parent: pipSession));
      expect(
        t.widget<Slider>(find.byType(Slider).first).value.round(),
        updatedOpacity,
      );
      await t.tap(find.text('恢复默认'));
      await t.pumpAndSettle();
      expect(t.widget<Slider>(find.byType(Slider).first).value.round(), 90);

      await open('ui.settings.pip--android', visit: pipSession);
      expect(find.text('90%'), findsOneWidget);
    },
  );
}
