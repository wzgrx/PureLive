import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/studio64/ext_craft_motion.dart';
import 'package:purelive_astra_ui/src/studio64/ext_multiclient_chrome.dart';
import 'package:purelive_astra_ui/studio64.dart' show SurfaceSpec64;

SurfaceSpec64 _makeSpec(
  String id, {
  String profile = 'android',
  String stage = 'main',
  double width = 393,
  double height = 852,
  bool dark = true,
  String group = 'craft64',
}) {
  final key = stage == 'main' ? '$id--$profile' : '$id--$profile--$stage';
  return SurfaceSpec64(
    [key, width, height, dark, 'extension', id, stage, ''],
    {
      'title': id,
      'group': group,
      'modes': {
        'main': {'name': id},
      },
    },
  );
}

Future<({List<String> toasts, List<String> navs, int backs})> _mount(
  WidgetTester tester,
  SurfaceSpec64 spec, {
  required Widget? Function(
    BuildContext context,
    SurfaceSpec64 spec, {
    required VoidCallback onBack,
    required ValueChanged<String> onNavigate,
    required ValueChanged<String> onToast,
  })
  builder,
  bool oled = false,
}) async {
  tester.view.physicalSize = Size(spec.width, spec.height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final toasts = <String>[];
  final navs = <String>[];
  var backs = 0;

  await tester.pumpWidget(
    MaterialApp(
      theme: AstraTheme.build(
        brightness: spec.dark ? Brightness.dark : Brightness.light,
        oled: oled,
        television: spec.tv,
      ),
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(spec.width, spec.height),
          textScaler: TextScaler.linear(spec.scale),
        ),
        child: InteractionConfig64(
          data: InteractionConfigData64(
            motionProfile: MotionProfile64.spring,
            materiality: MaterialityTier64.liquidGlass,
            television: spec.tv,
          ),
          child: Builder(
            builder: (ctx) =>
                builder(
                  ctx,
                  spec,
                  onBack: () => backs++,
                  onNavigate: navs.add,
                  onToast: toasts.add,
                ) ??
                const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (toasts: toasts, navs: navs, backs: backs);
}

void main() {
  testWidgets('Extension builders return null for unknown spec IDs', (
    tester,
  ) async {
    final unknown = _makeSpec('route.Unknown');
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (ctx) {
            expect(
              buildExtCraftMotion64(
                ctx,
                unknown,
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              ),
              isNull,
            );
            expect(
              buildExtMultiClientChrome64(
                ctx,
                unknown,
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              ),
              isNull,
            );
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });

  group('Zero overflow across all 8 identities x 6 target viewports', () {
    const viewports = [
      (profile: 'narrow', w: 320.0, h: 640.0, dark: false),
      (profile: 'large', w: 393.0, h: 852.0, dark: true),
      (profile: 'fold', w: 712.0, h: 840.0, dark: true),
      (profile: 'ipad', w: 1024.0, h: 768.0, dark: false),
      (profile: 'mac', w: 1280.0, h: 800.0, dark: true),
      (profile: 'tv', w: 1280.0, h: 720.0, dark: true),
    ];

    const craftIds = [
      'craft64.liquid_glass',
      'craft64.motion_physics',
      'craft64.dnd_zones',
      'craft64.theme_matrix',
    ];
    const clientIds = [
      'client.macos_window',
      'client.desktop_tray',
      'client.fold_ios_safe',
      'client.room_quick_switch',
    ];

    for (final vp in viewports) {
      for (final id in craftIds) {
        testWidgets('$id on ${vp.profile} (${vp.w.round()}x${vp.h.round()})', (
          tester,
        ) async {
          await _mount(
            tester,
            _makeSpec(
              id,
              profile: vp.profile,
              width: vp.w,
              height: vp.h,
              dark: vp.dark,
            ),
            builder: buildExtCraftMotion64,
          );
          expect(tester.takeException(), isNull);
        });
      }
      for (final id in clientIds) {
        testWidgets('$id on ${vp.profile} (${vp.w.round()}x${vp.h.round()})', (
          tester,
        ) async {
          await _mount(
            tester,
            _makeSpec(
              id,
              profile: vp.profile,
              width: vp.w,
              height: vp.h,
              dark: vp.dark,
              group: 'multiclient',
            ),
            builder: buildExtMultiClientChrome64,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('ext_craft_motion interactive controls', () {
    testWidgets('craft64.liquid_glass switches materiality & overVideo guard', (
      tester,
    ) async {
      final events = await _mount(
        tester,
        _makeSpec('craft64.liquid_glass', width: 1024, height: 768),
        builder: buildExtCraftMotion64,
      );
      expect(find.byType(LiquidGlassSurface64), findsOneWidget);

      await tester.tap(find.text('Ink 墨韵静态'));
      await tester.pumpAndSettle();
      expect(find.text('纯色高对比'), findsWidgets);
      expect(events.toasts.last, contains('Ink 墨韵静态'));

      await tester.tap(find.text('Refractive 液态折射'));
      await tester.pumpAndSettle();

      final sw = find.byKey(const ValueKey('craft-glass-overvideo-switch'));
      await tester.ensureVisible(sw);
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(find.textContaining('视频保护'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'craft64.motion_physics drives SingleCursor, NumberFlow, Async & Keyframes',
      (tester) async {
        await _mount(
          tester,
          _makeSpec('craft64.motion_physics', width: 1280, height: 800),
          builder: buildExtCraftMotion64,
        );
        expect(find.byType(SingleCursorTabBar64), findsNWidgets(2));
        expect(find.byType(NumberFlow64), findsNWidgets(2));
        expect(find.byType(AsyncActionButton64), findsOneWidget);

        // NumberFlow carry 99 -> 100
        await tester.tap(find.byKey(const ValueKey('carry-toggle')));
        await tester.pumpAndSettle();
        final carryState = tester.state<NumberFlow64State>(
          find.byKey(const ValueKey('motion-number-carry')),
        );
        expect(carryState.displayedParts.raw, '100 人气');

        // Unit transition 9,988 -> 1.0万
        await tester.tap(find.byKey(const ValueKey('unit-cycle')));
        await tester.pumpAndSettle();
        final unitState = tester.state<NumberFlow64State>(
          find.byKey(const ValueKey('motion-number-unit')),
        );
        expect(unitState.displayedParts.raw, '1.0万');

        // AsyncActionButton64 cycle idle -> busy -> done -> idle
        await tester.tap(find.byKey(const ValueKey('motion-async-btn')));
        await tester.pump(const Duration(milliseconds: 40));
        expect(find.text('状态: busy'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 140));
        expect(find.text('状态: done'), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 1000));
        await tester.pumpAndSettle();
        expect(find.text('状态: idle'), findsOneWidget);

        // Keyframe selector
        await tester.tap(find.byKey(const ValueKey('kf-cancel')));
        await tester.pumpAndSettle();
        expect(find.textContaining('反向回弹'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'craft64.dnd_zones enforces pin lock and required play/full slot guards',
      (tester) async {
        final events = await _mount(
          tester,
          _makeSpec('craft64.dnd_zones', width: 1024, height: 768),
          builder: buildExtCraftMotion64,
        );

        // Move switchRoom right
        await tester.tap(find.byKey(const ValueKey('dnd-move-right')));
        await tester.pumpAndSettle();
        expect(events.toasts.last, contains('兄弟位让位完成'));

        // Select pinned item and verify move rejection
        await tester.tap(find.byKey(const ValueKey('dnd-chip-lockPin')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('dnd-move-zone')));
        await tester.pumpAndSettle();
        expect(events.toasts.last, contains('Pin 锁定保护'));

        // Select required play slot and verify removal guard
        await tester.tap(find.byKey(const ValueKey('dnd-chip-play')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('dnd-try-remove')));
        await tester.pumpAndSettle();
        expect(events.toasts.last, contains('禁止移除 play / full'));

        // P2 guard: shifting unpinned 'quality' right into pinned 'lockPin' is rejected
        await tester.tap(find.byKey(const ValueKey('dnd-reset')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('dnd-chip-quality')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('dnd-move-right')));
        await tester.pumpAndSettle();
        expect(events.toasts.last, contains('禁止交换或挤占'));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('craft64.theme_matrix passes WCAG AA across all 4 themes', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec('craft64.theme_matrix', width: 1280, height: 800),
        builder: buildExtCraftMotion64,
      );
      expect(find.text('Light 浅色'), findsOneWidget);
      expect(find.text('Dark 深色'), findsOneWidget);
      expect(find.text('OLED 纯黑'), findsOneWidget);
      expect(find.textContaining('FAIL'), findsNothing);

      // Switch accent and HC polarity
      await tester.tap(find.byKey(const ValueKey('theme-accent-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('theme-hc-polarity')));
      await tester.pumpAndSettle();
      expect(find.textContaining('FAIL'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('ext_multiclient_chrome interactive controls', () {
    testWidgets(
      'client.macos_window preserves 78px traffic-light inset & shortcuts',
      (tester) async {
        await _mount(
          tester,
          _makeSpec(
            'client.macos_window',
            profile: 'mac',
            width: 1280,
            height: 800,
            group: 'multiclient',
          ),
          builder: buildExtMultiClientChrome64,
        );

        final inset = tester.getSize(
          find.byKey(const ValueKey('macos-traffic-inset')),
        );
        expect(inset.width, closeTo(78.0, 0.1));

        // ⌘K opens command palette
        await tester.tap(find.byKey(const ValueKey('macos-key-⌘K')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('macos-cmd-palette')), findsOneWidget);

        // ⌘R increments refresh counter
        await tester.tap(find.byKey(const ValueKey('macos-key-⌘R')));
        await tester.pumpAndSettle();
        final flowState = tester.state<NumberFlow64State>(
          find.byKey(const ValueKey('macos-refresh-count')),
        );
        expect(flowState.displayedParts.raw, '2 次');
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'client.desktop_tray toggles tray state, Wayland CSD & cursor auto-hide',
      (tester) async {
        await _mount(
          tester,
          _makeSpec(
            'client.desktop_tray',
            profile: 'windows',
            width: 1280,
            height: 800,
            group: 'multiclient',
          ),
          builder: buildExtMultiClientChrome64,
        );

        // Toggle mute via popup menu
        await tester.tap(find.byKey(const ValueKey('tray-menu-mute')));
        await tester.pumpAndSettle();
        expect(find.text('全部静音'), findsWidgets);

        // Toggle Wayland CSD comparison
        await tester.tap(find.byKey(const ValueKey('tray-wayland-csd-switch')));
        await tester.pumpAndSettle();
        expect(find.textContaining('系统冗余 SSD 标题栏'), findsOneWidget);

        // Step cursor auto-hide countdown 3 -> 0
        for (int i = 0; i < 3; i++) {
          await tester.tap(find.byKey(const ValueKey('cursor-step-down')));
          await tester.pumpAndSettle();
        }
        expect(find.text('指针已隐藏'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('cursor-wake-reset')));
        await tester.pumpAndSettle();
        expect(find.text('静止倒计时'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('client.fold_ios_safe switches Fold hinge & iOS safe modes', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec(
          'client.fold_ios_safe',
          profile: 'fold',
          width: 712,
          height: 840,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );

      expect(find.byKey(const ValueKey('fold-hinge-band')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('fold-posture-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fold-hinge-band')), findsOneWidget);

      // Switch to iPhone Dynamic Island mode
      await tester.tap(find.text('iPhone 灵动岛横竖屏安全区'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-island-band')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('ios-home-indicator-band')),
        findsOneWidget,
      );

      // Switch iPhone to Landscape
      await tester.tap(find.byKey(const ValueKey('ios-orientation-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ios-island-band')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'client.room_quick_switch exposes Level-1 switcher on wide desktop, compact gate on narrow phone, 150% boost & carousel',
      (tester) async {
        // Narrow phone keeps primary #365 switcher tucked in compact entry.
        await _mount(
          tester,
          _makeSpec(
            'client.room_quick_switch',
            profile: 'android',
            width: 393,
            height: 852,
            group: 'multiclient',
          ),
          builder: buildExtMultiClientChrome64,
        );
        expect(find.text('更多·切房'), findsOneWidget);

        // Wide desktop exposes Level-1 quick switch button (#365).
        await _mount(
          tester,
          _makeSpec(
            'client.room_quick_switch',
            profile: 'windows',
            width: 1280,
            height: 800,
            group: 'multiclient',
          ),
          builder: buildExtMultiClientChrome64,
        );

        expect(find.text('切换直播间'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('room-primary-switch-btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('room-quick-switch-drawer')),
          findsOneWidget,
        );

        // Switch anchor directly inside drawer
        await tester.tap(find.byKey(const ValueKey('quick-host-h2')));
        await tester.pumpAndSettle();
        expect(find.text('海滨公路日落骑行'), findsOneWidget);

        // Set 150% volume over-boost (#349)
        final boostBtn = find.byKey(const ValueKey('vol-150-btn'));
        await tester.ensureVisible(boostBtn);
        await tester.tap(boostBtn);
        await tester.pumpAndSettle();
        final volState = tester.state<NumberFlow64State>(
          find.byKey(const ValueKey('room-volume-number')),
        );
        expect(volState.displayedParts.raw, '150%');
        expect(find.textContaining('超额增益 +50%'), findsOneWidget);

        // Change carousel cadence to 15s (#352)
        final sec15 = find.byKey(const ValueKey('carousel-sec-15'));
        await tester.ensureVisible(sec15);
        await tester.tap(sec15);
        await tester.pumpAndSettle();
        expect(find.text('每 15s 自动轮播'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('First-frame stage differentiation (P1-2)', () {
    testWidgets('craft64.liquid_glass honors frosted, ink, overvideo stages', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec('craft64.liquid_glass', stage: 'ink', width: 800, height: 640),
        builder: buildExtCraftMotion64,
      );
      expect(find.text('纯色高对比'), findsWidgets);

      await _mount(
        tester,
        _makeSpec(
          'craft64.liquid_glass',
          stage: 'overvideo',
          width: 800,
          height: 640,
        ),
        builder: buildExtCraftMotion64,
      );
      expect(find.textContaining('视频保护'), findsWidgets);
    });

    testWidgets('craft64.motion_physics honors start, mid, settled, cancel', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec(
          'craft64.motion_physics',
          stage: 'start',
          width: 1024,
          height: 768,
        ),
        builder: buildExtCraftMotion64,
      );
      expect(find.textContaining('静止预备'), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'craft64.motion_physics',
          stage: 'mid',
          width: 1024,
          height: 768,
        ),
        builder: buildExtCraftMotion64,
      );
      expect(find.textContaining('峰值速度继承'), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'craft64.motion_physics',
          stage: 'settled',
          width: 1024,
          height: 768,
        ),
        builder: buildExtCraftMotion64,
      );
      expect(find.text('利落轻快'), findsWidgets);

      await _mount(
        tester,
        _makeSpec(
          'craft64.motion_physics',
          stage: 'cancel',
          width: 1024,
          height: 768,
        ),
        builder: buildExtCraftMotion64,
      );
      expect(find.textContaining('反向回弹'), findsOneWidget);
    });

    testWidgets('craft64.dnd_zones honors edit and pinned stages', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec('craft64.dnd_zones', stage: 'edit', width: 800, height: 640),
        builder: buildExtCraftMotion64,
      );
      expect(find.text('当前选中：弹幕 (danmaku)'), findsOneWidget);
      expect(find.textContaining('编辑态'), findsWidgets);

      await _mount(
        tester,
        _makeSpec(
          'craft64.dnd_zones',
          stage: 'pinned',
          width: 800,
          height: 640,
        ),
        builder: buildExtCraftMotion64,
      );
      expect(find.text('当前选中：防误触锁 (lockPin)'), findsOneWidget);
      expect(find.text('Pin 已锁定'), findsOneWidget);
    });

    testWidgets('client.macos_window honors search, shortcuts, sidebar stages', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec(
          'client.macos_window',
          profile: 'mac',
          stage: 'search',
          width: 1280,
          height: 800,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.byKey(const ValueKey('macos-cmd-palette')), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'client.macos_window',
          profile: 'mac',
          stage: 'shortcuts',
          width: 1280,
          height: 800,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.text('HUD 聚焦态'), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'client.macos_window',
          profile: 'mac',
          stage: 'sidebar',
          width: 1280,
          height: 800,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.text('侧栏已折叠'), findsOneWidget);
    });

    testWidgets(
      'client.desktop_tray honors main(online), recording, muted, autohide, wayland',
      (tester) async {
        for (final (stage, expected) in const [
          ('main', '常规在线'),
          ('recording', '正在录制 2 路'),
          ('muted', '全部静音'),
          ('autohide', '指针已隐藏'),
          ('wayland', '系统冗余 SSD 标题栏（已消除）'),
        ]) {
          await _mount(
            tester,
            _makeSpec(
              'client.desktop_tray',
              profile: 'windows',
              stage: stage,
              width: 1280,
              height: 800,
              group: 'multiclient',
            ),
            builder: buildExtMultiClientChrome64,
          );
          expect(find.text(expected), findsWidgets, reason: 'stage=$stage');
        }
      },
    );

    testWidgets('client.fold_ios_safe honors hinge and island stages', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec(
          'client.fold_ios_safe',
          profile: 'fold',
          stage: 'hinge',
          width: 712,
          height: 840,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.text('半折悬停态（上视频/下互动）'), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'client.fold_ios_safe',
          profile: 'ios',
          stage: 'island',
          width: 393,
          height: 852,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.text('横屏 Landscape'), findsOneWidget);
      expect(find.byKey(const ValueKey('ios-island-band')), findsOneWidget);
    });

    testWidgets('client.room_quick_switch honors main, boost150, carousel', (
      tester,
    ) async {
      await _mount(
        tester,
        _makeSpec(
          'client.room_quick_switch',
          profile: 'android',
          stage: 'main',
          width: 393,
          height: 852,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.text('轮播已暂停'), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'client.room_quick_switch',
          profile: 'android',
          stage: 'boost150',
          width: 393,
          height: 852,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.textContaining('超额增益 +50%'), findsOneWidget);

      await _mount(
        tester,
        _makeSpec(
          'client.room_quick_switch',
          profile: 'android',
          stage: 'carousel',
          width: 393,
          height: 852,
          group: 'multiclient',
        ),
        builder: buildExtMultiClientChrome64,
      );
      expect(find.text('每 15s 自动轮播'), findsOneWidget);
      expect(find.text('海滨公路日落骑行'), findsOneWidget);
    });
  });
}
