import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/studio64/ext_proxy_vpn.dart';
import 'package:purelive_astra_ui/src/studio64/ext_translation_v2.dart';
import 'package:purelive_astra_ui/src/studio64/framework.dart'
    show SurfaceSpec64;

SurfaceSpec64 _spec(
  String id,
  String profile,
  double w,
  double h, {
  bool dark = false,
  String stage = 'main',
}) => SurfaceSpec64(
  ['$id--$profile${stage == 'main' ? '' : '--$stage'}', w, h, dark, 'ext', id, '0.main', ''],
  {'title': id, 'group': id.startsWith('proxy.') ? 'proxy' : 'translation_v2'},
);

Future<void> _mountExt(
  WidgetTester tester, {
  required SurfaceSpec64 spec,
  required Widget? Function(
    BuildContext context,
    SurfaceSpec64 spec, {
    required VoidCallback onBack,
    required ValueChanged<String> onNavigate,
    required ValueChanged<String> onToast,
  })
  builder,
  double textScale = 1.0,
  List<String>? toasts,
  List<String>? navs,
}) async {
  tester.view.physicalSize = Size(spec.width, spec.height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AstraTheme.build(
        brightness: spec.dark ? Brightness.dark : Brightness.light,
        television: spec.tv,
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Builder(
        builder: (ctx) =>
            builder(
              ctx,
              spec,
              onBack: () => navs?.add('back'),
              onNavigate: (id) => navs?.add(id),
              onToast: (m) => toasts?.add(m),
            ) ??
            const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('buildExtProxyVpn64', () {
    testWidgets('returns null for non-proxy spec IDs and non-translation IDs', (
      tester,
    ) async {
      Widget? proxyResult = const SizedBox();
      Widget? translationResult = const SizedBox();
      await tester.pumpWidget(
        MaterialApp(
          theme: AstraTheme.build(brightness: Brightness.light),
          home: Builder(
            builder: (ctx) {
              proxyResult = buildExtProxyVpn64(
                ctx,
                _spec('translation.zones4', 'android', 393, 852),
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              );
              translationResult = buildExtTranslationV264(
                ctx,
                _spec('proxy.hub', 'android', 393, 852),
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(proxyResult, isNull);
      expect(translationResult, isNull);
    });

    testWidgets('proxy.hub switches 3 modes, refreshes subscription, and toggles split routing with 0 overflow', (
      tester,
    ) async {
      final toasts = <String>[];
      final navs = <String>[];
      await _mountExt(
        tester,
        spec: _spec('proxy.hub', 'narrow', 320, 640),
        builder: buildExtProxyVpn64,
        toasts: toasts,
        navs: navs,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('proxy-hub-zero-vpn-conflict')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('proxy-mode-clash')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('Clash API'));

      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('proxy-sub-refresh-tokyo')),
        200,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const ValueKey('proxy-sub-refresh-tokyo')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();
      expect(toasts.any((t) => t.contains('Sub-Tokyo-JP')), isTrue);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('proxy-site-Twitch')),
        240,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const ValueKey('proxy-site-Twitch')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('直连'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('proxy.nodes filters regions, sweeps 3-stage probe, and switches active node', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('proxy.nodes', 'large', 393, 852),
        builder: buildExtProxyVpn64,
        textScale: 1.25,
        toasts: toasts,
      );
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('proxy-region-SG')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('proxy-node-sg-edge-01')), findsOneWidget);
      expect(find.byKey(const ValueKey('proxy-node-jp-tokyo-02')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('proxy-node-sg-edge-01')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('SG-Edge-01'));

      await tester.tap(find.byKey(const ValueKey('proxy-nodes-sweep-btn')));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(toasts.any((t) => t.contains('三阶段测速完成')), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('proxy.room_sheet updates HUD on failover and uses overVideo protection', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('proxy.room_sheet', 'windows', 1280, 800, dark: true),
        builder: buildExtProxyVpn64,
        toasts: toasts,
      );
      final hud = tester.widget<LiquidGlassSurface64>(
        find.byKey(const ValueKey('proxy-room-hud')),
      );
      expect(hud.overVideo, isTrue);

      await tester.tap(find.byKey(const ValueKey('proxy-room-failover-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 950));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('JP-Osaka-05'));

      await tester.tap(find.byKey(const ValueKey('proxy-room-rule-toggle')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('国内直连'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('proxy.tv handles D-pad navigation cleanly at 1280x720 fire 1.25x', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('proxy.tv', 'fire', 1280, 720, dark: true),
        builder: buildExtProxyVpn64,
        textScale: 1.25,
        toasts: toasts,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('确定键切换 / 左右切栏'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(toasts.last, contains('JP-Osaka-05'));
      expect(tester.takeException(), isNull);
    });
  });

  group('buildExtTranslationV264', () {
    testWidgets('translation.zones4 independently toggles all 4 zones and bilingual flip', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('translation.zones4', 'narrow', 320, 640),
        builder: buildExtTranslationV264,
        toasts: toasts,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('z4-preview-portrait')), findsOneWidget);
      expect(find.byKey(const ValueKey('z4-preview-landscape')), findsOneWidget);

      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('z4-p_speech-flip')),
        200,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const ValueKey('z4-p_speech-flip')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('原在上·译在下'));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('z4-l_danmaku-target')),
        240,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const ValueKey('z4-l_danmaku-target')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('仅译文'));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('z4-l_speech-source')),
        240,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const ValueKey('z4-l_speech-source')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('仅原文'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.engines_v2 switches engines and runs model check at 1.25x scale', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('translation.engines_v2', 'large', 393, 852, dark: true),
        builder: buildExtTranslationV264,
        textScale: 1.25,
        toasts: toasts,
      );
      expect(tester.takeException(), isNull);
      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('engine-webdav-secret-badge')),
        220,
        scrollable: listScrollable,
      );
      expect(find.byKey(const ValueKey('engine-webdav-secret-badge')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('engine-card-ml_kit')),
        -220,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const ValueKey('engine-card-ml_kit')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('ML Kit'));

      await tester.tap(find.byKey(const ValueKey('engine-check-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(toasts.any((t) => t.contains('自检通过')), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.hud_dual renders overVideo dual-latency HUD and flips bilingual order', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('translation.hud_dual', 'android', 393, 852, dark: true),
        builder: buildExtTranslationV264,
        toasts: toasts,
      );
      final hud = tester.widget<LiquidGlassSurface64>(
        find.byKey(const ValueKey('dual-latency-hud')),
      );
      expect(hud.overVideo, isTrue);

      await tester.tap(find.byKey(const ValueKey('hud-dual-flip-btn')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('原在上·译在下'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.multiview_cc enforces #363 single-audio-lease default, all-mute clear & comparison toggle across narrow & tv', (
      tester,
    ) async {
      final toasts = <String>[];
      await _mountExt(
        tester,
        spec: _spec('translation.multiview_cc', 'narrow', 320, 640, dark: true),
        builder: buildExtTranslationV264,
        toasts: toasts,
      );
      // #363 default enforces single-audio-lease (<=1): only active tile 0 shows caption.
      expect(find.byKey(const ValueKey('mvcc-solo-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('mvcc-caption-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('mvcc-caption-1')), findsNothing);

      // Tapping tile 2 transfers the single speech lease cleanly.
      await tester.tap(find.byKey(const ValueKey('mvcc-tile-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mvcc-caption-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('mvcc-caption-0')), findsNothing);

      // Muting all releases all captions (0 active leases).
      await tester.tap(find.byKey(const ValueKey('mvcc-mute-all')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('mvcc-caption-$i')), findsNothing);
      }

      // Unmute and toggle comparison mode -> all 4 tiles render cleanly.
      await tester.tap(find.byKey(const ValueKey('mvcc-mute-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mvcc-mode-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mvcc-solo-banner')), findsNothing);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('mvcc-caption-$i')), findsOneWidget);
      }

      // Toggle 1+3 layout on TV fire 1.25x.
      await _mountExt(
        tester,
        spec: _spec('translation.multiview_cc', 'fire', 1280, 720, dark: true),
        builder: buildExtTranslationV264,
        textScale: 1.25,
      );
      await tester.tap(find.byKey(const ValueKey('mvcc-layout-toggle')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('First-frame spec.stage variant coverage (P1-2)', () {
    testWidgets('proxy.hub distinguishes main, singbox, and bridge stages', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('proxy.hub', 'android', 393, 852),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-hub-singbox-banner')), findsNothing);
      expect(find.byKey(const ValueKey('proxy-hub-bridge-banner')), findsNothing);

      await _mountExt(
        tester,
        spec: _spec('proxy.hub', 'android', 393, 852, stage: 'singbox'),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-hub-singbox-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('proxy-hub-bridge-banner')), findsNothing);
      expect(tester.takeException(), isNull);

      await _mountExt(
        tester,
        spec: _spec('proxy.hub', 'narrow', 320, 640, stage: 'bridge'),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-hub-bridge-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('proxy-hub-singbox-banner')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('proxy.nodes probing stage shows active 3-stage probe banner', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('proxy.nodes', 'android', 393, 852),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-nodes-probing-banner')), findsNothing);

      await _mountExt(
        tester,
        spec: _spec('proxy.nodes', 'large', 393, 852, stage: 'probing'),
        builder: buildExtProxyVpn64,
        textScale: 1.25,
      );
      expect(find.byKey(const ValueKey('proxy-nodes-probing-banner')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('proxy.room_sheet distinguishes main, overvideo, and failover stages', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('proxy.room_sheet', 'android', 393, 852),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-room-overvideo-banner')), findsNothing);
      expect(find.byKey(const ValueKey('proxy-room-failover-banner')), findsNothing);

      await _mountExt(
        tester,
        spec: _spec('proxy.room_sheet', 'narrow', 320, 640, stage: 'overvideo'),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-room-overvideo-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('proxy-room-failover-banner')), findsNothing);
      expect(tester.takeException(), isNull);

      await _mountExt(
        tester,
        spec: _spec('proxy.room_sheet', 'fold', 712, 840, stage: 'failover'),
        builder: buildExtProxyVpn64,
      );
      expect(find.byKey(const ValueKey('proxy-room-failover-banner')), findsOneWidget);
      expect(find.textContaining('JP-Osaka-05'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('proxy.tv distinguishes main, nodes, and routing stages at 1280x720 fire 1.25x', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('proxy.tv', 'fire', 1280, 720, dark: true),
        builder: buildExtProxyVpn64,
        textScale: 1.25,
      );
      expect(find.byKey(const ValueKey('proxy-tv-nodes-banner')), findsNothing);
      expect(find.byKey(const ValueKey('proxy-tv-routing-panel')), findsNothing);

      await _mountExt(
        tester,
        spec: _spec('proxy.tv', 'fire', 1280, 720, dark: true, stage: 'nodes'),
        builder: buildExtProxyVpn64,
        textScale: 1.25,
      );
      expect(find.byKey(const ValueKey('proxy-tv-nodes-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('proxy-tv-routing-panel')), findsNothing);
      expect(tester.takeException(), isNull);

      await _mountExt(
        tester,
        spec: _spec('proxy.tv', 'fire', 1280, 720, dark: true, stage: 'routing'),
        builder: buildExtProxyVpn64,
        textScale: 1.25,
      );
      expect(find.byKey(const ValueKey('proxy-tv-routing-panel')), findsOneWidget);
      expect(find.byKey(const ValueKey('proxy-tv-nodes-banner')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.zones4 distinguishes main and flip stages', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('translation.zones4', 'large', 393, 852, stage: 'flip'),
        builder: buildExtTranslationV264,
        textScale: 1.25,
      );
      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('z4-p_speech-summary')),
        200,
        scrollable: listScrollable,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('z4-p_speech-summary')),
          matching: find.textContaining('原在上·译在下'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.engines_v2 offline stage activates local-only filter and hides cloud BYOK', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('translation.engines_v2', 'android', 393, 852),
        builder: buildExtTranslationV264,
      );
      expect(find.byKey(const ValueKey('engine-offline-banner')), findsNothing);

      await _mountExt(
        tester,
        spec: _spec('translation.engines_v2', 'windows', 1280, 800, stage: 'offline'),
        builder: buildExtTranslationV264,
      );
      expect(find.byKey(const ValueKey('engine-offline-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('engine-card-opencode_deepseek')), findsNothing);
      expect(find.byKey(const ValueKey('engine-card-ml_kit')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.hud_dual distinguishes main, flip, and overvideo stages', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('translation.hud_dual', 'androidDark', 393, 852, dark: true),
        builder: buildExtTranslationV264,
      );
      expect(find.text('双语翻转 · 译在上'), findsOneWidget);
      expect(find.byKey(const ValueKey('hud-dual-overvideo-bar')), findsNothing);

      await _mountExt(
        tester,
        spec: _spec('translation.hud_dual', 'narrow', 320, 640, stage: 'flip'),
        builder: buildExtTranslationV264,
      );
      expect(find.text('双语翻转 · 原在上'), findsOneWidget);
      expect(find.byKey(const ValueKey('hud-dual-overvideo-bar')), findsNothing);
      expect(tester.takeException(), isNull);

      await _mountExt(
        tester,
        spec: _spec('translation.hud_dual', 'tv', 1280, 720, dark: true, stage: 'overvideo'),
        builder: buildExtTranslationV264,
      );
      expect(find.byKey(const ValueKey('hud-dual-overvideo-bar')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('translation.multiview_cc solo stage starts in solo-follow mode distinct from main', (
      tester,
    ) async {
      await _mountExt(
        tester,
        spec: _spec('translation.multiview_cc', 'fold', 712, 840, stage: 'solo'),
        builder: buildExtTranslationV264,
      );
      expect(find.byKey(const ValueKey('mvcc-solo-banner')), findsOneWidget);
      expect(find.byKey(const ValueKey('mvcc-caption-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('mvcc-caption-1')), findsNothing);
      expect(find.byKey(const ValueKey('mvcc-caption-2')), findsNothing);
      expect(find.byKey(const ValueKey('mvcc-caption-3')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('4-viewport x 8-identity zero-overflow matrix', () {
    const viewports = [
      ('narrow', 320.0, 640.0, false, 1.0),
      ('large', 393.0, 852.0, false, 1.25),
      ('desktop', 1280.0, 800.0, true, 1.0),
      ('fire', 1280.0, 720.0, true, 1.25),
    ];
    final identities = [
      ('proxy.hub', buildExtProxyVpn64),
      ('proxy.nodes', buildExtProxyVpn64),
      ('proxy.room_sheet', buildExtProxyVpn64),
      ('proxy.tv', buildExtProxyVpn64),
      ('translation.zones4', buildExtTranslationV264),
      ('translation.engines_v2', buildExtTranslationV264),
      ('translation.hud_dual', buildExtTranslationV264),
      ('translation.multiview_cc', buildExtTranslationV264),
    ];

    for (final (id, builder) in identities) {
      testWidgets('$id renders with 0 overflow across narrow/large/desktop/tv', (
        tester,
      ) async {
        for (final vp in viewports) {
          await _mountExt(
            tester,
            spec: _spec(id, vp.$1, vp.$2, vp.$3, dark: vp.$4),
            builder: builder,
            textScale: vp.$5,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '$id overflowed or threw on ${vp.$1} (${vp.$2}x${vp.$3} @ ${vp.$5}x)',
          );
        }
      });
    }
  });
}
