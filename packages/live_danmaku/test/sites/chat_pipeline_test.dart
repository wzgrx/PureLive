import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_danmaku/src/codec/protobuf.dart';
import 'package:live_net/live_net.dart';
import 'package:test/test.dart';

// Existing public protocol captures only: no meta/expected login headers or
// Cookies are read. Every connection below uses an in-memory fake channel.
Iterable<Uint8List> _incoming(String site, String sample) sync* {
  final path = '../../fixtures/$site/danmaku/$sample/frames.jsonl';
  for (final line in File(path).readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final row = jsonDecode(line) as Map<String, dynamic>;
    if (row['dir'] == 'in' && !row.containsKey('url') && row['b64'] is String) {
      yield base64Decode(row['b64'] as String);
    }
  }
}

final class _Fixture {
  new(this.bytes, this.chats, {this.room = '1', this.envelope});
  final Uint8List bytes;
  final int chats;
  final String room;
  final Uint8List? envelope;
}

_Fixture _douyin() {
  for (final bytes in _incoming('douyin', 'S13-live')) {
    try {
      final push = ProtoMessage.decode(bytes);
      final payload = push.bytes(8) ?? Uint8List(0);
      final compressed =
          (push.string(6) ?? '').toLowerCase() == 'gzip' ||
          (payload.length >= 2 && payload[0] == 31 && payload[1] == 139);
      final response = ProtoMessage.decode(compressed ? gzip.decode(payload) : payload);
      for (final field in response.fields) {
        if (field.number != 1 || field.wireType != ProtoMessage.lengthDelimitedType) continue;
        final raw = field.value as Uint8List;
        final envelope = ProtoMessage.decode(raw);
        if (envelope.string(1) != 'WebcastChatMessage') continue;
        final body = ProtoMessage.decode(envelope.bytes(2) ?? const []);
        final room = ProtoMessage.unsigned(body.message(1)?.integer(3) ?? 0);
        if (room == '0') continue;
        final chats = DouyinDanmakuProtocol.decode(
          bytes,
          roomId: room,
        ).messages.where((message) => message.type == LiveMessageType.chat).length;
        if (chats > 0) return _Fixture(bytes, chats, room: room, envelope: raw);
      }
    } on FormatException {
      // Other valid control frames and malformed fixture samples are skipped.
    }
  }
  throw StateError('recorded Douyin chat not found');
}

_Fixture _huya() {
  for (final bytes in _incoming('huya', 'S11-live')) {
    final chats = HuyaDanmakuProtocol.decode(
      bytes,
      now: DateTime.utc(2026),
    ).messages.where((message) => message.type == LiveMessageType.chat).length;
    if (chats > 0) return _Fixture(bytes, chats);
  }
  throw StateError('recorded Huya chat not found');
}

Uint8List _compressed(_Fixture fixture, int copies) {
  final response = ProtoWriter();
  for (var i = 0; i < copies; i++) {
    response.bytes(1, fixture.envelope!);
  }
  response
    ..string(5, 'synthetic-contract-ack')
    ..integer(9, 1);
  return (ProtoWriter()
        ..integer(2, 123)
        ..string(6, 'gzip')
        ..bytes(8, gzip.encode(response.toBytes())))
      .toBytes();
}

Uint8List _after(String room) {
  final chat = ProtoWriter()
    ..bytes(1, (ProtoWriter()..integer(3, int.parse(room))).toBytes())
    ..string(3, 'after-burst');
  final envelope = ProtoWriter()
    ..string(1, 'WebcastChatMessage')
    ..bytes(2, chat.toBytes());
  return (ProtoWriter()..bytes(8, (ProtoWriter()..bytes(1, envelope.toBytes())).toBytes())).toBytes();
}

final class _Channel implements SocketChannel {
  final incoming = StreamController<Object?>(sync: true);
  void Function()? onSend;
  @override
  Stream<Object?> get stream => incoming.stream;
  @override
  void add(Object data) => onSend?.call();
  @override
  Future<void> close([int? code, String? reason]) async {}
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;
}

Future<DanmakuConnection> _connect(String site, _Fixture fixture, _Channel channel) async {
  Future<SocketChannel> connect(
    Uri endpoint, {
    required Map<String, String> headers,
    required Iterable<String>? protocols,
    required ProxyRoute route,
    required Duration connectTimeout,
  }) async => channel;
  if (site == 'douyin') {
    final connection = DouyinDanmakuConnection(connector: connect, random: Random(7));
    await connection.connect(
      DouyinDanmakuArgs(webRid: '1', roomId: fixture.room, userId: '0000000000000000001', cookie: ''),
    );
    return connection;
  }
  final connection = HuyaDanmakuConnection(connector: connect, now: () => DateTime.utc(2026));
  await connection.connect(const HuyaDanmakuArgs(uid: 1, topSid: 0, subSid: 0));
  return connection;
}

void main() {
  test('D04.3: real Douyin caller offloads small gzip and yields all1000 chats in order after ACK', () async {
    final fixture = _douyin();
    final wire = _compressed(fixture, 1000);
    expect(wire.length, lessThan(8192));
    expect(DouyinDanmakuProtocol.decode(wire, roomId: fixture.room).messages, hasLength(1000));
    final channel = _Channel();
    final event = ReceivePort();
    addTearDown(event.close);
    final chats = <String>[];
    final ackPositions = <int>[];
    final done = Completer<void>();
    final uiEventAt = Completer<int>();
    var sendErrors = 0;
    await runZoned(
      () async {
        final connection = await _connect('douyin', fixture, channel);
        addTearDown(connection.close);
        channel.onSend = () => ackPositions.add(chats.length);
        event.listen((_) {
          if (!uiEventAt.isCompleted) uiEventAt.complete(chats.length);
        });
        connection.events.listen((received) {
          if (received case DanmakuReceived(:final message) when message.type == LiveMessageType.chat) {
            chats.add(message.message);
            if (chats.length == 1) event.sendPort.send(null);
            if (chats.length == 1001) done.complete();
          }
        });
        channel.incoming
          ..add(wire)
          ..add(_after(fixture.room));
        expect(chats, isEmpty, reason: 'wire size does not permit compressed chat to decode inline');
        await done.future.timeout(const Duration(seconds: 5));
        expect(chats.take(1000).toSet(), hasLength(1));
        expect(chats.last, 'after-burst', reason: 'the next frame waits for every chunk of the first');
        expect(ackPositions.first, 0);
        expect(await uiEventAt.future.timeout(const Duration(seconds: 5)), lessThan(1000));
      },
      zoneSpecification: ZoneSpecification(
        errorCallback: (self, parent, zone, error, stack) {
          if (error is ArgumentError && error.toString().contains('isolate message')) sendErrors++;
          return null;
        },
      ),
    );
    expect(sendErrors, 0, reason: 'the actual caller must not capture session/socket in its decoder');
  });

  for (final site in ['douyin', 'huya']) {
    test('D04.3: actual $site recorded large-frame caller has no silent sendability fallback', () async {
      final fixture = site == 'douyin' ? _douyin() : _huya();
      final padding = site == 'douyin'
          ? (ProtoWriter()..bytes(127, List<int>.filled(9000, 0))).toBytes()
          : (TarsWriter()..writeBytes(250, List<int>.filled(9000, 0))).toBytes();
      final wire = Uint8List.fromList([...fixture.bytes, ...padding]);
      final channel = _Channel();
      final done = Completer<void>();
      var chats = 0;
      var sendErrors = 0;
      await runZoned(
        () async {
          final connection = await _connect(site, fixture, channel);
          addTearDown(connection.close);
          connection.events.listen((event) {
            if (event case DanmakuReceived(:final message) when message.type == LiveMessageType.chat) {
              chats++;
              if (chats == fixture.chats) done.complete();
            }
          });
          channel.incoming.add(wire);
          expect(chats, 0);
          await done.future.timeout(const Duration(seconds: 5));
        },
        zoneSpecification: ZoneSpecification(
          errorCallback: (self, parent, zone, error, stack) {
            if (error is ArgumentError && error.toString().contains('isolate message')) sendErrors++;
            return null;
          },
        ),
      );
      expect(chats, fixture.chats);
      expect(sendErrors, 0);
    });
  }
}
