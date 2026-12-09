import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:ffmpeg_kit_extended_flutter/ffmpeg_kit_extended_flutter.dart' as kit;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_net/live_net.dart';
import 'package:live_record/live_record.dart';
import 'package:live_store/live_store.dart';
import 'package:path/path.dart' as p;
import 'package:pure_live/app/recording.dart';
import 'package:pure_live/app/recording_notice.dart';

/// Whether this build carries the FFmpeg bundle (`ffmpeg_kit_extended_config`
/// in the workspace pubspec: Android, Windows, Linux, iOS and macOS).
bool get platformHasFfmpeg => hasBundledFfmpeg(Platform.operatingSystem);

/// Whether [operatingSystem] has a native bundle in the build configuration.
bool hasBundledFfmpeg(String operatingSystem) =>
    const {'android', 'windows', 'linux', 'ios', 'macos'}.contains(operatingSystem);

/// Minimal FFmpegKit session surface used by [FfmpegKitRunner], allowing
/// deterministic lifecycle and concurrency tests without native libraries.
@visibleForTesting
abstract interface class FfmpegKitSessionAdapter {
  /// Whether this session's native handle has already been released.
  bool get isDisposed;

  /// Registers the per-session log callback.
  void setLogCallback(void Function(String message) callback);

  /// Registers the per-session statistics callback.
  void setStatisticsCallback(void Function(FfmpegStatistics statistics) callback);

  /// Registers the per-session completion callback.
  void setCompleteCallback(void Function(int returnCode) callback);

  /// Executes the session asynchronously and resolves once FFmpegKit settles it.
  Future<int> executeAsync();

  /// Requests native cancellation of the session.
  void cancel();

  /// Releases the native session handle.
  void dispose();
}

final class _NativeKitSessionAdapter implements FfmpegKitSessionAdapter {
  new(this._session);

  final kit.FFmpegSession _session;

  @override
  bool get isDisposed => _session.isDisposed;

  @override
  void setLogCallback(void Function(String message) callback) {
    _session.setLogCallback((entry) => callback(entry.message));
  }

  @override
  void setStatisticsCallback(void Function(FfmpegStatistics statistics) callback) {
    _session.setStatisticsCallback(
      (stats) => callback(
        FfmpegStatistics(
          time: stats.time,
          size: stats.size,
          bitrate: stats.bitrate,
          speed: stats.speed,
          videoFps: stats.videoFps,
          videoFrame: stats.videoFrameNumber,
        ),
      ),
    );
  }

  @override
  void setCompleteCallback(void Function(int returnCode) callback) {
    _session.setCompleteCallback((completed) {
      if (completed.isDisposed) return;
      try {
        callback(completed.getReturnCode());
      } on Object catch (error, stack) {
        developer.log('FFmpeg return code read failed', name: 'FfmpegKitRunner', error: error, stackTrace: stack);
      }
    });
  }

  @override
  Future<int> executeAsync() async {
    final completed = await _session.executeAsync();
    if (completed.isDisposed) return -1;
    try {
      return completed.getReturnCode();
    } on Object {
      return -1;
    }
  }

  @override
  void cancel() {
    if (!_session.isDisposed) _session.cancel();
  }

  @override
  void dispose() {
    if (!_session.isDisposed) _session.dispose();
  }
}

/// FFmpeg through FFmpegKit (3.x `FFmpegService` and `VideoProcessorService`
/// used `ffmpeg_kit_extended_flutter` 0.6.2 the same way): a session from the
/// argument list, async log/statistics delivery, serialized teardown before a
/// follow-up session starts, and deterministic native handle disposal.
final class FfmpegKitRunner implements FfmpegRunner {
  /// Creates the runner using the bundled FFmpegKit backend by default.
  new({
    @visibleForTesting Future<void> Function()? initialize,
    @visibleForTesting FfmpegKitSessionAdapter Function(List<String> arguments)? createSession,
    @visibleForTesting Duration? teardownTimeout,
  }) : _initializeNative = initialize ?? kit.FFmpegKitExtended.initialize,
       _createSession = createSession ?? _nativeSession,
       _teardownTimeout = teardownTimeout ?? const Duration(seconds: 10);

  static FfmpegKitSessionAdapter _nativeSession(List<String> arguments) =>
      _NativeKitSessionAdapter(kit.FFmpegKit.createSessionFromArguments(arguments));

  final Future<void> Function() _initializeNative;
  final FfmpegKitSessionAdapter Function(List<String> arguments) _createSession;
  final Duration _teardownTimeout;
  final Set<Future<void>> _pendingTeardowns = {};
  Future<void>? _initialized;

  Future<void> _initialize() => _initialized ??= _initializeNative().catchError((Object error, StackTrace stack) {
    _initialized = null;
    Error.throwWithStackTrace(error, stack);
  });

  void _trackTeardown(Future<void> settled) {
    if (!_pendingTeardowns.add(settled)) return;
    unawaited(
      settled.whenComplete(() {
        _pendingTeardowns.remove(settled);
      }),
    );
  }

  Future<void> _awaitPendingTeardowns() async {
    while (_pendingTeardowns.isNotEmpty) {
      final pending = _pendingTeardowns.toList();
      await Future.wait<void>(pending).timeout(_teardownTimeout, onTimeout: () => const []);
      if (pending.every(_pendingTeardowns.contains)) break;
    }
  }

  @override
  Future<FfmpegExecution> start(List<String> arguments) async {
    await _initialize();
    await _awaitPendingTeardowns();
    final session = _createSession(arguments);
    final execution = _KitExecution(session, _trackTeardown);
    session
      ..setLogCallback(execution.addLog)
      ..setStatisticsCallback(execution.addStatistic)
      ..setCompleteCallback(execution.recordReturnCode);
    unawaited(_drive(execution, session));
    return execution;
  }

  Future<void> _drive(_KitExecution execution, FfmpegKitSessionAdapter session) async {
    int code;
    try {
      final settledCode = await session.executeAsync();
      code = execution.recordedReturnCode ?? settledCode;
    } on kit.SessionCancelledException {
      code = kit.ReturnCode.cancel.value;
    } on Object catch (error, stack) {
      developer.log('FFmpeg failed before completion', name: 'FfmpegKitRunner', error: error, stackTrace: stack);
      execution.addLog('FFmpeg execution failed: $error');
      code = -1;
    }
    await execution.finish(code);
  }
}

final class _KitExecution implements FfmpegExecution {
  new(this._session, this._onTeardownStarted);

  final void Function(Future<void> settled) _onTeardownStarted;
  // Async broadcast streams prevent native FFmpegKit callbacks from
  // re-entering Dart recorder/UI state synchronously mid-cancel.
  final _logs = StreamController<String>.broadcast();
  final _statistics = StreamController<FfmpegStatistics>.broadcast();
  final _exit = Completer<int>();
  final _settled = Completer<void>();
  FfmpegKitSessionAdapter? _session;
  int? _recordedReturnCode;
  bool _cancelled = false;
  bool _finishing = false;

  int? get recordedReturnCode => _recordedReturnCode;

  void addLog(String line) {
    if (_finishing || _logs.isClosed) return;
    _logs.add(line);
  }

  void addStatistic(FfmpegStatistics value) {
    if (_finishing || _statistics.isClosed) return;
    _statistics.add(value);
  }

  void recordReturnCode(int code) {
    _recordedReturnCode ??= code;
    _onTeardownStarted(_settled.future);
  }

  Future<void> finish(int code) async {
    if (_finishing) return;
    _finishing = true;
    _onTeardownStarted(_settled.future);
    try {
      if (!_logs.isClosed) await _logs.close();
      if (!_statistics.isClosed) await _statistics.close();
      // Let queued native listener callbacks and async stream deliveries drain
      // before disposing the native session handle and completing exitCode.
      await Future<void>.delayed(Duration.zero);
    } finally {
      final current = _session;
      _session = null;
      if (current != null && !current.isDisposed) {
        try {
          current.dispose();
        } on Object catch (error, stack) {
          developer.log('FFmpeg session dispose failed', name: 'FfmpegKitRunner', error: error, stackTrace: stack);
        }
      }
      if (!_exit.isCompleted) _exit.complete(code);
      if (!_settled.isCompleted) _settled.complete();
    }
  }

  @override
  Stream<String> get logs => _logs.stream;

  @override
  Stream<FfmpegStatistics> get statistics => _statistics.stream;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  void cancel() {
    if (_cancelled || _finishing || _exit.isCompleted) return;
    _cancelled = true;
    _onTeardownStarted(_settled.future);
    final current = _session;
    if (current == null || current.isDisposed) return;
    try {
      current.cancel();
    } on Object catch (error) {
      addLog('FFmpeg cancel failed: $error');
    }
  }
}

/// The CA bundle FFmpeg's OpenSSL needs on Android and Linux (3.x
/// `FFmpegTlsTrustStore`): the app's copy of Mozilla's bundle, written next
/// to the data. Windows uses Schannel and needs none.
final class RecordCaBundle {
  /// Creates the bundle written into [directory].
  new(this.directory);

  /// The asset (3.x's, 2026-08-13).
  static const asset = 'assets/certificates/mozilla-ca-bundle.pem';

  /// Where the file goes.
  final Directory directory;

  String? _path;

  /// The file's path once [prepare] finished, else null.
  String? get path => _path;

  /// Writes the bundle when it is missing or differs (Android and Linux).
  Future<void> prepare(AssetBundle bundle) async {
    if (!Platform.isAndroid && !Platform.isLinux) return;
    try {
      final data = await bundle.load(asset);
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      final target = File(p.join(directory.path, 'mozilla-ca-bundle.pem'));
      if (!target.existsSync() || !_same(await target.readAsBytes(), bytes)) {
        await directory.create(recursive: true);
        final temporary = File('${target.path}.tmp');
        await temporary.writeAsBytes(bytes, flush: true);
        await temporary.rename(target.path);
      }
      _path = target.path;
    } on Object catch (error, stack) {
      developer.log('CA bundle unavailable', name: 'RecordCaBundle', error: error, stackTrace: stack);
    }
  }

  static bool _same(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }
}

const MethodChannel _recorderChannel = MethodChannel('pure_live/recorder');

/// Android's foreground service of recordings (3.x
/// `RecorderBackgroundService` over `RecorderForegroundService.kt`): the
/// first holder starts it, the last release stops it. When Android stops it
/// (the Android 15 data-sync time limit, or the service dies) the
/// recorder's tasks stop with the reason, and later starts are refused until
/// the user starts a task again ([allowUserRetry]).
///
/// The notification (docs/A-界面设计/A14-系统界面/A14.1-系统界面 c3–c5): [title] and [text], and
/// from [extra] the clock's start (`since`), the button words and the
/// channel names; [refresh] sends changed words while it shows, [alert]
/// posts a "录制已停止" reminder, and the notification's "停止录制" arrives
/// at [onStopAll].
final class AndroidRecordKeepAlive implements RecordingKeepAlive {
  /// Creates the keep-alive; [title] and [text] give the notification's
  /// words, [onInterrupted] receives Android's reason (`timeout`,
  /// `service_stopped`), [onStart] is told when the first holder starts the
  /// service (F.0a: the notification permission, U.14 c14).
  new({
    required this.title,
    required this.text,
    required this.onInterrupted,
    this.extra,
    this.onStart,
    this.onStopAll,
    this._channel = _recorderChannel,
    this._now = DateTime.now,
  }) {
    _channel.setMethodCallHandler(_native);
  }

  /// Notification title.
  final String Function() title;

  /// Notification text.
  final String Function() text;

  /// More of the notification: `since` (milliseconds since the epoch),
  /// `task` (the one active task's id, where a tap opens the recording
  /// centre; H05.2), `progress` (0–100 while one room joins, drawn as a
  /// bar; H05.3), the button words and the channel names (U.14 c3–c5).
  final Map<String, Object?> Function()? extra;

  /// Called when Android ended the service.
  final Future<void> Function(String reason) onInterrupted;

  /// Called, without waiting, when the first holder starts the service.
  final void Function()? onStart;

  /// The notification's "停止录制 / 全部停止".
  final Future<void> Function()? onStopAll;

  /// The shortest time between two updates of the join progress (H05.3):
  /// Android drops updates of one notification that come faster.
  static const progressGap = Duration(seconds: 1);

  final MethodChannel _channel;
  final DateTime Function() _now;
  final _owners = <Object>{};
  bool? _applied;
  String? _interruption;
  Future<void>? _applying;
  Map<String, Object?>? _shown;
  DateTime? _shownAt;
  Timer? _later;

  @override
  void allowUserRetry() => _interruption = null;

  Map<String, Object?> _words() => {'title': title(), 'text': text(), ...?extra?.call()};

  /// Posts the notification again with the same words: the notification
  /// permission was just given, and Android showed nothing before.
  Future<void> repost() {
    _shown = null;
    return _refresh(due: true);
  }

  /// Sends the notification's words again when they changed (the
  /// recordings changed); nothing while the service is off. A join's
  /// progress goes at most once per [progressGap], the latest when the gap
  /// is over; 100% and anything else at once (H05.3).
  Future<void> refresh() => _refresh();

  /// [refresh]; [due]: the wait for the progress is over.
  Future<void> _refresh({bool due = false}) async {
    if (_applied != true || _applying != null) return;
    final words = _words();
    if (_same(words, _shown)) return;
    final wait = due ? Duration.zero : _progressWait(words);
    if (wait > Duration.zero) {
      _later ??= Timer(wait, () {
        _later = null;
        unawaited(_refresh(due: true));
      });
      return;
    }
    _later?.cancel();
    _later = null;
    _shown = words;
    _shownAt = _now();
    try {
      await _channel.invokeMethod<void>('update', words);
    } on PlatformException catch (error) {
      developer.log('Recording notification update failed: ${error.message}', name: 'RecordKeepAlive');
    } on MissingPluginException {
      // A build without the native side.
    }
  }

  /// Posts the "录制已停止" reminder [id] (U.14 c5).
  Future<void> alert(String id, String title, String text) async {
    try {
      await _channel.invokeMethod<void>('alert', {...?extra?.call(), 'id': id, 'title': title, 'text': text});
    } on PlatformException catch (error) {
      developer.log('Recording reminder failed: ${error.message}', name: 'RecordKeepAlive');
    } on MissingPluginException {
      // A build without the native side.
    }
  }

  /// How long [words] must wait: only a join's progress moving on, while
  /// the last update is younger than [progressGap].
  Duration _progressWait(Map<String, Object?> words) {
    final shown = _shown;
    final shownAt = _shownAt;
    final progress = words['progress'];
    if (shown == null || shownAt == null || progress is! int || progress >= 100) return Duration.zero;
    if (shown['progress'] is! int || shown['title'] != words['title'] || shown['task'] != words['task']) {
      return Duration.zero;
    }
    final left = progressGap - _now().difference(shownAt);
    return left > Duration.zero ? left : Duration.zero;
  }

  static bool _same(Map<String, Object?> a, Map<String, Object?>? b) =>
      b != null && a.length == b.length && a.entries.every((entry) => b[entry.key] == entry.value);

  @override
  Future<void> acquire(Object owner) async {
    final interruption = _interruption;
    if (interruption != null) throw RecordKeepAliveException(interruption);
    if (_owners.isEmpty) onStart?.call();
    _owners.add(owner);
    try {
      await _apply();
      if (_applied != true) throw RecordKeepAliveException(_interruption ?? 'start_failed');
    } on Object {
      _owners.remove(owner);
      if (_owners.isEmpty) unawaited(_apply().catchError((Object _) {}));
      rethrow;
    }
  }

  @override
  Future<void> release(Object owner) async {
    if (!_owners.remove(owner)) return;
    await _apply();
  }

  Future<void> _apply() async {
    while (true) {
      final inFlight = _applying;
      if (inFlight != null) {
        await inFlight;
        continue;
      }
      final wanted = _owners.isNotEmpty && _interruption == null;
      if (_applied == wanted) return;
      final change = _set(wanted);
      _applying = change;
      try {
        await change;
      } finally {
        if (identical(_applying, change)) _applying = null;
      }
      if (wanted && _applied != true) return;
    }
  }

  Future<void> _set(bool active) async {
    try {
      final words = active ? _words() : null;
      _later?.cancel();
      _later = null;
      await _channel.invokeMethod<void>('setActive', {'active': active, ...?words});
      _shown = words;
      _shownAt = _now();
      _applied = active;
    } on PlatformException catch (error) {
      _applied = null;
      if (active) _interruption = 'start_failed';
      developer.log('Recording service ${active ? 'start' : 'stop'} failed: ${error.message}', name: 'RecordKeepAlive');
      if (!active) _applied = false;
    } on MissingPluginException {
      if (active) {
        _applied = null;
        _interruption = 'start_failed';
      } else {
        _applied = false;
      }
    }
  }

  Future<void> _native(MethodCall call) async {
    if (call.method == 'stopAll') {
      await onStopAll?.call();
      return;
    }
    if (call.method != 'interrupted') return;
    final arguments = call.arguments;
    final reason = arguments is Map ? '${arguments['reason'] ?? 'service_stopped'}' : 'service_stopped';
    if (_interruption != null) return;
    _interruption = reason;
    // The service is gone; the next stop must still reach Android so the
    // locks are released.
    _applied = null;
    await onInterrupted(reason);
    await _apply();
  }
}

/// Storage access for recordings (3.x `requestStoragePermission`): the
/// managed directory is writable, else Android asks for all-files access
/// (API 30+) or the storage permission, but only for a user action, and
/// after [explain] said why (U.14 c14; false: nothing opens).
Future<bool> androidStorageAccess(
  RecordStorage storage, {
  required bool interactive,
  Future<bool> Function()? explain,
}) async {
  if (!Platform.isAndroid) return true;
  if (await storage.canWrite()) return true;
  if (!interactive) return false;
  if (explain != null && !await explain()) return false;
  try {
    await _recorderChannel.invokeMethod<bool>('requestStorage');
  } on PlatformException catch (error) {
    developer.log('Storage permission request failed: ${error.message}', name: 'RecordStorage');
  } on MissingPluginException {
    return false;
  }
  return await storage.canWrite();
}

/// Recording with this platform's parts: FFmpegKit where the bundle exists,
/// Android's foreground service and storage access, the CA bundle on
/// Android and Linux (written in the background; FFmpeg gets it once
/// ready). [words] gives the notification's fixed words; its content
/// follows the recordings ([RecordingNotices], U.14 c3–c5).
/// [onServiceStart] is told when Android's service starts for the first
/// recording, with what posts its notification again (after the permission
/// question), [explainStorage] before the all-files page opens (U.14 c14).
AppRecording platformAppRecording({
  required LiveStore store,
  required SiteRegistry sites,
  required ProxyPolicy proxy,
  required Directory dataRoot,
  required String Function(String key) words,
  DanmakuRegistry? danmaku,
  String tasksKey = recorderTasksKey,
  void Function(Future<void> Function() repost)? onServiceStart,
  Future<bool> Function()? explainStorage,
}) {
  final caBundle = RecordCaBundle(Directory(p.join(dataRoot.path, 'certificates')));
  unawaited(caBundle.prepare(rootBundle));
  late final AppRecording recording;
  RecordingNotices? notices;
  RecordNotificationContent content() => recordNotificationContent(recording.recorder?.tasks ?? const []);
  late final AndroidRecordKeepAlive? keepAlive;
  keepAlive = Platform.isAndroid
      ? AndroidRecordKeepAlive(
          title: () => content().title,
          text: () => content().text,
          extra: () {
            final now = content();
            return {
              'since': now.since?.millisecondsSinceEpoch,
              'task': now.task,
              'progress': now.progress,
              'stop': now.stop,
              'center': words('record_center'),
              'open': words('record_notify_open_center'),
              'channel': words('record_channel_name'),
              'channelDescription': words('record_channel_desc'),
              'alertChannel': words('record_alert_channel_name'),
              'alertChannelDescription': words('record_alert_channel_desc'),
            };
          },
          onInterrupted: (reason) async => await recording.recorder?.keepAliveInterrupted(reason),
          onStart: onServiceStart == null ? null : () => onServiceStart(() => keepAlive!.repost()),
          onStopAll: () async => await notices?.stopAll(),
        )
      : null;
  recording = buildAppRecording(
    store: store,
    sites: sites,
    proxy: proxy,
    dataRoot: dataRoot,
    ffmpeg: platformHasFfmpeg ? FfmpegKitRunner() : null,
    danmaku: danmaku,
    keepAlive: keepAlive,
    storageAccess: (storage, {required interactive}) =>
        androidStorageAccess(storage, interactive: interactive, explain: explainStorage),
    caFile: () => caBundle.path,
    tasksKey: tasksKey,
  );
  final recorder = recording.recorder;
  if (keepAlive != null && recorder != null) {
    notices = RecordingNotices.of(recorder, refresh: keepAlive.refresh, alert: keepAlive.alert)..start();
  }
  return recording;
}
