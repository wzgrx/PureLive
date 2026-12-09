import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_player/live_player.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';
import 'package:pure_live/features/live_play/replay/replay_seek_gestures.dart';
import 'package:pure_live/features/live_play/replay/replay_seek_preview.dart';
import 'package:pure_live/features/live_play/replay/room_replay_controls.dart';
import 'package:pure_live/shared/navigation/edge_swipe_back.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/archive/bilibili_archive_controller.dart';
import 'package:pure_live/shared/rooms/archive/huya_archive_controller.dart';

import '../../qa_capture.dart';
import '../../support.dart';
import '../live_play/live_play_support.dart';
import 'replay_scrub_support.dart';
import 'replay_test_support.dart' as fixture;

Future<void> closeOwner(WidgetTester tester, ReplayScrubController scrub, ReplayTestArchive owner) async {
  await tester.pumpWidget(const SizedBox.shrink());
  scrub.dispose();
  owner.dispose();
  await tester.runAsync(owner.session.dispose);
}

void main() {
  testWidgets('picture horizontal drag commits once; taps, vertical drags and the return edge keep original owners', (
    tester,
  ) async {
    final owner = (await tester.runAsync(() => newReplayArchive(cleanup: false)))!;
    final held = <bool>[];
    final scrub = ReplayScrubController(archive: () => owner, onInteract: () {}, onHolding: held.add);
    var taps = 0;
    var vertical = 0;
    var back = 0;
    try {
      await tester.runAsync(loadStrings);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              height: 240,
              child: EdgeSwipeBack(
                enabled: true,
                onBack: () => back++,
                child: GestureDetector(
                  onVerticalDragUpdate: (_) => vertical++,
                  child: ReplaySeekGestureLayer(
                    scrub: scrub,
                    enabled: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => taps++,
                      child: const ColoredBox(color: OnVideoColors.ground),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final rect = tester.getRect(find.byType(ReplaySeekGestureLayer));
      await tester.tapAt(rect.center);
      await tester.pump();
      expect(taps, 1);
      expect(owner.seeks, isEmpty);
      await tester.dragFrom(rect.center, const Offset(0, 60));
      await tester.pump();
      expect(vertical, greaterThan(0));
      expect(owner.seeks, isEmpty);
      await tester.dragFrom(Offset(rect.left + 6, rect.center.dy), const Offset(140, 0));
      await tester.pump();
      expect(back, 1);
      expect(owner.seeks, isEmpty);
      final gesture = await tester.startGesture(Offset(rect.left + 100, rect.center.dy));
      await gesture.moveBy(const Offset(100, 2));
      await tester.pump();
      expect(scrub.preview!.target, const Duration(seconds: 130));
      expect(owner.seeks, isEmpty);
      await gesture.up();
      await tester.pump();
      expect(owner.seeks, [const Duration(seconds: 130)]);
      expect(held, [true, false]);
    } finally {
      await closeOwner(tester, scrub, owner);
    }
  });

  testWidgets('accepted pointer cancellation and locking discard the preview without a late seek', (tester) async {
    final owner = (await tester.runAsync(() => newReplayArchive(cleanup: false)))!;
    final scrub = ReplayScrubController(archive: () => owner, onInteract: () {}, onHolding: (_) {});
    var enabled = true;
    late StateSetter rebuild;
    try {
      await tester.runAsync(loadStrings);
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, set) {
              rebuild = set;
              return Center(
                child: SizedBox(
                  width: 400,
                  height: 240,
                  child: ReplaySeekGestureLayer(
                    scrub: scrub,
                    enabled: enabled,
                    child: const ColoredBox(color: OnVideoColors.ground),
                  ),
                ),
              );
            },
          ),
        ),
      );
      final rect = tester.getRect(find.byType(ReplaySeekGestureLayer));
      final cancelled = await tester.startGesture(rect.center);
      await cancelled.moveBy(const Offset(100, 0));
      await tester.pump();
      expect(scrub.preview, isNotNull);
      await cancelled.cancel();
      await tester.pump();
      expect(scrub.preview, isNull);
      expect(owner.seeks, isEmpty);
      final locked = await tester.startGesture(rect.center);
      await locked.moveBy(const Offset(100, 0));
      await tester.pump();
      rebuild(() => enabled = false);
      await tester.pump();
      expect(scrub.preview, isNull);
      await locked.up();
      await tester.pump();
      expect(owner.seeks, isEmpty);
    } finally {
      await closeOwner(tester, scrub, owner);
    }
  });

  testWidgets('short narrow time-only preview keeps the true target and scaled text without an image', (tester) async {
    await tester.runAsync(loadStrings);
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: SizedBox(
              width: 140,
              child: ReplaySeekPreview(
                maxHeight: 44,
                preview: ReplayScrubPreview(
                  origin: Duration(seconds: 10),
                  target: Duration(hours: 2, seconds: 35),
                  duration: Duration(hours: 3),
                  input: ReplayScrubInput.hover,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('2:00:35'), findsOneWidget);
    expect(find.byType(StoryboardCell), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('actual replay slider hover previews without seeking, drag commits once and cancel never commits', (
    tester,
  ) async {
    final setup = (await tester.runAsync(() async {
      final store = await LiveStore.memory(cipher: FakeCipher());
      final engine = FakeEngine();
      final session = fakeSession(engine);
      final site = FakeSite(liveRoom());
      final source = fixture.FakeBiliReplay();
      final room = LiveRoomController(
        room: site.room,
        site: site,
        session: session,
        danmaku: FakeDanmaku(),
        danmakuSupported: false,
        store: store,
        archiveFactory: (_) => BilibiliArchiveController(
          source: source,
          session: session,
          progress: HuyaArchiveProgress(read: () async => '{}', write: (_) async {}),
          ownsSession: false,
        ),
      );
      await room.start();
      await room.playArchive(
        ArchiveSelection(
          recording: const ArchiveRecording(
            fixture.archive,
            title: 'Generated replay',
            cover: '',
            date: null,
            duration: Duration(hours: 3),
          ),
          room: site.room,
        ),
      );
      engine.emit(const EnginePosition(Duration(seconds: 100)));
      await flushReplayMicrotasks();
      return (store, engine, session, room);
    }))!;
    final held = <bool>[];
    final scrub = ReplayScrubController(archive: () => setup.$4.archive, onInteract: () {}, onHolding: held.add);
    try {
      await tester.runAsync(loadStrings);
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 400,
              child: Material(
                child: RoomReplayTransport(
                  controller: setup.$4,
                  immersive: false,
                  onInteract: () {},
                  scrub: scrub,
                  maxPreviewHeight: 80,
                ),
              ),
            ),
          ),
        ),
      );
      final slider = find.byKey(const ValueKey('vod-seek'));
      expect(scrub.available, isTrue);
      final before = setup.$2.seeks.length;
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(slider));
      await mouse.moveTo(tester.getCenter(slider));
      await tester.pump();
      expect(scrub.preview!.input, ReplayScrubInput.hover);
      expect(find.byKey(const ValueKey('room-replay-seek-preview')), findsOneWidget);
      expect(setup.$2.seeks.length, before);
      await mouse.removePointer();
      await tester.pump();
      expect(scrub.preview, isNull);
      final drag = await tester.startGesture(tester.getCenter(slider));
      await drag.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(scrub.preview!.input, ReplayScrubInput.slider);
      expect(setup.$2.seeks.length, before);
      await drag.up();
      await tester.pump();
      expect(setup.$2.seeks.length, before + 1);
      final cancelled = await tester.startGesture(tester.getCenter(slider));
      await cancelled.moveBy(const Offset(-40, 0));
      await tester.pump();
      await cancelled.cancel();
      await tester.pump();
      expect(scrub.preview, isNull);
      expect(setup.$2.seeks.length, before + 1);
      expect(held.where((v) => v).length, held.where((v) => !v).length);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      scrub.dispose();
      await tester.runAsync(() async {
        setup.$4.dispose();
        await setup.$4.archiveRetirement;
        await setup.$3.dispose();
        await setup.$1.close();
      });
    }
  });

  testWidgets('real managed sprite decoding crops exact cells including a shorter final sheet', (tester) async {
    await tester.runAsync(loadStrings);
    final fixture = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint()..color = const Color(0xffff0000))
        ..drawRect(const Rect.fromLTWH(2, 0, 2, 2), Paint()..color = const Color(0xff0000ff));
      final picture = recorder.endRecording();
      final image = await picture.toImage(4, 2);
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
      image.dispose();
      picture.dispose();
      final file = await MemoryCacheSystem().createFile('generated-sprite.png');
      await file.writeAsBytes(data);
      return FileInfo(
        file,
        FileSource.Cache,
        DateTime.now().add(const Duration(hours: 1)),
        'https://images.example.test/generated-sheet.png',
      );
    }))!;
    final cache = _Cache(fixture);
    final boundary = GlobalKey();
    Widget widget(int column) => MaterialApp(
      theme: const LiveTheme().light,
      home: LiveUiScope(
        config: LiveUiConfig(imageCacheManager: cache),
        child: Center(
          child: RepaintBoundary(
            key: boundary,
            child: SizedBox(
              width: 220,
              child: ReplaySeekPreview(
                maxHeight: 128,
                preview: ReplayScrubPreview(
                  origin: Duration.zero,
                  target: const Duration(seconds: 35),
                  duration: const Duration(minutes: 10),
                  input: ReplayScrubInput.slider,
                  frame: VodStoryboardFrame(
                    image: 'https://images.example.test/generated-sheet.png',
                    position: const Duration(seconds: 30),
                    column: column,
                    row: 0,
                    columns: 2,
                    rows: 10,
                    width: 2,
                    height: 2,
                    headers: const {'referer': 'https://www.bilibili.com/'},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> paint(int column) async {
      // Flutter real codecs must first resolve in the real async zone.
      await tester.runAsync(() async {
        await tester.pumpWidget(widget(column));
        for (var i = 0; i < 6; i++) {
          await Future<void>.delayed(const Duration(seconds: 1));
          await tester.pump();
          if (find.byKey(const ValueKey('archive-storyboard-cell')).evaluate().isNotEmpty) break;
        }
      });
      await tester.pump();
      expect(find.byKey(const ValueKey('archive-storyboard-cell')), findsOneWidget);
    }

    Future<List<int>> centerPixel({int edge = 0}) async {
      final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundary));
      final cell = tester.getRect(find.byKey(const ValueKey('archive-storyboard-cell')));
      final origin = tester.getTopLeft(find.byKey(boundary));
      return (await tester.runAsync(() async {
        final image = await box.toImage(pixelRatio: 1);
        final data = (await image.toByteData())!.buffer.asUint8List();
        final x =
            ((edge < 0
                        ? cell.left + 2
                        : edge > 0
                        ? cell.right - 3
                        : cell.center.dx) -
                    origin.dx)
                .floor();
        final y = (cell.center.dy - origin.dy).floor();
        final offset = (y * image.width + x) * 4;
        final pixel = data.sublist(offset, offset + 4);
        image.dispose();
        return pixel;
      }))!;
    }

    try {
      await paint(1);
      expect(await centerPixel(), [0, 0, 255, 255]);
      expect(await centerPixel(edge: -1), [0, 0, 255, 255]);
      await captureQaFrame(tester, 'issue311-real-sprite-preview');
      await paint(0);
      expect(await centerPixel(), [255, 0, 0, 255]);
      expect(await centerPixel(edge: 1), [255, 0, 0, 255]);
      expect(cache.requests, 1);
      expect(cache.lastHeaders?.containsKey('cookie') ?? false, isFalse);
      expect(cache.lastHeaders?['referer'], 'https://www.bilibili.com/');
    } finally {
      await tester.runAsync(() async {
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  });
}

final class _Cache implements BaseCacheManager {
  new(this.info);
  final FileInfo info;
  int requests = 0;
  Map<String, String>? lastHeaders;
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) async* {
    requests++;
    lastHeaders = headers;
    yield info;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
