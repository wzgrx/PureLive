import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_danmaku/src/codec/protobuf.dart';
import 'package:test/test.dart';

const room = '7700000000000000001';
Uint8List chat({String target = room, int id = 1, String text = '你好🙂', int user = 42}) {
  final common = ProtoWriter()
    ..integer(2, id)
    ..integer(3, int.parse(target))
    ..integer(4, 1764619200);
  final author = ProtoWriter()
    ..integer(1, user)
    ..string(3, 'Viewer');
  return (ProtoWriter()
        ..bytes(1, common.toBytes())
        ..bytes(2, author.toBytes())
        ..string(3, text))
      .toBytes();
}

Uint8List message(List<int> payload, {String method = 'WebcastChatMessage'}) =>
    (ProtoWriter()
          ..string(1, method)
          ..bytes(2, payload)
          ..integer(3, 123))
        .toBytes();
Uint8List frame(List<List<int>> messages, {bool compressed = false, bool ack = true, String type = 'msg'}) {
  final batch = ProtoWriter();
  for (final item in messages) {
    batch.bytes(1, item);
  }
  batch
    ..string(5, 'synthetic-route')
    ..integer(9, ack ? 1 : 0);
  final result = ProtoWriter()
    ..integer(2, 777)
    ..string(6, 'pb')
    ..string(7, type);
  if (compressed) {
    result.bytes(
      5,
      (ProtoWriter()
            ..string(1, 'compress_type')
            ..string(2, 'gzip'))
          .toBytes(),
    );
  }
  result.bytes(8, compressed ? gzip.encode(batch.toBytes()) : batch.toBytes());
  return result.toBytes();
}

void main() {
  test('official gzip header, UTF8 chat and outer LogID ACK remain distinct', () {
    final value = TikTokDanmakuProtocol.decode(frame([message(chat())], compressed: true), room);
    expect(value.messages, hasLength(1));
    expect(value.messages.single.message, '你好🙂');
    expect(value.messages.single.userName, 'Viewer');
    expect(value.messages.single.userId, '42');
    expect(value.messages.single.messageId, 'tiktok:1');
    final ack = ProtoMessage.decode(value.ack!);
    expect(ack.integer(2), 777);
    expect(ack.string(7), 'ack');
    expect(ack.string(6), 'pb');
    expect(utf8.decode(ack.bytes(8)!), 'synthetic-route');
  });
  test('wrong-room, unknown and malformed siblings do not hide a valid current message or ACK', () {
    final value = TikTokDanmakuProtocol.decode(
      frame([
        message(chat(target: '7700000000000000002')),
        message(const [0xff]),
        message(const [1], method: 'FutureUnknownMethod'),
        message(chat(id: 9, user: -1)),
      ]),
      room,
    );
    expect(value.envelopes, 4);
    expect(value.messages, hasLength(1));
    expect(value.messages.single.userId, '18446744073709551615');
    expect(value.messages.single.messageId, 'tiktok:9');
    expect(value.ack, isNotNull);
  });
  test('entry and heartbeat are audience protocol frames without chat posting', () {
    final entry = ProtoMessage.decode(TikTokDanmakuProtocol.enter(room));
    expect(entry.string(7), 'im_enter_room');
    final body = ProtoMessage.decode(entry.bytes(8)!);
    expect(body.integer(1), int.parse(room));
    expect(body.integer(4), 12);
    expect(body.string(5), 'audience');
    expect(body.integer(7), 0);
    expect(body.integer(8), isNull);
    final numbered = ProtoMessage.decode(TikTokDanmakuProtocol.enter(room, enterId: 123));
    expect(ProtoMessage.decode(numbered.bytes(8)!).integer(8), 123);
    expect(ProtoMessage.decode(numbered.bytes(8)!).bytes(8), isNull);
    final heartbeat = ProtoMessage.decode(TikTokDanmakuProtocol.heartbeat(room, 3));
    expect(heartbeat.string(7), 'hb');
    expect(ProtoMessage.decode(heartbeat.bytes(8)!).integer(2), 3);
  });
  test('unsupported frames and oversized batches stay bounded', () {
    final ignored = TikTokDanmakuProtocol.decode((ProtoWriter()..string(7, 'future_type')).toBytes(), room);
    expect(ignored.messages, isEmpty);
    expect(ignored.ack, isNull);
    expect(() => TikTokDanmakuProtocol.decode(Uint8List(2 * 1024 * 1024 + 1), room), throwsFormatException);
    expect(
      () => TikTokDanmakuProtocol.decode(frame(List.generate(257, (_) => message(const [], method: 'unknown'))), room),
      throwsFormatException,
    );
    final bomb =
        (ProtoWriter()
              ..string(7, 'msg')
              ..bytes(8, gzip.encode(Uint8List(5 * 1024 * 1024))))
            .toBytes();
    expect(() => TikTokDanmakuProtocol.decode(bomb, room), throwsFormatException);
  });
  test('explicit server close is not a heartbeat or an endlessly retryable empty batch', () {
    final closed = TikTokDanmakuProtocol.decode((ProtoWriter()..string(7, 'close')).toBytes(), room);
    expect(closed.closed, isTrue);
    expect(closed.entered, isFalse);
    expect(closed.messages, isEmpty);
  });
  test('a malformed envelope cannot discard valid sibling chat or a known ACK', () {
    final value = TikTokDanmakuProtocol.decode(
      frame([
        const [255],
        message(chat(id: 17)),
      ]),
      room,
    );
    expect(value.messages.single.messageId, 'tiktok:17');
    expect(value.ack, isNotNull);
  });
}
