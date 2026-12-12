import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';

enum ChatStatus { idle, starting, active, reconnecting, unavailable }

/// Owns a room's chat independently of its rotating media URLs.
class ChatSession {
  ChatSession(this.refresh, this.show, {this.capacity = 300}) {
    if (capacity < 1) throw ArgumentError.value(capacity);
  }
  final void Function() refresh;
  final void Function(String) show;
  final int capacity;
  final messages = ListQueue<ChatEvent>();
  final highlights = <String, ChatEvent>{};
  final _buffer = ListQueue<ChatEvent>();
  ChatStatus state = ChatStatus.idle;
  Timer? _drain, _retry;
  int _attempts = 0, _generation = 0;
  StreamSubscription<ChatEvent>? _listen;
  RoomId? _room;
  LiveChat? _service;
  bool _closed = false;
  String? reason;

  void attach(RoomId room, LiveChat service) {
    if (_closed || _room == room) return;
    _room = room;
    _service = service;
    _attempts = 0;
    _buffer.clear();
    messages.clear();
    highlights.clear();
    connect();
  }

  void connect() {
    if (_closed || _room == null) return;
    _retry?.cancel();
    final token = ++_generation;
    _listen?.cancel();
    state = ChatStatus.starting;
    reason = null;
    refresh();
    void ended(Object error) {
      if (_closed || token != _generation) return;
      ++_generation;
      _listen?.cancel();
      reason = error is Failure ? error.description : '连接已结束';
      if (error is Failure &&
              {Problem.login, Problem.throttled, Problem.unsupported, Problem.offline}.contains(error.kind) ||
          _attempts >= 4) {
        state = ChatStatus.unavailable;
      } else {
        state = ChatStatus.reconnecting;
        _retry = Timer(Duration(seconds: 2 << _attempts++), connect);
      }
      refresh();
    }

    try {
      _listen = _service!
          .listen(_room!)
          .listen(
            (e) {
              if (token != _generation || _closed) return;
              switch (e.kind) {
                case ChatKind.connected:
                  state = ChatStatus.active;
                  reason = null;
                  refresh();
                  return;
                case ChatKind.deletion:
                  if (e.id.isEmpty) return;
                  highlights.remove(e.id);
                  messages.removeWhere(
                    (v) => v.id == e.id,
                  );
                  _buffer.removeWhere(
                    (v) => v.id == e.id,
                  );
                  refresh();
                  return;
                case ChatKind.highlight:
                  if (e.id.isNotEmpty && highlights.containsKey(e.id)) return;
                  highlights[e.id.isEmpty
                          ? 'fallback-' + highlights.length.toString()
                          : e.id] =
                      e;
                  break;
                default:
                  break;
              }
              if (e.text.isEmpty) return;
              _attempts = 0;
              if (_buffer.length >= capacity) _buffer.removeFirst();
              _buffer.add(e);
              _drain ??= Timer(const Duration(milliseconds: 85), _flush);
            },
            onError: ended,
            onDone: () => ended(const Failure(Problem.transport, '弹幕连接已断开')),
          );
    } catch (e) {
      ended(e);
    }
  }

  void _flush() {
    _drain = null;
    if (_closed) return;
    final first = _buffer.length - 6;
    var n = 0;
    while (_buffer.isNotEmpty) {
      final e = _buffer.removeFirst();
      _retain(e);
      if (n++ >= first && e.text.length <= 300) show(e.text);
    }
    refresh();
  }

  void _retain(ChatEvent e) {
    while (messages.length >= capacity) {
      messages.removeFirst();
    }
    messages.add(e);
  }

  void local(String text) {
    if (_closed || text.trim().isEmpty) return;
    _retain(ChatEvent(ChatKind.local, text, author: '我 · 本地'));
    show(text);
    refresh();
  }

  void close() {
    _closed = true;
    _generation++;
    _drain?.cancel();
    _retry?.cancel();
    _listen?.cancel();
    messages.clear();
    highlights.clear();
    _buffer.clear();
  }
}
