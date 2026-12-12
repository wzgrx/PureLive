import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';
import 'chat_filter.dart';

enum ChatStatus { idle, starting, active, reconnecting, unavailable }

/// Owns a room's chat independently of its rotating media URLs.
class ChatSession {
  ChatSession(this.refresh, this.show, {this.capacity = 300, this.flyGifts, this.filter, this.showEvent}) {
    if (capacity < 1) throw ArgumentError.value(capacity);
  }
  final void Function() refresh;
  final void Function(String) show;
  final int capacity;
  final ChatFilter? filter;
  final void Function(ChatEvent)? showEvent;
  void _fly(ChatEvent event) {
    final rich = showEvent;
    if (rich == null) { show(event.text); } else { rich(event); }
  }
  final bool Function()? flyGifts;
  final _seen = <(ChatKind,String)>{};
  final _combos = <String,int>{};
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
    _seen.clear();
    _combos.clear();
    filter?.counts.clear();
    messages.removeWhere((e) => e.kind != ChatKind.local);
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
              if (e.id.isNotEmpty && (e.kind == ChatKind.gift || e.kind == ChatKind.text)) {
                if (!_seen.add((e.kind,e.id))) return;
                if (_seen.length > capacity * 4) _seen.remove(_seen.first);
              }
              if (filter?.accepts(e) == false) {
                _attempts = 0;
                _drain ??= Timer(const Duration(milliseconds: 125),_flush);
                return;
              }
              final gift = e.gift;
              if (gift != null && gift.combo.isNotEmpty) {
                final key = gift.combo;
                if ((_combos[key] ?? 0) >= gift.count) return;
                _combos.remove(key);
                _combos[key] = gift.count;
                if (_combos.length > capacity) _combos.remove(_combos.keys.first);
                _buffer.removeWhere((old) => old.gift?.combo == key);
              }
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
    final visible = <ChatEvent>[];
    while (_buffer.isNotEmpty) {
      final e = _buffer.removeFirst();
      _retain(e);
      if (e.kind == ChatKind.gift && flyGifts?.call() != true) continue;
      if (e.kind != ChatKind.system && e.text.length <= 300) visible.add(e);
    }
    for (final message in visible.skip(visible.length > 6 ? visible.length - 6 : 0)) {
      _fly(message);
    }
    refresh();
  }

  void _retain(ChatEvent e) {
    final combo = e.gift?.combo;
    if (combo != null && combo.isNotEmpty) messages.removeWhere((old) => old.gift?.combo == combo);
    while (messages.length >= capacity) {
      messages.removeFirst();
    }
    messages.add(e);
  }

  void reapply() {
    if (_closed || filter == null) return;
    messages.removeWhere((event) => !filter!.existing(event));
    _buffer.removeWhere((event) => !filter!.existing(event));
    refresh();
  }

  void addPrivate(ChatEvent event,{bool overlay = true}) {
    if (_closed || event.kind != ChatKind.local) return;
    if (event.id.isNotEmpty) messages.removeWhere((e) => e.kind == ChatKind.local && e.id == event.id);
    _retain(event);
    if (overlay) _fly(event);
    refresh();
  }

  void local(String text) {
    if (_closed || text.trim().isEmpty) return;
    final event = ChatEvent(ChatKind.local,text,author:'我 · 本地');
    _retain(event);
    _fly(event);
    refresh();
  }

  void suspend() {
    if (_closed) return;
    _generation++;
    _drain?.cancel();
    _drain = null;
    _retry?.cancel();
    _listen?.cancel();
    _listen = null;
    _buffer.clear();
    _service = null;
    _room = null;
    state = ChatStatus.idle;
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
