// Issue #340 regression tests: closing the record panel sheet mid-stop must
// not notify a disposed ChangeNotifier, and rapid taps on Stop stay guarded.
import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/recording.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/shared/record/record_button.dart';
import 'package:pure_live/shared/record/record_panel.dart';

import '../support.dart';

final class _StoppableSite extends LiveSite {
  @override
  String get id => 'bilibili';

  @override
  String get name => 'Bilibili';

  @override
  Future<LiveRoom> getRoomDetail({required String roomId}) async =>
      LiveRoom(roomId: roomId, platform: id, nick: '主播', title: '直播中', liveStatus: LiveStatus.live);

  @override
  Future<List<LivePlayQuality>> getPlayQualities({required LiveRoom detail}) async => const [
    LivePlayQuality(quality: '原画', id: 'origin', sort: 1),
  ];

  @override
  Future<List<String>> getPlayUrls({required LiveRoom detail, required LivePlayQuality quality}) async => const [
    'rtmp://cdn.example/live/1',
  ];
}

final class _HoldStopExecution implements FfmpegExecution {
  new({this.initialStats}) {
    _stats = StreamController<FfmpegStatistics>.broadcast(
      onListen: () {
        final stats = initialStats;
        if (stats != null && !_emittedInitial && !_stats.isClosed) {
          _emittedInitial = true;
          scheduleMicrotask(() {
            if (!_stats.isClosed) _stats.add(stats);
          });
        }
      },
    );
  }

  final FfmpegStatistics? initialStats;
  final _logs = StreamController<String>.broadcast();
  late final StreamController<FfmpegStatistics> _stats;
  final _exit = Completer<int>();
  bool _emittedInitial = false;
  int cancelCount = 0;

  void finish(int code) {
    if (!_exit.isCompleted) _exit.complete(code);
    unawaited(_logs.close());
    unawaited(_stats.close());
  }

  @override
  Stream<String> get logs => _logs.stream;

  @override
  Stream<FfmpegStatistics> get statistics => _stats.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  void cancel() {
    cancelCount++;
  }
}

final class _HoldStopFfmpeg implements FfmpegRunner {
  final started = Completer<_HoldStopExecution>();
  final captures = <_HoldStopExecution>[];
  final merges = <_HoldStopExecution>[];

  void finishAll() {
    for (final execution in [...captures, ...merges]) {
      execution.finish(255);
    }
  }

  @override
  Future<FfmpegExecution> start(List<String> arguments) async {
    if (arguments.contains('concat')) {
      final execution = _HoldStopExecution();
      File(arguments.last).writeAsStringSync('mp4');
      merges.add(execution);
      scheduleMicrotask(() => execution.finish(0));
      return execution;
    }
    final execution = _HoldStopExecution(initialStats: const FfmpegStatistics(time: 4000, videoFrame: 60));
    captures.add(execution);
    final pattern = arguments.last;
    final journal = arguments[arguments.indexOf('-segment_list') + 1];
    final segment = pattern.replaceFirst('%06d', '000000');
    File(segment).writeAsBytesSync(List.filled(512, 1));
    File(journal).writeAsStringSync('${segment.split(Platform.pathSeparator).last},0.000000,4.000000\n');
    if (!started.isCompleted) started.complete(execution);
    return execution;
  }
}

void main() {
  testWidgets('closing RoomRecordPanel sheet while stopTask is in flight does not throw after dispose', (tester) async {
    tester.view
      ..physicalSize = const Size(420, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final room = LiveRoom(roomId: '1', platform: 'bilibili', nick: '主播', title: '直播中', liveStatus: LiveStatus.live);
    final setup = (await tester.runAsync(() async {
      final strings = await loadStrings();
      final services = await testServices();
      final folder = await Directory.systemTemp.createTemp('pure_live_record_panel_test_');
      final ffmpeg = _HoldStopFfmpeg();
      final sites = SiteRegistry({
        for (final id in services.sites.ids) id: () => services.sites.of(id),
        SiteIds.bilibili: _StoppableSite.new,
      });
      final recording = buildAppRecording(
        store: services.store,
        sites: sites,
        proxy: services.proxy,
        dataRoot: folder,
        ffmpeg: ffmpeg,
      );
      await recording.loadSettings();
      final running = recording.recorder!.changes.firstWhere(
        (tasks) => tasks.any((t) => t.status == RecordStatus.running),
      );
      final task = (await recording.recorder!.addTask(room))!;
      final capture = await ffmpeg.started.future;
      if (task.status != RecordStatus.running) await running;
      return (
        strings: strings,
        services: services,
        folder: folder,
        ffmpeg: ffmpeg,
        sites: sites,
        recording: recording,
        capture: capture,
        task: task,
      );
    }))!;
    final (:strings, :services, :folder, :ffmpeg, :sites, :recording, :capture, :task) = setup;

    addTearDown(
      () => tester.runAsync(() async {
        ffmpeg.finishAll();
        await recording.dispose();
        await services.close();
        if (folder.existsSync()) await folder.delete(recursive: true);
      }),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appServicesProvider.overrideWithValue(services),
          sitesProvider.overrideWithValue(sites),
          recordingProvider.overrideWithValue(recording),
          recorderProvider.overrideWithValue(recording.recorder),
        ],
        child: LiveUiScope(
          config: LiveUiConfig(strings: strings.ui),
          child: MaterialApp(
            theme: const LiveTheme(primaryColor: Colors.blue).light,
            home: Scaffold(
              body: Center(
                child: RecordButton(room: room, now: () => DateTime(2026, 12, 9, 12)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Open the detached record panel sheet just like multiview does.
    await tester.tap(find.byKey(const ValueKey('live-play-record')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('record-panel-stop')), findsOneWidget);

    // Tap stop twice rapidly; only one stop/cancel should fire.
    await tester.tap(find.byKey(const ValueKey('record-panel-stop')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('record-panel-stop')), warnIfMissed: false);
    await tester.pump();

    // Close the panel sheet immediately while stopTask is still waiting on capture.
    await tester.tap(find.byIcon(AppIcons.close));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(RoomRecordPanel), findsNothing);

    // Let capture finish and remux complete after panel disposal.
    // stopTask was invoked inside FakeAsync while capture ran in real async,
    // so alternate pump() and runAsync() to drain both zones cleanly.
    capture.finish(255);
    for (var i = 0; i < 10 && task.status != RecordStatus.stopped; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    }
    await tester.pump();

    expect(capture.cancelCount, 1);
    expect(task.status, RecordStatus.stopped);
    expect(tester.takeException(), isNull);
  });
}
