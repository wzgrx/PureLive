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

  static Uint8List _request(int channel) {
    // TUP3: network-order length followed by one request struct in sBuffer.
    List<int> number(int tag, int n) {
      if (n == 0) return [tag << 4 | 12];
      if (n <= 127) return [tag << 4, n];
      if (n <= 32767) return [tag << 4 | 1, n >> 8, n & 255];
      return [tag << 4 | 3, ...(ByteData(8)..setInt64(0,n)).buffer.asUint8List()];
    }
    List<int> string(int tag, String text) {
      final bytes = utf8.encode(text);
      return [tag << 4 | 6, bytes.length, ...bytes];
    }
    List<int> blob(int tag, List<int> bytes) =>
        [tag << 4 | 13, 0, ...number(0,bytes.length), ...bytes];
    final arg = <int>[
      10, ...number(0,channel), ...string(1,''),
      0x2a, ...number(0,0), ...string(1,''), ...string(2,''), ...string(3,_client),
      ...string(4,''), ...number(5,0), ...string(6,''), ...string(7,''), 11,
      ...number(3,0), ...number(4,10), 11,
    ];
    final params = <int>[8, ...number(0,1), ...string(0,'tReq'), ...blob(1,arg)];
    final packet = <int>[
      ...number(1,3), ...number(2,0), ...number(3,0), ...number(4,0),
      ...string(5,'wupui'), ...string(6,'getHeadLineMessageBoard'),
      ...blob(7,params), ...number(8,0), 0x98,12,0xa8,12,
    ];
    final bytes = Uint8List(packet.length+4);
    ByteData.sublistView(bytes).setUint32(0,bytes.length);
    bytes.setRange(4,bytes.length,packet);
    return bytes;
  }

  static Iterable<ChatEvent> _decode(Uint8List bytes) {
    if (bytes.length < 5 || ByteData.sublistView(bytes).getUint32(0) != bytes.length) {
      throw const FormatException('留言板响应长度不符');
    }
    final packet = _Fields(Uint8List.sublistView(bytes,4)).map();
    final raw = packet[7];
    if (packet[1] != 3 || raw is! Uint8List) throw const FormatException('留言板响应格式异常');
    final params = _Fields(raw).parameters();
    final status = params[''];
    if (status != null && _Fields(status).map()[0] != 0) return const [];
    final result = params['tRsp'];
    if (result == null) return const [];
    final root = _Fields(result).map()[0];
    final panel = root is Map ? root[1] : null;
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
