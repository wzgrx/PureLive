import 'dart:async';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

class _Chat implements LiveChat {
  final events = StreamController<ChatEvent>.broadcast(sync: true);
  int starts = 0;
  @override
  Stream<ChatEvent> listen(RoomId id) {
    starts++;
    return events.stream;
  }
}

void main() {
  test('guest names survive compressed Bilibili frames; malformed lengths stop parsing', () {
    final api = BiliChat(Bilibili(WebTransport()), WebSockets());
    final body = BiliChat.packet(
      5,
      '{"cmd":"DANMU_MSG","info":[[0,0,0,16777215],"hello",[1,"北辰"],[9,"云"]]}',
    );
    final compressed = ZLibEncoder().convert(body);
    final frame = BiliChat.packet(5, '0' * compressed.length);
    frame[7] = 2;
    frame.setAll(16, compressed);
    final event = api.decode(frame).single;
    expect(event.author, '北辰');
    expect(event.badge, '云');
    expect(event.text, 'hello');
    frame[3] = 0;
    expect(
      () => api.decode(frame.sublist(0, 16)).toList(),
      throwsFormatException,
    );
  });
  testWidgets(
    'session switches discard queued items, retain only current highlights and expire deletions',
    (t) async {
      final a = _Chat(), b = _Chat();
      final flying = <String>[];
      final s = ChatSession(() {}, flying.add, capacity: 10);
      addTearDown(() async {
        s.close();
        await a.events.close();
        await b.events.close();
      });
      s.attach(RoomId('douyu', '3'), a);
      a.events.add(const ChatEvent(ChatKind.text, 'old'));
      s.attach(RoomId('douyu', '4'), b);
      s.attach(RoomId('douyu', '4'), b);
      expect(b.starts, 1);
      final now=DateTime.now().millisecondsSinceEpoch;
      final packet = DouyuChat.encode(
        'type@=comm_chatmsg/rid@=4/vrid@=abc/cprice@=1200/now@=$now/cet@=60/'
        'chatmsg@=nn@A=guest@Stxt@A=nice@S/',
      );
      final item = DouyuChat.parse(packet, '4').single;
      expect(item.author, 'guest');
      expect(item.id, 'douyu:4:sc:abc');
      expect(DouyuChat.parse(packet, '5'), isEmpty);
      b.events.add(item);
      b.events.add(item);
      await t.pump(const Duration(milliseconds: 100));
      expect(s.highlights.length, 1);
      expect(flying, ['nice']);
      b.events.add(ChatEvent(ChatKind.deletion, '', id: item.id));
      expect(s.highlights, isEmpty);
      expect(s.messages, isEmpty);
      for (var i = 0; i < 250; i++) {
        b.events.add(ChatEvent(ChatKind.text, 'item$i'));
      }
      await t.pump(const Duration(milliseconds: 100));
      expect(s.messages.length, 10);
      expect(flying.length, 7);
      expect(flying.last, 'item249');
    },
  );
}
