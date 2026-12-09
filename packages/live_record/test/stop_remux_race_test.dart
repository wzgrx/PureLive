// Issue #340 regression tests: rapid stop-while-recording under multiview load,
// capture-to-merge handoff ordering, merge serialization, double-stop idempotency,
// failed-merge single retry, and keep-alive release guarantees.
import 'dart:async';
import 'dart:io';

import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:test/test.dart';

import 'support/fakes.dart';

final class _CountingKeepAlive implements RecordKeepAlive {
  final owners = <Object>{};
  int acquireCount = 0;
  int releaseCount = 0;

  @override
  Future<void> acquire(Object owner) async {
    acquireCount++;
    owners.add(owner);
  }

  @override
  Future<void> release(Object owner) async {
    releaseCount++;
    owners.remove(owner);
  }
}

final class _TrackedExecution implements FfmpegExecution {
  final _logs = StreamController<String>.broadcast();
  final _stats = StreamController<FfmpegStatistics>.broadcast();
  final _exit = Completer<int>();
  int cancelCount = 0;
  bool autoFinishOnCancel = true;
  void Function()? onCancelCalled;

  void emitLog(String line) {
    if (!_logs.isClosed) _logs.add(line);
  }

  void emitStats(FfmpegStatistics value) {
    if (!_stats.isClosed) _stats.add(value);
  }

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
    onCancelCalled?.call();
    if (autoFinishOnCancel) finish(255);
  }
}

final class _CoordinatedFfmpeg implements FfmpegRunner {
  final captures = <_TrackedExecution>[];
  final merges = <_TrackedExecution>[];
  final events = <String>[];
  final _captureStarts = <Completer<void>>[];
  final _mergeStarts = <Completer<void>>[];
  final _eventWaiters = <Completer<void>>[];
  int activeCaptures = 0;
  int activeMerges = 0;
  int maxConcurrentMerges = 0;
  bool mergeSawActiveCapture = false;
  bool holdCapturesOnCancel = false;
  bool holdMerges = false;
  bool failMerges = false;
  bool throwOnMergeStart = false;
  Completer<void>? captureStartGate;
  Completer<void>? mergeStartGate;

  void _notify(List<Completer<void>> waiters) {
    for (final waiter in waiters.toList()) {
      if (!waiter.isCompleted) waiter.complete();
    }
    waiters.clear();
  }

  void _recordEvent(String event) {
    events.add(event);
    _notify(_eventWaiters);
  }

  Future<void> waitForCaptures(int count) async {
    while (captures.length < count) {
      final waiter = Completer<void>();
      _captureStarts.add(waiter);
      await waiter.future;
    }
  }

  Future<void> waitForMerges(int count) async {
    while (merges.length < count) {
      final waiter = Completer<void>();
      _mergeStarts.add(waiter);
      await waiter.future;
    }
  }

  Future<void> waitForEvent(String event) async {
    while (!events.contains(event)) {
      final waiter = Completer<void>();
      _eventWaiters.add(waiter);
      await waiter.future;
    }
  }

  @override
  Future<FfmpegExecution> start(List<String> arguments) async {
    if (arguments.contains('concat')) {
      _recordEvent('merge:start');
      if (mergeStartGate case final gate?) await gate.future;
      if (throwOnMergeStart) throw StateError('synthetic merge start error');
      if (activeCaptures > 0) mergeSawActiveCapture = true;
      activeMerges++;
      if (activeMerges > maxConcurrentMerges) maxConcurrentMerges = activeMerges;
      final output = arguments.last;
      File(output).writeAsStringSync('mp4');
      final execution = _TrackedExecution();
      merges.add(execution);
      _notify(_mergeStarts);
      unawaited(
        execution.exitCode.whenComplete(() {
          activeMerges--;
          _recordEvent('merge:end');
        }),
      );
      if (!holdMerges) {
        scheduleMicrotask(() => execution.finish(failMerges ? 1 : 0));
      }
      return execution;
    }

    _recordEvent('capture:start');
    if (captureStartGate case final gate?) await gate.future;
    final pattern = arguments.last;
    final journal = arguments[arguments.indexOf('-segment_list') + 1];
    final segment = pattern.replaceFirst('%06d', '000000');
    File(segment).writeAsBytesSync(List.filled(1024, 1));
    File(journal).writeAsStringSync('${segment.split(Platform.pathSeparator).last},0.000000,4.000000\n');
    activeCaptures++;
    final execution = _TrackedExecution()..autoFinishOnCancel = !holdCapturesOnCancel;
    captures.add(execution);
    _notify(_captureStarts);
    unawaited(
      execution.exitCode.whenComplete(() {
        activeCaptures--;
        _recordEvent('capture:end');
      }),
    );
    scheduleMicrotask(() => execution.emitStats(const FfmpegStatistics(time: 4000, videoFrame: 100)));
    return execution;
  }
}

LiveRoom _room(String id) => LiveRoom(roomId: id, platform: 'fake', nick: '主播$id', liveStatus: LiveStatus.live);

void main() {
  late Directory root;
  late FakeSite site;
  late _CoordinatedFfmpeg ffmpeg;
  late _CountingKeepAlive keepAlive;
  late Recorder recorder;
  late RecordSettings settings;

  setUp(() {
    root = Directory.systemTemp.createTempSync('live_record_stop_race_');
    site = FakeSite();
    ffmpeg = _CoordinatedFfmpeg();
    keepAlive = _CountingKeepAlive();
    settings = RecordSettings(maxTaskCount: 4);
    recorder = Recorder(
      sites: (id) => id == 'fake' ? site : null,
      ffmpeg: ffmpeg,
      storage: RecordStorage(defaultDirectory: () async => root.path, configuredPath: () => ''),
      settings: () => settings,
      keepAlive: keepAlive,
      startGap: Duration.zero,
    );
  });

  tearDown(() async {
    await recorder.dispose();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('stop-recording waits for capture exit before launching MP4 remux', () async {
    ffmpeg.holdCapturesOnCancel = true;
    final task = (await recorder.addTask(_room('1')))!;
    await ffmpeg.waitForCaptures(1);

    final stopFuture = recorder.stopTask(task);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(ffmpeg.captures.single.cancelCount, 1);
    expect(ffmpeg.merges, isEmpty, reason: 'remux must wait for capture termination');

    ffmpeg.captures.single.finish(255);
    await stopFuture;

    expect(ffmpeg.mergeSawActiveCapture, isFalse);
    expect(ffmpeg.events, containsAllInOrder(['capture:start', 'capture:end', 'merge:start', 'merge:end']));
    expect(task.status, RecordStatus.stopped);
    expect(task.lastOutputPath, isNotNull);
    expect(File(task.lastOutputPath!).existsSync(), isTrue);
    expect(keepAlive.owners, isEmpty);
  });

  test('stopping four concurrent multiview recordings serializes FFmpeg remuxes', () async {
    ffmpeg.holdMerges = true;
    final tasks = <RecordTask>[];
    for (var i = 1; i <= 4; i++) {
      tasks.add((await recorder.addTask(_room('$i')))!);
    }
    await ffmpeg.waitForCaptures(4);
    expect(keepAlive.owners, hasLength(4));

    final stopAll = Future.wait([for (final task in tasks) recorder.stopTask(task)]);
    for (var i = 0; i < 4; i++) {
      await ffmpeg.waitForMerges(i + 1);
      expect(ffmpeg.activeMerges, 1, reason: 'only one FFmpeg remux should run at a time');
      ffmpeg.merges[i].finish(0);
    }
    await stopAll;

    expect(ffmpeg.maxConcurrentMerges, 1);
    expect(ffmpeg.merges, hasLength(4));
    for (final task in tasks) {
      expect(task.status, RecordStatus.stopped);
      expect(task.pendingAttempts, isEmpty);
      expect(File(task.lastOutputPath!).existsSync(), isTrue);
    }
    expect(keepAlive.owners, isEmpty);
  });

  test('concurrent duplicate stopTask calls cancel and merge at most once', () async {
    final task = (await recorder.addTask(_room('1')))!;
    await ffmpeg.waitForCaptures(1);

    await Future.wait([recorder.stopTask(task), recorder.stopTask(task), recorder.stopTask(task)]);

    expect(ffmpeg.captures.single.cancelCount, 1);
    expect(ffmpeg.merges, hasLength(1));
    expect(task.status, RecordStatus.stopped);
    expect(keepAlive.owners, isEmpty);
  });

  test('failed merge on user stop does not run a duplicate merge and releases keep-alive', () async {
    ffmpeg.failMerges = true;
    final task = (await recorder.addTask(_room('1')))!;
    await ffmpeg.waitForCaptures(1);

    await recorder.stopTask(task);

    expect(ffmpeg.merges, hasLength(1), reason: 'must not re-run a failed merge inside _userStop');
    expect(task.status, RecordStatus.failed);
    expect(task.pendingAttempts, hasLength(1));
    expect(keepAlive.owners, isEmpty);
  });

  test('unexpected merge start error during stop fails cleanly and still releases keep-alive', () async {
    ffmpeg.throwOnMergeStart = true;
    final task = (await recorder.addTask(_room('1')))!;
    await ffmpeg.waitForCaptures(1);

    await recorder.stopTask(task);

    expect(task.status, RecordStatus.failed);
    expect(task.lastErrorStage, 'merge');
    expect(keepAlive.owners, isEmpty);
  });

  test('stop while capture runner.start is still pending cancels once and stops cleanly', () async {
    final startGate = Completer<void>();
    ffmpeg.captureStartGate = startGate;
    final task = (await recorder.addTask(_room('1')))!;

    // Wait until _run enters runner.start.
    await ffmpeg.waitForEvent('capture:start');

    final stopFuture = recorder.stopTask(task);
    startGate.complete();
    await stopFuture;

    expect(ffmpeg.captures.single.cancelCount, 1);
    expect(task.status, RecordStatus.stopped);
    expect(keepAlive.owners, isEmpty);
  });

  test('RecordMerger cancels execution and cleans temporary files when cancelled mid-start', () async {
    final dir = Directory('${root.path}/cancel_merge')..createSync(recursive: true);
    final seg = File('${dir.path}/${SegmentClock.segmentName('p', 0)}')..writeAsBytesSync(List.filled(512, 1));
    final csv = File('${dir.path}/${SegmentClock.journalName('p')}')
      ..writeAsStringSync('${SegmentClock.segmentName('p', 0)},0.000000,4.000000\n');
    final mergeGate = Completer<void>();
    ffmpeg.mergeStartGate = mergeGate;
    var cancelled = false;

    final mergeFuture = RecordMerger(ffmpeg).merge(directory: dir.path, filePrefix: 'p', cancelled: () => cancelled);

    await ffmpeg.waitForEvent('merge:start');
    cancelled = true;
    mergeGate.complete();
    final result = await mergeFuture;

    expect(result.failure, MergeFailure.cancelled);
    expect(ffmpeg.merges.single.cancelCount, 1);
    expect(seg.existsSync(), isTrue);
    expect(csv.existsSync(), isTrue);
    expect(File('${dir.path}/.p.ffconcat').existsSync(), isFalse);
    expect(File('${dir.path}/p.mp4.partial').existsSync(), isFalse);
  });
}
