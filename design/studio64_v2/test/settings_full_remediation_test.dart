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

      // 1. Mobile route.Settings exposes full v6.1.1 4x14 IA top-level direct
      //    entries (`实时字幕与翻译` + `代理与 VPN`) and status pills (`已登录 0/9`, `v6.4`).
      await open('route.Settings--android');
      final mobileDirScroll = find
          .descendant(
            of: find.byKey(const PageStorageKey('settings-overview')),
            matching: find.byType(Scrollable),
          )
          .first;
      final mobileLiveSub = find.byKey(
        const ValueKey('settings-direct-liveTranslation'),
      );
      await t.scrollUntilVisible(
        mobileLiveSub,
        240,
        scrollable: mobileDirScroll,
        maxScrolls: 20,
      );
      expect(mobileLiveSub, findsOneWidget);
      expect(find.text('Cat 1–4'), findsOneWidget);
      await t.tap(mobileLiveSub);
      await t.pumpAndSettle();
      expect(actions.last, 'translation.settings');

      final mobileProxyDirect = find.byKey(
        const ValueKey('settings-direct-proxyVpn'),
      );
      await t.scrollUntilVisible(
        mobileProxyDirect,
        240,
        scrollable: mobileDirScroll,
        maxScrolls: 20,
      );
      expect(mobileProxyDirect, findsOneWidget);
      expect(find.text('sing-box'), findsOneWidget);
      expect(find.text('已登录 0/9'), findsOneWidget);
      await t.tap(mobileProxyDirect);
      await t.pumpAndSettle();
      expect(actions.last, 'proxy.hub');

      // 2. Desktop route.Settings hides Android-only dynamic_color, renders inline
      //    ThemeMode + TextScale + 13-Pillar Craft card + Advanced disclosure,
      //    and surfaces translation.settings + proxy.hub shortcuts.
      await open('route.Settings--windows');
      expect(
        find.byKey(const ValueKey('settings-option-setting.dynamic_color')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('settings-direct-liveTranslation')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('settings-direct-proxyVpn')),
        findsOneWidget,
      );
      // Inline ThemeMode chips & TextScale slider live in Appearance right pane,
      // and persist across route.Settings -> category.appearance in the same session.
      final themeSession = StudioVisit64();
      await open('route.Settings--windows', visit: themeSession);
      expect(
        find.byKey(const ValueKey('inline-theme-mode-深色')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inline-theme-mode-深色')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('inline-theme-mode-深色')));
      await t.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inline-theme-mode-深色')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      await open(
        'category.appearance--android',
        visit: StudioVisit64(parent: themeSession),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('inline-theme-mode-深色')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      // Filtering reveals folded Advanced settings without needing manual expand
      final catFilter = find.byKey(const ValueKey('category-filter'));
      expect(
        find.byKey(const ValueKey('category-item-setting.liquid_glass')),
        findsNothing,
      );
      await t.enterText(catFilter, '液体玻璃');
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('category-item-setting.liquid_glass')),
        findsOneWidget,
      );
      // Re-open route.Settings--windows for desktop detail & disclosure checks
      await open('route.Settings--windows');
      final detailScroll = find.byType(Scrollable).last;
      final craftCard = find.byKey(
        const ValueKey('pillar-craft-preferences-card'),
      );
      await t.scrollUntilVisible(craftCard, 280, scrollable: detailScroll);
      expect(craftCard, findsOneWidget);
      final advToggle = find.byKey(
        const ValueKey('settings-advanced-toggle-appearance'),
      );
      await t.scrollUntilVisible(advToggle, 280, scrollable: detailScroll);
      await t.ensureVisible(advToggle);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('settings-option-setting.liquid_glass')),
        findsNothing,
      );
      await t.tap(advToggle);
      await t.pumpAndSettle();
      final liquidGlassRow = find.byKey(
        const ValueKey('settings-option-setting.liquid_glass'),
      );
      await t.scrollUntilVisible(liquidGlassRow, 240, scrollable: detailScroll);
      await t.ensureVisible(liquidGlassRow);
      await t.pumpAndSettle();
      expect(liquidGlassRow, findsOneWidget);

      // Playback category shows 13-Pillar browse density & quick-slots card
      await t.tap(find.byKey(const ValueKey('settings-category-playback')));
      await t.pumpAndSettle();
      final roomPillarsCard = find.byKey(
        const ValueKey('pillar-room-preferences-card'),
      );
      await t.scrollUntilVisible(
        roomPillarsCard,
        280,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 30,
      );
      expect(roomPillarsCard, findsOneWidget);

      // Danmaku category shows Forced-Dark live preview + 4 presets + translation shortcut
      await t.tap(find.byKey(const ValueKey('settings-category-danmaku')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('danmaku-live-preview')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('danmaku-preset-极简沉浸')));
      await t.pumpAndSettle();
      expect(find.textContaining('25% · 60% · 14sp'), findsOneWidget);
      final subRow = find.byKey(
        const ValueKey('settings-option-translation.settings'),
      );
      await t.scrollUntilVisible(
        subRow,
        280,
        scrollable: find.byType(Scrollable).last,
        maxScrolls: 30,
      );
      await t.ensureVisible(subRow);
      await t.pumpAndSettle();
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
        maxScrolls: 30,
      );
      await t.ensureVisible(proxyRow);
      await t.pumpAndSettle();
      await t.tap(proxyRow);
      await t.pumpAndSettle();
      expect(actions.last, 'proxy.hub');

      // 2b. Diagnostics subpage renders 120Hz frame-budget telemetry card
      await open('subpage.diagnostics--android');
      expect(
        find.byKey(const ValueKey('pillar-frame-budget-card')),
        findsOneWidget,
      );
      expect(find.text('99.4%'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('pillar-frame-budget-reset')));
      await t.pumpAndSettle();
      expect(find.text('待采样'), findsOneWidget);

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

      // 8. TV Settings renders v6.1.1 grouped direct-control cards + proxy.tv + #362 focus.
      await open('ui.tv.settings--tv');
      expect(find.text('电视'), findsOneWidget);
      expect(find.text('主题与质感'), findsOneWidget);
      expect(find.text('焦点放大'), findsOneWidget);
      expect(find.text('导航栏始终展开'), findsOneWidget);
      expect(find.text('代理与 VPN'), findsOneWidget);
      expect(find.text('实时字幕翻译'), findsOneWidget);
      Future<void> tapTv(String text) async {
        await t.tap(
          find.ancestor(of: find.text(text), matching: find.byType(InkWell)).first,
        );
        await t.pumpAndSettle();
      }

      // Direct TV switch toggle flips visual pill alignment in place without drill-down
      final focusZoomRow = find.byKey(
        const ValueKey('tv-direct-appearance-focusZoom'),
      );
      Align focusZoomAlign() => t.widget<Align>(
        find
            .descendant(of: focusZoomRow, matching: find.byType(Align))
            .last,
      );
      expect(focusZoomAlign().alignment, Alignment.centerRight);
      await tapTv('焦点放大');
      expect(focusZoomAlign().alignment, Alignment.centerLeft);
      await tapTv('代理与 VPN');
      expect(find.text('内置 sing-box 环回代理'), findsOneWidget);
      expect(find.text('启用内置环回核心'), findsOneWidget);
      await tapTv('代理订阅与分流 (sing-box)');
      expect(actions.last, 'proxy.tv');

      await tapTv('实时字幕翻译');
      expect(find.text('实时双语字幕'), findsOneWidget);
      expect(find.text('启用电视实时字幕'), findsOneWidget);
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
