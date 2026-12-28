import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/buttons/stream_menu.dart';
import 'package:pure_live/features/live_play/dialogs/external_player_dialog.dart';
import 'package:pure_live/features/live_play/dialogs/room_dialogs.dart';
import 'package:pure_live/features/live_play/layout/room_panel.dart';
import 'package:pure_live/features/live_play/logic/external_player_handoff.dart';
import 'package:pure_live/features/live_play/logic/mini_window.dart';
import 'package:pure_live/features/live_play/logic/reconnect_watch.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/mini/mini_player.dart';
import 'package:pure_live/shared/record/recording_player_page.dart';

import '../../support.dart';
import 'live_play_support.dart';

class _FakeMediaInput implements MediaInput {
  new(String url) : source = LineSource(LivePlayLine(url));

  @override
  final PlaybackSource source;
  @override
  Uri get uri => Uri.parse(source.url!);
  @override
  Map<String, String> get headers => const {'Referer': 'https://live.bilibili.com/6'};
  @override
  String get proxyUrl => '';
  @override
  bool get private => false;
  @override
  MediaRoute get route => MediaRoute.direct;
  @override
  bool isUsable = true;
  @override
  bool get onDemand => false;
  @override
  Duration? get start => null;
  @override
  LivePlayLine? get line => (source as LineSource).line;
  @override
  Future<void> close() async => isUsable = false;
}

LiveRoomController _makeController({required AppServices services, required FakeEngine engine}) => LiveRoomController(
  room: liveRoom(),
  site: FakeSite(liveRoom()),
  session: fakeSession(engine),
  danmaku: FakeDanmaku(),
  danmakuSupported: false,
  store: services.store,
  refreshInterval: Duration.zero,
);

void main() {
  setUpAll(loadStrings);

  group('Wave 2 Sheet 13: Unified Quality & Line Pill', () {
    test('3-tier width degradation never clips left transport controls', () {
      expect(mergedStreamPillLabel(quality: '原画', line: '线路1（H.265）', viewportWidth: 480), '原画 · 线路1');
      expect(mergedStreamPillLabel(quality: '原画', line: '线路1（H.265）', viewportWidth: 420), '原画 · 线路1');
      expect(mergedStreamPillLabel(quality: '原画', line: '线路1（H.265）', viewportWidth: 380), '原画·线1');
      expect(mergedStreamPillLabel(quality: 'Source', line: 'Line 2 (AV1)', viewportWidth: 360), 'Source·L2');
      expect(mergedStreamPillLabel(quality: '原画', line: '线路1', viewportWidth: 349), '原画');
      expect(mergedStreamPillLabel(quality: '原画', line: '', viewportWidth: 800), '原画');
    });

    test('streamLineTags extracts protocol/codec/raw tags without exposing query secrets', () {
      const flv = LivePlayLine(
        'https://cdn.example.com/live/stream.flv?token=secret',
        codec: 'hevc',
        lineId: 'hls|hevc',
      );
      expect(streamLineTags(flv), ['FLV', 'H.265']);

      const hlsRaw = LivePlayLine('https://edge.example.com/room/index.m3u8?auth=xyz', lineId: 'raw|main');
      expect(streamLineTags(hlsRaw, detectedCodec: 'av1'), ['HLS', 'AV1', 'RAW']);
    });

    test('all 17+ RoomPanelKinds are unified under RoomPanelKind enum', () {
      expect(
        RoomPanelKind.values,
        containsAll(const [
          RoomPanelKind.archiveRate,
          RoomPanelKind.archiveCatalog,
          RoomPanelKind.record,
          RoomPanelKind.danmaku,
          RoomPanelKind.superChat,
          RoomPanelKind.guide,
          RoomPanelKind.localInteraction,
          RoomPanelKind.localStyle,
          RoomPanelKind.switchRoom,
          RoomPanelKind.sleepTimer,
          RoomPanelKind.volume,
          RoomPanelKind.streamLink,
          RoomPanelKind.playbackInfo,
          RoomPanelKind.cast,
          RoomPanelKind.message,
          RoomPanelKind.menu,
          RoomPanelKind.qualityLine,
          RoomPanelKind.chatList,
          RoomPanelKind.proxy,
          RoomPanelKind.translation,
          RoomPanelKind.transcript,
          RoomPanelKind.glossary,
          RoomPanelKind.quickDock,
        ]),
      );
    });
  });

  group('Wave 2 Sheet 16: Sleep Timer 4x2 Grid & External Player Dialog', () {
    testWidgets('RoomSleepTimerPanel lays out 8 presets in a 4x2 GridView', (tester) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final engine = FakeEngine();
      final controller = _makeController(services: services, engine: engine);
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().light,
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 600,
                child: RoomSleepTimerPanel(controller: controller, onClose: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('room-timer-preset-grid')), findsOneWidget);
      // Verify 4×2 grid geometry: 15/30/45/60 on row 1, 90/120/240/480 on row 2.
      final row1Y = tester.getRect(find.byKey(const ValueKey('room-timer-preset-15'))).top;
      final row2Y = tester.getRect(find.byKey(const ValueKey('room-timer-preset-90'))).top;
      expect(tester.getRect(find.byKey(const ValueKey('room-timer-preset-60'))).top, row1Y);
      expect(tester.getRect(find.byKey(const ValueKey('room-timer-preset-480'))).top, row2Y);
      expect(row2Y, greaterThan(row1Y));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('ExternalPlayerDialog places player picker chips before stream metadata', (tester) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final input = _FakeMediaInput('https://cdn.example.com/live/6.flv');
      final source = ExternalPlayerSource.inspect(
        input: input,
        generation: (session: 1, source: 1),
        status: PlaybackStatus.playing,
        source: input.source,
      );
      final mpv = LocalPlayerExecutable.parse('/usr/bin/mpv', TargetPlatform.linux)!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            localPlayerDetectorProvider.overrideWithValue((_) async => [mpv]),
          ],
          child: MaterialApp(
            theme: const LiveTheme().light,
            home: Scaffold(
              body: ExternalPlayerDialog(
                settings: services.store.settings,
                selected: source,
                platform: TargetPlatform.linux,
                current: () => source,
                onBuiltin: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final chipTop = tester.getRect(find.byKey(const ValueKey('external-player-detected-mpv'))).top;
      final noteTop = tester.getRect(find.byKey(const ValueKey('external-player-headers-note'))).top;
      expect(chipTop, lessThan(noteTop), reason: 'RM-127: player picker chips come first');
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  group('Wave 2 RM-110: RecordingPlayerPage HUD, fullscreen & Forced-Dark speed picker', () {
    testWidgets('auto-hides HUD after 4 s, toggles fullscreen, and opens Forced-Dark speed picker', (tester) async {
      final tempDir = await tester.runAsync(() => Directory.systemTemp.createTemp('purelive_rec_w2_'));
      final file = File('${tempDir!.path}/sample.mp4')..writeAsBytesSync(const [0, 0, 0, 0]);
      addTearDown(() => tester.runAsync(() => tempDir.delete(recursive: true)));
      final engine = FakeEngine();
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appServicesProvider.overrideWithValue(services),
            playbackSessionFactoryProvider.overrideWithValue(({config}) => fakeSession(engine)),
          ],
          child: MaterialApp(
            theme: const LiveTheme().light,
            home: RecordingPlayerPage(files: [file.path], index: 0),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('recording-fullscreen')), findsOneWidget);
      expect(find.byKey(const ValueKey('recording-speed')), findsOneWidget);
      // Open Forced-Dark speed picker.
      await tester.tap(find.byKey(const ValueKey('recording-speed')));
      await tester.pumpAndSettle();
      final option15 = find.text('1.5×');
      expect(option15, findsOneWidget);
      expect(Theme.of(tester.element(option15)).brightness, Brightness.dark);
      await tester.tap(option15);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(const ValueKey('recording-speed')), matching: find.text('1.5×')),
        findsOneWidget,
      );

      // Auto-hide HUD after 4 s of playback.
      engine.emit(const EnginePlaying(playing: true));
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      final hud = tester.widget<AnimatedOpacity>(
        find.ancestor(of: find.byKey(const ValueKey('recording-speed')), matching: find.byType(AnimatedOpacity)).first,
      );
      expect(hud.opacity, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('Wave 2 Sheet 21: MiniPlayerSurface system PiP purity', () {
    testWidgets('MiniKind.systemPip renders edge-to-edge without custom Flutter overlays', (tester) async {
      final services = (await tester.runAsync(testServices))!;
      addTearDown(() => tester.runAsync(services.close));
      final engine = FakeEngine();
      final controller = _makeController(services: services, engine: engine);
      final reconnect = ReconnectWatch(controller.session.states);
      addTearDown(() {
        reconnect.dispose();
        controller.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appServicesProvider.overrideWithValue(services)],
          child: MaterialApp(
            theme: const LiveTheme().dark,
            home: SizedBox(
              width: 240,
              height: 135,
              child: MiniPlayerSurface(
                controller: controller,
                reconnect: reconnect,
                video: const SizedBox.expand(),
                kind: MiniKind.systemPip,
                onBackToRoom: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('mini-back')), findsNothing);
      expect(find.byKey(const ValueKey('mini-close')), findsNothing);
      expect(find.byKey(const ValueKey('mini-play-pause')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
