import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/dialogs/external_player_dialog.dart';
import 'package:pure_live/features/live_play/logic/external_player_handoff.dart';

import '../../qa_capture.dart';
import '../../support.dart';

class _Input implements MediaInput {
  new({
    this.headers = const {},
    this.proxyUrl = '',
    this.private = false,
    this.route = MediaRoute.direct,
    this.isUsable = true,
    String url = 'https://media.example/live.m3u8?a=1&b=literal;value',
  }) : source = LineSource(LivePlayLine(url));
  @override
  final PlaybackSource source;
  @override
  Uri get uri => Uri.parse(source.url!);
  @override
  final Map<String, String> headers;
  @override
  final String proxyUrl;
  @override
  final bool private;
  @override
  final MediaRoute route;
  @override
  bool isUsable;
  @override
  bool get onDemand => false;
  @override
  Duration? get start => null;
  @override
  LivePlayLine? get line => (source as LineSource).line;
  @override
  Future<void> close() async {
    isUsable = false;
  }
}

ExternalPlayerSource _snapshot(
  _Input input, {
  int generation = 1,
  bool audio = false,
  PlaybackStatus status = PlaybackStatus.playing,
  bool recovering = false,
}) => ExternalPlayerSource.inspect(
  input: input,
  generation: (session: 1, source: generation),
  status: status,
  source: input.source,
  hasExternalAudioConfiguration: audio,
  recovering: recovering,
);

void main() {
  test('337 executable profiles accept supported desktop players across Windows, Linux and macOS', () {
    expect(LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.linux)?.kind, LocalPlayerKind.mpv);
    expect(LocalPlayerExecutable.parse('/usr/bin/vlc', TargetPlatform.linux)?.kind, LocalPlayerKind.vlc);
    expect(LocalPlayerExecutable.parse('/usr/bin/celluloid', TargetPlatform.linux)?.kind, LocalPlayerKind.celluloid);
    expect(LocalPlayerExecutable.parse('/usr/bin/haruna', TargetPlatform.linux)?.kind, LocalPlayerKind.haruna);
    expect(LocalPlayerExecutable.parse('/usr/bin/smplayer', TargetPlatform.linux)?.kind, LocalPlayerKind.smplayer);
    expect(
      LocalPlayerExecutable.parse('C:/Program Files/mpv/mpv.exe', TargetPlatform.windows)?.kind,
      LocalPlayerKind.mpv,
    );
    expect(
      LocalPlayerExecutable.parse(r'C:\Program Files\mpv.net\mpvnet.exe', TargetPlatform.windows)?.kind,
      LocalPlayerKind.mpvNet,
    );
    expect(
      LocalPlayerExecutable.parse(r'C:\Program Files\DAUM\PotPlayer\PotPlayerMini64.exe', TargetPlatform.windows)?.kind,
      LocalPlayerKind.potPlayer,
    );
    expect(
      LocalPlayerExecutable.parse(r'C:\Program Files\MPC-HC\mpc-hc64.exe', TargetPlatform.windows)?.kind,
      LocalPlayerKind.mpcHc,
    );
    expect(
      LocalPlayerExecutable.parse(r'C:\Program Files\SMPlayer\smplayer.exe', TargetPlatform.windows)?.kind,
      LocalPlayerKind.smplayer,
    );
    expect(
      LocalPlayerExecutable.parse('/Applications/IINA.app/Contents/MacOS/iina-cli', TargetPlatform.macOS)?.kind,
      LocalPlayerKind.iina,
    );
    expect(LocalPlayerExecutable.parse('/opt/homebrew/bin/iina', TargetPlatform.macOS)?.kind, LocalPlayerKind.iina);
    expect(LocalPlayerExecutable.parse('/Applications/IINA.app/Contents/MacOS/IINA', TargetPlatform.macOS), isNull);
    expect(
      LocalPlayerExecutable.parse('/Applications/VLC.app/Contents/MacOS/VLC', TargetPlatform.macOS)?.kind,
      LocalPlayerKind.vlc,
    );
    expect(LocalPlayerExecutable.parse('//server/share/mpv.exe', TargetPlatform.windows), isNull);
    for (final path in ['mpv', '/tmp/player.sh', '/usr/bin/mpv --script=other', '/usr/bin/iina']) {
      expect(LocalPlayerExecutable.parse(path, TargetPlatform.linux), isNull, reason: path);
    }
    expect(LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.android), isNull);
    expect(LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.iOS), isNull);
  });

  test('337 source policy allows safe headers while stripping credentials and refusing relays/proxies', () {
    final direct = _Input();
    expect(_snapshot(direct).ready, isTrue);
    expect(_snapshot(direct).unavailableReason, ExternalPlayerUnavailableReason.none);
    expect(_snapshot(direct, status: PlaybackStatus.paused).ready, isTrue);

    final withHeaders = _Input(
      headers: const {
        'User-Agent': 'Mozilla/5.0 PureLiveTest',
        'Referer': 'https://live.bilibili.com/6',
        'Origin': 'https://live.bilibili.com',
        'Cookie': 'SESSDATA=secret_cookie_value',
        'Authorization': 'Bearer top_secret_token',
        'Proxy-Authorization': 'Basic c2VjcmV0',
        'X-Custom-Token': 'should_be_dropped',
      },
    );
    final inspected = _snapshot(withHeaders);
    expect(inspected.ready, isTrue);
    expect(inspected.safeHeaders.userAgent, 'Mozilla/5.0 PureLiveTest');
    expect(inspected.safeHeaders.referer, 'https://live.bilibili.com/6');
    expect(inspected.safeHeaders.origin, 'https://live.bilibili.com');
    expect(inspected.safeHeaders.strippedSensitiveHeaders, isTrue);
    expect(inspected.toString(), isNot(contains('secret')));
    expect(inspected.toString(), isNot(contains(withHeaders.uri.toString())));

    final maliciousHeaders = _Input(
      headers: const {
        'User-Agent': 'bad\r\nCookie: injected=1',
        'Referer': 'https://user:pass@live.example/room',
        'Origin': 'https://a.example,https://b.example',
      },
    );
    final sanitized = _snapshot(maliciousHeaders);
    expect(sanitized.ready, isTrue);
    expect(sanitized.safeHeaders.isEmpty, isTrue);

    expect(_snapshot(_Input(proxyUrl: 'http://user:pass@proxy.example:8080')).ready, isFalse);
    expect(
      _snapshot(_Input(proxyUrl: 'http://proxy.example:8080')).unavailableReason,
      ExternalPlayerUnavailableReason.proxyConfigured,
    );
    expect(_snapshot(_Input(private: true)).unavailableReason, ExternalPlayerUnavailableReason.privateSource);
    expect(_snapshot(_Input(isUsable: false)).unavailableReason, ExternalPlayerUnavailableReason.notPlaying);
    expect(
      _snapshot(_Input(route: MediaRoute.values.firstWhere((route) => route != MediaRoute.direct))).unavailableReason,
      ExternalPlayerUnavailableReason.localRelay,
    );
    expect(
      _snapshot(_Input(url: 'file:///tmp/media')).unavailableReason,
      ExternalPlayerUnavailableReason.unsupportedScheme,
    );
    expect(_snapshot(direct, audio: true).unavailableReason, ExternalPlayerUnavailableReason.separateAudio);
    expect(_snapshot(direct, recovering: true).ready, isFalse);
    expect(_snapshot(direct, status: PlaybackStatus.opening).ready, isFalse);
    expect(
      ExternalPlayerSource.inspect(
        input: direct,
        generation: (session: 1, source: 1),
        status: PlaybackStatus.playing,
        source: _Input().source,
      ).ready,
      isFalse,
    );
    expect(_snapshot(direct).toString(), isNot(contains(direct.uri.toString())));
  });

  test('337 typed dispatch passes safe headers per player without shell or secrets', () async {
    final withHeaders = _Input(
      headers: const {
        'User-Agent': 'PureLiveUA/1.0',
        'Referer': 'https://live.bilibili.com/',
        'Origin': 'https://live.bilibili.com',
        'Cookie': 'SESSDATA=must_never_leak',
        'Authorization': 'Bearer must_never_leak',
      },
    );
    final selected = _snapshot(withHeaders);
    final cases = <(String, TargetPlatform, List<String>)>[
      (
        '/usr/bin/mpv',
        TargetPlatform.linux,
        [
          '--no-config',
          '--user-agent=PureLiveUA/1.0',
          '--referrer=https://live.bilibili.com/',
          '--http-header-fields=Origin: https://live.bilibili.com',
          '--',
          withHeaders.uri.toString(),
        ],
      ),
      (
        '/usr/bin/vlc',
        TargetPlatform.linux,
        [
          '--no-one-instance',
          '--http-user-agent=PureLiveUA/1.0',
          '--http-referrer=https://live.bilibili.com/',
          withHeaders.uri.toString(),
        ],
      ),
      (
        '/usr/bin/celluloid',
        TargetPlatform.linux,
        [
          '--mpv-user-agent=PureLiveUA/1.0',
          '--mpv-referrer=https://live.bilibili.com/',
          '--mpv-http-header-fields=Origin: https://live.bilibili.com',
          '--',
          withHeaders.uri.toString(),
        ],
      ),
      (
        '/Applications/IINA.app/Contents/MacOS/iina-cli',
        TargetPlatform.macOS,
        [
          '--no-stdin',
          '--mpv-user-agent=PureLiveUA/1.0',
          '--mpv-referrer=https://live.bilibili.com/',
          '--mpv-http-header-fields=Origin: https://live.bilibili.com',
          withHeaders.uri.toString(),
        ],
      ),
      (
        r'C:\Program Files\DAUM\PotPlayer\PotPlayerMini64.exe',
        TargetPlatform.windows,
        ['/new', '/user_agent=PureLiveUA/1.0', '/referer=https://live.bilibili.com/', withHeaders.uri.toString()],
      ),
      (r'C:\Program Files\MPC-HC\mpc-hc64.exe', TargetPlatform.windows, ['/new', withHeaders.uri.toString()]),
    ];

    for (final (path, platform, expectedArgs) in cases) {
      final calls = <(String, List<String>, bool)>[];
      final action = ExternalPlayerHandoff(
        inspect: (_, _) async => true,
        launch: (executable, args, {required runInShell}) async => calls.add((executable, args, runInShell)),
      );
      final status = await action.start(
        program: LocalPlayerExecutable.parse(path, platform)!,
        platform: platform,
        selected: selected,
        current: () => _snapshot(withHeaders),
      );
      expect(status, ExternalPlayerLaunchStatus.started, reason: path);
      expect(calls.single.$1, path);
      expect(calls.single.$2, expectedArgs, reason: path);
      expect(calls.single.$3, isFalse);
      expect(calls.single.$2.join(' '), isNot(contains('must_never_leak')));
      expect(withHeaders.isUsable, isTrue);
    }
  });

  test('337 detectLocalPlayers discovers and deduplicates verified players per platform', () async {
    final linuxFound = await detectLocalPlayers(
      TargetPlatform.linux,
      environment: const {'PATH': '/custom/bin:/usr/bin'},
      fileExists: (path) =>
          const {'/custom/bin/mpv', '/usr/bin/mpv', '/usr/bin/celluloid', '/usr/bin/vlc'}.contains(path),
      inspect: (program, _) async => program.path != '/usr/bin/vlc',
    );
    expect(linuxFound.map((p) => (p.kind, p.path)).toList(), [
      (LocalPlayerKind.mpv, '/custom/bin/mpv'),
      (LocalPlayerKind.celluloid, '/usr/bin/celluloid'),
    ]);

    final winFound = await detectLocalPlayers(
      TargetPlatform.windows,
      environment: const {'ProgramFiles': r'C:\Program Files', 'PATH': ''},
      fileExists: (path) => const {
        r'C:\Program Files\DAUM\PotPlayer\PotPlayerMini64.exe',
        r'C:\Program Files\mpv.net\mpvnet.exe',
      }.contains(path),
      inspect: (_, _) async => true,
    );
    expect(winFound.map((p) => p.kind).toList(), [LocalPlayerKind.mpvNet, LocalPlayerKind.potPlayer]);

    final macFound = await detectLocalPlayers(
      TargetPlatform.macOS,
      environment: const {'PATH': ''},
      fileExists: (path) => const {
        '/Applications/IINA.app/Contents/MacOS/iina-cli',
        '/Applications/IINA.app/Contents/MacOS/IINA',
      }.contains(path),
      inspect: (_, _) async => true,
    );
    expect(macFound.map((p) => (p.kind, p.path)).toList(), [
      (LocalPlayerKind.iina, '/Applications/IINA.app/Contents/MacOS/iina-cli'),
    ]);

    final macGuiOnly = await detectLocalPlayers(
      TargetPlatform.macOS,
      environment: const {'PATH': ''},
      fileExists: (path) => path == '/Applications/IINA.app/Contents/MacOS/IINA',
      inspect: (_, _) async => true,
    );
    expect(macGuiOnly, isEmpty);
  });

  test('337 delayed inspection and duplicate confirmations cannot start stale media', () async {
    final input = _Input();
    final selected = _snapshot(input);
    var generation = 1;
    var launches = 0;
    final inspect = Completer<bool>();
    final action = ExternalPlayerHandoff(
      inspect: (_, _) => inspect.future,
      launch: (_, _, {required runInShell}) async {
        launches++;
      },
    );
    final program = LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.linux)!;
    final pending = action.start(
      program: program,
      platform: TargetPlatform.linux,
      selected: selected,
      current: () => _snapshot(input, generation: generation),
    );
    expect(
      await action.start(
        program: program,
        platform: TargetPlatform.linux,
        selected: selected,
        current: () => _snapshot(input),
      ),
      ExternalPlayerLaunchStatus.busy,
    );
    generation++;
    inspect.complete(true);
    expect(await pending, ExternalPlayerLaunchStatus.changed);
    expect(launches, 0);
    expect(selected.matches(_snapshot(_Input())), isFalse);
  });

  test('337 process errors do not claim decoded playback', () async {
    final input = _Input();
    final selected = _snapshot(input);
    final action = ExternalPlayerHandoff(
      inspect: (_, _) async => true,
      launch: (_, args, {required runInShell}) async => throw StateError(args.last),
    );
    expect(
      await action.start(
        program: LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.linux)!,
        platform: TargetPlatform.linux,
        selected: selected,
        current: () => _snapshot(input),
      ),
      ExternalPlayerLaunchStatus.failed,
    );
  });

  testWidgets('337 program selection needs confirmation, shows detected players and backup excludes local path', (
    tester,
  ) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await prepareQaFonts(tester);
    final input = _Input(headers: const {'Referer': 'https://live.bilibili.com/6', 'Cookie': 'SESSDATA=secret'});
    final selected = _snapshot(input);
    var launched = 0;
    final detectedMpv = LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.linux)!;
    final detectedCelluloid = LocalPlayerExecutable.parse('/usr/bin/celluloid', TargetPlatform.linux)!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localPlayerSelectorProvider.overrideWithValue(() async => '/usr/bin/mpv'),
          localPlayerDetectorProvider.overrideWithValue((_) async => [detectedMpv, detectedCelluloid]),
          localPlayerInspectorProvider.overrideWithValue((_, _) async => true),
          localPlayerLauncherProvider.overrideWithValue((_, args, {required runInShell}) async {
            launched++;
            expect(runInShell, isFalse);
            expect(args, contains('--referrer=https://live.bilibili.com/6'));
            expect(args.join(' '), isNot(contains('secret')));
          }),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            home: Scaffold(
              body: ExternalPlayerDialog(
                settings: services.store.settings,
                selected: selected,
                current: () => _snapshot(input),
                platform: TargetPlatform.linux,
                onBuiltin: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('external-player-detected-mpv')), findsOneWidget);
    expect(find.byKey(const ValueKey('external-player-detected-celluloid')), findsOneWidget);
    expect(find.byKey(const ValueKey('external-player-headers-note')), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('external-player-choose')));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(launched, 0);
    expect(services.store.settings.get(Settings.externalPlayerExecutablePath), '/usr/bin/mpv');
    final backup = await tester.runAsync(() => BackupService(services.store).exportAll());
    expect(jsonEncode(backup), isNot(contains('/usr/bin/mpv')));
    expect(Settings.externalPlayerExecutablePath.scope, SettingScope.local);
    await captureQaFrame(tester, 'external-player-confirmation');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('external-player-confirm')));
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pumpAndSettle();
    expect(launched, 1);
  });
}
