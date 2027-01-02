import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/downloads.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/remote_receiver/playback_remote_page.dart';
import 'package:pure_live/features/version/update_download.dart';
import 'package:pure_live/features/version/update_prompt.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/version/app_version.dart';
import 'package:pure_live/shared/version/update_feed.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/tv_app.dart';
import 'package:pure_live/tv/tv_navigation.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_dialogs.dart';

import '../features/live_play/live_play_support.dart';
import '../support.dart';

final class _StubSite extends LiveSite {
  @override
  String get id => SiteIds.bilibili;
  @override
  String get name => '哔哩哔哩';
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async =>
      LiveRoom(platform: id, roomId: roomId, nick: '主播$roomId', title: '测试间', liveStatus: LiveStatus.live);
  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async => const [
    LivePlayQuality(id: 'hd', quality: '高清'),
  ];
  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async => const [
    'https://example.invalid/live.flv',
  ];
}

final class _GatedDownloadHttp implements LiveHttp {
  final body = StreamController<List<int>>();
  @override
  Future<LiveStreamedResponse> open(LiveRequest request) async =>
      LiveStreamedResponse(status: 200, body: body.stream, url: request.url, contentLength: 1024);
  @override
  Future<LiveResponse> send(LiveRequest request) async => await (await open(request)).collect();
  @override
  void close() {}
}

bool _focusedUnder(WidgetTester tester, Key key) {
  final primary = FocusManager.instance.primaryFocus?.context;
  if (primary == null) return false;
  final target = find.byKey(key);
  if (target.evaluate().isEmpty) return false;
  return tester.element(target) == primary ||
      find.descendant(of: target, matching: find.byElementPredicate((e) => e == primary)).evaluate().isNotEmpty;
}

void _focusKey(WidgetTester tester, Key key) {
  final target = find.byKey(key);
  Focus.of(tester.element(find.descendant(of: target, matching: find.byType(Text)).first)).requestFocus();
}

BorderSide? _resolvedFocusSide(WidgetTester tester, Key key) {
  final button = tester.widget<ButtonStyleButton>(find.byKey(key));
  final theme = Theme.of(tester.element(find.byKey(key)));
  final themeStyle = switch (button) {
    FilledButton() => theme.filledButtonTheme.style,
    TextButton() => theme.textButtonTheme.style,
    OutlinedButton() => theme.outlinedButtonTheme.style,
    _ => theme.elevatedButtonTheme.style,
  };
  const states = {WidgetState.focused};
  return button.style?.side?.resolve(states) ?? themeStyle?.side?.resolve(states);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key, [int times = 1]) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(loadStrings);

  testWidgets('#398: 4K TV NewVersionDialog & UpdateDownloadDialog keep white focus rings and linear footer order', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(3840, 2160)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final strings = (await tester.runAsync(loadStrings))!;
    final dir = Directory.systemTemp.createTempSync('tv398_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final payload = List<int>.filled(1024, 7);
    final build = appBuild + 1;
    final apk = ReleaseFile(
      name: 'PureLive-9.9.9-$build-android-arm64-v8a-release.apk',
      size: '1 KB',
      sizeBytes: payload.length,
      sha256: crypto.sha256.convert(payload).toString(),
      downloads: 1,
      url:
          'https://github.com/wzgrx/PureLive/releases/download/v9.9.9/PureLive-9.9.9-$build-android-arm64-v8a-release.apk',
    );
    final gatedHttp = _GatedDownloadHttp();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          updateDownloadToolsProvider.overrideWithValue(
            UpdateDownloadTools(downloader: FileDownloader(gatedHttp), folder: () async => dir, pickFastest: false),
          ),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            theme: const LiveTheme().dark,
            builder: (context, child) => TvAppFrame(child: child!),
            home: const Scaffold(body: Text('tv-home')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(
      showAppDialog<void>(
        context: tester.element(find.text('tv-home')),
        builder: (_) => NewVersionDialog(
          info: UpdateInfo(version: '9.9.9', buildNumber: build, log: '- 修复 TV 弹窗焦点顺序'),
          package: apk,
          sources: [apk.url],
          settings: services.store.settings,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(_focusedUnder(tester, const ValueKey('new-version-update')), isTrue);
    expect(_resolvedFocusSide(tester, const ValueKey('new-version-update'))?.color, TvColors.focusRing);
    expect(_resolvedFocusSide(tester, const ValueKey('new-version-details'))?.color, TvColors.focusRing);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedUnder(tester, const ValueKey('new-version-log-focus')), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedUnder(tester, const ValueKey('new-version-open-project')), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedUnder(tester, const ValueKey('new-version-open-project')), isTrue);
    await _press(tester, LogicalKeyboardKey.arrowDown, 2);
    expect(_focusedUnder(tester, const ValueKey('new-version-update')), isTrue);

    for (final key in ['new-version-cancel', 'new-version-details', 'new-version-skip']) {
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(_focusedUnder(tester, ValueKey(key)), isTrue);
    }
    for (final key in ['new-version-details', 'new-version-cancel', 'new-version-update']) {
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedUnder(tester, ValueKey(key)), isTrue);
    }

    Navigator.of(tester.element(find.byKey(const ValueKey('new-version-dialog')))).pop();
    await tester.pumpAndSettle();

    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 40 && !done(); i++) {
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        });
      }
    }

    var dialogClosed = false;
    await tester.runAsync(() async {
      unawaited(
        showAppDialog<void>(
          context: tester.element(find.text('tv-home')),
          dismissible: false,
          builder: (_) => UpdateDownloadDialog(file: apk, sources: [Uri.parse(apk.url)], version: '9.9.9'),
        ).whenComplete(() => dialogClosed = true),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await tester.pump();
    });
    await until(() => find.byKey(const ValueKey('update-download-cancel')).evaluate().isNotEmpty);
    expect(_focusedUnder(tester, const ValueKey('update-download-cancel')), isTrue);

    await tester.runAsync(() async {
      gatedHttp.body.add(payload);
      await gatedHttp.body.close();
    });
    await until(() => find.byKey(const ValueKey('update-download-install')).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 250));
    expect(_focusedUnder(tester, const ValueKey('update-download-install')), isTrue);
    expect(_resolvedFocusSide(tester, const ValueKey('update-download-install'))?.color, TvColors.focusRing);

    await tester.tap(find.byKey(const ValueKey('update-download-close')));
    await tester.pump(const Duration(milliseconds: 300));
    await until(() => dialogClosed);
    expect(dialogClosed, isTrue);
  });

  testWidgets('#399: TV PlaybackRemotePage D-Pad scrolls past text fields without IME and OK edits via TvTextInput', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));
    final strings = (await tester.runAsync(loadStrings))!;

    String? nextPromptReply;
    var promptCalls = 0;
    final oldPrompt = TvTextInput.prompt;
    TvTextInput.prompt =
        (context, {required title, hint = '', text = '', subtitle, numeric = false, suffix, maxLength}) async {
          promptCalls++;
          return nextPromptReply;
        };
    addTearDown(() => TvTextInput.prompt = oldPrompt);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appServicesProvider.overrideWithValue(services)],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            theme: const LiveTheme().dark,
            builder: (context, child) => TvAppFrame(child: child!),
            home: const PlaybackRemotePage(route: RouteArgs(RoutePath.kPlaybackRemote)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(EditableText), findsNothing);
    _focusKey(tester, const ValueKey('remote-control-discover'));
    await tester.pumpAndSettle();
    await _press(tester, LogicalKeyboardKey.arrowDown, 6);
    expect(promptCalls, 0);
    expect(find.byKey(const ValueKey('screen-share-card')), findsOneWidget);

    _focusKey(tester, const ValueKey('remote-control-address'));
    await tester.pumpAndSettle();
    nextPromptReply = null;
    await _press(tester, LogicalKeyboardKey.select);
    expect(promptCalls, 1);
    expect(find.byType(PlaybackRemotePage), findsOneWidget);
    expect(_focusedUnder(tester, const ValueKey('remote-control-address')), isTrue);

    nextPromptReply = 'http://192.168.1.88:9876';
    await _press(tester, LogicalKeyboardKey.select);
    expect(find.text('http://192.168.1.88:9876'), findsOneWidget);
    expect(_focusedUnder(tester, const ValueKey('remote-control-address')), isTrue);
  });

  testWidgets('#400: Portrait TV monitor in-room Play Settings clamps bottom D-Pad Down across all short tabs', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 1920)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final site = _StubSite();
    final room = LiveRoom(
      platform: SiteIds.bilibili,
      roomId: '100',
      nick: '主播',
      title: '竖屏测试',
      liveStatus: LiveStatus.live,
    );
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
          playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(FakeEngine())),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            theme: ThemeData(colorScheme: scheme),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
              child: TvTheme(palette: TvPalette.of(scheme), child: child!),
            ),
            home: TvLivePlayPage(
              route: RouteArgs(
                RoutePath.kLivePlay,
                arguments: TvRoomArgs(room: room, playlist: [room]),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    await _press(tester, LogicalKeyboardKey.arrowRight);
    expect(find.byKey(const ValueKey('tv-room-settings')), findsOneWidget);

    for (final tabId in ['shield', 'record', 'tools']) {
      _focusKey(tester, ValueKey('tv-tab-$tabId'));
      await tester.pumpAndSettle();
      await _press(tester, LogicalKeyboardKey.select);
      await _press(tester, LogicalKeyboardKey.arrowDown, 16);
      expect(_focusedUnder(tester, const ValueKey('tv-room-settings')), isTrue, reason: 'tab=$tabId');
      await _press(tester, LogicalKeyboardKey.arrowUp, 16);
      expect(_focusedUnder(tester, ValueKey('tv-tab-$tabId')), isTrue, reason: 'tab=$tabId');
    }
  });
}
