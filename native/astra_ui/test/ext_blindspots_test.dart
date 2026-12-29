import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';
import 'package:purelive_astra_ui/src/studio64/ext_blindspots_64.dart';
import 'package:purelive_astra_ui/studio64.dart';

SurfaceSpec64 _bsSpec(
  String id, {
  String profile = 'android',
  double width = 393,
  double height = 852,
  bool dark = false,
  String stage = 'main',
}) {
  final key = stage == 'main' ? '$id--$profile' : '$id--$profile--$stage';
  return SurfaceSpec64(
    <dynamic>[key, width, height, dark, 'ext', id, 'main', '公开'],
    <String, dynamic>{
      'title': id,
      'group': 'resilience64',
      'modes': const <String, dynamic>{},
      'fields': const <String>[],
    },
  );
}

Future<void> _pumpBsFirstFrame(
  WidgetTester tester,
  SurfaceSpec64 spec, {
  double? textScaleOverride,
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
          textScaler: TextScaler.linear(textScaleOverride ?? spec.scale),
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
                buildExtBlindspots64(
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
}

void main() {
  group('Pure deterministic Blindspots & Resilience state models', () {
    test('ResilienceRecoveryModel handles exponential backoff, agegate fallbacks, and audio-only', () {
      final m = ResilienceRecoveryModel();
      expect(m.wsConnected, isFalse);
      expect(m.wsAttempt, 2);
      expect(m.backoffSeconds, 4);

      m.advanceBackoffFailure();
      expect(m.wsAttempt, 3);
      expect(m.backoffSeconds, 8);

      m.triggerReconnectNow();
      expect(m.wsConnected, isTrue);
      expect(m.backoffSeconds, 0);

      m.applyStage('agegate');
      expect(m.mode, ResilienceFocusMode.agegate);
      m.applyGuardFallback('降级标清播放');
      expect(m.bitrateIndex, 2);
      expect(m.lastFallbackAction, contains('降级标清播放'));

      m.applyStage('audioonly');
      expect(m.audioOnly, isTrue);
      expect(m.bandwidthSavedPct, 94);
    });

    test('FrameBudgetGuardModel locks FPS >= 60 under 500 msg/s storm via auto glass downgrade', () {
      final m = FrameBudgetGuardModel();
      expect(m.fps, 120);
      expect(m.activeGlassTier, MaterialityTier64.liquidGlass);

      m.applyStage('storm');
      expect(m.danmakuPerSec, 500);
      expect(m.activeGlassTier, MaterialityTier64.frostedStatic);
      expect(m.mergeRatePct, 34);
      expect(m.fps, greaterThanOrEqualTo(60));

      m.toggleAutoGlassDowngrade(false);
      expect(m.activeGlassTier, MaterialityTier64.liquidGlass);
      expect(m.fps, lessThan(60));

      m.applyStage('unfocused');
      expect(m.fps, 60);
      expect(m.wallpaperLayerCache, isTrue);
      expect(m.activeGlassTier, MaterialityTier64.frostedStatic);
    });

    test('A11yPrivacyI18nModel redacts sensitive data in privacy mode and expands German/Russian copy', () {
      final m = A11yPrivacyI18nModel(stage: 'privacy');
      expect(m.privacyMasked, isTrue);
      expect(m.redact('secret-token'), '••••••');
      m.togglePrivacyMask(false);
      expect(m.redact('secret-token'), 'secret-token');

      m.applyStage('i18n_de');
      expect(m.localeCode, 'de');
      expect(m.localizedStrings['caption'], 'Echtzeit-Untertitel & Übersetzung');
      m.setLocaleIndex(2);
      expect(m.localeCode, 'ru');
      expect(m.localizedStrings['chat'], 'Настройки отображения чата');
    });

    test('HardwareScheduleModel handles low-disk remux recovery, BT auto-pause, priority swap, and sleep timer', () {
      final m = HardwareScheduleModel(stage: 'storage');
      expect(m.isLowDisk, isTrue);
      expect(m.remuxQueue.first.completed, isFalse);
      m.runRemuxRecovery();
      expect(m.isLowDisk, isFalse);
      expect(m.remuxQueue.every((j) => j.completed), isTrue);

      m.applyStage('main');
      expect(m.smtcPlaying, isTrue);
      m.simulateBluetoothDisconnect();
      expect(m.bluetoothConnected, isFalse);
      expect(m.smtcPlaying, isFalse);

      m.applyStage('schedule');
      final firstBefore = m.conflictQueue.first.$1;
      m.swapConflictPriority();
      expect(m.conflictQueue.first.$1, isNot(firstBefore));
      m.adjustSleepMinutes(15);
      expect(m.sleepMinutesRemaining, 45);
    });
  });

  group('buildExtBlindspots64 widget matrix & distinct first-frame stage tests', () {
    testWidgets('returns null for unrelated spec ids', (tester) async {
      Widget? built;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              built = buildExtBlindspots64(
                ctx,
                _bsSpec('route.Favorite'),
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

    final viewports = <(String label, String profile, double w, double h, bool dark, double? scale)>[
      ('narrow-320', 'narrow', 320, 640, false, 1.0),
      ('narrow-320@1.35x', 'narrow', 320, 640, false, 1.35),
      ('large@1.25x', 'large', 393, 852, false, 1.25),
      ('large@1.35x', 'large', 393, 852, true, 1.35),
      ('ipad', 'ipad', 1024, 768, false, 1.0),
      ('windows', 'windows', 1280, 800, false, 1.0),
      ('mac-dark', 'mac', 1280, 800, true, 1.0),
      ('fire-tv@1.25x', 'fire', 1280, 720, true, 1.25),
      ('fire-tv@1.35x', 'fire', 1280, 720, true, 1.35),
      ('tv-dark', 'tv', 1280, 720, true, 1.0),
    ];

    final stageExpectations = <String, Map<String, (String heading, String badge)>>{
      'system.resilience_matrix': {
        'main': ('弱网故障恢复与仅听兜底', '弱网退避与切线恢复'),
        'agegate': ('弱网故障恢复与仅听兜底', '风控与年龄校验护栏'),
        'audioonly': ('弱网故障恢复与仅听兜底', '仅听省流 94% 兜底'),
      },
      'system.perf_frame_budget': {
        'main': ('120Hz 帧预算与防卡顿护栏', '120Hz 流畅基线'),
        'storm': ('120Hz 帧预算与防卡顿护栏', '500 条/秒 弹幕风暴护栏'),
        'unfocused': ('120Hz 帧预算与防卡顿护栏', '失焦与壁纸缓存审计'),
      },
      'system.a11y_privacy_i18n': {
        'main': ('无障碍 · 老板键隐私 · 多语言膨胀', '色盲双编码 · 大字号 · 读屏'),
        'privacy': ('无障碍 · 老板键隐私 · 多语言膨胀', '老板键隐私遮罩已开启'),
        'i18n_de': ('无障碍 · 老板键隐私 · 多语言膨胀', 'DE/RU 2.5x 长文本膨胀'),
      },
      'system.hardware_schedule': {
        'main': ('多屏音频 · 存储温控 · 定时仲裁', '多屏连动与音频路由'),
        'storage': ('多屏音频 · 存储温控 · 定时仲裁', '存储与温控护栏 #239'),
        'schedule': ('多屏音频 · 存储温控 · 定时仲裁', '开播仲裁与睡眠倒计时'),
      },
    };

    for (final entry in stageExpectations.entries) {
      for (final vp in viewports) {
        testWidgets(
          '${entry.key} renders visible non-empty first frame with zero overflow on ${vp.$1}',
          (tester) async {
            for (final stEntry in entry.value.entries) {
              await _pumpBsFirstFrame(
                tester,
                _bsSpec(
                  entry.key,
                  profile: vp.$2,
                  width: vp.$3,
                  height: vp.$4,
                  dark: vp.$5,
                  stage: stEntry.key,
                ),
                textScaleOverride: vp.$6,
              );
              expect(
                tester.takeException(),
                isNull,
                reason: '${entry.key}--${vp.$1}--${stEntry.key} (first frame)',
              );
              final headingFinder = find.text(stEntry.value.$1);
              final badgeFinder = find.text(stEntry.value.$2);
              expect(headingFinder, findsOneWidget);
              expect(badgeFinder, findsOneWidget);
              final headingRect = tester.getRect(headingFinder);
              final badgeRect = tester.getRect(badgeFinder);
              final viewportRect = Offset.zero & Size(vp.$3, vp.$4);
              expect(headingRect.width, greaterThan(0));
              expect(headingRect.height, greaterThan(0));
              expect(viewportRect.overlaps(headingRect), isTrue);
              expect(viewportRect.overlaps(badgeRect), isTrue);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: '${entry.key}--${vp.$1}--${stEntry.key} (settled)',
              );
            }
          },
        );
      }
    }

    testWidgets('system.resilience_matrix first-frame stages, retained-state transitions, and reconnect', (tester) async {
      await _pumpBsFirstFrame(tester, _bsSpec('system.resilience_matrix', stage: 'main'));
      expect(find.text('弱网退避与切线恢复'), findsOneWidget);
      expect(find.text('第 2 次重连 · 4s 后重试'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('resilience-reconnect-btn')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('弹幕 WebSocket 已连接 · 0 丢包'), findsOneWidget);

      // Retained-state transition via didUpdateWidget: immediate first-frame update.
      await _pumpBsFirstFrame(tester, _bsSpec('system.resilience_matrix', stage: 'agegate'));
      expect(find.text('风控与年龄校验护栏'), findsOneWidget);
      expect(find.text('SOOP 年龄验证受限'), findsOneWidget);
      await tester.pumpAndSettle();

      await _pumpBsFirstFrame(tester, _bsSpec('system.resilience_matrix', stage: 'audioonly'));
      expect(find.text('仅听省流 94% 兜底'), findsOneWidget);
      expect(find.text('128 kbps AAC'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('system.perf_frame_budget first-frame stages and retained-state transitions', (tester) async {
      await _pumpBsFirstFrame(tester, _bsSpec('system.perf_frame_budget', stage: 'main'));
      expect(find.text('120Hz 流畅基线'), findsOneWidget);
      expect(find.textContaining('120Hz 预算充裕'), findsOneWidget);
      await tester.pumpAndSettle();

      await _pumpBsFirstFrame(tester, _bsSpec('system.perf_frame_budget', stage: 'storm'));
      expect(find.text('500 条/秒 弹幕风暴护栏'), findsOneWidget);
      expect(find.textContaining('overVideo 静态玻璃降级已触发'), findsOneWidget);
      await tester.pumpAndSettle();

      await _pumpBsFirstFrame(tester, _bsSpec('system.perf_frame_budget', stage: 'unfocused'));
      expect(find.text('失焦与壁纸缓存审计'), findsOneWidget);
      expect(find.textContaining('页面切换零镂空'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('system.a11y_privacy_i18n first-frame stages and Russian stress under 320dp @ 1.35x', (tester) async {
      await _pumpBsFirstFrame(tester, _bsSpec('system.a11y_privacy_i18n', stage: 'main'));
      expect(find.text('色盲双编码 · 大字号 · 读屏'), findsOneWidget);
      expect(find.text('直播中 · 实心圆'), findsOneWidget);
      await tester.pumpAndSettle();

      await _pumpBsFirstFrame(tester, _bsSpec('system.a11y_privacy_i18n', stage: 'privacy'));
      expect(find.text('老板键隐私遮罩已开启'), findsOneWidget);
      expect(find.text('••••••'), findsNWidgets(5));
      await tester.pumpAndSettle();

      await _pumpBsFirstFrame(
        tester,
        _bsSpec(
          'system.a11y_privacy_i18n',
          profile: 'narrow',
          width: 320,
          height: 640,
          stage: 'i18n_de',
        ),
        textScaleOverride: 1.35,
      );
      expect(find.text('DE/RU 2.5x 长文本膨胀'), findsOneWidget);
      expect(find.text('Echtzeit-Untertitel & Übersetzung'), findsOneWidget);
      expect(find.text('Abonnement-Proxy automatisch wechseln'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('i18n-tab-ru')));
      await tester.pumpAndSettle();
      expect(find.text('Субтитры и перевод в реальном времени'), findsOneWidget);
      expect(find.text('Автоматическое переключение прокси-узла'), findsOneWidget);
      expect(find.text('Настройки отображения чата'), findsOneWidget);
      expect(find.text('Применить резервный маршрут потока'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('system.hardware_schedule first-frame stages, remux recovery, priority swap, and sleep timer delta', (tester) async {
      await _pumpBsFirstFrame(tester, _bsSpec('system.hardware_schedule', stage: 'main'));
      expect(find.text('多屏连动与音频路由'), findsOneWidget);
      expect(find.textContaining('SMTC / MPRIS'), findsOneWidget);
      await tester.pumpAndSettle();

      await _pumpBsFirstFrame(tester, _bsSpec('system.hardware_schedule', stage: 'storage'));
      expect(find.text('存储与温控护栏 #239'), findsOneWidget);
      expect(find.text('剩余 4.2 GB · 自动暂停新录制'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hw-remux-btn')));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('剩余 6.8 GB · 空间充足'), findsOneWidget);

      await _pumpBsFirstFrame(tester, _bsSpec('system.hardware_schedule', stage: 'schedule'));
      expect(find.text('开播仲裁与睡眠倒计时'), findsOneWidget);
      final firstSlot = find.byKey(const ValueKey('schedule-conflict-0'));
      final secondSlot = find.byKey(const ValueKey('schedule-conflict-1'));
      final sleepMinutes = find.byKey(const ValueKey('schedule-sleep-minutes'));
      expect((tester.widget<Text>(firstSlot)).data, contains('阿岚在路上'));
      expect((tester.widget<Text>(secondSlot)).data, contains('山野阿澈'));
      expect(tester.widget<NumberFlow64>(sleepMinutes).text, '30 分钟');
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('schedule-swap-priority')));
      await tester.pumpAndSettle();
      expect((tester.widget<Text>(firstSlot)).data, contains('山野阿澈'));
      expect((tester.widget<Text>(secondSlot)).data, contains('阿岚在路上'));

      await tester.tap(find.byKey(const ValueKey('schedule-sleep-plus')));
      await tester.pumpAndSettle();
      expect(tester.widget<NumberFlow64>(sleepMinutes).text, '35 分钟');

      await tester.tap(find.byKey(const ValueKey('schedule-sleep-minus')));
      await tester.pumpAndSettle();
      expect(tester.widget<NumberFlow64>(sleepMinutes).text, '30 分钟');
      expect(tester.takeException(), isNull);
    });
  });
}
