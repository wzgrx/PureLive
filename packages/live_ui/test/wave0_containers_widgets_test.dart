import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('Container 1: AppAnchoredMenu & StreamMenuButton', () {
    testWidgets('onVideo: true forces Dark Theater elevated surface even in Light Mode', (tester) async {
      tester.view
        ..physicalSize = const Size(400, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: Center(
              child: StreamMenuButton(
                label: '原画',
                entries: const ['原画', '蓝光', '本房间线路恢复自动选择'],
                current: 0,
                resetIndex: 2,
                onVideo: true,
                tooltip: '画质',
                onSelected: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(StreamMenuButton));
      await tester.pumpAndSettle();

      final item = find.byKey(const ValueKey('stream-menu-item-0'));
      final resetItem = find.byKey(const ValueKey('stream-menu-item-2'));
      final material = tester.widget<Material>(find.ancestor(of: item, matching: find.byType(Material)).first);
      expect(material.color, LiveColorTokens.darkTheater.elevated);
      final shape = material.shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, AppRadii.menu);
      expect(shape.side.width, 1);

      // Selected highlight pill spans the full menu width (not shrinking to short text)
      // and pins the trailing checkmark to the end edge.
      final pill = find.descendant(of: item, matching: find.byType(DecoratedBox)).first;
      expect(tester.getRect(pill).width, closeTo(tester.getRect(resetItem).width - 12, 0.5));
      final check = tester.widget<Icon>(find.byIcon(AppIcons.selected));
      expect(check.size, AppIconSizes.md);
      expect(tester.getRect(find.byIcon(AppIcons.selected)).right, closeTo(tester.getRect(pill).right - 8, 1));
      final selectedLabel = tester.widget<Text>(find.descendant(of: item, matching: find.text('原画')));
      final blendedBg = Color.alphaBlend(LiveColorTokens.darkTheater.brandSoft, LiveColorTokens.darkTheater.elevated);
      final fgLum = selectedLabel.style!.color!.computeLuminance();
      final bgLum = blendedBg.computeLuminance();
      final ratio = (fgLum > bgLum ? fgLum + 0.05 : bgLum + 0.05) / (fgLum > bgLum ? bgLum + 0.05 : fgLum + 0.05);
      expect(ratio, greaterThanOrEqualTo(4.5), reason: 'selected Dark Theater menu row must pass WCAG AA');
      expect(find.byIcon(AppIcons.restoreDefault), findsOneWidget);
      expect(find.byType(PopupMenuDivider), findsOneWidget);
    });

    testWidgets('sectionTitle, trailing metadata, and 2-line descriptions expand cleanly at 2x text scale', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(400, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => TextButton(
                  onPressed: () => unawaited(
                    AppAnchoredMenu.show<int>(
                      context,
                      selected: 0,
                      entries: const [
                        AppMenuEntry(
                          key: ValueKey('q0'),
                          value: 0,
                          sectionTitle: '画质选择',
                          label: '原画 1080P60',
                          description: '高帧率原画流，推荐 Wi-Fi 观看',
                          trailing: Text('8.4M'),
                        ),
                        AppMenuEntry(key: ValueKey('q1'), value: 1, reset: true, label: '恢复自动选择'),
                      ],
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('画质选择'), findsOneWidget);
      expect(find.text('8.4M'), findsOneWidget);
      expect(find.byIcon(AppIcons.restoreDefault), findsOneWidget);
    });
  });

  group('Container 2: AppDrawerPanel & PanelHeader', () {
    testWidgets('forcedDark compact sheet renders Dark Theater surface and drag handle in Light Mode', (tester) async {
      tester.view
        ..physicalSize = const Size(393, 852)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  AppDrawerPanel.show<void>(
                    context,
                    forcedDark: true,
                    builder: (_) => const PanelFrame(
                      expand: false,
                      header: PanelHeader(title: '画质与线路', subtitle: '当前：原画 · 线路 1'),
                      child: SizedBox(height: 120, child: Center(child: Text('内容'))),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('panel-drag-handle')), findsOneWidget);
      expect(find.byKey(const ValueKey('panel-subtitle')), findsOneWidget);
      final titleContext = tester.element(find.byKey(const ValueKey('panel-title')));
      expect(Theme.of(titleContext).brightness, Brightness.dark);
      expect(LiveColorTokens.of(titleContext).surface, LiveColorTokens.darkTheater.surface);
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, LiveColorTokens.darkTheater.surface);
    });

    testWidgets(
      'RTL wide side drawer docks on the left edge with directional start corners and respects reduced motion',
      (tester) async {
        tester.view
          ..physicalSize = const Size(1024, 700)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: const LiveTheme().light,
            builder: (context, child) => Directionality(
              textDirection: TextDirection.rtl,
              child: MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => unawaited(
                    AppDrawerPanel.show<void>(
                      context,
                      forcedDark: true,
                      builder: (_) => const PanelFrame(
                        header: PanelHeader(title: 'RTL Panel'),
                        child: SizedBox.expand(),
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pump();
        // With disableAnimations: true the drawer appears immediately on frame 1.
        final panelFinder = find.byKey(const ValueKey('side-panel'));
        expect(panelFinder, findsOneWidget);
        final rect = tester.getRect(panelFinder);
        expect(rect.left, 0, reason: 'centerEnd in RTL is the left edge');
        expect(rect.width, sidePanelWidth);
        final material = tester.widget<Material>(
          find.descendant(of: panelFinder, matching: find.byType(Material)).first,
        );
        expect(material.color, LiveColorTokens.darkTheater.surface);
        final shape = material.shape! as RoundedRectangleBorder;
        expect(shape.borderRadius, AppRadii.panelSideDirectional);
        expect(shape.side.color, LiveColorTokens.darkTheater.borderSubtle);
      },
    );
  });

  group('Container 3: AppModalDialog, CardDialog & DialogButtonsTheme', () {
    testWidgets('auto-divided scrollable body shows bottom divider on open and top divider once scrolled', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(500, 360)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  showAppDialog<void>(
                    context: context,
                    builder: (dialogContext) => AppModalDialog(
                      title: '长内容弹窗',
                      content: Column(
                        children: [for (var i = 0; i < 30; i++) SizedBox(height: 36, child: Text('条目 $i'))],
                      ),
                      actions: [
                        const DialogCancelButton(),
                        DialogActionButton(label: '保存', onPressed: () => Navigator.pop(dialogContext)),
                      ],
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      Color topDivider() => tester.widget<Divider>(find.byKey(const ValueKey('app-dialog-top-divider'))).color!;
      Color bottomDivider() => tester.widget<Divider>(find.byKey(const ValueKey('app-dialog-bottom-divider'))).color!;
      final border = LiveColorTokens.fromTheme(const LiveTheme().light).borderSubtle;

      expect(topDivider(), Colors.transparent);
      expect(bottomDivider(), border);

      await tester.drag(find.byKey(const ValueKey('app-dialog-body')), const Offset(0, -160));
      await tester.pumpAndSettle();
      expect(topDivider(), border);
      expect(bottomDivider(), border);
    });

    testWidgets('forcedDark dialog renders Dark Theater surface and RTL icon padding sits on the start side', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          builder: (context, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => unawaited(
                  showAppDialog<void>(
                    context: context,
                    forcedDark: true,
                    builder: (_) => const AppModalDialog(
                      title: '音量增益',
                      icon: AppIcons.settings,
                      message: '调节当前房间音量偏移',
                      actions: [DialogCancelButton()],
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final material = tester.widget<Material>(
        find.descendant(of: find.byType(Dialog), matching: find.byType(Material)).first,
      );
      expect(material.color, LiveColorTokens.darkTheater.elevated);
      // In RTL, the leading icon sits to the right (start) of the title.
      expect(
        tester.getCenter(find.byIcon(AppIcons.settings)).dx,
        greaterThan(tester.getCenter(find.byKey(const ValueKey('app-dialog-title'))).dx),
      );
    });

    testWidgets('CardDialog uses unified 12 px action buttons and 14 px subtitle/detail text', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: CardDialog(
              leading: const SizedBox.square(dimension: 24),
              title: '星辰大海',
              subtitle: '哔哩哔哩 · 10086',
              detail: '2 小时前看过',
              body: '深夜巅峰排位赛',
              closeLabel: '关闭',
              actions: [
                [CardDialogAction(key: const ValueKey('act'), label: '复制链接', icon: AppIcons.share, onPressed: () {})],
              ],
            ),
          ),
        ),
      );
      final button = tester.widget<OutlinedButton>(find.byKey(const ValueKey('act')));
      final shape = button.style!.shape!.resolve({})! as RoundedRectangleBorder;
      expect(shape.borderRadius, AppRadii.button);
      final detail = tester.widget<Text>(find.byKey(const ValueKey('card-dialog-detail')));
      expect(detail.style!.fontSize, 14);
    });

    testWidgets('DialogButtonsTheme unifies shape (12 px) and text (14/w600) across all 4 button types', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: DialogButtonsTheme(
              child: Wrap(
                children: [
                  TextButton(onPressed: () {}, child: const Text('T')),
                  FilledButton(onPressed: () {}, child: const Text('F')),
                  OutlinedButton(onPressed: () {}, child: const Text('O')),
                  ElevatedButton(onPressed: () {}, child: const Text('E')),
                ],
              ),
            ),
          ),
        ),
      );
      final theme = Theme.of(tester.element(find.text('E')));
      for (final style in [
        theme.textButtonTheme.style!,
        theme.filledButtonTheme.style!,
        theme.outlinedButtonTheme.style!,
        theme.elevatedButtonTheme.style!,
      ]) {
        expect((style.shape!.resolve({})! as RoundedRectangleBorder).borderRadius, AppRadii.button);
        expect(style.textStyle!.resolve({})!.fontSize, 14);
        expect(style.textStyle!.resolve({})!.fontWeight, FontWeight.w600);
      }
    });
  });

  group('Core Shared Widget Fixes', () {
    testWidgets('PipDanmakuPreview inherits DefaultTextStyle fontFamily when fontFamily is omitted', (tester) async {
      late ({String? fontFamily, List<String>? fontFamilyFallback}) resolved;
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme(fontFamily: 'NotoSansCJKTest').light,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Builder(
                builder: (context) {
                  resolved = PipDanmakuPreview.resolveFont(context);
                  return const SizedBox(
                    width: 360,
                    child: PipDanmakuPreview(
                      enabled: true,
                      label: '小窗弹幕预览',
                      disabledLabel: '小窗弹幕已关闭',
                      opacity: 0.9,
                      fontSize: 14,
                      fontWeight: 600,
                      speed: 90,
                      area: 0.5,
                      maxVisible: 4,
                      emitInterval: 0.35,
                      fps: 30,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(resolved.fontFamily, 'NotoSansCJKTest');
      expect(find.descendant(of: find.byType(PipDanmakuPreview), matching: find.byType(CustomPaint)), findsOneWidget);
    });

    testWidgets('QrCodeCard dark mode uses high-contrast dark ink on white veil; light QrCodeWidget has 1 px border', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          darkTheme: const LiveTheme().dark,
          themeMode: ThemeMode.dark,
          home: Scaffold(
            body: QrCodeCard(
              data: 'https://example.com',
              status: QrCodeStatus.failed,
              message: '加载失败',
              actionLabel: '重试',
              onAction: () {},
            ),
          ),
        ),
      );
      final failIcon = tester.widget<Icon>(find.byIcon(AppIcons.qrCardFailed));
      expect(failIcon.color, QrColors.errorInk);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().dark,
          home: const Scaffold(
            body: QrCodeCard(data: 'https://example.com', status: QrCodeStatus.loading, message: '加载中'),
          ),
        ),
      );
      final spinner = tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
      expect(spinner.color, QrColors.ink);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: const Scaffold(
            body: Center(child: QrCodeWidget(data: 'https://example.com')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final box = tester.widget<Container>(
        find.descendant(of: find.byType(QrCodeWidget), matching: find.byType(Container)).first,
      );
      expect((box.decoration! as BoxDecoration).border, isNotNull);
    });

    testWidgets('CommonAvatar clamps fallback initial with TextScaler.noScaling at 2x system scale', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: const MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: Center(
                child: CommonAvatar(avatarUrl: '', fallbackName: '星辰', dense: true),
              ),
            ),
          ),
        ),
      );
      final text = tester.widget<Text>(find.text('星'));
      expect(text.textScaler, TextScaler.noScaling);
      expect(tester.getSize(find.byType(CommonAvatar)), const Size(34, 34));
      expect(tester.takeException(), isNull);
    });

    testWidgets('EmoteText scales inline emote height proportionally via MediaQuery.textScalerOf', (tester) async {
      final segment = ChatEmoteSegment(url: '', alt: '[e]', asset: PlatformLogos.assetFor('douyu'));
      Future<double> emoteHeight(double scale) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: const LiveTheme().light,
            home: MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                body: EmoteText([const ChatTextSegment('hi '), segment], style: const TextStyle(fontSize: 14)),
              ),
            ),
          ),
        );
        final box = tester.widget<SizedBox>(
          find.descendant(of: find.byType(EmoteText), matching: find.byType(SizedBox)).first,
        );
        return box.height!;
      }

      final h1 = await emoteHeight(1);
      final h2 = await emoteHeight(2);
      expect(h2, closeTo(h1 * 2, 0.01));
    });

    testWidgets('FocusRing is strictly gated by FocusHighlightMode.traditional', (tester) async {
      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
      addTearDown(() => FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic);
      final node = FocusNode();
      addTearDown(node.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Scaffold(
            body: Center(
              child: FocusRing(
                child: Focus(focusNode: node, child: const SizedBox(width: 80, height: 40)),
              ),
            ),
          ),
        ),
      );
      node.requestFocus();
      await tester.pump();
      Finder paintedRing() =>
          find.byWidgetPredicate((w) => w is CustomPaint && w.foregroundPainter is FocusRingPainter);
      expect(paintedRing(), findsNothing, reason: 'touch highlight mode must never paint focus halo');

      FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
      await tester.pump();
      expect(paintedRing(), findsOneWidget);
    });

    testWidgets('LoadingStyles native loaders respect MediaQuery.disableAnimationsOf', (tester) async {
      final colors = const LiveTheme().light.colorScheme;
      for (final key in LoadingStyles.keys) {
        await tester.pumpWidget(
          MaterialApp(
            theme: const LiveTheme().light,
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: Center(
                  child: LoadingStyles.build(key, color: colors.primary, size: 32, colors: colors),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull, reason: key);
      }
      // DefaultLoadingIndicator specifically freezes rotation at 0.25 under disableAnimations.
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: DefaultLoadingIndicator(color: Colors.blue, size: 32),
          ),
        ),
      );
      final rot = tester.widget<RotationTransition>(find.byType(RotationTransition));
      final before = rot.turns.value;
      await tester.pump(const Duration(milliseconds: 300));
      expect(rot.turns.value, before);
    });

    testWidgets('HighlightedText highlights accurately across multiple wordJoiner characters (replaceAll fix)', (
      tester,
    ) async {
      const multiJoiner = '第一段$wordJoiner内容\n第二段$wordJoiner目标词在这里';
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: const Scaffold(
            body: HighlightedText(multiJoiner, words: ['目标词'], style: TextStyle()),
          ),
        ),
      );
      final rich = tester.widget<RichText>(
        find.descendant(of: find.byType(HighlightedText), matching: find.byType(RichText)),
      );
      final outer = (rich.text as TextSpan).children!.single as TextSpan;
      final spans = outer.children!.cast<TextSpan>();
      final highlighted = spans.where((s) => s.style?.backgroundColor != null).map((s) => s.text).toList();
      expect(highlighted, ['目标词']);
    });

    testWidgets('SettingsSliderRow is RTL-safe and renders end-aligned tabular value pill without overlap', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: const LiveTheme().light,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SizedBox(
                width: 380,
                child: SettingsSliderRow(
                  title: '音量增益',
                  subtitle: '调节当前房间相对音量偏移',
                  value: -6,
                  min: -12,
                  max: 12,
                  label: '-6.0 dB',
                  marks: const [-12, 0, 12],
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final pill = tester.getRect(find.byKey(const ValueKey('settings-slider-pill')));
      final subtitle = tester.getRect(find.text(withoutOrphan('调节当前房间相对音量偏移')));
      // In RTL, end-aligned pill sits to the LEFT of the subtitle without overlapping.
      expect(pill.right, lessThanOrEqualTo(subtitle.left));
      expect(find.byType(PositionedDirectional), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'SettingsLinkRow destructive: true tints title and icon in error red; SettingsSearchField handles 2x scale',
      (tester) async {
        final controller = TextEditingController(text: '弹幕');
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: const LiveTheme().light,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2)),
              child: Scaffold(
                body: Column(
                  children: [
                    SettingsSearchField(controller: controller, hint: '搜索设置', clearTooltip: '清除'),
                    SettingsLinkRow(title: '清空录制目录', icon: AppIcons.delete, destructive: true, onTap: () {}),
                  ],
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final error = Theme.of(tester.element(find.text('清空录制目录'))).colorScheme.error;
        expect(tester.widget<Icon>(find.byIcon(AppIcons.delete)).color, error);
        // Verify FocusRing wraps non-TV SettingsRow.
        expect(find.byType(FocusRing), findsOneWidget);
      },
    );
  });
}
