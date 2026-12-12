import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';

export 'src/lanes.dart';
export 'src/conversation.dart';

final class Catalog {
  Catalog(Iterable<Source> providers) {
    for (final source in providers) {
      if (_sources.containsKey(source.id))
        throw ArgumentError('来源重复 ' + source.id);
      _sources[source.id] = source;
    }
  }
  final _sources = <String, Source>{};
  Iterable<Source> get all => _sources.values;
  Source lookup(String id, Capability capability) {
    final s = _sources[id];
    if (s == null || !s.capabilities.contains(capability)) {
      throw const Failure(Problem.unsupported, '此来源暂不支持该操作，已保留原有记录');
    }
    return s;
  }

  Room? identify(String input) {
    for (final source in all) {
      final match = source.recognize(input.trim());
      if (match != null) return match;
    }
    return null;
  }
}

enum Stage { idle, resolving, buffering, playing, paused, failed, closing }

typedef Changed = void Function();

/// UI lifetime and transport lifetime are independent. Every event belongs to an
/// attempt. A late lookup, timeout or callback cannot act on its successor.
final class WatchSession {
  WatchSession(
    this.catalog,
    this.store,
    this.create,
    this.changed, {
    DateTime Function()? clock,
    this.firstFrameTimeout = const Duration(seconds: 22),
  }) : clock = clock ?? DateTime.now;
  final Catalog catalog;
  final Library store;
  final Decoder Function() create;
  final Changed changed;
  final DateTime Function() clock;
  final Duration firstFrameTimeout;
  int _epoch = 0;
  int _visit = 0;
  int? _recorded;
  Future<void> _closing = Future.value();
  Decoder? _active;
  Decoder? get active => _active;
  StreamSubscription<Failure>? _errors;
  Stage _stage = Stage.idle;
  Stage get stage => _stage;
  Room? room;
  StreamInfo? info;
  int selected = 0;
  Failure? problem;
  bool _disposed = false;
  void _set(Stage next) {
    _stage = next;
    if (!_disposed) changed();
  }

  bool _owns(int token) => !_disposed && _epoch == token;
  Future<void> _release() {
    final sub = _errors, old = _active;
    _errors = null;
    _active = null;
    if (old != null) {
      _closing = _closing
          .then((_) async {
            try {
              await sub?.cancel();
            } finally {
              await old.close();
            }
          })
          .catchError((Object error) {
            problem = const Failure(Problem.decoder, '播放器释放失败');
          });
    }
    return _closing;
  }

  void _fail(int token, Object error) {
    if (!_owns(token)) return;
    ++_epoch;
    problem = error is Failure
        ? error
        : const Failure(Problem.transport, '播放失败，请检查网络或切换线路');
    unawaited(_release());
    _set(Stage.failed);
  }

  Future<void> enter(Room target) {
    _visit++;
    room = target;
    return retry();
  }

  Future<void> retry() async {
    final target = room;
    if (target == null || _disposed) return;
    final token = ++_epoch;
    selected = 0;
    info = null;
    problem = null;
    final freed = _release();
    _set(Stage.resolving);
    try {
      final s = catalog.lookup(target.id.source, Capability.playback);
      final result = await s
          .resolve(target)
          .timeout(const Duration(seconds: 20));
      if (!_owns(token)) return;
      room = result.room;
      info = result;
      await freed;
      if (_owns(token)) await choose(0);
    } catch (e) {
      _fail(token, e);
    }
  }

  Future<void> choose(int index) async {
    final result = info;
    if (_disposed ||
        result == null ||
        index < 0 ||
        index >= result.lines.length)
      return;
    final token = ++_epoch;
    final visit = _visit;
    problem = null;
    selected = index;
    final freed = _release();
    _set(Stage.buffering);
    try {
      await freed;
      if (!_owns(token)) return;
      final device = _active = create();
      _errors = device.failures.listen((e) => _fail(token, e));
      changed();
      await device.open(result.lines[index]).timeout(firstFrameTimeout);
      if (!_owns(token)) return;
      await device.rendered.timeout(firstFrameTimeout);
      if (!_owns(token)) return;
      if (_recorded != visit) {
        try {
          store.watched(result.room, clock());
          _recorded = visit;
        } catch (_) {
          problem = const Failure(Problem.unavailable, '播放正常，观看记录未保存');
        }
      }
      _set(Stage.playing);
    } on TimeoutException {
      _fail(token, const Failure(Problem.decoder, '未收到视频首帧，请重试或换线'));
    } catch (e) {
      _fail(token, e);
    }
  }

  Future<void> toggle() async {
    if (!{Stage.playing, Stage.paused}.contains(stage)) return;
    final token = _epoch;
    final stop = stage == Stage.playing;
    try {
      await _active?.pause(stop);
      if (_owns(token)) _set(stop ? Stage.paused : Stage.playing);
    } catch (e) {
      _fail(token, e);
    }
  }

  Future<void> leave() async {
    final token = ++_epoch;
    room = null;
    info = null;
    problem = null;
    final freed = _release();
    _set(Stage.closing);
    await freed;
    if (_owns(token)) _set(Stage.idle);
  }

  Future<void> dispose() {
    _disposed = true;
    return leave();
  }
}
