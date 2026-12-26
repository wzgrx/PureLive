import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_media/live_media.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/live_play/player/video_frame_export.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/watch_history/watch_journal_recorder.dart';
import 'package:pure_live/tv/room/tv_live_play_page.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/video/video_player_page.dart';
import 'package:pure_live/tv/video/video_source.dart';
import 'package:pure_live/tv/video/video_store.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_video_frame_capture.dart';

import '../features/live_play/live_play_support.dart';
import '../qa_capture.dart';
import '../support.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
);
const _first = VideoItem(
  bvid: 'BVfixture1',
  aid: 1,
  cid: 11,
  title: '原视频第一段',
  archiveTitle: '生成测试视频',
  duration: Duration(minutes: 1),
);
const _second = VideoItem(
  bvid: 'BVfixture2',
  aid: 2,
  cid: 22,
  title: '原视频第二段',
  archiveTitle: '生成测试视频',
  duration: Duration(minutes: 1),
);
LiveRoom _room(String id) =>
    LiveRoom(platform: SiteIds.bilibili, roomId: id, nick: '生成主播$id', title: '生成直播$id', liveStatus: LiveStatus.live);

class _Source implements VideoSource {
  Future<void>? streamGate;
  @override
  bool get signedIn => false;
  @override
  Stream<void> get loginChanges => const Stream.empty();
  @override
  Future<VodStreams> streams(VideoItem item, {int qn = 0}) async {
    await streamGate;
    return const VodStreams(
      quality: 80,
      headers: {},
      videos: [VodRendition(id: 80, url: 'https://fixture.invalid/video.m4s')],
      audios: [VodRendition(id: 1, url: 'https://fixture.invalid/audio.m4s')],
    );
  }

  @override
  Future<VodPlayerInfo> playerInfo(VideoItem item) async => const VodPlayerInfo();
  @override
  Future<List<VodDanmaku>> danmakuSegment(VideoItem item, int segment) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Site extends FakeSite {
  new() : super(_room('1'));
  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async => _room(roomId);
}

class _CaptureEngine implements PlayerEngine, VideoFrameCapture {
  final inner = FakeEngine();
  int captures = 0;
  Future<Uint8List?> Function()? answer;
  @override
  Future<Uint8List?> captureVideoFrame() {
    captures++;
    return answer?.call() ?? Future.syncValue(_png);
  }

  @override
  Stream<EngineEvent> get events => inner.events;
  @override
  bool get reportsFrames => false;
  @override
  Future<void> open(EngineMedia media) => inner.open(media);
  @override
  Future<void> play() => inner.play();
  @override
  Future<void> pause() => inner.pause();
  @override
  Future<void> stop() => inner.stop();
  @override
  Future<void> seek(Duration at) => inner.seek(at);
  @override
  Future<void> setVolume(double value) => inner.setVolume(value);
  @override
  Future<void> setAudioOnly({required bool enabled}) => inner.setAudioOnly(enabled: enabled);
  @override
  Future<void> dispose() => inner.dispose();
}

Future<void> _turn(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
  await tester.pump();
}

Future<({AppServices services, List<PlaybackSession> sessions, List<PlayerEngine> engines, List<String> toasts})>
_mount(
  WidgetTester tester, {
  bool live = false,
  PlayerEngine? engine,
  double scale = 1,
  VideoFrameSaver? saver,
  VideoSource? source,
}) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final services = (await tester.runAsync(testServices))!;
  await tester.runAsync(loadStrings);
  await prepareQaFonts(tester);
  final videoStore = VideoStore(services.store.meta);
  await tester.runAsync(videoStore.load);
  final sessions = <PlaybackSession>[];
  final engines = <PlayerEngine>[];
  final toasts = <String>[];
  final previous = AppNavigator.toast;
  AppNavigator.toast = toasts.add;
  final scheme = ColorScheme.fromSeed(seedColor: LiveTheme.brandBlue, brightness: Brightness.dark);
  final site = _Site();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(services),
        videoSourceProvider.overrideWithValue(source ?? _Source()),
        videoStoreProvider.overrideWithValue(videoStore),
        sitesProvider.overrideWithValue(SiteRegistry({SiteIds.bilibili: () => site})),
        danmakuProvider.overrideWithValue(DanmakuRegistry({SiteIds.bilibili: FakeDanmaku.new})),
        playbackSessionFactoryProvider.overrideWithValue(({config}) {
          final selected = sessions.isEmpty && engine != null ? engine : _CaptureEngine();
          engines.add(selected);
          final session = PlaybackSession(engine: () async => selected, opener: MediaOpener());
          sessions.add(session);
          return session;
        }),
        if (saver != null) videoFrameSaverProvider.overrideWithValue(saver),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorScheme: scheme),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale), navigationMode: NavigationMode.directional),
          child: child!,
        ),
        home: TvTheme(
          palette: TvPalette.of(scheme),
          child: live
              ? TvLivePlayPage(
                  route: RouteArgs(
                    '/fixture-tv-live',
                    arguments: LiveRoomArgs(room: _room('1'), playlist: [_room('1'), _room('2')]),
                  ),
                )
              : const TvVideoPlayerPage(items: [_first, _second], index: 0),
        ),
      ),
    ),
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    // Page-owned retirement began in the Fake zone. Drive its continuations
    // before awaiting the real store; never block runAsync on that origin.
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(services.close);
    AppNavigator.toast = previous;
  });
  await _turn(tester);
  await _turn(tester);
  if (live) {
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    final more = find.byKey(const ValueKey('tv-room-more'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
  }
  return (services: services, sessions: sessions, engines: engines, toasts: toasts);
}

Finder _capture(bool live) => find.byKey(ValueKey(live ? 'tv-room-capture-frame' : 'tv-video-capture-frame'));
TvButton _captureButton(WidgetTester tester, bool live) => tester.widget<TvButton>(_capture(live));
Future<void> _pressCapture(WidgetTester tester, bool live) async {
  await tester.ensureVisible(_capture(live));
  await tester.pumpAndSettle();
  _captureButton(tester, live).focusNode!.requestFocus();
  await tester.pump();
  await tester.sendKeyEvent(LogicalKeyboardKey.select);
  await tester.pump();
}

Future<PlaybackSession> _playing(_CaptureEngine engine) async {
  final session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
  await session.open(
    PlaybackRequest(
      site: SiteIds.bilibili,
      plan: PlaybackPlan.of(LivePlayUrlResolution.lines(const [LivePlayLine('https://fixture.invalid/frame.flv')])),
    ),
  );
  addTearDown(session.dispose);
  return session;
}

void main() {
  for (final live in [false, true]) {
    testWidgets(
      'issue317 ${live ? 'TV live' : 'TV standalone video'} exposes original-frame capture in its actual controls',
      (tester) async {
        await _mount(tester, live: live);
        expect(find.byKey(ValueKey(live ? 'tv-room-settings' : 'tv-video-play')), findsOneWidget);
        expect(find.byKey(ValueKey(live ? 'tv-room-capture-frame' : 'tv-video-capture-frame')), findsOneWidget);
      },
    );
  }
  for (final live in [false, true]) {
    for (final cancelled in [false, true]) {
      testWidgets(
        'issue317 ${live ? 'TV live' : 'TV video'} exports exact original PNG bytes and handles cancel=$cancelled',
        (tester) async {
          final engine = _CaptureEngine();
          final saved = <Uint8List>[];
          final destination = Uri.parse('content://generated.test/frames/original%20frame.png');
          final h = await _mount(
            tester,
            live: live,
            engine: engine,
            saver: (bytes, {required fileName}) async {
              saved.add(Uint8List.fromList(bytes));
              expect(fileName, matches(r'^purelive-frame-[0-9]+\.png$'));
              return cancelled ? null : destination;
            },
          );
          expect(_captureButton(tester, live).onTap, isNotNull);
          await _pressCapture(tester, live);
          await _turn(tester);
          expect(saved, hasLength(1));
          expect(saved.single, orderedEquals(_png));
          expect(engine.captures, 1);
          expect(engine.inner.opens, hasLength(1));
          expect(h.sessions.single.state.status, PlaybackStatus.playing);
          expect(h.toasts.any((s) => s.contains(destination.toString())), !cancelled);
        },
      );
    }
    testWidgets('issue317 ${live ? 'TV live' : 'TV video'} leaves unavailable native capability disabled', (
      tester,
    ) async {
      await _mount(tester, live: live, engine: FakeEngine());
      expect(_captureButton(tester, live).onTap, isNull);
      expect(find.byType(TvVideoFrameCaptureButton), findsOneWidget);
    });
    testWidgets('issue317 ${live ? 'TV live' : 'TV video'} capture is reached by remote and horizontal scroll at 2x', (
      tester,
    ) async {
      await _mount(tester, live: live, scale: 2);
      final target = _captureButton(tester, live).focusNode!;
      final hops = <String>[];
      final key = live ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowRight;
      for (var step = 0; step < 12 && !target.hasFocus; step++) {
        await tester.sendKeyEvent(key);
        await tester.pumpAndSettle();
        hops.add('${FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TvButton>()?.key}');
      }
      expect(target.hasFocus, isTrue, reason: hops.join(' -> '));
      final rect = tester.getRect(_capture(live));
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(1280));
      await captureQaFrame(tester, live ? 'issue317-live-2x-focus' : 'issue317-video-2x-focus');
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('issue317 loading TV video keeps the capture entry unavailable until actual input opens', (tester) async {
    final gate = Completer<void>();
    final source = _Source()..streamGate = gate.future;
    final h = await _mount(tester, source: source);
    addTearDown(() {
      if (!gate.isCompleted) gate.complete();
    });
    expect(_captureButton(tester, false).onTap, isNull);
    expect(
      h.sessions.single.engine,
      isNull,
      reason: 'No native playback engine is attached while streams are still loading',
    );
    expect(h.engines.whereType<_CaptureEngine>().every((engine) => engine.inner.opens.isEmpty), isTrue);
    gate.complete();
    await _turn(tester);
    await _turn(tester);
    expect(_captureButton(tester, false).onTap, isNotNull);
  });
  testWidgets('issue317 TV video single-flight survives controls hiding/reopening while save is pending', (
    tester,
  ) async {
    final gate = Completer<Uri?>();
    final engine = _CaptureEngine();
    var saves = 0;
    await _mount(
      tester,
      engine: engine,
      saver: (bytes, {required fileName}) {
        saves++;
        return gate.future;
      },
    );
    addTearDown(() {
      if (!gate.isCompleted) gate.complete(null);
    });
    await _pressCapture(tester, false);
    await _turn(tester);
    expect(find.text('正在截取/保存'), findsOneWidget);
    expect(_captureButton(tester, false).onTap, isNull);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(_capture(false), findsNothing);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    expect(_captureButton(tester, false).onTap, isNull);
    expect(engine.captures, 1);
    expect(saves, 1);
    gate.complete(Uri.parse('file:///generated/original.png'));
    await _turn(tester);
    expect(_captureButton(tester, false).onTap, isNotNull);
  });
  for (final live in [false, true]) {
    testWidgets(
      'issue317 ${live ? 'TV room switch' : 'TV episode change'} rejects a late original frame before opening any picker',
      (tester) async {
        final gate = Completer<Uint8List?>();
        final engine = _CaptureEngine()..answer = () => gate.future;
        var saves = 0;
        final h = await _mount(
          tester,
          live: live,
          engine: engine,
          saver: (bytes, {required fileName}) async {
            saves++;
            return Uri.parse('file:///generated/late.png');
          },
        );
        addTearDown(() {
          if (!gate.isCompleted) gate.complete(null);
        });
        await _pressCapture(tester, live);
        await _turn(tester);
        expect(engine.captures, 1);
        if (live) {
          tester.state<TvLivePlayPageState>(find.byType(TvLivePlayPage)).switchTo(1);
        } else {
          await tester.tap(find.byKey(const ValueKey('tv-video-next')));
        }
        await _turn(tester);
        gate.complete(_png);
        await _turn(tester);
        expect(saves, 0);
        expect(h.toasts.where((s) => s.contains('late.png')), isEmpty);
      },
    );
  }
  test(
    'issue317 a save result after owner retirement is cancelled without leaking success into a new source',
    () async {
      final engine = _CaptureEngine();
      final session = await _playing(engine);
      final action = TvVideoFrameCaptureAction();
      addTearDown(action.dispose);
      final entered = Completer<void>();
      final gate = Completer<Uri?>();
      var owner = true;
      final result = action.run(
        session: session,
        current: () => owner,
        save: (bytes, {required fileName}) {
          entered.complete();
          return gate.future;
        },
      );
      await entered.future.timeout(const Duration(seconds: 1));
      expect(action.busy, isTrue);
      final second = await action.run(
        session: session,
        current: () => owner,
        save: (bytes, {required fileName}) async => throw StateError('second picker must not open'),
      );
      expect(second.status, VideoFrameExportStatus.busy);
      owner = false;
      gate.complete(Uri.parse('file:///generated/old.png'));
      expect((await result).status, VideoFrameExportStatus.cancelled);
      expect(action.busy, isFalse);
      expect(engine.captures, 1);
    },
  );
  testWidgets('issue317 TV capture errors show a fixed explanation without a native exception or another open', (
    tester,
  ) async {
    final engine = _CaptureEngine()..answer = () => Future.error(StateError('generated-private-native-detail'));
    final h = await _mount(tester, engine: engine);
    await _pressCapture(tester, false);
    await _turn(tester);
    expect(h.toasts, contains('视频帧截取失败，请稍后重试'));
    expect(h.toasts.any((s) => s.contains('generated-private')), isFalse);
    expect(engine.inner.opens, hasLength(1));
  });

  testWidgets(
    'issue317 a paused TV video re-enables its original capture button after a timed-out native flight ends',
    (tester) async {
      final gate = Completer<Uint8List?>();
      final engine = _CaptureEngine()..answer = () => gate.future;
      var saves = 0;
      final h = await _mount(
        tester,
        engine: engine,
        saver: (bytes, {required fileName}) async {
          saves++;
          return Uri.parse('file:///generated/timeout.png');
        },
      );
      addTearDown(() {
        if (!gate.isCompleted) gate.complete(null);
      });
      await tester.tap(find.byKey(const ValueKey('tv-video-play')));
      await tester.pump();
      expect(h.sessions.single.state.status, PlaybackStatus.paused);
      expect(h.sessions.single.canCaptureVideoFrame, isTrue);
      expect(_captureButton(tester, false).onTap, isNotNull);
      await _pressCapture(tester, false);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(engine.captures, 1);
      expect(saves, 0, reason: 'a timed-out frame never opens a save dialog');
      expect(tester.widget<TvVideoFrameCaptureButton>(find.byType(TvVideoFrameCaptureButton)).action.busy, isFalse);
      expect(_capture(false), findsOneWidget, reason: 'the original paused controls stay open');
      expect(_captureButton(tester, false).onTap, isNull);
      expect(h.sessions.single.canCaptureVideoFrame, isFalse, reason: 'the pending native command still owns its slot');
      gate.complete(_png);
      await _turn(tester);
      expect(h.sessions.single.canCaptureVideoFrame, isTrue, reason: 'the underlying native slot really finished');
      expect(h.sessions.single.state.status, PlaybackStatus.paused);
      expect(
        _captureButton(tester, false).onTap,
        isNotNull,
        reason:
            'native completion must refresh this button without reopening controls, seeking or another playback event',
      );
      expect(engine.inner.opens, hasLength(1));
      expect(engine.inner.seeks, isEmpty);
      expect(saves, 0);
      await _pressCapture(tester, false);
      await _turn(tester);
      expect(engine.captures, 2);
      expect(saves, 1, reason: 'only the second explicit capture reaches the saver');
      expect(engine.inner.opens, hasLength(1));
      expect(h.sessions.single.state.status, PlaybackStatus.paused);
    },
  );

  test('issue317 capture-release capability notifications do not duplicate local journal observations', () async {
    final services = await testServices();
    addTearDown(services.close);
    await services.store.settings.set(Settings.watchJournalEnabled, true);
    final engine = _CaptureEngine();
    final gate = Completer<Uint8List?>();
    engine.answer = () => gate.future;
    final session = await _playing(engine);
    final room = _room('journal-capture');
    final recorder = WatchJournalRecorder(store: services.store, session: session, room: () => room);
    addTearDown(recorder.close);
    await services.store.watchJournal.drained;
    final capturing = session.captureVideoFrame();
    gate.complete(_png);
    expect(await capturing, isNotNull);
    await services.store.watchJournal.drained;
    var entries = await services.store.watchJournal.list(roomKey: WatchJournalStore.keyOf(room), count: 20);
    expect(entries.where((entry) => entry.kind == WatchJournalKind.started), hasLength(1));
    expect(entries.where((entry) => entry.kind == WatchJournalKind.stopped), isEmpty);
    recorder.close();
    await services.store.watchJournal.drained;
    entries = await services.store.watchJournal.list(roomKey: WatchJournalStore.keyOf(room), count: 20);
    expect(entries.where((entry) => entry.kind == WatchJournalKind.started), hasLength(1));
    expect(entries.where((entry) => entry.kind == WatchJournalKind.stopped), hasLength(1));
  });
}
