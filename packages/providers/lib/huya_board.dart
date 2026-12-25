part of 'astra_providers.dart';

/// The public message board and websocket carry the same panel. Channel IDs
/// belong to the resolved room and must not be inferred from its display ID.
final class _HuyaBoard {
  _HuyaBoard(this.transport, this.channel) {
    notices = StreamController<ChatEvent>(
      onListen: () => _queue(initial: true),
      onCancel: () {
        _closed = true;
        _timer?.cancel();
      },
    );
  }

  final PublicBinaryPoster transport;
  final int channel;
  late final StreamController<ChatEvent> notices;
  static const _client = 'HYSDK(Windows,30000002)_APP(pc_exe&7100004&official)_SDK(trans&2.40.0.6448)';
  static const _delays = [0, 600, 1800, 4000];
  Timer? _timer;
  bool _closed = false, _running = false, _dirty = false;
  final _reported = <String>{};
  final _anonymous = <ChatEvent>[];

  static Iterable<ChatEvent> cards(List<Object?> entries, DateTime now) sync* {
    for (final card in entries.whereType<Map<int, Object>>().take(512)) {
      final person = card[0], text = card[1], seconds = card[5] ?? card[4];
      if (text is! String || text.trim().isEmpty ||
          seconds is! int || seconds <= 0 || seconds > 604800) continue;
      final cost = card[2], paid = card[12];
      final cents = cost is int && cost > 0 ? cost * 100 : paid is int && paid > 0 ? paid : 0;
      final key = card[9];
      final name = person is Map ? person[1]?.toString().trim() ?? '' : '';
      final sender = person is Map && person[0] is int && person[0] != 0
          ? person[0].toString() : '';
      final body = text.trim();
      final end = now.add(Duration(seconds: seconds));
      final total = card[4];
      final duration = total is int && total >= seconds && total <= 604800 ? total : seconds;
      yield ChatEvent(ChatKind.highlight, body, paidMinor: cents,
          amount: cents ~/ 100, author: name, senderId: sender,
          id: key is int && key > 0 ? 'huya:$key' : '',
          expiresAt: end, estimatedStart: end.subtract(Duration(seconds: duration)));
    }
  }

  static Uint8List _request(int channel) => _HuyaRpc.request('wupui', 'getHeadLineMessageBoard', [
    ..._HuyaRpc.number(0, channel), ..._HuyaRpc.text(1, ''),
    ..._HuyaRpc.identity(2, _client), ..._HuyaRpc.number(3, 0), ..._HuyaRpc.number(4, 10),
  ]);

  static Iterable<ChatEvent> _decode(Uint8List bytes) {
    final panel = _HuyaRpc.response(bytes)?[1];
    final entries = panel is Map ? panel[1] : null;
    return entries is List && entries is! Uint8List ? cards(entries,DateTime.now()) : const [];
  }

  void acceptPush(List<ChatEvent> events, bool changed) {
    for (final e in events) {
      if (e.kind == ChatKind.highlight) _remember(e);
    }
    if (changed) _queue(initial: false);
  }

  bool _remember(ChatEvent event) {
    if (event.id.isEmpty) {
      if (_anonymous.any(event.sameHighlight)) return false;
      _anonymous.add(event);
      if (_anonymous.length > 64) _anonymous.removeAt(0);
      return true;
    }
    if (!_reported.add(event.id)) return false;
    if (_reported.length > 512) _reported.remove(_reported.first);
    return true;
  }

  void _queue({required bool initial}) {
    if (_closed) return;
    if (_running) {
      _dirty = true;
      return;
    }
    _running = true;
    _timer = Timer(Duration.zero, () => unawaited(_fetch(0,initial)));
  }

  Future<void> _fetch(int step, bool initial) async {
    if (_closed) return;
    var added = false;
    try {
      final bytes = await transport.postBinary(Uri.https('wup.huya.com','/'),
        _request(channel), headers: const {
          'Content-Type':'application/x-wup', 'Origin':'https://www.huya.com',
          'Referer':'https://www.huya.com/', 'User-Agent':_client,
        }, maxBytes: 512*1024, timeout: const Duration(seconds:3));
      if (_closed) return;
      for (final event in _decode(bytes)) {
        if (_remember(event)) {
          notices.add(initial?event.asHistory():event);
          added = true;
        }
      }
    } catch (_) {
      // An unavailable board must never take the live socket down.
    }
    if (_closed) return;
    if (!initial && !added && step + 1 < _delays.length) {
      _timer = Timer(Duration(milliseconds: _delays[step+1]),
          () => unawaited(_fetch(step+1,false)));
      return;
    }
    _running = false;
    if (_dirty) {
      _dirty = false;
      _queue(initial:false);
    }
  }
}
