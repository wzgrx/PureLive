import 'dart:async';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart' as kit;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_core/live_core.dart';
import 'package:live_record/live_record.dart';
import 'package:pure_live/features/recorder/recorder_texts.dart';
import 'package:pure_live/platform/recording_platform.dart';

import '../../support.dart';

final class _FakeKitSession implements FfmpegKitSessionAdapter {
  void Function(String message)? _onLog;
  void Function(FfmpegStatistics statistics)? _onStats;
  void Function(int returnCode)? _onComplete;
  final executeCompleter = Completer<int>();
  int cancelCalls = 0;
  int disposeCalls = 0;
  bool _disposed = false;

  @override
  bool get isDisposed => _disposed;

  @override
  void setLogCallback(void Function(String message) callback) => _onLog = callback;

  @override
  void setStatisticsCallback(void Function(FfmpegStatistics statistics) callback) => _onStats = callback;

  @override
  void setCompleteCallback(void Function(int returnCode) callback) => _onComplete = callback;

  void emitLog(String message) => _onLog?.call(message);

  void emitStats(FfmpegStatistics stats) => _onStats?.call(stats);

  void emitComplete(int code) => _onComplete?.call(code);

  @override
  Future<int> executeAsync() => executeCompleter.future;

  @override
  void cancel() {
    cancelCalls++;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    disposeCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadStrings);

  test('a refused restricted room is explained with the live room words (22-1)', () {
    final task = RecordTask(
      taskId: 'tiktok_a',
      roomId: 'a',
      platform: 'tiktok',
      title: 't',
      nick: '主播甲',
      avatar: '',
      cover: '',
      createTime: DateTime(2026),
    );
    final notice = RecordNotice(
      task,
      RecordNoticeKind.resolveFailed,
      streamError: const RecordStreamException(
        RecordStreamErrorType.restricted,
        'no stream',
        retryable: false,
        restriction: LiveRestriction.subscribersOnly,
      ),
    );
    expect(recordNoticeText(notice), '主播甲: 该直播仅限主播的订阅者或会员观看');
    task
      ..lastErrorStage = 'ffmpeg.inputopen'
      ..lastError = 'Connection refused';
    final failure = recordFailureText(task);
    expect(failure.summary, contains('录制内核未能打开当前直播线路'));
    expect(failure.detail, 'Connection refused');
  });

  test('a failed join says in Chinese that the segments are kept, the diagnostic below (H01.5)', () {
    final task =
        RecordTask(
            taskId: 'bilibili_1',
            roomId: '1',
            platform: 'bilibili',
            title: 't',
            nick: '主播甲',
            avatar: '',
            cover: '',
            createTime: DateTime(2026),
          )
          ..lastErrorStage = 'merge'
          ..lastError = 'Joining the recording failed';
    final failure = recordFailureText(task);
    expect(failure.summary, '最近失败（文件合并）：分段没能合成 MP4，原始分段保留在录制文件夹里');
    expect(failure.detail, 'Joining the recording failed');
  });

  test('a limited quality is said like the player says it', () {
    final task = RecordTask(
      taskId: 'bilibili_1',
      roomId: '1',
      platform: 'bilibili',
      title: 't',
      nick: '主播甲',
      avatar: '',
      cover: '',
      createTime: DateTime(2026),
    );
    expect(recordNoticeText(RecordNotice(task, RecordNoticeKind.qualityLimited, quality: '超清')), '平台实际返回 超清，已按真实画质录制');
    expect(recordNoticeText(RecordNotice(task, RecordNoticeKind.qualityLimited)), isNull);
  });

  test(
    "Android's recording service: one start for many tasks, refused after Android stopped it until a user start",
    () async {
      const channel = MethodChannel('pure_live/recorder');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add((call.arguments as Map)['active']);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final interrupted = <String>[];
      final first = Object();
      final second = Object();
      late final AndroidRecordKeepAlive keepAlive;
      keepAlive = AndroidRecordKeepAlive(
        title: () => 'title',
        text: () => 'text',
        onInterrupted: (reason) async {
          interrupted.add(reason);
          await keepAlive.release(first);
        },
      );

      await keepAlive.acquire(first);
      await keepAlive.acquire(second);
      await keepAlive.release(second);
      expect(calls, [true]);

      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('interrupted', {'reason': 'timeout'})),
        (_) {},
      );
      expect(interrupted, ['timeout']);
      expect(calls, [true, false], reason: 'the stop still reaches Android so the locks are released');
      await expectLater(
        keepAlive.acquire(Object()),
        throwsA(isA<RecordKeepAliveException>().having((error) => error.reason, 'reason', 'timeout')),
      );

      keepAlive.allowUserRetry();
      await keepAlive.acquire(first);
      expect(calls, [true, false, true]);
    },
  );

  test('AndroidRecordKeepAlive handles MissingPluginException cleanly on release', () async {
    const channel = MethodChannel('pure_live/recorder');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var active = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final wanted = (call.arguments as Map)['active'] == true;
      if (!wanted) throw MissingPluginException('detached');
      active = true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final keepAlive = AndroidRecordKeepAlive(title: () => 't', text: () => 'b', onInterrupted: (_) async {});
    final owner = Object();
    await keepAlive.acquire(owner);
    expect(active, isTrue);
    await expectLater(keepAlive.release(owner), completes);
  });

  group('FfmpegKitRunner lifecycle (#340)', () {
    test('delivers logs and statistics asynchronously and disposes only after executeAsync settles', () async {
      final created = <_FakeKitSession>[];
      final runner = FfmpegKitRunner(
        initialize: () async {},
        createSession: (_) {
          final session = _FakeKitSession();
          created.add(session);
          return session;
        },
      );
      final execution = await runner.start(const ['-i', 'in.flv', 'out.ts']);
      final session = created.single;

      var syncLogSeen = false;
      var syncStatsSeen = false;
      final logs = <String>[];
      final stats = <FfmpegStatistics>[];
      final logSub = execution.logs.listen((line) {
        syncLogSeen = true;
        logs.add(line);
      });
      final statSub = execution.statistics.listen((value) {
        syncStatsSeen = true;
        stats.add(value);
      });
      addTearDown(() async {
        await logSub.cancel();
        await statSub.cancel();
      });

      session
        ..emitLog('frame=10')
        ..emitStats(const FfmpegStatistics(time: 1000, size: 512));
      expect(syncLogSeen, isFalse, reason: 'native log callbacks must not re-enter synchronously');
      expect(syncStatsSeen, isFalse, reason: 'native statistics callbacks must not re-enter synchronously');

      var exited = false;
      final exitFuture = execution.exitCode.then((code) {
        exited = true;
        return code;
      });

      // Native completion fires before executeAsync settles queue/leases.
      session.emitComplete(0);
      await Future<void>.microtask(() {});
      expect(exited, isFalse, reason: 'exitCode must wait for executeAsync settlement');
      expect(session.isDisposed, isFalse);

      session.executeCompleter.complete(0);
      expect(await exitFuture, 0);
      expect(logs, ['frame=10']);
      expect(stats, hasLength(1));
      expect(stats.single.size, 512);
      expect(session.isDisposed, isTrue);
      expect(session.disposeCalls, 1);

      // Post-dispose stray callbacks and cancel must remain harmless no-ops.
      session
        ..emitLog('late-log')
        ..emitStats(const FfmpegStatistics(time: 2000))
        ..emitComplete(1);
      execution.cancel();
      expect(session.cancelCalls, 0);
      expect(session.disposeCalls, 1);
    });

    test('serializes follow-up remux start behind cancelled capture session teardown', () async {
      final created = <_FakeKitSession>[];
      final events = <String>[];
      final runner = FfmpegKitRunner(
        initialize: () async {},
        createSession: (args) {
          final kind = args.contains('concat') ? 'merge' : 'capture';
          events.add('create:$kind');
          final session = _FakeKitSession();
          created.add(session);
          return session;
        },
      );

      final capture = await runner.start(const ['-i', 'in.flv', 'seg.ts']);
      final captureSession = created.single;
      capture
        ..cancel()
        ..cancel();
      expect(captureSession.cancelCalls, 1, reason: 'double cancel must not hit native cancel twice');

      // Launch merge immediately while captureSession is still cancelling.
      final mergeFuture = runner.start(const ['-f', 'concat', '-i', 'list', 'out.mp4']);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(created, hasLength(1), reason: 'remux session must wait until cancelled capture settles and disposes');

      captureSession
        ..emitComplete(255)
        ..executeCompleter.complete(255);
      final merge = await mergeFuture;
      expect(captureSession.isDisposed, isTrue);
      expect(await capture.exitCode, 255);
      expect(created, hasLength(2));
      expect(events, ['create:capture', 'create:merge']);

      final mergeSession = created[1]
        ..emitComplete(0)
        ..executeCompleter.complete(0);
      expect(await merge.exitCode, 0);
      expect(mergeSession.isDisposed, isTrue);
    });

    test('handles SessionCancelledException cleanly and disposes native handle', () async {
      final created = <_FakeKitSession>[];
      final runner = FfmpegKitRunner(
        initialize: () async {},
        createSession: (_) {
          final session = _FakeKitSession();
          created.add(session);
          return session;
        },
      );
      final execution = await runner.start(const ['-i', 'in.flv', 'out.ts']);
      final session = created.single;
      execution.cancel();
      session.executeCompleter.completeError(kit.SessionCancelledException('cancelled before start'));
      expect(await execution.exitCode, kit.ReturnCode.cancel.value);
      expect(session.isDisposed, isTrue);
      expect(session.disposeCalls, 1);
    });
  });
}
