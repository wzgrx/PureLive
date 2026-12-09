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
  test('337 executable profiles accept only absolute supported program names', () {
    expect(LocalPlayerExecutable.parse('/usr/bin/vlc', TargetPlatform.linux)?.kind, LocalPlayerKind.vlc);
    expect(
      LocalPlayerExecutable.parse('C:/Program Files/mpv/mpv.exe', TargetPlatform.windows)?.kind,
      LocalPlayerKind.mpv,
    );
    expect(LocalPlayerExecutable.parse('//server/share/mpv.exe', TargetPlatform.windows), isNull);
    for (final path in ['mpv', '/tmp/player.sh', '/usr/bin/mpv --script=other']) {
      expect(LocalPlayerExecutable.parse(path, TargetPlatform.linux), isNull);
    }
    expect(LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.android), isNull);
  });

  test('337 source policy refuses incomplete media without original URL fallback', () {
    final direct = _Input();
    expect(_snapshot(direct).ready, isTrue);
    expect(_snapshot(direct, status: PlaybackStatus.paused).ready, isTrue);
    for (final input in [
      _Input(headers: const {'referer': 'https://room.example'}),
      _Input(proxyUrl: 'http://proxy.example:8080'),
      _Input(private: true),
      _Input(isUsable: false),
      _Input(route: MediaRoute.values.firstWhere((route) => route != MediaRoute.direct)),
      _Input(url: 'file:///tmp/media'),
    ]) {
      expect(_snapshot(input).ready, isFalse);
    }
    expect(_snapshot(direct, audio: true).ready, isFalse);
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

  test('337 typed dispatch keeps the URL separate and disables the shell', () async {
    for (final path in ['/usr/bin/mpv', '/usr/bin/vlc']) {
      final input = _Input();
      final selected = _snapshot(input);
      final calls = <(String, List<String>, bool)>[];
      final action = ExternalPlayerHandoff(
        inspect: (_, _) async => true,
        launch: (executable, args, {required runInShell}) async => calls.add((executable, args, runInShell)),
      );
      final status = await action.start(
        program: LocalPlayerExecutable.parse(path, TargetPlatform.linux)!,
        platform: TargetPlatform.linux,
        selected: selected,
        current: () => _snapshot(input),
      );
      expect(status, ExternalPlayerLaunchStatus.started);
      expect(calls.single.$1, path);
      expect(calls.single.$2.last, input.uri.toString());
      expect(calls.single.$3, isFalse);
      expect(input.isUsable, isTrue);
    }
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

  testWidgets('337 program selection needs confirmation and backup excludes local path', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(services.close);
    });
    final strings = (await tester.runAsync(loadStrings))!;
    await prepareQaFonts(tester);
    final input = _Input();
    final selected = _snapshot(input);
    var launched = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localPlayerSelectorProvider.overrideWithValue(() async => '/usr/bin/mpv'),
          localPlayerInspectorProvider.overrideWithValue((_, _) async => true),
          localPlayerLauncherProvider.overrideWithValue((_, _, {required runInShell}) async {
            launched++;
            expect(runInShell, isFalse);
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
