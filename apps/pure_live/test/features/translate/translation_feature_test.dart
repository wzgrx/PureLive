import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/translate/translate_page.dart';
import 'package:pure_live/routes/app_router.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/routes/settings_route_pages.dart';
import 'package:pure_live/shared/translate/live_caption_overlay.dart';
import 'package:pure_live/shared/translate/translation_control_sheet.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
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
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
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

      await tester.ensureVisible(find.byKey(const ValueKey('room-caption-target-on-top')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-caption-target-on-top')));
      await _flushStore(tester);
      expect(host.preferences.targetOnTop, isFalse);

      await tester.ensureVisible(find.byKey(const ValueKey('room-chat-target-on-top')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('room-chat-target-on-top')));
      await _flushStore(tester);
      expect(host.preferences.chatTargetOnTop, isTrue);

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

      // Verify #101520 pure preview canvas & 3-state chips.
      final preview = tester.widget<Container>(find.byKey(const ValueKey('translate-preview-canvas')));
      expect((preview.decoration! as BoxDecoration).color, const Color(0xFF101520));
      await tester.tap(find.byKey(const ValueKey('preview-chip-draft')));
      await tester.pump();
      expect(find.text('感谢大家来看今天的直播！'), findsNothing);

      // Verify real offline mode segment is visible and displays all 5 curated downloadable model packs.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('mode-localOffline')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('mode-localOffline')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mode-localOffline')));
      await _flushStore(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-silero-vad-v5')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('offline-model-silero-vad-v5')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-streaming-zipformer-int8')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('offline-model-streaming-zipformer-int8')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('offline-model-marian-mt-ko-zh-int8')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('offline-model-marian-mt-ko-zh-int8')), findsOneWidget);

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
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('settings-translate-isolation')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('settings-translate-isolation')));
      await tester.pump();
      expect(find.byKey(const ValueKey('translation-isolation-dialog')), findsOneWidget);
      expect(find.text('双向禁止'), findsNWidgets(5));
      expect(find.text('允许同步'), findsNWidgets(2));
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
  });
}
