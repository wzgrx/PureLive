import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/studio64/ext_tv_issues.dart';
import 'package:purelive_astra_ui/studio64.dart';

SurfaceSpec64 _spec(
  String id, {
  String profile = 'tv',
  double width = 1280,
  double height = 720,
  bool dark = true,
  String stage = 'main',
}) {
  final key = stage == 'main' ? '$id--$profile' : '$id--$profile--$stage';
  return SurfaceSpec64(
    <dynamic>[key, width, height, dark, 'ext', id, 'main', '公开'],
    <String, dynamic>{
      'title': id,
      'group': 'issues64',
      'modes': const <String, dynamic>{},
      'fields': const <String>[],
    },
  );
}

Future<void> _pumpExt(
  WidgetTester tester,
  SurfaceSpec64 spec, {
  VoidCallback? onBack,
  ValueChanged<String>? onNavigate,
  ValueChanged<String>? onToast,
}) async {
  tester.view.physicalSize = Size(spec.width, spec.height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final theme = AstraTheme.build(
    brightness: spec.dark ? Brightness.dark : Brightness.light,
    television: spec.tv,
  );
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(
          size: Size(spec.width, spec.height),
          textScaler: TextScaler.linear(spec.scale),
        ),
        child: InteractionConfig64(
          data: InteractionConfigData64(
            motionProfile: MotionProfile64.ink,
            reducedMotion: true,
            hapticsEnabled: false,
            television: spec.tv,
          ),
          child: Builder(
            builder: (ctx) =>
                buildExtTvIssues64(
                  ctx,
                  spec,
                  onBack: onBack ?? () {},
                  onNavigate: onNavigate ?? (_) {},
                  onToast: onToast ?? (_) {},
                ) ??
                const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Pure deterministic Issue #362 / #361 / #360 models', () {
    test('TvTwoStepFocusModel guards sliders/capsules in browsing and exits editing in 1 Back (#362(2)/#357)', () {
      final m = TvTwoStepFocusModel();
      expect(m.phase, TvFocusPhase.browsing);
      expect(m.pane, TvFocusPane.controls);
      expect(m.controls[0].value, 18);

      // Right in browsing mode MUST NOT mutate slider value.
      expect(m.handleRight(), TvFocusActionResult.blockedInBrowsing);
      expect(m.controls[0].value, 18);

      // Left in browsing mode switches to categories pane without mutating slider.
      expect(m.handleLeft(), TvFocusActionResult.switchedPane);
      expect(m.pane, TvFocusPane.categories);
      expect(m.controls[0].value, 18);

      // Right returns to controls pane, still browsing.
      expect(m.handleRight(), TvFocusActionResult.switchedPane);
      expect(m.pane, TvFocusPane.controls);
      expect(m.phase, TvFocusPhase.browsing);

      // OK enters editing phase; now Left/Right adjusts value, Up/Down stays locked.
      expect(m.handleSelect(), TvFocusActionResult.enteredEditing);
      expect(m.isEditing, isTrue);
      expect(m.handleRight(), TvFocusActionResult.adjustedValue);
      expect(m.controls[0].value, 20);
      expect(m.handleRight(), TvFocusActionResult.adjustedValue);
      expect(m.controls[0].value, 22);
      expect(m.handleLeft(), TvFocusActionResult.adjustedValue);
      expect(m.controls[0].value, 20);
      expect(m.handleDown(), TvFocusActionResult.lockedWhileEditing);
      expect(m.controlIndex, 0);

      // Single Back exits editing -> browsing (never double-back #357).
      expect(m.handleBack(), TvFocusActionResult.exitedEditing);
      expect(m.phase, TvFocusPhase.browsing);

      // Next Back while browsing navigates back cleanly.
      expect(m.handleBack(), TvFocusActionResult.navigateBack);

      // Move to capsule switch (index 3): browsing Right does not flip, editing Right flips.
      m.focusControl(3);
      expect(m.controls[3].enabled, isTrue);
      expect(m.handleRight(), TvFocusActionResult.blockedInBrowsing);
      expect(m.controls[3].enabled, isTrue);
      expect(m.handleSelect(), TvFocusActionResult.enteredEditing);
      expect(m.handleRight(), TvFocusActionResult.toggledSwitch);
      expect(m.controls[3].enabled, isFalse);
    });

    test('TvCaptionTraversalModel moves strictly monotonically 0..5 (#362(3))', () {
      final m = TvCaptionTraversalModel();
      expect(m.focusedIndex, 0);
      expect(m.moveUp(), 0);
      for (int expected = 1; expected <= 5; expected++) {
        expect(m.moveDown(), expected);
      }
      expect(m.moveDown(), 5);
      for (int expected = 4; expected >= 0; expected--) {
        expect(m.moveUp(), expected);
      }
      expect(m.moveUp(), 0);
    });

    test('VodSeekAnchorModel advances relative to current PTS without jumping to 0 (#360)', () {
      final vod = VodSeekAnchorModel(durationSeconds: 3600, initialSeconds: 1425);
      expect(VodSeekAnchorModel.formatPts(vod.currentSeconds), '23:45');
      expect(vod.seekBy(10), 1435);
      expect(vod.anchorSeconds, 1425);
      expect(VodSeekAnchorModel.formatPts(vod.currentSeconds), '23:55');
      expect(vod.seekBy(-10), 1425);
      expect(vod.seekBy(-5000), 0);
      expect(vod.seekBy(5000), 3600);
    });

    test('UpdateMirrorFallbackModel falls back automatically from 10003ms timed-out primary (#362(4))', () {
      final model = UpdateMirrorFallbackModel();
      expect(model.mirrors[0].host, 'raw.githubusercontent.com');
      expect(model.mirrors[0].latencyMs, 10003);
      expect(model.mirrors[0].healthy, isFalse);
      model.selectMirror(0);
      final chosen = model.runFallbackProbe();
      expect(chosen.healthy, isTrue);
      expect(model.activeMirrorIndex, 1);
    });
  });

  group('buildExtTvIssues64 widget & viewport matrix verification', () {
    testWidgets('returns null for unrelated spec ids', (tester) async {
      Widget? built;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              built = buildExtTvIssues64(
                ctx,
                _spec('route.Favorite'),
                onBack: () {},
                onNavigate: (_) {},
                onToast: (_) {},
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(built, isNull);
    });

    final matrix = <(String profile, double w, double h, bool dark)>[
      ('tv', 1280, 720, true),
      ('fire', 1280, 720, true),
      ('narrow', 320, 640, false),
      ('large', 393, 852, false),
      ('android', 393, 852, false),
      ('androidDark', 393, 852, true),
      ('windows', 1280, 800, false),
    ];

    for (final id in const [
      'tv.issue362_align',
      'tv.issue362_dpad_guard',
      'tv.issue362_caption_focus',
      'system.issue361_362_update',
    ]) {
      for (final p in matrix) {
        testWidgets('$id renders with zero overflow on ${p.$1} (${p.$2.toInt()}x${p.$3.toInt()})', (tester) async {
          await _pumpExt(
            tester,
            _spec(id, profile: p.$1, width: p.$2, height: p.$3, dark: p.$4),
          );
          expect(tester.takeException(), isNull, reason: '$id on ${p.$1}');
        });
      }
    }

    testWidgets('tv.issue362_align toggles center ruler, honors ruler/platforms stages, and reorders nav items', (tester) async {
      final toasts = <String>[];
      await _pumpExt(
        tester,
        _spec('tv.issue362_align', profile: 'tv'),
        onToast: toasts.add,
      );
      expect(find.byKey(const ValueKey('align-center-guide')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('align-ruler-toggle')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('align-center-guide')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('align-nav-down-0')));
      await tester.pumpAndSettle();
      expect(toasts.last, contains('关注'));
      expect(tester.takeException(), isNull);

      // First-frame stage verification: ruler & platforms.
      await _pumpExt(
        tester,
        _spec('tv.issue362_align', profile: 'tv', stage: 'ruler'),
      );
      expect(find.byKey(const ValueKey('align-center-guide')), findsOneWidget);
      expect(find.text('中轴偏差 0.0px · 对称标尺已激活'), findsOneWidget);

      await _pumpExt(
        tester,
        _spec('tv.issue362_align', profile: 'tv', stage: 'platforms'),
      );
      expect(find.byKey(const ValueKey('align-center-guide')), findsNothing);
      expect(find.text('焦点：平台显示'), findsOneWidget);
    });

    testWidgets('tv.issue362_dpad_guard enforces 2-step OK-to-edit and 1-step Back via D-pad & keys', (tester) async {
      int backCalls = 0;
      await _pumpExt(
        tester,
        _spec('tv.issue362_dpad_guard', profile: 'tv'),
        onBack: () => backCalls++,
      );
      expect(find.text('18 sp'), findsOneWidget);
      expect(find.text('导航态 (browsing)'), findsOneWidget);

      // Right while browsing must be intercepted without changing 18 sp.
      await tester.tap(find.byKey(const ValueKey('tv-dpad-right')));
      await tester.pumpAndSettle();
      expect(find.text('18 sp'), findsOneWidget);
      expect(find.textContaining('导航态已拦截'), findsOneWidget);

      // Press OK to enter editing mode, then Right -> 20 sp, then Back -> browsing (backCalls stays 0).
      await tester.tap(find.byKey(const ValueKey('tv-dpad-ok')));
      await tester.pumpAndSettle();
      expect(find.text('编辑锁定态 (editing)'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('20 sp'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('导航态 (browsing)'), findsOneWidget);
      expect(backCalls, 0);

      // Second Back in browsing exits page.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(backCalls, 1);

      // First-frame stage verification: browsing vs edit.
      await _pumpExt(
        tester,
        _spec('tv.issue362_dpad_guard', profile: 'tv', stage: 'browsing'),
      );
      expect(find.text('导航态 (browsing)'), findsOneWidget);
      expect(find.textContaining('导航态已拦截 → 键，未误改「透明度」'), findsOneWidget);

      await _pumpExt(
        tester,
        _spec('tv.issue362_dpad_guard', profile: 'tv', stage: 'edit'),
      );
      expect(find.text('编辑锁定态 (editing)'), findsOneWidget);
      expect(find.text('20 sp'), findsOneWidget);
    });

    testWidgets('tv.issue362_dpad_guard intercepts Android system Back via PopScope while editing (#357)', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          theme: AstraTheme.build(brightness: Brightness.dark, television: true),
          home: const Scaffold(body: Center(child: Text('TV Root'))),
        ),
      );
      await tester.pumpAndSettle();

      navKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (ctx) => InteractionConfig64(
            data: const InteractionConfigData64(
              motionProfile: MotionProfile64.ink,
              reducedMotion: true,
              hapticsEnabled: false,
              television: true,
            ),
            child: buildExtTvIssues64(
              ctx,
              _spec('tv.issue362_dpad_guard', profile: 'tv'),
              onBack: () => Navigator.of(ctx).maybePop(),
              onNavigate: (_) {},
              onToast: (_) {},
            )!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter editing phase.
      await tester.tap(find.byKey(const ValueKey('tv-dpad-ok')));
      await tester.pumpAndSettle();
      expect(find.text('编辑锁定态 (editing)'), findsOneWidget);

      // First Android system Back (handlePopRoute) MUST keep route mounted and return to browsing.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('导航态 (browsing)'), findsOneWidget);
      expect(find.text('TV Root'), findsNothing);

      // Second Android system Back in browsing pops the route cleanly.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('TV Root'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tv.issue362_caption_focus traverses strictly monotonically #0 -> #1 -> #2 -> #1', (tester) async {
      await _pumpExt(
        tester,
        _spec('tv.issue362_caption_focus', profile: 'tv'),
      );
      expect(find.text('当前 #0 / 5'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('caption-focus-down')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('caption-focus-down')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('caption-focus-up')));
      await tester.pumpAndSettle();
      expect(find.text('当前 #1 / 5'), findsOneWidget);
      expect(
        find.text('焦点轨迹：#0 → #1 → #2 → #1'),
        findsOneWidget,
      );

      // First-frame stage verification: focus stage lands on #2 with trace.
      await _pumpExt(
        tester,
        _spec('tv.issue362_caption_focus', profile: 'tv', stage: 'focus'),
      );
      expect(find.text('当前 #2 / 5'), findsOneWidget);
      expect(find.text('焦点轨迹：#0 → #1 → #2'), findsOneWidget);
    });

    testWidgets('system.issue361_362_update verifies mirror fallback, signature preflight, +10s anchor seek, and stage variants', (tester) async {
      final toasts = <String>[];
      await _pumpExt(
        tester,
        _spec('system.issue361_362_update', profile: 'windows', width: 1280, height: 800, dark: false),
        onToast: toasts.add,
      );
      expect(find.textContaining('10003ms'), findsWidgets);
      expect(find.textContaining('com.mystyle.purelive.astra'), findsOneWidget);
      expect(find.text('23:45'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('vod-seek-fwd')));
      await tester.tap(find.byKey(const ValueKey('vod-seek-fwd')));
      await tester.pumpAndSettle();
      expect(find.text('23:55'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('update-mirror-retry')));
      await tester.tap(find.byKey(const ValueKey('update-mirror-retry')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(toasts, isNotEmpty);
      expect(tester.takeException(), isNull);

      // First-frame stage verification: mirror, signature, replay.
      await _pumpExt(
        tester,
        _spec('system.issue361_362_update', profile: 'android', width: 393, height: 852, dark: false, stage: 'mirror'),
      );
      expect(find.text('镜像已回退 · jsDelivr CDN'), findsOneWidget);

      await _pumpExt(
        tester,
        _spec('system.issue361_362_update', profile: 'android', width: 393, height: 852, dark: false, stage: 'signature'),
      );
      expect(find.text('签名不一致 · 已阻止覆盖安装'), findsOneWidget);
      expect(find.text('签名冲突阻断'), findsOneWidget);

      await _pumpExt(
        tester,
        _spec('system.issue361_362_update', profile: 'android', width: 393, height: 852, dark: false, stage: 'replay'),
      );
      expect(find.text('23:55'), findsOneWidget);
      expect(find.text('23:45 +10s → 23:55'), findsOneWidget);
    });
  });
}
