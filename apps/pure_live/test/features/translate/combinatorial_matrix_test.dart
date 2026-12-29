import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_net/live_net.dart';
import 'package:live_store/live_store.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/features/translate/translation_settings_page.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_offline_controller.dart';
import 'package:pure_live/shared/version/update_feed.dart';
import 'package:pure_live/tv/settings/tv_menu_settings_page.dart';
import 'package:pure_live/tv/settings/tv_platform_settings_page.dart';
import 'package:pure_live/tv/settings/tv_settings_section_page.dart';
import 'package:pure_live/tv/tv_theme.dart';

import '../../support.dart';

final ColorScheme _tvScheme = ColorScheme.fromSeed(seedColor: const Color(0xFF2196F3), brightness: Brightness.dark);

final class _StaticJsonHttp implements LiveHttp {
  new(this.responder);
  final Future<LiveStreamedResponse> Function(LiveRequest req) responder;
  final List<Uri> requested = [];

  @override
  Future<LiveStreamedResponse> open(LiveRequest request) {
    requested.add(request.url);
    return responder(request);
  }

  @override
  Future<LiveResponse> send(LiveRequest request) async => await (await open(request)).collect();

  @override
  void close() {}
}

void main() {
  group('Combinatorial Stress & Issue #362/#363 Regressions', () {
    test(
      'Vector #1: concurrent ensureBundledSileroVadPath serializes extraction with zero races or temp leftovers',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final root = Directory.systemTemp.createTempSync('pl_vad_race_');
        addTearDown(() {
          if (root.existsSync()) root.deleteSync(recursive: true);
        });
        final ctrl = TranslationOfflineController(modelRootDir: root, onChanged: () {});
        final results = await Future.wait(List.generate(12, (_) => ctrl.ensureBundledSileroVadPath()));
        final nonNull = results.whereType<String>().toSet();
        expect(nonNull, hasLength(1), reason: 'all 12 concurrent callers must resolve to one identical VAD file');
        final vadFile = File(nonNull.first);
        expect(vadFile.existsSync(), isTrue);
        expect(vadFile.lengthSync(), greaterThan(500000));
        final leftovers = root.listSync().where((e) => e.path.endsWith('.tmp')).toList();
        expect(leftovers, isEmpty, reason: 'unique temp files must never leak after concurrent extraction');
      },
    );

    test('Vector #3: latencyProfile switch tears down local speech pipeline even in cloudByok hybrid mode', () async {
      var opens = 0;
      var cancels = 0;
      final speech = _CountingSpeechProvider(
        mode: TranslationMode.cloudByok,
        onOpen: () => opens++,
        onCancel: () => cancels++,
      );
      final audio = _FakeAudioSource();
      final ctrl = TranslationSessionController(
        initialPreferences: const TranslationPreferences(enabled: true),
        lowLatencyStabilizer: true,
      );
      addTearDown(ctrl.dispose);

      await ctrl.configureEndpoints(speechProvider: speech, audioSource: audio);
      await ctrl.enterRoom(roomKey: 'twitch:shroud');
      await Future<void>.delayed(const Duration(milliseconds: 25));
      expect(opens, 1);

      for (final profile in const [
        TranslationLatencyProfile.accurate,
        TranslationLatencyProfile.balanced,
        TranslationLatencyProfile.ultraLow,
      ]) {
        await ctrl.updatePreferences(ctrl.preferences.copyWith(latencyProfile: profile));
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(opens, 4, reason: 'every latencyProfile switch must reopen Sherpa with updated endpoint rules');
      expect(cancels, greaterThanOrEqualTo(3));
    });

    test(
      'Issue #362-4: UpdateFeed races verified mirrors when githubOrigin=false and reports up-to-date for older feed',
      () async {
        final http = _StaticJsonHttp((req) async {
          if (req.url.host == 'raw.githubusercontent.com') {
            throw const SocketException('Connection timed out');
          }
          final bytes = utf8.encode(
            jsonEncode({
              'version': '5.8.0',
              'build_number': 5152,
              'version_desc': 'Older baseline release',
              'download_url': 'https://github.com/wzgrx/PureLive/releases/tag/v5.8.0',
            }),
          );
          return LiveStreamedResponse(
            status: 200,
            body: Stream.value(bytes),
            contentLength: bytes.length,
            url: req.url,
          );
        });
        final feed = UpdateFeed(http, githubOrigin: false, platform: 'android');
        addTearDown(feed.deactivate);

        final snapshot = await feed.check();
        expect(
          snapshot,
          isNotNull,
          reason: 'valid mirror response older than installed must not become a network failure',
        );
        expect(snapshot!.info.isNewer, isFalse);
        expect(snapshot.info.isInstallableUpdate, isFalse);
        expect(snapshot.info.version, '5.8.0');
        expect(http.requested.length, greaterThan(1), reason: 'mirrors must race alongside raw.githubusercontent.com');
      },
    );

    testWidgets('Issue #362-1: TvPlatformSettingsPage and TvMenuSettingsPage center TvSettingsColumn horizontally', (
      tester,
    ) async {
      final services = (await tester.runAsync(testServices))!;
      final strings = (await tester.runAsync(loadStrings))!;
      addTearDown(services.close);
      tester.view
        ..physicalSize = const Size(1920, 1080)
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      Widget wrap(Widget child) => ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            theme: ThemeData(colorScheme: _tvScheme),
            home: TvTheme(palette: TvPalette.of(_tvScheme), child: child),
          ),
        ),
      );

      await tester.pumpWidget(wrap(const TvPlatformSettingsPage()));
      await tester.pumpAndSettle();

      final col = tester.widget<Align>(
        find.descendant(of: find.byType(TvSettingsColumn), matching: find.byType(Align)).first,
      );
      expect(col.alignment, Alignment.topCenter);

      await tester.pumpWidget(wrap(const TvMenuSettingsPage()));
      await tester.pumpAndSettle();
      final menuAlign = tester.widget<Align>(
        find.descendant(of: find.byType(TvSettingsColumn), matching: find.byType(Align)).first,
      );
      expect(menuAlign.alignment, Alignment.topCenter);
    });

    testWidgets('Issue #362-3: TranslationSettingsPage on TV focuses top master switch first and walks top-to-bottom', (
      tester,
    ) async {
      final services = (await tester.runAsync(testServices))!;
      final strings = (await tester.runAsync(loadStrings))!;
      addTearDown(services.close);
      await tester.runAsync(() => services.store.settings.set(Settings.uiMode, 'tv'));
      final host = TranslationHost(store: services.store, observeLifecycle: false);
      addTearDown(host.dispose);
      await tester.runAsync(() => host.ready);

      tester.view
        ..physicalSize = const Size(1920, 1080)
        ..devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            translationHostProvider.overrideWithValue(host),
            televisionDeviceProvider.overrideWithValue(true),
          ],
          child: LiveUiScope(
            config: LiveUiConfig(strings: strings.ui),
            child: MediaQuery(
              data: const MediaQueryData(size: Size(960, 540), navigationMode: NavigationMode.directional),
              child: MaterialApp(
                theme: ThemeData(colorScheme: _tvScheme),
                home: TvTheme(
                  palette: TvPalette.of(_tvScheme),
                  child: const TvSettingsScaffold(
                    title: '实时字幕与翻译',
                    contentHasHeader: true,
                    child: TranslationSettingsPage(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final primaryCtx = FocusManager.instance.primaryFocus?.context;
      expect(primaryCtx, isNotNull);
      final inPreviewDock =
          primaryCtx!.findAncestorWidgetOfExactType<ColoredBox>()?.key ==
          const ValueKey('translate-pinned-preview-dock');
      expect(inPreviewDock, isFalse, reason: 'initial TV focus must never land on the decorative left preview pane');

      final firstBox = tester.getRect(find.byKey(const ValueKey('settings-translate-enabled')));
      final focusRect = (primaryCtx.findRenderObject()! as RenderBox).localToGlobal(Offset.zero);
      expect((focusRect.dy - firstBox.top).abs(), lessThan(48), reason: 'initial focus must start at row 1');
    });
  });
}

final class _FakeAudioSource implements AudioSource {
  final _ctrl = StreamController<AudioEvent>.broadcast();

  @override
  AudioSourceCapabilities get capabilities => const AudioSourceCapabilities(kind: AudioSourceKind.flvAudioTap);

  @override
  Stream<AudioEvent> open(AudioRequest request) => _ctrl.stream;

  @override
  Future<void> close() async {
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

final class _CountingSpeechProvider implements SpeechProvider {
  new({required this.mode, required this.onOpen, required this.onCancel});

  @override
  final TranslationMode mode;
  final VoidCallback onOpen;
  final VoidCallback onCancel;

  @override
  String get id => 'counting_speech';

  @override
  String get displayName => 'Counting Speech';

  @override
  SpeechCapabilities get capabilities => const SpeechCapabilities(
    modes: {SpeechMode.streamingAsr},
    acceptedFormats: [AudioFormat.pcm16kMono],
    supportsInterim: true,
    supportsNativeFinal: true,
  );

  @override
  Future<SpeechSession> open(SpeechRequest request) async {
    onOpen();
    return _CountingSpeechSession(onCancel: onCancel);
  }

  @override
  Future<ProviderHealthResult> testConnection() async =>
      const ProviderHealthResult(ok: true, authenticated: true, latencyMs: 10);
}

final class _CountingSpeechSession implements SpeechSession {
  new({required this.onCancel});
  final VoidCallback onCancel;
  final _events = StreamController<SpeechEvent>.broadcast();

  @override
  Stream<SpeechEvent> get events => _events.stream;

  @override
  Future<void> send(TimedAudioFrame frame) async {}

  @override
  Future<void> finishInput() async {}

  @override
  Future<void> cancel() async {
    onCancel();
    if (!_events.isClosed) await _events.close();
  }
}
