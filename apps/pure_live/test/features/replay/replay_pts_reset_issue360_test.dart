import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_player/live_player.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/logic/room_controller.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';
import 'package:pure_live/features/live_play/replay/room_replay_controls.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';

import '../../support.dart';
import '../huya_replay/huya_archive_support.dart';
import '../live_play/live_play_support.dart';
import 'replay_scrub_support.dart';

void main() {
  setUpAll(loadStrings);

  test('#360: ReplayPositionTracker preserves continuous timeline across unannounced HLS PTS reset', () {
    const duration = Duration(minutes: 40);
    final tracker = ReplayPositionTracker();

    // Smooth continuous playback up to 20:00.
    for (var sec = 0; sec <= 1200; sec += 2) {
      final reported = tracker.observe(
        rawPosition: Duration(seconds: sec),
        duration: duration,
        status: PlaybackStatus.playing,
        partId: 'part-1',
      );
      expect(reported, Duration(seconds: sec));
    }

    // Segment boundary PTS reset without discontinuity tag: raw jumps from 20:00 down to 02:00.
    final atReset = tracker.observe(
      rawPosition: const Duration(minutes: 2),
      duration: duration,
      status: PlaybackStatus.playing,
      partId: 'part-1',
    );
    expect(atReset, const Duration(minutes: 20));

    // Playback continues advancing from raw 02:00 -> 02:05: logical position advances to 20:05.
    final afterAdvance = tracker.observe(
      rawPosition: const Duration(minutes: 2, seconds: 5),
      duration: duration,
      status: PlaybackStatus.playing,
      partId: 'part-1',
    );
    expect(afterAdvance, const Duration(minutes: 20, seconds: 5));

    // Explicit user seek clears the PTS offset and anchors cleanly at the chosen target.
    tracker.beginSeek(const Duration(minutes: 10), duration: duration);
    final afterSeek = tracker.observe(
      rawPosition: const Duration(minutes: 10),
      duration: duration,
      status: PlaybackStatus.playing,
      partId: 'part-1',
    );
    expect(afterSeek, const Duration(minutes: 10));
  });

  testWidgets('#360: +/-10s and scrub drag land on 20:10 / 19:50 (never 02:00) after HLS PTS reset', (tester) async {
    final services = (await tester.runAsync(testServices))!;
    addTearDown(() => tester.runAsync(services.close));

    final room = liveRoom(platform: SiteIds.huya);
    final site = FakeSite(room)..siteId = SiteIds.huya;
    final engine = FakeEngine();
    final session = fakeSession(engine);
    late ReplayTestArchive archive;

    const recording = ArchiveRecording(
      firstArchive,
      title: '40m Replay',
      cover: '',
      date: null,
      duration: Duration(minutes: 40),
    );

    final controller = LiveRoomController(
      room: room,
      site: site,
      session: session,
      danmaku: FakeDanmaku(),
      danmakuSupported: false,
      store: services.store,
      archiveFactory: (_) => archive = ReplayTestArchive(session, id: firstArchive.id, engine: engine)
        ..length = const Duration(minutes: 40)
        ..at = Duration.zero,
    );
    addTearDown(controller.dispose);

    await tester.runAsync(() async {
      await controller.playArchive(ArchiveSelection(recording: recording, room: room));
    });

    final scrub = ReplayScrubController(
      archive: () => controller.archive,
      onInteract: () {},
      onHolding: (_) {},
      positionOf: () => controller.archivePosition,
      seekTo: controller.seekArchive,
    );
    addTearDown(scrub.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: const LiveTheme().dark,
        home: Scaffold(
          body: RoomReplayTransport(controller: controller, immersive: false, onInteract: () {}, scrub: scrub),
        ),
      ),
    );
    await tester.pump();

    void reportRaw(Duration pos) {
      archive.at = pos;
      engine
        ..emit(const EnginePlaying(playing: true))
        ..emit(EngineDuration(archive.length))
        ..emit(EnginePosition(pos));
      archive.notifyListeners();
    }

    // Advance continuously to 20:00 in 2-second ticks.
    for (var sec = 0; sec <= 1200; sec += 2) {
      reportRaw(Duration(seconds: sec));
    }
    await tester.pump();
    expect(controller.archivePosition, const Duration(minutes: 20));
    expect(find.text('20:00'), findsOneWidget);

    // Sudden unannounced PTS drop to 02:00 at a segment boundary.
    reportRaw(const Duration(minutes: 2));
    await tester.pump();

    // Displayed & protected position remains at 20:00 (not 02:00).
    expect(controller.archivePosition, const Duration(minutes: 20));
    expect(find.text('20:00'), findsOneWidget);

    // Tap +10s: must seek to 20:10 (NOT 02:10).
    await tester.tap(find.byTooltip(i18n('archive_forward')));
    await tester.pump();
    expect(archive.seeks.last, const Duration(minutes: 20, seconds: 10));

    // Reset back to 20:00 then simulate another PTS drop to 02:00 before pressing -10s.
    await tester.runAsync(() => controller.seekArchive(const Duration(minutes: 20)));
    reportRaw(const Duration(minutes: 20));
    reportRaw(const Duration(minutes: 2));
    await tester.pump();

    // Tap -10s: must seek to 19:50 (NOT 01:50).
    await tester.tap(find.byTooltip(i18n('archive_rewind')));
    await tester.pump();
    expect(archive.seeks.last, const Duration(minutes: 19, seconds: 50));

    // Drag scrub origin also starts from protected position (never corrupted 02:00).
    reportRaw(const Duration(minutes: 20));
    reportRaw(const Duration(minutes: 2));
    scrub.begin(input: ReplayScrubInput.picture);
    expect(scrub.preview?.origin, const Duration(minutes: 20));
    scrub.update(const Duration(minutes: 22));
    await tester.runAsync(scrub.commit);
    expect(archive.seeks.last, const Duration(minutes: 22));

    await tester.pumpWidget(const SizedBox.shrink());
  });
}
