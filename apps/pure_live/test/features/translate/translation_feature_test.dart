import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart' show withoutOrphan;
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/translate/translate_page.dart';
import 'package:pure_live/features/translate/translation_engine_section.dart';
import 'package:pure_live/features/translate/translation_offline_section.dart';
import 'package:pure_live/platform/offline_translate.dart';
import 'package:pure_live/routes/app_router.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/routes/settings_route_pages.dart';
import 'package:pure_live/shared/translate/companion_pairing_sheet.dart';
import 'package:pure_live/shared/translate/live_caption_overlay.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_host_helpers.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/tv_translation_dialog.dart';

import '../../support.dart';

final class _FakeHttp implements TranslationHttpClient {
  @override
  Future<TranslationHttpResponse> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async => TranslationHttpResponse(
    statusCode: 200,
    body: jsonEncode({
      'data': [
        {'id': 'deepseek-chat'},
      ],
    }),
  );

  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    Map<String, Object?> body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async => TranslationHttpResponse(
    statusCode: 200,
    body: jsonEncode({
      'choices': [
        {
          'message': {
            'content': jsonEncode({
              'translations': [
                {'id': 'playground', 'text': '感谢大家来看今天的直播！'},
              ],
            }),
          },
        },
      ],
    }),
  );

  @override
  Future<TranslationHttpResponse> postMultipart(
    Uri uri, {
    required Map<String, String> fields,
    required String fileField,
    required String filename,
    required Uint8List fileBytes,
    required String contentType,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
    TranslationCancelToken? cancelToken,
  }) async => const TranslationHttpResponse(statusCode: 200, body: '{}');
}

Future<({LiveStore store, AppServices services, Directory tempDir})> _makeEnv() async {
  final dir = await Directory.systemTemp.createTemp('purelive_tr_test_');
  final services = await testServices();
  return (store: services.store, services: services, tempDir: dir);
}

Future<({LiveStore store, AppServices services, Directory tempDir, TranslationHost host})> _makeWidgetEnv(
  WidgetTester tester,
) async {
  final res = (await tester.runAsync(() async {
    final env = await _makeEnv();
    final host = TranslationHost(store: env.store, httpClient: _FakeHttp(), observeLifecycle: false);
    await host.ready;
    return (store: env.store, services: env.services, tempDir: env.tempDir, host: host);
  }))!;
  addTearDown(
    () => tester.runAsync(() async {
      res.host.dispose();
      await res.services.close();
      if (res.tempDir.existsSync()) res.tempDir.deleteSync(recursive: true);
    }),
  );
  return res;
}

Future<void> _flushStore(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  await tester.pump();
}

Widget _wrapWithHost(AppServices services, TranslationHost host, Widget child) => ProviderScope(
  overrides: [appServicesProvider.overrideWithValue(services), translationHostProvider.overrideWithValue(host)],
  child: MaterialApp(home: child),
);

void main() {
  group('LiveCaptionOverlay & Layout Geometry', () {
    testWidgets('default OFF renders strictly nothing (zero layout/paint cost)', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LiveCaptionOverlay(
              enabled: false,
              geometry: CaptionLayoutGeometry(
                viewport: Rect.fromLTWH(0, 0, 400, 800),
                videoContent: Rect.fromLTWH(0, 0, 400, 800),
              ),
              appearance: CaptionAppearanceConfig(),
              caption: CaptionLineModel(
                utteranceId: 'u1',
                phase: CaptionPhase.committed,
                sourceText: 'hello',
                targetText: '你好',
              ),
            ),
          ),
        ),
      );
      expect(find.byKey(const ValueKey('live-caption-card')), findsNothing);
      expect(find.text('你好'), findsNothing);
    });

    testWidgets('draft never borrows prior target text; stabilized and committed render progressively', (tester) async {
      const geo = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, 400, 800),
        videoContent: Rect.fromLTWH(0, 0, 400, 800),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LiveCaptionOverlay(
              enabled: true,
              geometry: geo,
              appearance: CaptionAppearanceConfig(),
              caption: CaptionLineModel(
                utteranceId: 'u-draft',
                phase: CaptionPhase.draft,
                sourceText: '안녕하세요',
                targetText: 'STALE TARGET MUST BE HIDDEN',
              ),
            ),
          ),
        ),
      );
      expect(find.text('안녕하세요'), findsOneWidget);
      expect(find.text('STALE TARGET MUST BE HIDDEN'), findsNothing);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: LiveCaptionOverlay(
              enabled: true,
              geometry: geo,
              appearance: CaptionAppearanceConfig(),
              caption: CaptionLineModel(
                utteranceId: 'u-commit',
                phase: CaptionPhase.committed,
                sourceText: 'おはようございます',
                targetText: '早上好',
              ),
            ),
          ),
        ),
      );
      expect(find.text('早上好'), findsOneWidget);
      expect(find.text('おはようございます'), findsOneWidget);
    });

    test('Douyin vertical fullscreen strictly enforces bottomInset >= max(152, measured + 8)', () {
      const smallBar = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, 390, 844),
        videoContent: Rect.fromLTWH(0, 0, 390, 844),
        streamerBar: Rect.fromLTWH(0, 784, 390, 60),
      );
      final safeSmall = smallBar.computeSafeRect(isDouyinVertical: true);
      expect(844 - safeSmall.bottom, greaterThanOrEqualTo(152));

      const tallBar = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, 390, 844),
        videoContent: Rect.fromLTWH(0, 0, 390, 844),
        streamerBar: Rect.fromLTWH(0, 664, 390, 180),
      );
      final safeTall = tallBar.computeSafeRect(isDouyinVertical: true);
      expect(844 - safeTall.bottom, greaterThanOrEqualTo(188));
    });

    testWidgets('edit mode supports dragging and committing anchor; 2.0x TextScaler degrades without overflow', (
      tester,
    ) async {
      Offset? committed;
      var completed = false;
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(360, 200), textScaler: TextScaler.linear(2)),
          child: MaterialApp(
            home: Scaffold(
              body: LiveCaptionOverlay(
                enabled: true,
                editing: true,
                geometry: const CaptionLayoutGeometry(
                  viewport: Rect.fromLTWH(0, 0, 360, 200),
                  videoContent: Rect.fromLTWH(0, 0, 360, 200),
                ),
                appearance: const CaptionAppearanceConfig(),
                onAnchorChanged: (v) => committed = v,
                onEditComplete: () => completed = true,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.drag(find.byKey(const ValueKey('live-caption-card')), const Offset(0, -40));
      await tester.pump();
      await tester.tap(find.text('完成'));
      await tester.pump();
      expect(completed, isTrue);
      expect(committed, isNotNull);
      expect(committed!.dy, lessThan(1));
    });

    testWidgets('playbackClockSynced transitions immediately on translated lines and uses 350ms draft dwell', (
      tester,
    ) async {
      const geo = CaptionLayoutGeometry(
        viewport: Rect.fromLTWH(0, 0, 400, 800),
        videoContent: Rect.fromLTWH(0, 0, 400, 800),
      );
      Widget buildOverlay(CaptionLineModel caption) => MaterialApp(
        home: Scaffold(
          body: LiveCaptionOverlay(
            enabled: true,
            playbackClockSynced: true,
            geometry: geo,
            appearance: const CaptionAppearanceConfig(),
            caption: caption,
          ),
        ),
      );
      await tester.pumpWidget(
        buildOverlay(
          const CaptionLineModel(utteranceId: 'u1', phase: CaptionPhase.committed, sourceText: '一', targetText: 'One'),
        ),
      );
      expect(find.text('One'), findsOneWidget);
      await tester.pumpWidget(
        buildOverlay(
          const CaptionLineModel(utteranceId: 'u2', phase: CaptionPhase.committed, sourceText: '二', targetText: 'Two'),
        ),
      );
      expect(find.text('Two'), findsOneWidget);
      await tester.pumpWidget(
        buildOverlay(const CaptionLineModel(utteranceId: 'u3', phase: CaptionPhase.draft, sourceText: '三')),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('三'), findsOneWidget);
    });
  });

  group('TranslationControlSheet, SettingsPage, TV Dialog & Host', () {
    testWidgets('Control sheet toggles master switch, display mode, and -3s..+3s offset', (tester) async {
      final env = await _makeWidgetEnv(tester);
      final host = env.host;

      expect(host.preferences.enabled, isFalse);
      expect(host.isRuntimeActive, isFalse);

      await tester.pumpWidget(
        _wrapWithHost(
          env.services,
          host,
          Scaffold(
            body: TranslationControlSheet(onClose: () {}, onOpenTranscript: () {}, onOpenSettings: () {}),
          ),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('translate-master-switch')));
      await _flushStore(tester);
      expect(host.preferences.enabled, isTrue);
      expect(host.isRuntimeActive, isTrue);

      await tester.tap(find.byKey(const ValueKey('format-targetOnly')));
      await _flushStore(tester);
      expect(host.preferences.displayMode, TranslationDisplayMode.targetOnly);

      expect(find.byKey(const ValueKey('room-translate-telemetry-strip')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('offset-plus')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('offset-plus')));
      await _flushStore(tester);
      expect(host.preferences.subtitleOffsetMs, 100);
      expect(find.text('+0.1 秒'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('offset-reset')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('offset-reset')));
      await _flushStore(tester);
      expect(host.preferences.subtitleOffsetMs, 0);

      // Switch Zone 1 back to bilingual and verify all 4 zones' independent mode & top/bottom order controls.
      await tester.ensureVisible(find.byKey(const ValueKey('format-bilingual')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('format-bilingual')));
      await _flushStore(tester);
      expect(host.preferences.displayMode, TranslationDisplayMode.bilingual);

      await tester.ensureVisible(find.byKey(const ValueKey('room-1-order-source-top')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-1-order-source-top')));
      await _flushStore(tester);
      expect(host.preferences.targetOnTop, isFalse);

      await tester.ensureVisible(find.byKey(const ValueKey('room-2-order-target-top')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-2-order-target-top')));
      await _flushStore(tester);
      expect(host.preferences.chatTargetOnTop, isTrue);

      // Zone 3 (Landscape Top Flying Danmaku) -> bilingual -> flip order independently of Zone 2.
      final z3Bilingual = find.descendant(
        of: find.byKey(const ValueKey('room-landscape-danmaku-mode')),
        matching: find.text('双语'),
      );
      await tester.ensureVisible(z3Bilingual);
      await tester.pump();
      await tester.tap(z3Bilingual);
      await _flushStore(tester);
      expect(host.preferences.danmakuDisplayMode, TranslationDisplayMode.bilingual);
      expect(host.preferences.translateVisibleChat, isTrue);

      await tester.ensureVisible(find.byKey(const ValueKey('room-3-order-source-top')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-3-order-source-top')));
      await _flushStore(tester);
      expect(host.preferences.danmakuTargetOnTop, isFalse);
      expect(host.preferences.chatTargetOnTop, isTrue);

      // Zone 4 (Landscape Bottom Speech Caption) -> bilingual -> targetOnTop independently of Zone 1.
      final z4Bilingual = find.descendant(
        of: find.byKey(const ValueKey('room-landscape-caption-mode')),
        matching: find.text('双语'),
      );
      await tester.ensureVisible(z4Bilingual);
      await tester.pump();
      await tester.tap(z4Bilingual);
      await _flushStore(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('room-4-order-target-top')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-4-order-target-top')));
      await _flushStore(tester);
      expect(host.preferences.effectiveLandscapeCaptionTargetOnTop, isTrue);
      expect(host.preferences.targetOnTop, isFalse);

      // Disable again -> runtime tears down cleanly to zero overhead.
      await tester.ensureVisible(find.byKey(const ValueKey('translate-master-switch')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('translate-master-switch')));
      await _flushStore(tester);
      expect(host.isRuntimeActive, isFalse);
    });

    testWidgets('Settings page shows #101520 preview, 5 offline models, 7 isolation rules & testConnection', (
      tester,
    ) async {
      final env = await _makeWidgetEnv(tester);
      final host = env.host;
      await tester.runAsync(
        () => host.saveCloudConfig(selection: host.cloudSelection, apiKey: 'sk-test-1234567890abcdef'),
      );

      await tester.pumpWidget(_wrapWithHost(env.services, host, const TranslationSettingsPage()));
      await tester.pump();

      // Verify #101520 pinned preview canvas, chat order preview, & 3-state chips stay fixed while scrolling.
      expect(find.byKey(const ValueKey('translate-pinned-preview-dock')), findsOneWidget);
      final preview = tester.widget<Container>(find.byKey(const ValueKey('translate-preview-canvas')));
      expect((preview.decoration! as BoxDecoration).color, const Color(0xFF101520));
      final previewTopBefore = tester.getTopLeft(find.byKey(const ValueKey('translate-pinned-preview-dock'))).dy;
      await tester.tap(find.byKey(const ValueKey('preview-chip-draft')));
      await tester.pump();
      expect(find.text('感谢大家来看今天的直播！'), findsNothing);

      // Verify curated tiered offline mode separates ASR (3 curated winners) vs MT (ML Kit + HY-MT 1.8B) cleanly.
      final settingsScroll = find.descendant(
        of: find.byKey(const ValueKey('settings-translate-scroll')),
        matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down),
      );
      await tester.scrollUntilVisible(find.byKey(const ValueKey('mode-localOffline')), 200, scrollable: settingsScroll);
      expect(find.byKey(const ValueKey('mode-localOffline')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mode-localOffline')));
      await _flushStore(tester);
      // Verify all-8-client form-factor switcher renders and lets user inspect desktop/TV/Apple guides.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-client-formfactor-strip')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-client-formfactor-strip')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-sensevoice-small-int8-2025')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-sensevoice-small-int8-2025')), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-model-nemotron-streaming-en-0.6b-int8')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-peel-listen-1-46mb-int8')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-peel-listen-1-46mb-int8')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-tinylid-v10')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-tinylid-v10')), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-tinyasr-expansion')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-hy-mt3-1.8b-q4km')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-hy-mt3-1.8b-q4km')), findsOneWidget);
      // Retired HY-MT1.5 & legacy uninstalled Zipformer / dead Silero / Marian rows stay completely hidden.
      expect(find.byKey(const ValueKey('offline-model-hy-mt1.5-1.8b-q4km')), findsNothing);
      expect(find.byKey(const ValueKey('offline-model-streaming-zipformer-en-20m')), findsNothing);
      expect(find.byKey(const ValueKey('offline-model-silero-vad-v5')), findsNothing);
      expect(find.byKey(const ValueKey('offline-model-silero-vad-v6')), findsNothing);
      expect(find.byKey(const ValueKey('offline-model-marian-mt-ko-zh-int8')), findsNothing);
      // Confirm pinned preview never moved while scrolling down!
      final previewTopAfter = tester.getTopLeft(find.byKey(const ValueKey('translate-pinned-preview-dock'))).dy;
      expect(previewTopAfter, previewTopBefore);

      // Switch back to Cloud BYOK and verify testConnection() & real quickTranslate() playground.
      await tester.runAsync(() => host.updatePreferences(host.preferences.copyWith(mode: TranslationMode.cloudByok)));
      await tester.pump();
      final res = (await tester.runAsync(host.testConnection))!;
      await tester.pump();
      expect(res.ok, isTrue);
      expect(host.connectionSummary, contains('连接成功'));
      final quick = (await tester.runAsync(() => host.quickTranslate('配信ありがとう！')))!;
      expect(quick.ok, isTrue);
      expect(quick.translated, isNotEmpty);

      // Verify 7-category WebDAV isolation dialog opens cleanly.
      final isolationRow = find.byKey(const ValueKey('settings-translate-isolation'));
      tester.state<ScrollableState>(settingsScroll.first).position.jumpTo(0);
      await tester.pump();
      await tester.scrollUntilVisible(isolationRow, 300, scrollable: settingsScroll.first);
      await tester.ensureVisible(isolationRow);
      await tester.pump();
      await tester.tap(isolationRow);
      await tester.pump();
      expect(find.byKey(const ValueKey('translation-isolation-dialog')), findsOneWidget);
      expect(find.text('双向禁止'), findsNWidgets(5));
      expect(find.text('允许同步'), findsNWidgets(2));
    });

    testWidgets('Offline section splits ML Kit, embedded GGUF, Apple MT, and 7B/30B-A3B desktop gates', (tester) async {
      final env = await _makeWidgetEnv(tester);
      final host = env.host;
      await tester.runAsync(
        () => host.updatePreferences(host.preferences.copyWith(mode: TranslationMode.localOffline)),
      );
      await tester.pumpWidget(
        _wrapWithHost(
          env.services,
          host,
          Scaffold(
            body: SingleChildScrollView(child: TranslationOfflineSection(host: host)),
          ),
        ),
      );
      await tester.pump();
      final rootScroll = find.byType(Scrollable).first;
      final clientStrip = find.descendant(
        of: find.byKey(const ValueKey('offline-client-formfactor-strip')),
        matching: find.byType(Scrollable),
      );
      // Windows: no ML Kit, embedded Hy-MT3 unlocked (HY-MT1.5 retired), 7B/30B-A3B VRAM gates shown.
      final winChip = find.byKey(const ValueKey('offline-client-windows'));
      await tester.scrollUntilVisible(winChip, 120, scrollable: clientStrip);
      await tester.ensureVisible(winChip);
      await tester.pump();
      await tester.tap(winChip);
      await tester.pump();
      expect(find.byKey(const ValueKey('offline-mt-mlkit-card')), findsNothing);
      expect(find.byKey(const ValueKey('offline-apple-mt-card')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-hy-mt3-1.8b-q4km')),
        250,
        scrollable: rootScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-hy-mt3-1.8b-q4km')), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-model-hy-mt1.5-1.8b-q4km')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-companion-gate-hy-mt3-30b-a3b-q4km')),
        250,
        scrollable: rootScroll,
      );
      expect(find.byKey(const ValueKey('offline-companion-gate-hy-mt3-7b-q4km')), findsOneWidget);
      expect(find.byKey(const ValueKey('offline-companion-gate-hy-mt3-30b-a3b-q4km')), findsOneWidget);
      // iPhone: Apple native Translation shown, no ML Kit, no embedded GGUF.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-client-formfactor-strip')),
        -250,
        scrollable: rootScroll,
      );
      final iosChip = find.byKey(const ValueKey('offline-client-iosPhone'));
      await tester.scrollUntilVisible(iosChip, -120, scrollable: clientStrip);
      await tester.ensureVisible(iosChip);
      await tester.pump();
      await tester.tap(iosChip);
      await tester.pump();
      expect(find.byKey(const ValueKey('offline-mt-mlkit-card')), findsNothing);
      expect(find.byKey(const ValueKey('offline-model-hy-mt3-1.8b-q4km')), findsNothing);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('offline-apple-mt-card')), 250, scrollable: rootScroll);
      expect(find.byKey(const ValueKey('offline-apple-mt-card')), findsOneWidget);
    });

    testWidgets('TV translation D-Pad dialog toggles enabled & closes on Escape', (tester) async {
      final env = await _makeWidgetEnv(tester);
      final host = env.host;
      var closed = false;

      await tester.pumpWidget(
        _wrapWithHost(env.services, host, Scaffold(body: TvTranslationMenuDialog(onClose: () => closed = true))),
      );
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await _flushStore(tester);
      expect(host.preferences.enabled, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(closed, isTrue);
    });

    test('Host background circuit breaker, route registration, and atomic recording .srt export', () async {
      final env = await _makeEnv();
      final host = TranslationHost(store: env.store, httpClient: _FakeHttp(), observeLifecycle: false);
      addTearDown(() async {
        host.dispose();
        await env.services.close();
        if (env.tempDir.existsSync()) env.tempDir.deleteSync(recursive: true);
      });

      // Route wiring check.
      expect(buildSettingsRoutePage(const RouteArgs(RoutePath.kLiveTranslation)), isA<TranslationSettingsPage>());
      expect(pageRoutes.containsKey(RoutePath.kLiveTranslation), isTrue);

      // Lifecycle background circuit breaker (even when setEnabled is called before ready completes!).
      await host.setEnabled(enabled: true);
      await host.ready;
      host.didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(host.snapshot.state, TranslationRuntimeState.suspended);
      expect(host.snapshot.reason, TranslationStateReason.backgrounded);

      host.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(host.snapshot.state, isNot(TranslationRuntimeState.suspended));

      // Atomic recording .srt export without lingering .partial files.
      final mediaFile = File('${env.tempDir.path}/clip.mp4')..writeAsBytesSync([0, 1, 2, 3]);
      final job = await host.exportRecordingSubtitles(
        recordingId: 'rec-1',
        directory: env.tempDir,
        baseName: 'clip',
        mediaFile: mediaFile,
        variants: const {SubtitleExportVariant.bilingual},
        postProcessor:
            ({
              required mediaFile,
              required resumeFrom,
              required isInterrupted,
              required registerCancel,
              required onCheckpoint,
            }) async => const [
              RecordingSubtitleCue(
                startUs: RecordTimeUs(0),
                endUs: RecordTimeUs(2000000),
                sourceText: 'Hello stream',
                translatedText: '你好直播间',
              ),
            ],
      );
      expect(job.phase, RecordingSubtitlePhase.completed);
      expect(host.recordingJobFor('rec-1')?.phase, RecordingSubtitlePhase.completed);
      final srt = File('${env.tempDir.path}/clip.bilingual.srt');
      expect(srt.existsSync(), isTrue);
      expect(srt.readAsStringSync(), contains('你好直播间'));
      final leftoverPartials = env.tempDir.listSync().where((e) => e.path.endsWith('.partial'));
      expect(leftoverPartials, isEmpty);
    });

    test('OnDeviceOfflineTextTranslator strips Chatterino U+034F invisible characters on 0ms slang fast-path', () {
      OnDeviceOfflineTextTranslator.clearCache();
      final tx = OnDeviceOfflineTextTranslator();
      expect(tx.tryTranslateInstantSync('KEKW \u034f', targetLanguage: 'zh-CN'), '爆笑 (KEKW)');
      expect(tx.tryTranslateInstantSync('\u200Bggwp\uFEFF', targetLanguage: 'zh-CN'), '打得漂亮 (GGWP)');
      expect(tx.tryTranslateInstantSync('KEKW', targetLanguage: 'zh-CN', allowMlKitCache: false), '爆笑 (KEKW)');
      expect(tx.lastLatencyMs, 0);
    });

    test(
      'Direct reopen is strictly bounded to max 1 per logical source and skips unsupported protocols (NEW-P0-01)',
      () async {
        final env = await _makeEnv();
        final host = TranslationHost(store: env.store, httpClient: _FakeHttp(), observeLifecycle: false);
        addTearDown(() async {
          host.dispose();
          await env.services.close();
          if (env.tempDir.existsSync()) env.tempDir.deleteSync(recursive: true);
        });
        await host.ready;
        await host.saveCloudConfig(selection: host.cloudSelection, apiKey: 'sk-test-key');
        await host.updatePreferences(const TranslationPreferences(enabled: true));

        // 1. Unsupported direct protocol (rtmp://) must NEVER invoke reopenForAudioObservation().
        final rtmpRoom = _FakeDirectRoom(
          room: LiveRoom(platform: 'bilibili', roomId: '101', title: 'RTMP', nick: 'Host'),
          initialInput: _FakeDirectMediaInput(Uri.parse('rtmp://live.example.com/app/stream')),
        );
        await host.attachRoom(rtmpRoom);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(rtmpRoom.reopenCount, 0);
        expect(host.audioObservationUnavailable, isTrue);
        await host.detachRoom(rtmpRoom);

        // 2. Eligible HTTP FLV direct input that keeps returning fresh DirectInput instances must reopen AT MOST ONCE.
        final flvRoom = _FakeDirectRoom(
          room: LiveRoom(platform: 'bilibili', roomId: '102', title: 'FLV', nick: 'Host'),
          initialInput: _FakeDirectMediaInput(
            Uri.parse('https://cdn.example.com/live/102.flv'),
            format: StreamFormat.flv,
          ),
          onReopenEmitFreshDirect: true,
        );
        await host.attachRoom(flvRoom);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(flvRoom.reopenCount, 1);
        expect(host.audioObservationUnavailable, isTrue);
        await host.detachRoom(flvRoom);
        await rtmpRoom.dispose();
        await flvRoom.dispose();
      },
    );

    test(
      'Background teardown resets _isBackgrounded so subsequent foreground re-enable attaches cleanly (NEW-P0-05)',
      () async {
        final env = await _makeEnv();
        final host = TranslationHost(store: env.store, httpClient: _FakeHttp(), observeLifecycle: false);
        addTearDown(() async {
          host.dispose();
          await env.services.close();
          if (env.tempDir.existsSync()) env.tempDir.deleteSync(recursive: true);
        });
        await host.ready;
        await host.setEnabled(enabled: true);
        host.didChangeAppLifecycleState(AppLifecycleState.paused);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(host.snapshot.state, TranslationRuntimeState.suspended);

        // Disable while backgrounded -> teardown must reset backgrounded flag!
        await host.setEnabled(enabled: false);
        expect(host.isRuntimeActive, isFalse);

        // Re-enable in foreground -> must NOT stay stuck in backgrounded state!
        await host.setEnabled(enabled: true);
        expect(host.needsObservableRelay, isTrue);
        expect(host.snapshot.reason, isNot(TranslationStateReason.backgrounded));
      },
    );

    test('paused direct stream preserves single reopen opportunity until playback resumes (B02)', () async {
      final env = await _makeEnv();
      final host = TranslationHost(
        store: env.store,
        httpClient: _FakeHttp(),
        modelRootDir: env.tempDir,
        observeLifecycle: false,
      );
      await host.ready;
      await host.saveCloudConfig(selection: host.cloudSelection, apiKey: 'sk-test-key');
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'bilibili', roomId: '202', title: 'paused test', nick: 'Host'),
        initialInput: _FakeDirectMediaInput(
          Uri.parse('https://cdn.example.com/live/202.flv'),
          format: StreamFormat.flv,
        ),
        initiallyPaused: true,
      );
      addTearDown(() async {
        await room.dispose();
        host.dispose();
        await env.services.close();
        if (env.tempDir.existsSync()) env.tempDir.deleteSync(recursive: true);
      });

      await host.attachRoom(room);
      await host.updatePreferences(const TranslationPreferences(enabled: true));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      // While paused, single reopen budget must NOT be wasted!
      expect(room.reopenCount, 0);
      expect(host.audioObservationUnavailable, isFalse);

      // Resuming playback triggers the single direct->relay reopen cleanly.
      room.paused = false;
      await host.setPlaybackPaused(paused: false);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(room.reopenCount, 1);
    });

    test('rapid A->B->A preference update never leaves offline providers unconfigured (B05)', () async {
      final env = await _makeEnv();
      final host = TranslationHost(
        store: env.store,
        httpClient: _FakeHttp(),
        modelRootDir: env.tempDir,
        observeLifecycle: false,
      );
      await host.ready;
      addTearDown(() async {
        host.dispose();
        await env.services.close();
        if (env.tempDir.existsSync()) env.tempDir.deleteSync(recursive: true);
      });

      const prefsA = TranslationPreferences(
        enabled: true,
        mode: TranslationMode.localOffline,
        translateVisibleChat: true,
      );
      const prefsB = TranslationPreferences(enabled: true, translateVisibleChat: true);
      await host.updatePreferences(prefsA);
      // Fire B immediately followed by A without awaiting B.
      final fB = host.updatePreferences(prefsB);
      final fA = host.updatePreferences(prefsA);
      await Future.wait([fB, fA]);

      expect(host.preferences.mode, TranslationMode.localOffline);
      expect(host.isRuntimeActive, isTrue);
      // Local offline text translator must still be wired (supportsTextTranslation == true).
      expect(host.snapshot.capabilities.supportsTextTranslation, isTrue);
    });

    test('RelayAudioTapBinding rejects late parts after full parent and supports cross-parent compensation (B12)', () async {
      final relay = _FakeObservableHlsRelay();
      final input = _FakeObservableHlsInput(Uri.parse('http://127.0.0.1:9999/live/index.m3u8'), relay);
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: '42', title: 'll-hls', nick: 'Host'),
        initialInput: input,
      );
      final binding = RelayAudioTapBinding();
      final source = binding.attach(room);
      expect(source, isA<HlsAudioSubscriber>());
      final hlsSub = source! as HlsAudioSubscriber;
      final emitted = <TimedAudioFrame>[];
      final sub = hlsSub.open(const AudioRequest(epoch: TranslationEpoch())).listen((ev) {
        if (ev is AudioFrameEvent) emitted.add(ev.frame);
      });
      addTearDown(() async {
        await sub.cancel();
        binding.detach();
        await room.dispose();
      });

      final adts = Uint8List.fromList([
        0xFF,
        0xF1,
        0x4C,
        0x80,
        0x02,
        0x1F,
        0xFC,
        0x01,
        0x02,
        0x03,
        0x04,
        0x05,
        0x06,
        0x07,
        0x08,
        0x09,
      ]);

      // Multi-frame ADTS (27 frames = 3 demuxed 192 ms units = 576 ms) for compensated full parents so the
      // covered 500 ms part-0 prefix trims the first 2 units (384 ms) and emits exactly 1 uncovered tail unit.
      final adtsComp = Uint8List.fromList([for (var i = 0; i < 27; i++) ...adts]);

      // Case 1: Full parent 41 arrives first -> late part of 41 must be rejected.
      relay
        ..emitSegment(
          HlsObservedSegment(
            sequence: 41,
            uri: Uri.parse('https://cdn.example/seg41.ts'),
            bytes: adts,
            durationUs: 2000000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4100,
            parentSequence: 41,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg41_p0.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(emitted, hasLength(1));

      // Case 2: Part 0 of parent 42 (500ms) -> Full parent 42 (2000ms) -> Late part 1 of parent 42 (500ms).
      // Late part 1 must be rejected and cumulative media timeline must stay at 4000ms (2000+2000), NOT 4500ms!
      relay
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4200,
            parentSequence: 42,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg42_p0.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 42,
            uri: Uri.parse('https://cdn.example/seg42.ts'),
            bytes: adtsComp,
            durationUs: 2000000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4201,
            parentSequence: 42,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg42_p1.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(emitted, hasLength(3));
      // Full parent 42 compensation trims the covered 500ms prefix and emits the uncovered tail with discontinuity=true.
      expect(emitted.last.mediaStartUs.us, inInclusiveRange(2350000, 2500000));
      expect(emitted.last.discontinuity, isTrue);

      // Case 3: Strict chronological ordering across parents: part 0 of 43 -> part 0 of 44 ->
      // late full parent 43 (dropped rather than replayed out-of-order after 44.0!) ->
      // active full parent 44 (trims covered 500ms prefix, emits tail) -> full parent 45.
      relay
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4300,
            parentSequence: 43,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg43_p0.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4400,
            parentSequence: 44,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg44_p0.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 43,
            uri: Uri.parse('https://cdn.example/seg43.ts'),
            bytes: adtsComp,
            durationUs: 2000000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 44,
            uri: Uri.parse('https://cdn.example/seg44.ts'),
            bytes: adtsComp,
            durationUs: 2000000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 45,
            uri: Uri.parse('https://cdn.example/seg45.ts'),
            bytes: adts,
            durationUs: 2000000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(emitted, hasLength(7));
      // 43.0 at 4000ms, 44.0 at 4500ms, full 43 dropped (chronological), full 44 trimmed at ~4884ms, full 45 at 6500ms.
      expect(emitted[3].mediaStartUs.us, 4000000);
      expect(emitted[4].mediaStartUs.us, 4500000);
      expect(emitted[5].mediaStartUs.us, inInclusiveRange(4850000, 5000000));
      expect(emitted[5].discontinuity, isTrue);
      expect(emitted[6].mediaStartUs.us, 6500000);
      expect(emitted[6].discontinuity, isFalse);

      // Case 4: Active-parent continuation after partial gap stays strictly monotonic (46.0 -> 47.0 -> late 46 dropped -> 47.1).
      relay
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4600,
            parentSequence: 46,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg46_p0.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4700,
            parentSequence: 47,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg47_p0.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 46,
            uri: Uri.parse('https://cdn.example/seg46.ts'),
            bytes: adtsComp,
            durationUs: 2000000,
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4701,
            parentSequence: 47,
            isPart: true,
            uri: Uri.parse('https://cdn.example/seg47_p1.ts'),
            bytes: adts,
            durationUs: 500000,
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(emitted, hasLength(10));
      expect(emitted[7].mediaStartUs.us, 8500000);
      expect(emitted[8].mediaStartUs.us, 9000000);
      expect(emitted[9].mediaStartUs.us, 9500000);
      expect(emitted[9].discontinuity, isFalse);
    });

    test(
      'Hardware decode state rejects software and unknown/timeout transitions until confirmed hardware (B17)',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const channel = MethodChannel('pure_live/offline_translate');
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
          call,
        ) async {
          if (call.method == 'getDeviceTelemetry') {
            return <String, Object?>{
              'totalRamBytes': 8 * 1024 * 1024 * 1024,
              'availRamBytes': 4 * 1024 * 1024 * 1024,
              'lowMemory': false,
              'isArm64': true,
              'thermalStatus': 'nominal',
              'nativeHeapBytes': 0,
              'processPssBytes': 0,
              'hwDecoderAvailable': true,
              'loadedTranslatorPairs': 0,
            };
          }
          if (call.method == 'isSupported') return true;
          if (call.method == 'listInstalled') return <String>['en', 'zh'];
          if (call.method == 'warmUp') return true;
          if (call.method == 'releaseTranslators') return true;
          return null;
        });
        addTearDown(
          () =>
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
        );

        final env = await _makeEnv();
        bool? currentHwState = false;
        final room = _FakeDirectRoom(
          room: LiveRoom(platform: 'twitch', roomId: '17', title: 'hwdec', nick: 'Host'),
          initialInput: _FakeDirectMediaInput(Uri.parse('https://cdn.example/live.m3u8'), format: StreamFormat.hls),
          hwDecodeReader: () async => currentHwState,
        );
        final host = TranslationHost(
          store: env.store,
          httpClient: _FakeHttp(),
          modelRootDir: env.tempDir,
          observeLifecycle: false,
        );
        await host.ready;
        addTearDown(() async {
          await room.dispose();
          host.dispose();
          await env.services.close();
          if (env.tempDir.existsSync()) env.tempDir.deleteSync(recursive: true);
        });

        await host.attachRoom(room);
        await host.updatePreferences(
          const TranslationPreferences(enabled: true, mode: TranslationMode.localOffline, translateVisibleChat: true),
        );

        // 1. Confirmed software decode -> chat remains available while speech is blocked.
        expect(host.snapshot.state, TranslationRuntimeState.degraded);
        expect(host.snapshot.reason, TranslationStateReason.softwareVideoDecode);

        // 2. Subsequent stats timeout/unknown (`null`) must NEVER promote software -> verified!
        currentHwState = null;
        await host.pollDeviceGuardrailsForTest();
        expect(host.snapshot.state, TranslationRuntimeState.degraded);
        expect(host.snapshot.reason, TranslationStateReason.softwareVideoDecode);

        // 3. Confirmed hardware decode (`true`) recovers admission cleanly!
        currentHwState = true;
        await host.pollDeviceGuardrailsForTest();
        expect(host.snapshot.reason, isNot(TranslationStateReason.softwareVideoDecode));

        // 4. Stale async hardware-decode result from Room A arriving AFTER switching to Room B
        //    (software decode) must be discarded and NEVER pollute Room B's cache or device profile!
        final delayedRoomACompleter = Completer<bool?>();
        var roomAReadCalls = 0;
        final roomA = _FakeDirectRoom(
          room: LiveRoom(platform: 'twitch', roomId: '17a', title: 'roomA', nick: 'HostA'),
          initialInput: _FakeDirectMediaInput(Uri.parse('https://cdn.example/roomA.m3u8'), format: StreamFormat.hls),
          hwDecodeReader: () {
            roomAReadCalls++;
            return delayedRoomACompleter.future;
          },
        );
        bool? roomBHwState = false;
        var roomBReadCalls = 0;
        final roomB = _FakeDirectRoom(
          room: LiveRoom(platform: 'twitch', roomId: '17b', title: 'roomB', nick: 'HostB'),
          initialInput: _FakeDirectMediaInput(Uri.parse('https://cdn.example/roomB.m3u8'), format: StreamFormat.hls),
          hwDecodeReader: () async {
            roomBReadCalls++;
            return roomBHwState;
          },
        );
        addTearDown(() async {
          if (!delayedRoomACompleter.isCompleted) delayedRoomACompleter.complete(null);
          await roomA.dispose();
          await roomB.dispose();
        });

        await host.detachRoom(room);
        await host.attachRoom(roomA);
        // Start Room A poll without awaiting so its hardware stats read stays in flight.
        final staleRoomAPoll = host.pollDeviceGuardrailsForTest();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(roomAReadCalls, 1);

        // Switch to Room B (reusing the same TranslationSessionController) and confirm software decode.
        await host.detachRoom(roomA);
        await host.attachRoom(roomB);
        await host.pollDeviceGuardrailsForTest();
        expect(roomBReadCalls, 1);
        expect(host.snapshot.state, TranslationRuntimeState.degraded);
        expect(host.snapshot.reason, TranslationStateReason.softwareVideoDecode);

        // Now Room A's delayed read resolves `true` (hardware) — MUST be completely ignored!
        delayedRoomACompleter.complete(true);
        await staleRoomAPoll;
        expect(host.snapshot.state, TranslationRuntimeState.degraded);
        expect(host.snapshot.reason, TranslationStateReason.softwareVideoDecode);

        // Even a subsequent `null` (timeout/unknown) on Room B must stay blocked (cache not poisoned!).
        roomBHwState = null;
        await host.pollDeviceGuardrailsForTest();
        expect(host.snapshot.state, TranslationRuntimeState.degraded);
        expect(host.snapshot.reason, TranslationStateReason.softwareVideoDecode);
      },
    );

    test('resolveDanmakuTranslation coalesces in-flight chat translation without duplicating ML Kit calls', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var translateCalls = 0;
      const offlineCh = MethodChannel('pure_live/offline_translate');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(offlineCh, (
        call,
      ) async {
        if (call.method == 'isSupported') return true;
        if (call.method == 'listInstalled') return ['en', 'zh'];
        if (call.method == 'warmUp') return true;
        if (call.method == 'translate') {
          translateCalls++;
          await Future<void>.delayed(const Duration(milliseconds: 25));
          return <String, Object?>{'text': '你好世界', 'sourceLang': 'en', 'latencyMs': 18, 'sameLanguage': false};
        }
        if (call.method == 'getDeviceTelemetry') {
          return <String, Object?>{
            'totalRamBytes': 12 * 1024 * 1024 * 1024,
            'availRamBytes': 6 * 1024 * 1024 * 1024,
            'isArm64': true,
            'thermalSeverity': 0,
            'processPssBytes': 100 * 1024 * 1024,
            'nativeHeapBytes': 20 * 1024 * 1024,
            'lowMemory': false,
            'hwDecoderAvailable': true,
            'loadedTranslatorPairs': 1,
          };
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(offlineCh, null);
      });

      OnDeviceOfflineTextTranslator.clearCache();
      final env = await _makeEnv();
      addTearDown(() async {
        await env.services.close();
        if (env.tempDir.existsSync()) await env.tempDir.delete(recursive: true);
      });

      final host = TranslationHost(store: env.store, modelRootDir: env.tempDir, observeLifecycle: false);
      addTearDown(host.dispose);
      await host.ready;
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'fly1', title: 'FlyTest', nick: 'Host'),
        initialInput: _FakeDirectMediaInput(Uri.parse('https://cdn.example/fly.m3u8'), format: StreamFormat.hls),
        hwDecodeReader: () async => true,
      );
      addTearDown(room.dispose);
      await host.attachRoom(room);
      await host.updatePreferences(
        host.preferences.copyWith(
          enabled: true,
          mode: TranslationMode.localOffline,
          targetLanguage: 'zh-CN',
          translateVisibleChat: true,
          danmakuDisplayMode: TranslationDisplayMode.targetOnly,
        ),
      );

      const msg = LiveMessage(
        type: LiveMessageType.chat,
        userName: 'alice',
        message: 'hello world live test',
        color: LiveMessageColor.white,
      );
      // Chat list submits first, then flying danmaku resolves the same message immediately while in-flight.
      host.submitChatMessage('chat-1', msg);
      final resolved = await host.resolveDanmakuTranslation(msg);
      expect(resolved, '你好世界');
      expect(translateCalls, 1);

      // Second lookup hits room text cache in 0 ms without another ML Kit call.
      final second = await host.resolveDanmakuTranslation(msg);
      expect(second, '你好世界');
      expect(translateCalls, 1);
    });

    test('RelayAudioTapBinding forwards CMAF init segments without polluting throughput samples', () {
      final relay = _FakeObservableHlsRelay();
      final input = _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay);
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'cmaf1', title: 'CMAF', nick: 'Host'),
        initialInput: input,
      );
      addTearDown(room.dispose);

      var throughputCalls = 0;
      final binding = RelayAudioTapBinding();
      addTearDown(binding.detach);
      final source = binding.attach(
        room,
        onSegmentThroughput: ({
          required bytes,
          required elapsedMs,
          downloadStartedAt,
          downloadCompletedAt,
          downloadRouteEpoch,
          sampleKey,
        }) => throughputCalls++,
      );
      expect(source, isA<HlsAudioSubscriber>());
      final hlsSub = source! as HlsAudioSubscriber;

      final initBytes = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 0]);
      relay.emitSegment(
        HlsObservedSegment(
          sequence: 0,
          uri: Uri.parse('https://cdn.example/live/init.mp4'),
          bytes: initBytes,
          isInitSegment: true,
          downloadDurationMs: 12,
        ),
      );
      expect(throughputCalls, 0);
      expect(hlsSub.feed.latestInitSegment, isNotNull);
      expect(hlsSub.feed.latestInitSegment!.isInitSegment, isTrue);
      expect(hlsSub.feed.latestInitSegment!.bytes, initBytes);
    });

    test('RelayAudioTapBinding blocks delayed pre-rewind full segment 16 after 16.0 -> fresh 0', () {
      final relay = _FakeObservableHlsRelay();
      final input = _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay);
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'rewind16', title: 'Rewind16', nick: 'Host'),
        initialInput: input,
      );
      addTearDown(room.dispose);

      final binding = RelayAudioTapBinding();
      addTearDown(binding.detach);
      final hlsSub = binding.attach(room)! as HlsAudioSubscriber;

      final initA = Uri.parse('https://cdn.example/live/initA.mp4');
      final initBytes = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 0]);
      final payload = Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0x01, 0x1F, 0xFC, 0x21]);
      relay
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytes, isInitSegment: true, playlistKey: 'audio'),
        )
        // Part 16.0 on prior lease
        ..emitSegment(
          HlsObservedSegment(
            sequence: 1600,
            parentSequence: 16,
            isPart: true,
            uri: Uri.parse('https://cdn.example/live/seg16.0.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 500000,
            playlistKey: 'audio',
          ),
        )
        // Fresh 0 rewind on same MAP
        ..emitSegment(
          HlsObservedSegment(
            sequence: 0,
            uri: Uri.parse('https://cdn.example/live/seg0.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      final afterRewind = hlsSub.feed
          .readFrom(0)
          .segments
          .where((e) => !e.isInitSegment)
          .map((e) => e.uri!.path)
          .toList();
      expect(afterRewind, ['/live/seg16.0.m4s', '/live/seg0.m4s']);

      // Delayed full segment 16 must be rejected rather than jumping cursor and dropping 1..15.
      relay
        ..emitSegment(
          HlsObservedSegment(
            sequence: 16,
            uri: Uri.parse('https://cdn.example/live/seg16.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        // Subsequent new-lease segment 1 must be admitted cleanly.
        ..emitSegment(
          HlsObservedSegment(
            sequence: 1,
            uri: Uri.parse('https://cdn.example/live/seg1.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      final finalPaths = hlsSub.feed
          .readFrom(0)
          .segments
          .where((e) => !e.isInitSegment)
          .map((e) => e.uri!.path)
          .toList();
      expect(finalPaths, ['/live/seg16.0.m4s', '/live/seg0.m4s', '/live/seg1.m4s']);
    });

    test('RelayAudioTapBinding advances across fresh MAP switch with forward gap (A47 -> init B -> B52)', () {
      final relay = _FakeObservableHlsRelay();
      final input = _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay);
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'mapswitch', title: 'MapSwitch', nick: 'Host'),
        initialInput: input,
      );
      addTearDown(room.dispose);

      final binding = RelayAudioTapBinding();
      addTearDown(binding.detach);
      final hlsSub = binding.attach(room)! as HlsAudioSubscriber;

      final initA = Uri.parse('https://cdn.example/live/initA.mp4');
      final initB = Uri.parse('https://cdn.example/live/initB.mp4');
      final initBytesA = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 1]);
      final initBytesB = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 2]);
      final payload = Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0x01, 0x1F, 0xFC, 0x21]);

      relay
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytesA, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 47,
            uri: Uri.parse('https://cdn.example/live/seg47.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initB, bytes: initBytesB, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 52,
            uri: Uri.parse('https://cdn.example/live/seg52.m4s'),
            initUri: initB,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 53,
            uri: Uri.parse('https://cdn.example/live/seg53.m4s'),
            initUri: initB,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );

      final paths = hlsSub.feed.readFrom(0).segments.where((e) => !e.isInitSegment).map((e) => e.uri!.path).toList();
      expect(paths, ['/live/seg47.m4s', '/live/seg52.m4s', '/live/seg53.m4s']);
    });

    test('RelayAudioTapBinding allows post-rewind gap 38 -> 43..51 after timeline stabilizes', () {
      final relay = _FakeObservableHlsRelay();
      final input = _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay);
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'rewindgap', title: 'RewindGap', nick: 'Host'),
        initialInput: input,
      );
      addTearDown(room.dispose);

      final binding = RelayAudioTapBinding();
      addTearDown(binding.detach);
      final hlsSub = binding.attach(room)! as HlsAudioSubscriber;

      final initA = Uri.parse('https://cdn.example/live/initA.mp4');
      final initBytes = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 0]);
      final payload = Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0x01, 0x1F, 0xFC, 0x21]);
      relay
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytes, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 47,
            uri: Uri.parse('https://cdn.example/live/old47.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      for (final seq in [0, 1, 2, 3, 4, 38, 43, 44, 45]) {
        relay.emitSegment(
          HlsObservedSegment(
            sequence: seq,
            uri: Uri.parse('https://cdn.example/live/new$seq.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      }
      final paths = hlsSub.feed.readFrom(0).segments.where((e) => !e.isInitSegment).map((e) => e.uri!.path).toList();
      expect(paths, containsAllInOrder(['/live/new38.m4s', '/live/new43.m4s', '/live/new44.m4s', '/live/new45.m4s']));
    });

    test('RelayAudioTapBinding blocks delayed full A47 after cached B0..4 and same-MAP 0..4', () {
      final relay = _FakeObservableHlsRelay();
      final input = _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay);
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'cachedmap', title: 'CachedMap', nick: 'Host'),
        initialInput: input,
      );
      addTearDown(room.dispose);

      final binding = RelayAudioTapBinding();
      addTearDown(binding.detach);
      final hlsSub = binding.attach(room)! as HlsAudioSubscriber;

      final initB = Uri.parse('https://cdn.example/live/initB.mp4');
      final initA = Uri.parse('https://cdn.example/live/initA.mp4');
      final initBytesB = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 2]);
      final initBytesA = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 1]);
      final payload = Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0x01, 0x1F, 0xFC, 0x21]);

      // init B -> init A -> A47.0 -> cached B0..4 -> delayed full A47 -> B5
      relay
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initB, bytes: initBytesB, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytesA, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4700,
            parentSequence: 47,
            isPart: true,
            uri: Uri.parse('https://cdn.example/live/A47.0.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 500000,
            playlistKey: 'audio',
          ),
        );
      for (final seq in [0, 1, 2, 3, 4]) {
        relay.emitSegment(
          HlsObservedSegment(
            sequence: seq,
            uri: Uri.parse('https://cdn.example/live/B$seq.m4s'),
            initUri: initB,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      }
      relay
        ..emitSegment(
          HlsObservedSegment(
            sequence: 47,
            uri: Uri.parse('https://cdn.example/live/A47.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 5,
            uri: Uri.parse('https://cdn.example/live/B5.m4s'),
            initUri: initB,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );

      final paths = hlsSub.feed.readFrom(0).segments.where((e) => !e.isInitSegment).map((e) => e.uri!.path).toList();
      expect(paths, isNot(contains('/live/A47.m4s')));
      expect(paths, containsAllInOrder(['/live/B4.m4s', '/live/B5.m4s']));
    });

    test('RelayAudioTapBinding preserves held boundary 51 -> 52 and OOO parts 43.0 -> 43.2 -> 43.1 -> 44', () {
      final initA = Uri.parse('https://cdn.example/live/initA.mp4');
      final initBytes = Uint8List.fromList([0x00, 0x00, 0x00, 0x10, ...'ftypisom'.codeUnits, 0, 0, 0, 0]);
      final payload = Uint8List.fromList([0xFF, 0xF1, 0x50, 0x80, 0x01, 0x1F, 0xFC, 0x21]);

      // Case 1: 47 -> reset 0..38 -> 51 -> 52 preserves 51 at upper range boundary.
      final relay1 = _FakeObservableHlsRelay();
      final room1 = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'bound51', title: 'Bound51', nick: 'Host'),
        initialInput: _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay1),
      );
      addTearDown(room1.dispose);
      final binding1 = RelayAudioTapBinding();
      addTearDown(binding1.detach);
      final hlsSub1 = binding1.attach(room1)! as HlsAudioSubscriber;
      relay1
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytes, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 47,
            uri: Uri.parse('https://cdn.example/live/old47.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      for (final seq in [0, 1, 38, 51, 52]) {
        relay1.emitSegment(
          HlsObservedSegment(
            sequence: seq,
            uri: Uri.parse('https://cdn.example/live/b$seq.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      }
      final paths1 = hlsSub1.feed.readFrom(0).segments.where((e) => !e.isInitSegment).map((e) => e.uri!.path).toList();
      expect(paths1, containsAllInOrder(['/live/b38.m4s', '/live/b51.m4s', '/live/b52.m4s']));

      // Case 2: 47 -> reset 0..38 -> 43.0 -> 43.2 -> 43.1 -> 44 preserves all three parts in order.
      final relay2 = _FakeObservableHlsRelay();
      final room2 = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'ooo43', title: 'Ooo43', nick: 'Host'),
        initialInput: _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay2),
      );
      addTearDown(room2.dispose);
      final binding2 = RelayAudioTapBinding();
      addTearDown(binding2.detach);
      final hlsSub2 = binding2.attach(room2)! as HlsAudioSubscriber;
      relay2
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytes, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 47,
            uri: Uri.parse('https://cdn.example/live/old47.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 0,
            uri: Uri.parse('https://cdn.example/live/p0.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 38,
            uri: Uri.parse('https://cdn.example/live/p38.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4300,
            parentSequence: 43,
            isPart: true,
            uri: Uri.parse('https://cdn.example/live/p43.0.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 500000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4302,
            parentSequence: 43,
            isPart: true,
            uri: Uri.parse('https://cdn.example/live/p43.2.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 500000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4301,
            parentSequence: 43,
            isPart: true,
            uri: Uri.parse('https://cdn.example/live/p43.1.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 500000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 44,
            uri: Uri.parse('https://cdn.example/live/p44.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      final paths2 = hlsSub2.feed.readFrom(0).segments.where((e) => !e.isInitSegment).map((e) => e.uri!.path).toList();
      expect(
        paths2,
        containsAllInOrder(['/live/p38.m4s', '/live/p43.0.m4s', '/live/p43.1.m4s', '/live/p43.2.m4s', '/live/p44.m4s']),
      );

      // Case 3: 47 -> reset 0..38 -> full 43 -> late 43.1 -> 44 preserves full 43 intact.
      final relay3 = _FakeObservableHlsRelay();
      final room3 = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'full43', title: 'Full43', nick: 'Host'),
        initialInput: _FakeObservableHlsInput(Uri.parse('https://cdn.example/live/index.m3u8'), relay3),
      );
      addTearDown(room3.dispose);
      final binding3 = RelayAudioTapBinding();
      addTearDown(binding3.detach);
      final hlsSub3 = binding3.attach(room3)! as HlsAudioSubscriber;
      relay3
        ..emitSegment(
          HlsObservedSegment(sequence: 0, uri: initA, bytes: initBytes, isInitSegment: true, playlistKey: 'audio'),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 47,
            uri: Uri.parse('https://cdn.example/live/old47.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 0,
            uri: Uri.parse('https://cdn.example/live/f0.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 38,
            uri: Uri.parse('https://cdn.example/live/f38.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 43,
            uri: Uri.parse('https://cdn.example/live/f43.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 4301,
            parentSequence: 43,
            isPart: true,
            uri: Uri.parse('https://cdn.example/live/f43.1.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 500000,
            playlistKey: 'audio',
          ),
        )
        ..emitSegment(
          HlsObservedSegment(
            sequence: 44,
            uri: Uri.parse('https://cdn.example/live/f44.m4s'),
            initUri: initA,
            bytes: payload,
            durationUs: 2000000,
            playlistKey: 'audio',
          ),
        );
      final paths3 = hlsSub3.feed.readFrom(0).segments.where((e) => !e.isInitSegment).map((e) => e.uri!.path).toList();
      expect(paths3, containsAllInOrder(['/live/f38.m4s', '/live/f43.m4s', '/live/f44.m4s']));
    });

    test('OnDeviceOfflineTextTranslator cleans U+E0000 tags and normalizes ALL-CAPS spam for ML Kit', () {
      expect(OnDeviceOfflineTextTranslator.cleanInput('\u{E0000}notCinema\u034F '), 'notCinema');
      expect(OnDeviceOfflineTextTranslator.prepareChatForMlKit('HILL CLIMB LOOP IT @xQc'), 'Hill climb loop it @xQc');
      expect(
        OnDeviceOfflineTextTranslator.prepareChatForMlKit(
          'INTERUPT INC HOLDD INTERUPT INC HOLDD INTERUPT INC HOLDD INTERUPT INC HOLDD',
        ),
        'Interupt inc holdd',
      );
      expect(OnDeviceOfflineTextTranslator.prepareChatForMlKit('FASTER PTSD 7731001 LOL'), 'Faster PTSD 7731001 LOL');
      // Mixed-case normal sentences remain untouched.
      expect(
        OnDeviceOfflineTextTranslator.prepareChatForMlKit('This is a normal Twitch message'),
        'This is a normal Twitch message',
      );
    });

    test('TranslationHost skips re-submitting untranslatable chat emotes after terminal settlement', () async {
      var mlKitCalls = 0;
      const offlineCh = MethodChannel('pure_live/offline_translate');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(offlineCh, (
        call,
      ) async {
        switch (call.method) {
          case 'isSupported':
            return true;
          case 'listInstalled':
            return <String>['en', 'zh'];
          case 'warmUp':
            return true;
          case 'getDeviceTelemetry':
            return <String, Object?>{
              'totalRamBytes': 12 * 1024 * 1024 * 1024,
              'availRamBytes': 8 * 1024 * 1024 * 1024,
              'isArm64': true,
              'thermalStatus': 'nominal',
              'processPssBytes': 120 * 1024 * 1024,
              'nativeHeapBytes': 40 * 1024 * 1024,
              'lowMemory': false,
              'hwDecoderAvailable': true,
              'loadedTranslatorPairs': 1,
            };
          case 'translate':
            mlKitCalls++;
            final args = Map<String, Object?>.from(call.arguments! as Map);
            final text = (args['text'] as String?) ?? '';
            return <String, Object?>{'text': text, 'sourceLang': 'en', 'latencyMs': 4, 'sameLanguage': false};
          default:
            return null;
        }
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(offlineCh, null);
      });
      OnDeviceOfflineTextTranslator.clearCache();
      final env = await _makeEnv();
      addTearDown(() async {
        await env.services.close();
        if (env.tempDir.existsSync()) await env.tempDir.delete(recursive: true);
      });
      final host = TranslationHost(store: env.store, modelRootDir: env.tempDir, observeLifecycle: false);
      addTearDown(host.dispose);
      await host.ready;
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'twitch', roomId: 'negcache1', title: 'NegCache', nick: 'Host'),
        initialInput: _FakeDirectMediaInput(Uri.parse('https://cdn.example/live.flv')),
        hwDecodeReader: () async => true,
      );
      addTearDown(room.dispose);
      await host.attachRoom(room);
      await host.updatePreferences(
        host.preferences.copyWith(
          enabled: true,
          mode: TranslationMode.localOffline,
          targetLanguage: 'zh-CN',
          translateVisibleChat: true,
        ),
      );
      const emoteMsg = LiveMessage(
        type: LiveMessageType.chat,
        userName: 'viewer',
        message: 'loophaRandy',
        color: LiveMessageColor.white,
      );
      host.submitChatMessage('chat-neg-1', emoteMsg);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(mlKitCalls, 1);

      // Re-submitting the same settled untranslatable presentation ID must be skipped cleanly.
      host.submitChatMessage('chat-neg-1', emoteMsg);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(mlKitCalls, 1);
    });

    test('Batch 5 regressions: cross-room chat isolation, canonical YouTube roomKey sync, and instant skip', () async {
      final env = await _makeEnv();
      addTearDown(() async {
        await env.services.close();
        if (env.tempDir.existsSync()) await env.tempDir.delete(recursive: true);
      });
      final host = TranslationHost(
        store: env.store,
        httpClient: _BatchEchoHttp(),
        modelRootDir: env.tempDir,
        observeLifecycle: false,
      );
      addTearDown(host.dispose);
      await host.ready;
      await host.saveCloudConfig(selection: host.cloudSelection, apiKey: 'sk-test-b5');
      final room = _FakeDirectRoom(
        room: LiveRoom(platform: 'youtube', roomId: 'gCNeDWCI0vo', title: 'Live', nick: 'AJ'),
        initialInput: _FakeDirectMediaInput(Uri.parse('https://cdn.example/live.m3u8')),
        hwDecodeReader: () async => true,
      );
      addTearDown(room.dispose);
      await host.attachRoom(room);
      await host.updatePreferences(
        host.preferences.copyWith(
          enabled: true,
          mode: TranslationMode.cloudByok,
          targetLanguage: 'zh-CN',
          latencyProfile: TranslationLatencyProfile.ultraLow,
          translateVisibleChat: true,
          danmakuDisplayMode: TranslationDisplayMode.bilingual,
        ),
      );

      // 1. Cross-room stale route submission must be dropped cleanly.
      const foreignMsg = LiveMessage(
        type: LiveMessageType.chat,
        userName: 'jp_user',
        message: 'sekiNike',
        color: LiveMessageColor.white,
      );
      host.submitChatMessage('chat-19', foreignMsg, roomKey: 'twitch:stylishnoob4');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(host.lookupMessageTranslation(room.room.identityKey, 'chat-19'), isNull);

      // 2. Canonical roomKey mutation after attach (videoId -> channelId) syncs seamlessly.
      room.room = LiveRoom(platform: 'youtube', roomId: 'UCNye-wNBqNL5ZzHSJj3l8Bg', title: 'Live', nick: 'AJ');
      const liveMsg = LiveMessage(
        type: LiveMessageType.chat,
        userName: 'viewer',
        message: 'Breaking news live',
        color: LiveMessageColor.white,
      );
      host.submitChatMessage('chat-19', liveMsg, roomKey: room.room.identityKey);
      await Future<void>.delayed(const Duration(milliseconds: 220));
      final hit = host.lookupMessageTranslation(room.room.identityKey, 'chat-19', sourceText: 'Breaking news live');
      expect(hit, isNotNull);
      expect(hit!.translatedText, contains('Breaking news live'));
      // Source-text guard blocks mismatched text even on identical presentationId.
      expect(
        host.lookupMessageTranslation(room.room.identityKey, 'chat-19', sourceText: 'Different foreign chat'),
        isNull,
      );
    });

    test(
      'Batch 5 regressions: buildCompanionClient honors TLS SHA-256 pinning and ML Kit rejects garbled cross-script',
      () async {
        final env = await _makeEnv();
        addTearDown(() async {
          await env.services.close();
          if (env.tempDir.existsSync()) await env.tempDir.delete(recursive: true);
        });
        await env.store.translation.secrets.writeCompanionCredentials(
          host: 'https://192.168.1.238:9420',
          token: 'pair-token',
          tlsFingerprint: '745d2685b03c3fdd40eef3337431012c6b62580d083ad42d35af4ccfae51c6ed',
        );
        String? resolvedFp;
        final client = await buildCompanionClient(
          secrets: env.store.translation.secrets,
          resolveHttp: (fp) {
            resolvedFp = fp;
            return _FakeHttp();
          },
        );
        expect(client, isNotNull);
        expect(resolvedFp, '745d2685b03c3fdd40eef3337431012c6b62580d083ad42d35af4ccfae51c6ed');

        // ML Kit garbled cross-script rejection (DEFECT-B1-01).
        expect(
          OnDeviceOfflineTextTranslator.isInvalidMlKitOutput(
            source: '언젠가 내달라',
            output: '언젠가내달라',
            targetLanguage: 'zh-CN',
          ),
          isTrue,
        );
        expect(
          OnDeviceOfflineTextTranslator.isInvalidMlKitOutput(source: '안녕하세요', output: '안녕', targetLanguage: 'zh-CN'),
          isTrue,
        );
        expect(
          OnDeviceOfflineTextTranslator.isInvalidMlKitOutput(source: '안녕하세요', output: '你好', targetLanguage: 'zh-CN'),
          isFalse,
        );
      },
    );

    test(
      'Offline ASR selection, Hy-MT3 default and retired HY-MT1.5 isolation preserve installed models and preferences',
      () async {
        final env = await _makeEnv();
        addTearDown(() async {
          await env.services.close();
          if (env.tempDir.existsSync()) await env.tempDir.delete(recursive: true);
        });
        // Seed two committed ASR bundles + retired HY-MT1.5 gguf file on disk with `.ready` markers.
        for (final spec in [OfflineModelCatalog.senseVoiceSmallInt8, OfflineModelCatalog.parakeetTdt110mEnInt8]) {
          final dir = Directory('${env.tempDir.path}/${spec.modelId}')..createSync(recursive: true);
          if (spec.modelId == OfflineModelCatalog.senseVoiceSmallInt8.modelId) {
            File('${dir.path}/model.int8.onnx').writeAsBytesSync(const [1, 2, 3]);
          } else {
            File('${dir.path}/encoder.int8.onnx').writeAsBytesSync(const [1, 2, 3]);
            File('${dir.path}/decoder.int8.onnx').writeAsBytesSync(const [1, 2, 3]);
            File('${dir.path}/joiner.int8.onnx').writeAsBytesSync(const [1, 2, 3]);
          }
          File('${dir.path}/tokens.txt').writeAsStringSync('<blk> 0\n');
          File('${dir.path}/.ready').writeAsStringSync('deadbeef');
        }
        final hyDir = Directory('${env.tempDir.path}/hy-mt1.5-1.8b-q4km')..createSync(recursive: true);
        File('${hyDir.path}/HY-MT1.5-1.8B-Q4_K_M.gguf').writeAsBytesSync(const [0x47, 0x47, 0x55, 0x46]);
        File('${hyDir.path}/.ready').writeAsStringSync('cafebabe');

        final host = TranslationHost(store: env.store, modelRootDir: env.tempDir, observeLifecycle: false);
        addTearDown(host.dispose);
        await host.ready;
        expect(host.offline.resolveInstalledAsrBundle()?.modelId, 'sensevoice-small-int8-2025');
        // Retired HY-MT1.5 must NOT be resolved as active MT and is flagged for safe cleanup.
        expect(host.offline.hasInstalledHyMtModel, isFalse);
        expect(host.offline.resolveInstalledHyMtModelId(), isNull);

        final hy3 = Directory('${env.tempDir.path}/${OfflineModelCatalog.hyMt3_18bQ4Km.modelId}')..createSync();
        File('${hy3.path}/Hy-MT3-1.8B-Q4_K_M.gguf').writeAsStringSync('GGUF');
        File('${hy3.path}/.ready').writeAsStringSync('cafebabe');
        final asrRam = host.offline.estimatedRunningRamBytesFor(includeHyMt: false);
        expect(host.offline.resolveInstalledHyMtModelId(), 'hy-mt3-1.8b-q4km');
        expect(host.offline.estimatedRunningRamBytes, asrRam + 140 * 1024 * 1024);
        // Attempting to pin retired HY-MT1.5 is ignored cleanly.
        await host.setPreferredHyMtModelId('hy-mt1.5-1.8b-q4km');
        expect(host.offline.resolveInstalledHyMtModelId(), 'hy-mt3-1.8b-q4km');

        await host.setPreferredAsrModelId('parakeet-tdt-110m-en-int8');
        expect(host.offline.resolveInstalledAsrBundle()?.modelId, 'parakeet-tdt-110m-en-int8');

        await host.setHyMtEnabled(enabled: false);
        expect(host.offline.hasInstalledHyMtFile, isTrue);
        expect(host.offline.hasInstalledHyMtModel, isFalse);
        expect(host.offline.resolveInstalledHyMtModelPath(), isNull);
        expect(host.offline.resolveInstalledHyMtModelId(), isNull);
      },
    );

    testWidgets('Batch 5 regression: TranslationEngineSection rebuilds live on testConnection()', (tester) async {
      final env = await _makeWidgetEnv(tester);
      final host = env.host;
      await tester.runAsync(() async {
        await host.saveCloudConfig(selection: host.cloudSelection, apiKey: 'sk-live-rebuild');
        await host.updatePreferences(host.preferences.copyWith(enabled: true, mode: TranslationMode.cloudByok));
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TranslationEngineSection(host: host)),
          ),
        ),
      );
      await tester.pump();
      expect(find.text(withoutOrphan('尚未测试连接')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('settings-translate-test-btn')));
      await _flushStore(tester);
      await tester.pump();
      expect(find.textContaining('连接成功'), findsOneWidget);
    });

    testWidgets('Class-2 UI: decoupled cloud speech config & Dolphin/CT-Transformer model cards', (tester) async {
      final env = await _makeWidgetEnv(tester);
      final host = env.host;
      await tester.runAsync(() async {
        await host.saveCloudConfig(
          selection: host.cloudSelection.copyWith(
            textPreset: OpenAiProviderPreset.deepseek,
            speechPreset: CloudSpeechPreset.dashscopeQwenAsr,
          ),
          apiKey: 'sk-text-deepseek',
          speechApiKey: 'sk-speech-dashscope',
        );
        await host.updatePreferences(host.preferences.copyWith(enabled: true, mode: TranslationMode.cloudByok));
      });

      await tester.pumpWidget(_wrapWithHost(env.services, host, const TranslationSettingsPage()));
      await tester.pump();

      final settingsScroll = find.descendant(
        of: find.byKey(const ValueKey('settings-translate-scroll')),
        matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-translate-cloud-speech')),
        200,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('settings-translate-cloud-speech')), findsOneWidget);
      expect(find.textContaining('Qwen3-ASR'), findsWidgets);

      // Switch to localOffline and verify Dolphin + CT-Transformer cards render cleanly.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('mode-localOffline')),
        -200,
        scrollable: settingsScroll,
      );
      await tester.tap(find.byKey(const ValueKey('mode-localOffline')));
      await _flushStore(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-dolphin-small-ctc-int8-2025')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-dolphin-small-ctc-int8-2025')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-punct-ct-transformer-zh-en-int8')),
        250,
        scrollable: settingsScroll,
      );
      expect(find.byKey(const ValueKey('offline-model-punct-ct-transformer-zh-en-int8')), findsOneWidget);
    });

    testWidgets(
      'Phase 7 UI: CompanionPairingSheet defaults to 18765, probes before saving, and desktop server renders',
      (tester) async {
        final env = await _makeWidgetEnv(tester);
        final host = env.host;
        await tester.runAsync(() async {
          await host.store.translation.secrets.writeCompanionCredentials(
            host: 'https://192.168.1.99:18765',
            token: 'existing-good-token',
          );
          await host.updatePreferences(host.preferences.copyWith(enabled: true, mode: TranslationMode.companion));
        });

        await tester.pumpWidget(
          _wrapWithHost(env.services, host, Scaffold(body: TranslationEngineSection(host: host))),
        );
        await tester.pump();
        // On desktop test runner (Linux), Desktop Companion Server card is immediately available.
        if (host.offline.isDesktopPlatform) {
          expect(find.byKey(const ValueKey('desktop-companion-server-card')), findsOneWidget);
        }

        // Open CompanionPairingSheet and verify saved credentials pre-fill & bad probe does NOT overwrite them.
        await tester.pumpWidget(_wrapWithHost(env.services, host, Scaffold(body: CompanionPairingSheet(host: host))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final hostField = tester.widget<TextField>(find.byKey(const ValueKey('companion-host-field')));
        expect(hostField.controller?.text, contains(':18765'));
        await tester.enterText(find.byKey(const ValueKey('companion-host-field')), 'not-a-valid-uri');
        await tester.tap(find.byKey(const ValueKey('companion-handshake-btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final after = await tester.runAsync(host.store.translation.secrets.readCompanionCredentials);
        expect(after?.token, 'existing-good-token');
        expect(after?.host, 'https://192.168.1.99:18765');
      },
    );
  });
}

final class _BatchEchoHttp extends _FakeHttp {
  @override
  Future<TranslationHttpResponse> postJson(
    Uri uri,
    Map<String, Object?> body, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 15),
    TranslationCancelToken? cancelToken,
  }) async {
    final messages = (body['messages'] as List?) ?? const [];
    final userMsg = messages.isNotEmpty ? ((messages.last as Map)['content'] as String? ?? '') : '';
    final parsedItems = <Map<String, String>>[];
    try {
      final decoded = jsonDecode(userMsg);
      if (decoded is Map && decoded['items'] is List) {
        for (final item in decoded['items']! as List) {
          if (item is Map) {
            parsedItems.add({'id': '${item['id']}', 'text': '[zh] ${item['text']}'});
          }
        }
      }
    } on Object {
      // Fallback below.
    }
    if (parsedItems.isEmpty) {
      parsedItems.add({'id': 'm1', 'text': '[zh] Breaking news live'});
    }
    return TranslationHttpResponse(
      statusCode: 200,
      body: jsonEncode({
        'choices': [
          {
            'message': {
              'content': jsonEncode({'translations': parsedItems}),
            },
          },
        ],
      }),
    );
  }
}

final class _FakeDirectMediaInput implements MediaInput {
  new(this.uri, {StreamFormat? format})
    : line = LivePlayLine(uri.toString(), format: format),
      source = LineSource(LivePlayLine(uri.toString(), format: format));

  @override
  final PlaybackSource source;
  @override
  final LivePlayLine line;
  @override
  final Uri uri;
  @override
  MediaRoute get route => MediaRoute.direct;
  @override
  Map<String, String> get headers => const {};
  @override
  bool get private => false;
  @override
  String get proxyUrl => '';
  @override
  bool get onDemand => false;
  @override
  Duration? get start => null;
  @override
  bool get isUsable => true;
  @override
  Future<void> close() async {}
}

final class _FakeDirectRoom implements TranslationRoomBinding {
  new({
    required this.room,
    required MediaInput initialInput,
    this.onReopenEmitFreshDirect = false,
    bool initiallyPaused = false,
    this.hwDecodeReader,
  }) : _input = initialInput,
       paused = initiallyPaused;

  @override
  LiveRoom room;
  final bool onReopenEmitFreshDirect;
  final Future<bool?> Function()? hwDecodeReader;
  final _changes = StreamController<Object?>.broadcast();
  MediaInput _input;
  bool paused;
  int reopenCount = 0;

  @override
  SubtitleTrackSource? get translationSubtitleSource => null;

  @override
  Object? get translationMediaInput => _input;

  @override
  Stream<Object?> get translationMediaInputChanges => _changes.stream;

  @override
  bool get isPlaybackPaused => paused;

  @override
  Future<bool?> readHardwareVideoDecodeActive() => hwDecodeReader?.call() ?? Future<bool?>.syncValue(null);

  @override
  Future<void> reopenForAudioObservation() async {
    reopenCount++;
    if (onReopenEmitFreshDirect) {
      // Emit a brand-new _FakeDirectMediaInput object with the same logical URL (reproduces NEW-P0-01!).
      _input = _FakeDirectMediaInput(_input.uri, format: _input.line?.format);
      _changes.add(_input);
    }
  }

  Future<void> dispose() => _changes.close();
}

final class _FakeObservableHlsRelay implements RelayInput, RelayStreamObserverControl {
  HlsSegmentObserver? _hlsObserver;

  void emitSegment(HlsObservedSegment segment) => _hlsObserver?.call(segment);

  @override
  Uri get uri => Uri.parse('http://127.0.0.1:9999/live/index.m3u8');

  @override
  LivePlayLine get line => const LivePlayLine('https://cdn.example/live.m3u8', format: StreamFormat.hls);

  @override
  bool get isClosed => false;

  @override
  Future<bool> renewNow() async => false;

  @override
  Future<void> close() async {}

  @override
  void setAudioTagObserver(FlvAudioTagObserver? observer) {}

  @override
  void setHlsSegmentObserver(HlsSegmentObserver? observer) => _hlsObserver = observer;
}

final class _FakeObservableHlsInput extends _FakeDirectMediaInput implements ObservableMediaInput {
  new(super.uri, this.relay) : super(format: StreamFormat.hls);

  @override
  final RelayInput relay;

  @override
  MediaRoute get route => MediaRoute.hlsRelay;
}
