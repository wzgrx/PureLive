import 'dart:async';
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_danmaku/src/codec/protobuf.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

const room = '7700000000000000001';
const args = TikTokDanmakuArgs(username: 'creator', liveRoomId: room);
TikTokSocketSeed seed() => TikTokSocketSeed(
  username: 'creator',
  liveRoomId: room,
  location: 'wss://webcast-ws.us.tiktok.com/webcast/im/ws_proxy/ws_reuse_supplement/?room_id=$room&msToken=synthetic',
  headers: const {'origin': 'https://www.tiktok.com', 'user-agent': 'Synthetic browser', 'cookie': 'ttwid=synthetic'},
);

class _Guest implements TikTokGuest {
  Completer<TikTokSocketSeed>? pending;
  CancelToken? cancel;
  int calls = 0;
  @override
  Future<TikTokSocketSeed> bootstrap(TikTokDanmakuArgs room, {CancelToken? cancel}) async {
    calls++;
    this.cancel = cancel;
    return pending == null ? seed() : await pending!.future;
  }

  @override
  Future<List<LiveCategory>> categories({CancelToken? cancel}) => throw UnimplementedError();
  @override
  Future<LiveDirectoryPage> directory({int page = 1, LiveArea? category, CancelToken? cancel}) =>
      throw UnimplementedError();
}

class _Channel implements SocketChannel {
  final incoming = StreamController<Object?>.broadcast(sync: true);
  final sent = <Object>[];
  bool closed = false;
  @override
  Stream<Object?> get stream => incoming.stream;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
  @override
  void add(Object value) => sent.add(value);
  @override
  Future<void> close([int? code, String? reason]) async {
    closed = true;
  }
}

class _Connector {
  final channels = <_Channel>[];
  Future<SocketChannel> call(
    Uri endpoint, {
    required Map<String, String> headers,
    required Iterable<String>? protocols,
    required ProxyRoute route,
    required Duration connectTimeout,
  }) async {
    expect(endpoint.queryParameters['room_id'], room);
    expect(headers['cookie'], 'ttwid=synthetic');
    final channel = _Channel();
    channels.add(channel);
    return channel;
  }
}

Future<void> flush() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.value();
  }
}

Uint8List chat() {
  final common = ProtoWriter()
    ..integer(2, 17)
    ..integer(3, int.parse(room));
  final user = ProtoWriter()
    ..integer(1, 42)
    ..string(3, 'Viewer');
  final chat = ProtoWriter()
    ..bytes(1, common.toBytes())
    ..bytes(2, user.toBytes())
    ..string(3, 'Native text');
  final message = ProtoWriter()
    ..string(1, 'WebcastChatMessage')
    ..bytes(2, chat.toBytes());
  final batch = ProtoWriter()..bytes(1, message.toBytes());
  return (ProtoWriter()
        ..string(7, 'msg')
        ..bytes(8, batch.toBytes()))
      .toBytes();
}

void main() {
  test('closing a pending browser bootstrap cancels its exact owner and suppresses late socket creation', () async {
    final guest = _Guest()..pending = Completer<TikTokSocketSeed>();
    final connector = _Connector();
    final connection = TikTokDanmakuConnection(guest: guest, connector: connector.call);
    final events = <DanmakuEvent>[];
    final sub = connection.events.listen(events.add);
    addTearDown(() async {
      await connection.close();
      await sub.cancel();
    });
    final started = connection.connect(args);
    await flush();
    expect(guest.calls, 1);
    await connection.close();
    expect(guest.cancel!.isCancelled, isTrue);
    guest.pending!.complete(seed());
    await started;
    await flush();
    expect(connector.channels, isEmpty);
    expect(events, isEmpty);
  });
  test('native room entry becomes ready once, deduplicates chat and retires on explicit server close', () async {
    final guest = _Guest();
    final connector = _Connector();
    final connection = TikTokDanmakuConnection(guest: guest, connector: connector.call);
    final events = <DanmakuEvent>[];
    final sub = connection.events.listen(events.add);
    addTearDown(() async {
      await connection.close();
      await sub.cancel();
    });
    await connection.connect(args);
    final channel = connector.channels.single;
    expect(ProtoMessage.decode(channel.sent.first as List<int>).string(7), 'im_enter_room');
    channel.incoming.add(
      (ProtoWriter()
            ..string(7, 'im_enter_room_resp')
            ..bytes(8, const []))
          .toBytes(),
    );
    await flush();
    channel.incoming
      ..add(chat())
      ..add(chat());
    await flush();
    expect(events.whereType<DanmakuReady>(), hasLength(1));
    expect(events.whereType<DanmakuReceived>(), hasLength(1));
    channel.incoming.add((ProtoWriter()..string(7, 'close')).toBytes());
    await flush();
    expect(connection.status, DanmakuStatus.closed);
    expect(guest.calls, 1);
    expect(channel.closed, isTrue);
    channel.incoming.add(chat());
    await flush();
    expect(events.whereType<DanmakuReceived>(), hasLength(1));
  });
}
