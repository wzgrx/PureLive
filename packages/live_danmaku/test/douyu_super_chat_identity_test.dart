import 'dart:async';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

String _stt(Map<String, String> fields) =>
    fields.entries.map((entry) => '${entry.key}@=${entry.value.replaceAll('@', '@A').replaceAll('/', '@S')}/').join();

String _paid(String id, {String room = '1'}) => _stt({
  'type': 'comm_chatmsg',
  'rid': room,
  if (id.isNotEmpty) 'vrid': id,
  'btype': 'voiceDanmu',
  'now': '1790519453123',
  'cet': '60',
  'cprice': '5000',
  'chatmsg': _stt({'nn': 'Synthetic viewer', 'txt': 'Same paid text'}),
});

String _voice(List<String> ids, {String room = '1'}) => _stt({
  'type': 'voice_trlt',
  'rid': room,
  'list': [
    for (final id in ids)
      _stt({
        if (id.isNotEmpty) 'vrId': id,
        'acptime': '1790519453',
        'etime': '1790519513',
        'realPrice': '5000',
        'content': 'Same paid text',
        'un': 'Synthetic viewer',
      }),
  ].map((item) => item.replaceAll('@', '@A').replaceAll('/', '@S')).join('/'),
});

List<int> _frame(Iterable<String> bodies) => [
  for (final body in bodies) ...DouyuDanmakuProtocol.packet(body, type: DouyuDanmakuProtocol.serverPacketType),
];

List<LiveSuperChatMessage> _cards(Iterable<LiveMessage> messages) => [
  for (final message in messages)
    if (message.data case final LiveSuperChatMessage card) card,
];

final class _Channel implements SocketChannel {
  final incoming = StreamController<Object?>();
  @override
  Stream<Object?> get stream => incoming.stream;
  @override
  void add(Object data) {}
  @override
  Future<void> close([int? code, String? reason]) async {}
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

final class _Harness {
  final channels = <_Channel>[];
  final messages = <LiveMessage>[];
  late final connection = DouyuDanmakuConnection(connector: _connect);
  StreamSubscription<DanmakuEvent>? _subscription;
  var _marker = 0;

  Future<SocketChannel> _connect(
    Uri endpoint, {
    required Map<String, String> headers,
    required Iterable<String>? protocols,
    required ProxyRoute route,
    required Duration connectTimeout,
  }) async {
    final channel = _Channel();
    channels.add(channel);
    return channel;
  }

  Future<void> start([String room = '1']) async {
    _subscription ??= connection.events.listen((event) {
      if (event case DanmakuReceived(:final message)) messages.add(message);
    });
    await connection.connect(DouyuDanmakuArgs(room));
  }

  Future<void> deliver(List<String> bodies) async {
    final marker = 'complete-${_marker++}';
    final complete = Completer<void>();
    final sub = connection.events.listen((event) {
      if (event case DanmakuReceived(message: LiveMessage(message: final text)) when text == marker) {
        complete.complete();
      }
    });
    try {
      channels.last.incoming.add(
        _frame([
          ...bodies,
          _stt({'type': 'chatmsg', 'dms': '4', 'txt': marker}),
        ]),
      );
      await complete.future.timeout(const Duration(seconds: 5));
    } finally {
      await sub.cancel();
    }
  }

  Future<void> dispose() async {
    await connection.close();
    await _subscription?.cancel();
    for (final channel in channels) {
      if (!channel.incoming.isClosed) await channel.incoming.close();
    }
  }
}

void main() {
  group('issue319 authoritative super-chat identity', () {
    test('both wire representations preserve the exact server id despite timestamp precision', () {
      const id = '2122000000000000001';
      final messages = DouyuDanmakuProtocol.decode(
        _frame([
          _paid(id),
          _voice([id]),
        ]),
        roomId: '1',
      );
      final cards = _cards(messages);
      expect(cards, hasLength(2));
      expect(cards.first.messageId, isNotEmpty);
      expect(cards.first.messageId, cards.last.messageId);
      expect(cards.first.isSameEventAs(cards.last), isTrue);
      expect(messages.map((message) => message.messageId), everyElement(cards.first.messageId));
    });

    test('all voice list entries are decoded', () {
      final cards = _cards(
        DouyuDanmakuProtocol.decode(
          _frame([
            _voice(['one', 'two', 'three']),
          ]),
          roomId: '1',
        ),
      );
      expect(cards, hasLength(3));
      expect(cards.map((card) => card.messageId).toSet(), hasLength(3));
    });

    test('different ids retain distinct purchases with identical payload and timestamps', () {
      final cards = _cards(DouyuDanmakuProtocol.decode(_frame([_paid('one'), _paid('two')]), roomId: '1'));
      expect(cards, hasLength(2));
      expect(cards.first.isSameEventAs(cards.last), isFalse);
    });

    test('missing server ids stay unidentified instead of inventing a payload identity', () {
      final cards = _cards(
        DouyuDanmakuProtocol.decode(
          _frame([
            _paid(''),
            _voice(['']),
          ]),
          roomId: '1',
        ),
      );
      expect(cards, hasLength(2));
      expect(cards.every((card) => card.messageId.isEmpty), isTrue);
      expect(cards.first.isSameEventAs(cards.last), isFalse);
    });

    test('cross-format duplicates and list retransmissions emit once per server event', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.start();
      await harness.deliver([
        _paid('one'),
        _voice(['one', 'two']),
      ]);
      await harness.deliver([
        _voice(['one', 'two', 'three']),
        _paid('three'),
      ]);
      final cards = _cards(harness.messages);
      expect(cards, hasLength(3));
      expect(cards.map((card) => card.messageId).toSet(), hasLength(3));
      expect(cards.every((card) => card.price == 50), isTrue);
    });

    test('same contents without an id are not discarded by the connection', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.start();
      await harness.deliver([_paid(''), _paid('')]);
      expect(_cards(harness.messages), hasLength(2));
    });

    test('an explicit packet room mismatch cannot poison this room event identity', () {
      expect(
        DouyuDanmakuProtocol.decode(
          _frame([
            _paid('one', room: '2'),
            _voice(['one'], room: '2'),
          ]),
          roomId: '1',
        ),
        isEmpty,
      );
    });

    test('a malformed voice entry does not hide the valid entry behind it', () {
      final body = _voice(['bad', 'good']).replaceFirst('realPrice@AA=5000', 'realPrice@AA=invalid');
      final cards = _cards(DouyuDanmakuProtocol.decode(_frame([body]), roomId: '1'));
      expect(cards, hasLength(1));
      expect(cards.single.messageId, endsWith(':good'));
    });

    test('socket reconnects keep the same logical run deduplication window', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.start();
      await harness.deliver([_paid('one')]);
      final ready = Completer<void>();
      final sub = harness.connection.events.listen((event) {
        if (event is DanmakuReady && !ready.isCompleted) ready.complete();
      });
      try {
        await runZoned(
          () async {
            await harness.channels.single.incoming.close();
            await ready.future.timeout(const Duration(seconds: 5));
          },
          zoneSpecification: ZoneSpecification(
            createTimer: (self, parent, zone, duration, callback) =>
                parent.createTimer(zone, duration == const Duration(seconds: 2) ? Duration.zero : duration, callback),
          ),
        );
        await harness.deliver([
          _voice(['one', 'two']),
        ]);
        expect(_cards(harness.messages), hasLength(2));
      } finally {
        await sub.cancel();
      }
    });

    test('the recent-id window is bounded and retains the newest event', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.start();
      for (var start = 0; start < 1025; start += 8) {
        await harness.deliver([for (var index = start; index < start + 8 && index < 1025; index++) _paid('id-$index')]);
      }
      expect(_cards(harness.messages), hasLength(1025));
      await harness.deliver([_paid('id-1024'), _paid('id-0')]);
      expect(_cards(harness.messages), hasLength(1026));
      expect(_cards(harness.messages).last.messageId, endsWith(':id-0'));
    });

    test('a new logical run can receive the same server event again', () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      await harness.start();
      await harness.deliver([_paid('one')]);
      await harness.connection.close();
      await harness.start();
      await harness.deliver([_paid('one')]);
      expect(_cards(harness.messages), hasLength(2));
    });
  });
}
