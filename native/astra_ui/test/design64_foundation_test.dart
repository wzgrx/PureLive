import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

void main() {
  group('PureLive 6.4 tokens & WCAG AA contrast', () {
    test('all brightness x OLED x materiality tiers meet >= 4.5:1 text contrast', () {
      for (final brightness in Brightness.values) {
        for (final oled in const [false, true]) {
          for (final tier in MaterialityTier64.values) {
            for (final highContrast in const [false, true]) {
              final tokens = PureLiveTokens64.resolve(
                brightness: brightness,
                oled: oled && brightness == Brightness.dark,
                materiality: tier,
                highContrast: highContrast,
              );
              final minRatio = highContrast ? 7.0 : 4.5;
              expect(
                contrastRatio64(tokens.ink, tokens.canvas),
                greaterThanOrEqualTo(minRatio),
                reason: 'ink/canvas failed for $brightness oled=$oled tier=$tier hc=$highContrast',
              );
              expect(
                contrastRatio64(tokens.ink, tokens.surface),
                greaterThanOrEqualTo(minRatio),
                reason: 'ink/surface failed for $brightness oled=$oled tier=$tier hc=$highContrast',
              );
              expect(
                contrastRatio64(tokens.inkMuted, tokens.surface),
                greaterThanOrEqualTo(4.5),
                reason: 'inkMuted/surface failed for $brightness oled=$oled tier=$tier hc=$highContrast',
              );
              expect(
                contrastRatio64(tokens.accent, tokens.surface),
                greaterThanOrEqualTo(4.5),
                reason: 'accent/surface failed for $brightness oled=$oled tier=$tier hc=$highContrast',
              );
              expect(
                contrastRatio64(tokens.onAccent, tokens.accent),
                greaterThanOrEqualTo(4.5),
                reason: 'onAccent/accent failed for $brightness oled=$oled tier=$tier hc=$highContrast',
              );
            }
          }
        }
      }
    });

    test('cross-polarity lerp snaps without gray mid-frame', () {
      final light = PureLiveTokens64.resolve(brightness: Brightness.light);
      final dark = PureLiveTokens64.resolve(brightness: Brightness.dark, oled: true);
      expect(light.lerp(dark, 0.25).canvas, light.canvas);
      expect(light.lerp(dark, 0.49).canvas, light.canvas);
      expect(light.lerp(dark, 0.50).canvas, dark.canvas);
      expect(light.lerp(dark, 0.75).canvas, dark.canvas);
    });

    test('AstraTheme attaches PureLiveTokens64 with requested materiality', () {
      final theme = AstraTheme.build(
        brightness: Brightness.dark,
        oled: true,
        materiality: MaterialityTier64.frostedStatic,
      );
      final tokens = theme.extension<PureLiveTokens64>();
      expect(tokens, isNotNull);
      expect(tokens!.isOled, isTrue);
      expect(tokens.canvas, Colors.black);
      expect(tokens.materiality, MaterialityTier64.frostedStatic);
    });
  });

  group('PureLive 6.4 interaction & chrome widgets', () {
    testWidgets('SingleCursorTabBar64 switches index smoothly and invokes callback', (tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, setState) => SingleCursorTabBar64(
                  selectedIndex: selected,
                  onSelect: (i) => setState(() => selected = i),
                  items: const [
                    CursorTabItem64(id: 't0', key: ValueKey('t0'), label: '已开播'),
                    CursorTabItem64(id: 't1', key: ValueKey('t1'), label: '录播'),
                    CursorTabItem64(id: 't2', key: ValueKey('t2'), label: '未开播'),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('t2')));
      await tester.pumpAndSettle();
      expect(selected, 2);
    });

    testWidgets('FeedbackIslandHost64 displays below top clearance and triggers undo', (tester) async {
      bool undone = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: FeedbackIslandHost64(
            child: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () {
                      FeedbackIslandHost64.show(
                        ctx,
                        '已移动关注按钮',
                        actionLabel: '撤销',
                        onAction: () => undone = true,
                      );
                    },
                    child: const Text('Trigger'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Trigger'));
      await tester.pumpAndSettle();
      expect(find.text('已移动关注按钮'), findsOneWidget);
      final rect = tester.getRect(find.text('已移动关注按钮'));
      expect(rect.top, greaterThanOrEqualTo(58.0));
      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(undone, isTrue);
      expect(find.text('已移动关注按钮'), findsNothing);
    });

    testWidgets('FollowingView keeps header lanes symmetrically centered at 393dp and overflow-free at 320dp 1.35x', (tester) async {
      Future<void> pumpAt(Size size, double scale) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            builder: (ctx, child) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: FollowingView(
                rooms: const [
                  FollowRoom(
                    id: 'r1',
                    title: '星海漫游直播间',
                    host: '阿澈',
                    platform: '哔哩哔哩',
                    lane: FollowLane.live,
                    audience: '2.4万',
                  ),
                ],
                onSearch: () {},
                onOpen: (_) {},
                onRefresh: () {},
                onMenu: () {},
                onTags: (_, {required remove}) async => true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpAt(const Size(393, 852), 1.0);
      expect(tester.takeException(), isNull);
      final liveRect = tester.getRect(find.byKey(const ValueKey('lane-live')));
      final offlineRect = tester.getRect(find.byKey(const ValueKey('lane-offline')));
      final tabsCenterX = (liveRect.left + offlineRect.right) * 0.5;
      expect((tabsCenterX - 393 / 2).abs(), lessThanOrEqualTo(8.0));

      await pumpAt(const Size(320, 680), 1.35);
      expect(tester.takeException(), isNull);
    });

    testWidgets('LocalMessageBar respects InteractionConfig64 leftHandArc mirroring', (tester) async {
      Future<double> sendButtonCenterX(bool leftHand) async {
        tester.view.physicalSize = const Size(393, 200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: AstraTheme.build(brightness: Brightness.light),
            home: InteractionConfig64(
              data: InteractionConfigData64(leftHandArc: leftHand),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: LocalMessageBar(onSend: (_) {}),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        return tester.getCenter(find.byKey(const ValueKey('local-composer-send'))).dx;
      }

      final rightHandX = await sendButtonCenterX(false);
      final leftHandX = await sendButtonCenterX(true);
      expect(rightHandX, greaterThan(393 * 0.7));
      expect(leftHandX, lessThan(393 * 0.3));
    });
  });
}
