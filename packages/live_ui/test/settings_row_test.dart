import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 400,
  double textScale = 1,
  ThemeData? theme,
  bool tv = false,
  bool settle = true,
}) async {
  tester.view
    ..physicalSize = Size(width, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme:
          theme ??
          const LiveTheme(primaryColor: LiveTheme.brandBlue, schemeVariant: DynamicSchemeVariant.fidelity).light,
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 1200), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: SettingsRowStyle(
            tv: tv,
            child: ListView(padding: const EdgeInsets.all(16), children: [child]),
          ),
        ),
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(seconds: 1));
  }
}

double _luminance(Color color) => color.computeLuminance();

double _contrast(Color a, Color b) {
  final l1 = _luminance(a);
  final l2 = _luminance(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void main() {
  group('settings rows (U.6a, U.1c)', () {
    for (final tv in [false, true]) {
      testWidgets('custom value badge stays bounded with scaled text (tv=$tv)', (tester) async {
        await _pump(
          tester,
          SettingsLinkRow(
            title: '在线更新',
            valueWidget: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                '发现新版本 9.0.0+5123',
                key: ValueKey('update-badge'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            onTap: () {},
          ),
          tv: tv,
          textScale: 1.5,
          width: 640,
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(find.byKey(const ValueKey('update-badge'))).width, lessThan(200));
        expect(find.byIcon(AppIcons.navigate), findsOneWidget);
      });
    }

    testWidgets('a group: title, card, rows in order, auto divider indent (16 without icon, 56 with icon)', (
      tester,
    ) async {
      await _pump(
        tester,
        SettingsGroup(
          title: '主题',
          children: [
            SettingsLinkRow(key: const ValueKey('a'), title: '主题模式', value: '跟随系统', onTap: () {}),
            SettingsSwitchRow(key: const ValueKey('b'), title: '纯黑背景', value: false, onChanged: (_) {}),
          ],
        ),
      );
      expect(find.text('主题'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('b'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const ValueKey('a'))).dy),
      );
      expect(find.byType(Divider), findsOneWidget);
      // Without leading icons the divider aligns with the 16 px text start.
      expect(tester.getTopLeft(find.byType(Divider)).dx, 16 + 16);

      await _pump(
        tester,
        SettingsGroup(
          title: '主题',
          children: [
            SettingsLinkRow(
              key: const ValueKey('a'),
              icon: AppIcons.themeColor,
              title: '主题模式',
              value: '跟随系统',
              onTap: () {},
            ),
            SettingsSwitchRow(
              key: const ValueKey('b'),
              icon: AppIcons.themeColor,
              title: '纯黑背景',
              value: false,
              onChanged: (_) {},
            ),
          ],
        ),
      );
      // With leading icons the divider aligns with the 56 px text start.
      expect(tester.getTopLeft(find.byType(Divider)).dx, 16 + 56);
    });

    testWidgets('a group in the TV look does not clip, so the focused row keeps the sides of its ring', (tester) async {
      Material groupMaterial() => tester.widget<Material>(
        find.descendant(of: find.byType(SettingsGroup), matching: find.byType(Material)).first,
      );
      final group = SettingsGroup(
        title: '主题',
        children: [SettingsLinkRow(key: const ValueKey('a'), title: '主题模式', value: '跟随系统', onTap: () {})],
      );
      await _pump(tester, group);
      expect(groupMaterial().clipBehavior, Clip.antiAlias);
      expect(groupMaterial().borderRadius, AppRadii.card);
      await _pump(tester, group, tv: true);
      expect(groupMaterial().clipBehavior, Clip.none);
      expect(groupMaterial().borderRadius, AppRadii.listRow);
    });

    testWidgets('issue 30: a focused TV settings row keeps its full painted target inside its layout', (tester) async {
      const key = ValueKey('bounded-tv-row');
      await _pump(tester, SettingsLinkRow(key: key, title: '首选直播平台', onTap: () {}), tv: true, width: 1280);
      final row = find.byKey(key);
      final ink = find.descendant(of: row, matching: find.byType(InkWell));
      Focus.of(tester.element(find.descendant(of: ink, matching: find.byType(LayoutBuilder)).first)).requestFocus();
      await tester.pumpAndSettle();
      final available = tester.getRect(row);
      final target = tester.getRect(ink);
      expect(target.left, greaterThanOrEqualTo(available.left));
      expect(target.right, lessThanOrEqualTo(available.right));
      expect(target.top, greaterThanOrEqualTo(available.top));
      expect(target.bottom, lessThanOrEqualTo(available.bottom));
    });

    testWidgets('issue 30: focused row ink does not paint a rectangular background outside its rounded frame', (
      tester,
    ) async {
      final boundary = GlobalKey();
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      await _pump(
        tester,
        RepaintBoundary(
          key: boundary,
          child: SettingsLinkRow(title: '首选直播平台', onTap: () {}),
        ),
        tv: true,
      );
      final ink = find.byType(InkWell);
      Focus.of(tester.element(find.descendant(of: ink, matching: find.byType(LayoutBuilder)).first)).requestFocus();
      await tester.pumpAndSettle();
      final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final alpha = (await tester.runAsync(() async {
        final image = await render.toImage();
        final bytes = (await image.toByteData())!;
        final corner = bytes.getUint8((image.width + 1) * 4 + 3);
        image.dispose();
        return corner;
      }))!;
      expect(alpha, 0, reason: 'the extreme corner is outside the rounded row and focus frame');
    });

    testWidgets('explanations: three lines (A01.4 c2), secondary colour above 4.5:1 on the card', (tester) async {
      await _pump(
        tester,
        SettingsGroup(
          children: [SettingsLinkRow(title: '外观', subtitle: '主题模式和颜色、加载动画、房间卡片、列表间距、语言、字体和文字大小' * 3, onTap: () {})],
        ),
      );
      final text = tester.widget<HighlightedText>(find.byType(HighlightedText).last);
      expect(text.maxLines, 3);
      expect(text.explanation, isTrue);
      for (final seed in [LiveTheme.brandBlue, LiveTheme.legacyBlue, Colors.orange, Colors.teal]) {
        for (final brightness in Brightness.values) {
          final scheme = ColorScheme.fromSeed(
            seedColor: seed,
            brightness: brightness,
            dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
          );
          expect(_contrast(scheme.onSurfaceVariant, scheme.surfaceContainerLow), greaterThanOrEqualTo(4.5));
          expect(_contrast(scheme.primary, scheme.surface), greaterThanOrEqualTo(4.5), reason: '$seed $brightness');
        }
      }
    });

    testWidgets('an explanation may show whole (a folder path, U.7b c3)', (tester) async {
      await _pump(
        tester,
        SettingsGroup(
          children: [
            SettingsSwitchRow(
              title: '同时录制弹幕',
              subtitle: '在录像旁保存同名 .xml 弹幕文件' * 4,
              subtitleMaxLines: null,
              value: false,
              onChanged: (_) {},
            ),
          ],
        ),
      );
      expect(tester.widget<HighlightedText>(find.byType(HighlightedText).last).maxLines, isNull);
    });

    testWidgets('the frame of settings-like pages: a centred 820 column, the title at the start, 48 high when short', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(900, 393)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Builder(
            builder: (context) => Scaffold(
              appBar: settingsPageAppBar(context, title: '录制设置', subtitle: '我的网盘'),
              body: const SettingsPageList(children: [SizedBox(key: ValueKey('c'), height: 40)]),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(AppBar)).height, 48);
      // 3.x's titles sat at the platform's place (the start on Android).
      expect(tester.getTopLeft(find.text('录制设置')).dx, lessThan(80));
      expect(find.text('我的网盘'), findsOneWidget);
      final column = tester.getRect(find.byKey(const ValueKey('c')));
      expect(column.width, readableContentMaxWidth);
      expect(column.left, closeTo((900 - readableContentMaxWidth) / 2, 1));
    });

    testWidgets('embedded SettingsPane binds AppBar title and actions to the centered 820px track', (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: SettingsPane(
            child: Builder(
              builder: (context) => Scaffold(
                appBar: settingsPageAppBar(
                  context,
                  title: '本地配置预览',
                  actions: [
                    IconButton(
                      key: const ValueKey('bound-action'),
                      onPressed: () {},
                      icon: const Icon(AppIcons.refresh),
                    ),
                  ],
                ),
                body: const SettingsPageList(children: [SizedBox(key: ValueKey('track'), height: 40)]),
              ),
            ),
          ),
        ),
      );
      final track = tester.getRect(find.byKey(const ValueKey('track')));
      final action = tester.getRect(find.byKey(const ValueKey('bound-action')));
      final title = tester.getRect(find.text('本地配置预览'));
      expect(track.width, readableContentMaxWidth);
      expect(title.left, greaterThanOrEqualTo(track.left - 1));
      expect(action.right, lessThanOrEqualTo(track.right + 1), reason: 'action stays flush with 820px track');
    });

    testWidgets('SettingsDisclosureGroup unmounts collapsed children and reveals them on tap', (tester) async {
      await _pump(
        tester,
        const SettingsDisclosureGroup(
          toggleKey: ValueKey('adv-toggle'),
          collapsedTitle: '展开高级选项',
          expandedTitle: '收起高级选项',
          badge: '高级',
          children: [
            SettingsGroup(
              children: [SettingsRow(key: ValueKey('adv-row'), title: '高级参数')],
            ),
          ],
        ),
      );
      expect(find.byKey(const ValueKey('adv-row')), findsNothing);
      expect(find.text('展开高级选项'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('adv-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('adv-row')), findsOneWidget);
      expect(find.text('收起高级选项'), findsOneWidget);
    });

    testWidgets('a switch row: a tap on the row switches; the thumb stays visible when on', (tester) async {
      var value = false;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => SettingsSwitchRow(
            key: const ValueKey('row'),
            title: '动态取色',
            value: value,
            onChanged: (next) => setState(() => value = next),
          ),
        ),
      );
      await tester.tap(find.text('动态取色'));
      await tester.pumpAndSettle();
      expect(value, isTrue);
      final toggle = tester.widget<Switch>(find.byType(Switch));
      expect(toggle.value, isTrue);
      // No primary-on-primary thumb (3.x activeThumbColor: primary, U.4f).
      expect(toggle.activeThumbColor, isNull);
    });

    testWidgets('disabled: greyed, the reason replaces the explanation, taps ignored', (tester) async {
      var taps = 0;
      await _pump(
        tester,
        SettingsLinkRow(
          title: '主题颜色',
          subtitle: '切换软件的主题颜色',
          enabled: false,
          disabledReason: '动态取色开着',
          onTap: () => taps++,
        ),
      );
      expect(find.text(withoutOrphan('动态取色开着')), findsOneWidget);
      expect(find.text('切换软件的主题颜色'), findsNothing);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.38);
      await tester.tap(find.text('主题颜色'), warnIfMissed: false);
      expect(taps, 0);
    });

    testWidgets('busy: a spinner at the end, taps ignored', (tester) async {
      var taps = 0;
      await _pump(tester, SettingsLinkRow(title: '清空本地缓存', busy: true, onTap: () => taps++), settle: false);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(AppIcons.navigate), findsNothing);
      await tester.tap(find.text('清空本地缓存'));
      expect(taps, 0);
    });

    testWidgets('the value moves under the title when narrow or with 1.5× text', (tester) async {
      Widget row() => SettingsLinkRow(title: '主题模式', subtitle: '切换系统/亮色/暗色模式', value: '跟随系统', onTap: () {});
      await _pump(tester, row());
      expect(tester.getTopLeft(find.text('跟随系统')).dy, lessThan(tester.getBottomLeft(find.text('主题模式')).dy + 20));
      expect(tester.getTopLeft(find.text('跟随系统')).dx, greaterThan(tester.getTopRight(find.text('主题模式')).dx));
      await _pump(tester, row(), textScale: 1.5);
      expect(
        tester.getTopLeft(find.text('跟随系统')).dy,
        greaterThan(tester.getBottomLeft(find.text(withoutOrphan('切换系统/亮色/暗色模式'))).dy),
      );
      await _pump(tester, row(), width: 340);
      expect(
        tester.getTopLeft(find.text('跟随系统')).dy,
        greaterThan(tester.getBottomLeft(find.text(withoutOrphan('切换系统/亮色/暗色模式'))).dy),
      );
    });

    testWidgets('a lone chevron stays at the end when narrow or with 1.5× text (A04.1)', (tester) async {
      Widget row() => SettingsLinkRow(title: '外观', subtitle: '主题模式和颜色', onTap: () {});
      for (final (width, scale) in [(340.0, 1.0), (400.0, 1.5)]) {
        await _pump(tester, row(), width: width, textScale: scale);
        final chevron = tester.getRect(find.byIcon(AppIcons.navigate));
        expect(chevron.left, greaterThan(tester.getTopRight(find.text('外观')).dx), reason: '$width × $scale');
        expect(
          chevron.top,
          lessThan(tester.getBottomLeft(find.text(withoutOrphan('主题模式和颜色'))).dy),
          reason: '$width × $scale',
        );
      }
    });

    testWidgets('a counter: − and + with names, the number opens its dialog, ends disable', (tester) async {
      final calls = <String>[];
      await _pump(
        tester,
        SettingsCounterRow(
          title: '列间距 (横向)',
          value: '0 px',
          decreaseTooltip: '减小',
          increaseTooltip: '增大',
          onDecrease: null,
          onIncrease: () => calls.add('+'),
          onValueTap: () => calls.add('value'),
        ),
      );
      final buttons = find.byType(IconButton);
      expect(tester.getTopLeft(buttons.first).dx, lessThan(tester.getTopLeft(find.text('0 px')).dx));
      expect(tester.getTopLeft(buttons.last).dx, greaterThan(tester.getTopLeft(find.text('0 px')).dx));
      expect(find.byTooltip('减小'), findsOneWidget);
      expect(tester.widget<IconButton>(buttons.first).onPressed, isNull);
      await tester.tap(buttons.last);
      await tester.tap(find.text('0 px'));
      expect(calls, ['+', 'value']);
    });

    testWidgets('a slider: the value in a pill, the slider under the text, an example below', (tester) async {
      double? moved;
      await _pump(
        tester,
        SettingsSliderRow(
          title: '文字大小',
          value: 1,
          min: 0.5,
          max: 2,
          label: '100%',
          marks: const [0.5, 1, 2],
          onChanged: (value) => moved = value,
          below: const Text('示例'),
        ),
      );
      expect(find.text('100%'), findsOneWidget);
      expect(tester.getTopLeft(find.byType(Slider)).dy, greaterThan(tester.getTopLeft(find.text('文字大小')).dy));
      expect(tester.getTopLeft(find.text('示例')).dy, greaterThan(tester.getTopLeft(find.byType(Slider)).dy));
      await tester.tap(find.byType(Slider));
      expect(moved, isNotNull);
    });

    testWidgets('chips: the chosen one is filled; a tap picks', (tester) async {
      String? picked;
      await _pump(
        tester,
        SettingsChipsRow<String>(
          title: '卡片布局',
          options: const [(value: 'cover', label: '封面卡片', key: null), (value: 'compact', label: '紧凑信息行', key: null)],
          selected: 'cover',
          onSelected: (value) => picked = value,
        ),
      );
      // The one chip of the app (U.1c c13).
      final chips = tester.widgetList<AppChip>(find.byType(AppChip)).toList();
      expect(chips.map((chip) => chip.selected), [true, false]);
      await tester.tap(find.text('紧凑信息行'));
      expect(picked, 'compact');
    });

    testWidgets('search words are marked; keyboard and TV focus draw the frame', (tester) async {
      await _pump(
        tester,
        SettingsHighlight(
          words: const ['字体'],
          child: SettingsLinkRow(title: '更换弹幕字体', onTap: () {}),
        ),
      );
      final rich = tester.widget<RichText>(
        find.descendant(of: find.byType(HighlightedText), matching: find.byType(RichText)),
      );
      final outer = (rich.text as TextSpan).children!.single as TextSpan;
      final spans = outer.children!.cast<TextSpan>();
      expect(spans.map((span) => span.text), ['更换弹幕', '字体']);
      expect(spans.last.style!.backgroundColor, isNotNull);

      await _pump(tester, SettingsLinkRow(title: '外观', onTap: () {}), tv: true);
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final frame = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where(
            (box) => box.position == DecorationPosition.foreground && (box.decoration as BoxDecoration).border != null,
          );
      expect(frame, isNotEmpty);
    });
  });

  group('colour picker (U.6b c10)', () {
    const labels = LiveColorPickerLabels(
      recommended: '推荐',
      primary: '常用色',
      accent: '鲜艳色',
      wheel: '调色盘',
      shades: '选择色阶',
      opacity: '选择透明度',
      code: 'RGB 颜色代码',
      invalidCode: '代码不对',
    );

    testWidgets('recommended first with the brand blue; shades; the code is checked', (tester) async {
      final changes = <Color>[];
      final key = GlobalKey<LiveColorPickerState>();
      await _pump(
        tester,
        LiveColorPicker(key: key, color: LiveTheme.legacyBlue, labels: labels, onChanged: changes.add),
      );
      expect(find.text('推荐'), findsOneWidget);
      // 3.x's blue is in the recommended list: that tab opens with it ticked.
      expect(
        find.descendant(of: find.byKey(const ValueKey('color-recommended-8')), matching: find.byType(Icon)),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('color-recommended-0')));
      await tester.pumpAndSettle();
      expect(changes.last, LiveTheme.brandBlue);
      expect(find.text('#2E6FE0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('color-shade-0')));
      await tester.pumpAndSettle();
      expect(changes.last.computeLuminance(), greaterThan(LiveTheme.brandBlue.computeLuminance()));

      await tester.tap(find.byKey(const ValueKey('color-tab-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('color-accent-0')));
      await tester.pumpAndSettle();
      expect(changes.last, Color(Colors.accents.first.toARGB32()));

      await tester.enterText(find.byKey(const ValueKey('color-code')), '#12');
      expect(key.currentState!.commit(), isNull);
      await tester.pump();
      expect(find.text('代码不对'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('color-code')), '0x009688');
      expect(key.currentState!.commit(), const Color(0xFF009688));
    });

    testWidgets('the wheel and the opacity', (tester) async {
      final changes = <Color>[];
      await _pump(
        tester,
        LiveColorPicker(color: const Color(0x802196F3), opacity: true, labels: labels, onChanged: changes.add),
      );
      expect(find.text('0x802196F3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('color-tab-3')));
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(find.byKey(const ValueKey('color-wheel-square'))) + const Offset(2, 2));
      await tester.pumpAndSettle();
      // Top left of the square: white.
      expect(changes.last.computeLuminance(), greaterThan(0.9));
      await tester.drag(find.byKey(const ValueKey('color-opacity')), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(changes.last.a, lessThan(0.1));
    });

    test('codes', () {
      expect(parseColorCode('2196F3'), LiveTheme.legacyBlue);
      expect(parseColorCode('#802196F3'), LiveTheme.legacyBlue);
      expect(parseColorCode('#802196F3', opacity: true), const Color(0x802196F3));
      expect(parseColorCode('xyz'), isNull);
      expect(formatColorCode(LiveTheme.brandBlue), '#2E6FE0');
      expect(formatColorCode(LiveTheme.brandBlue, opacity: true), '0xFF2E6FE0');
      expect(LivePalettes.recommended.first.$2, LiveTheme.brandBlue);
      expect(LivePalettes.recommended, hasLength(15));
      expect(LivePalettes.shadesOf(LiveTheme.brandBlue), hasLength(10));
      expect(LivePalettes.shadesOf(LiveTheme.brandBlue)[5], LiveTheme.brandBlue);
    });
  });

  group('theme (U.6b C-3, C-4, C-5)', () {
    test('fidelity keeps the chosen colour as the primary; the brand blue reads with white text', () {
      const theme = LiveTheme(primaryColor: LiveTheme.brandBlue, schemeVariant: DynamicSchemeVariant.fidelity);
      final light = theme.light.colorScheme;
      expect(_contrast(light.primary, light.onPrimary), greaterThanOrEqualTo(4.5));
      // Tonal spot turned 3.x's blue grey (#36618E); fidelity stays close.
      final hue = HSVColor.fromColor(light.primary).hue;
      expect((hue - HSVColor.fromColor(LiveTheme.brandBlue).hue).abs(), lessThan(10));
      final tonal = const LiveTheme(primaryColor: LiveTheme.legacyBlue).light.colorScheme.primary;
      expect(HSVColor.fromColor(tonal).saturation, lessThan(HSVColor.fromColor(light.primary).saturation));
    });

    test('pure black darkens only the dark theme', () {
      const theme = LiveTheme(primaryColor: LiveTheme.brandBlue, pureBlack: true);
      expect(theme.dark.colorScheme.surface, LivePureBlack.surface);
      expect(theme.dark.colorScheme.surfaceContainerLow, LivePureBlack.containerLow);
      expect(theme.dark.scaffoldBackgroundColor, LivePureBlack.surface);
      expect(theme.light.colorScheme.surface, isNot(LivePureBlack.surface));
      final dynamic = LiveTheme(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.green, brightness: Brightness.dark),
        pureBlack: true,
      );
      expect(dynamic.dark.colorScheme.surface, LivePureBlack.surface);
      expect(theme, const LiveTheme(primaryColor: LiveTheme.brandBlue, pureBlack: true));
      expect(theme == const LiveTheme(primaryColor: LiveTheme.brandBlue), isFalse);
    });

    test("the app's text size multiplies the system's", () {
      const scaler = AppTextScaler(TextScaler.linear(1.3), 1.5);
      expect(scaler.scale(10), closeTo(19.5, 1e-9));
      expect(const AppTextScaler(TextScaler.noScaling, 0.5).scale(20), 10);
      expect(scaler, const AppTextScaler(TextScaler.linear(1.3), 1.5));
    });
  });

  group('A17.9: the TV look', () {
    testWidgets('a switch row toggles on OK/Select and leaves ←/→ free for TV navigation', (tester) async {
      var value = false;
      final changes = <bool>[];
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) => SettingsSwitchRow(
            title: '开关',
            value: value,
            onChanged: (next) => setState(() {
              changes.add(next);
              value = next;
            }),
          ),
        ),
        tv: true,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      for (final key in [LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.arrowLeft]) {
        await tester.sendKeyEvent(key);
        await tester.pump();
      }
      expect(changes, isEmpty, reason: 'bare Left/Right must not toggle switches on TV');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(changes, [true, false], reason: 'OK/Select flips switch on and off');
    });

    testWidgets('an option dialog under a presenter is asked of it', (tester) async {
      AppOptionRequest? asked;
      String? picked;
      await _pump(
        tester,
        AppOptionPresenter(
          present: (context, request) async {
            asked = request;
            return 'b';
          },
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showAppOptionDialog<String>(
                context: context,
                title: '选择',
                selected: 'a',
                options: const [
                  AppDialogOption(value: 'a', label: '甲'),
                  AppDialogOption(value: 'b', label: '乙', description: '说明'),
                ],
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(asked?.title, '选择');
      expect(asked?.selected, 'a');
      expect(
        [for (final option in asked!.options) (option.value, option.label, option.description)],
        [('a', '甲', null), ('b', '乙', '说明')],
      );
      expect(picked, 'b');
    });
  });
}
