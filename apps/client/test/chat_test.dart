import 'dart:async';
import 'dart:io';

import 'package:astra_adapters/astra_adapters.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:astra_providers/astra_providers.dart';
import 'package:flutter_test/flutter_test.dart';

class _TimeoutSockets implements Sockets {
  @override
  Future<Duplex> dial(Uri url, {Map<String, String> headers = const {}}) =>
      Future.error(TimeoutException('private connection details'));
  @override
  List<int> inflate(List<int> compressed, {required int maxBytes}) => throw UnimplementedError();
}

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
  test('text and binary feeds distinguish connection timeouts from disconnects', () async {
    final socket = _TimeoutSockets();
    final timeout = isA<Failure>()
        .having((e) => e.kind, 'type', Problem.transport)
        .having((e) => e.description, 'message', '弹幕连接超时');
    await expectLater(DouyuChat(socket).listen(RoomId('douyu', '123')).first, throwsA(timeout));
    await expectLater(TwitchChat(socket).listen(RoomId('twitch', 'room')).first, throwsA(timeout));
  });
  test('Kugou chat accepts the implicit secure port and preserves the route', () {
    final address = KugouChat.chatEndpoint('chat.kugou.com/socket');
    expect(address, Uri.parse('wss://chat.kugou.com:443/socket'));
    expect(KugouChat.chatEndpoint('chat.kugou.com:443/socket'), address);
    expect(KugouChat.chatEndpoint('chat.kugou.com:80'), isNull);
    expect(KugouChat.chatEndpoint('chat.example.com'), isNull);
  });

  testWidgets('CHZZK reconnect history stays in the list without replaying alerts or flights', (t) async {
    final chat = _Chat(), flying = <String>[], alerts = <String>[];
    final session = ChatSession(() {}, flying.add, onHighlight: (e, _) => alerts.add(e.text));
    addTearDown(() async {
      session.close();
      await chat.events.close();
    });
    session.attach(RoomId('chzzk', 'channel'), chat);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final history = ChzzkChat.messages(15101, {
      'messageList': [
        for (final code in [1, 10, 11, 12])
          {'userId': 'viewer', 'messageTime': stamp - code, 'messageTypeCode': code, 'content': 'past $code'},
      ],
    }).toList();
    expect(history.map((e) => e.kind), [
      ChatKind.text, ChatKind.highlight, ChatKind.system, ChatKind.text, ChatKind.system,
    ]);
    expect(history.every((e) => e.replayed && e.sentAt != null), isTrue);
    for (final e in [...history, ...history]) { chat.events.add(e); }
    await t.pump(const Duration(milliseconds: 150));
    expect(session.messages.where((e) => e.replayed), hasLength(5));
    expect(flying, isEmpty);
    expect(alerts, isEmpty);

    for (final e in ChzzkChat.messages(94008, {'userId': 'viewer', 'messageTime': stamp - 1})) {
      chat.events.add(e);
    }
    for (final e in ChzzkChat.messages(93101, [
      {'uid': 'viewer', 'msgTime': stamp - 1, 'msg': 'past 1'},
      {'uid': 'viewer', 'msgTime': stamp, 'msg': 'now'},
    ])) { chat.events.add(e); }
    for (final e in ChzzkChat.messages(93102, [
      {'uid': 'viewer', 'msgTime': stamp + 1, 'msgTypeCode': 10, 'msg': 'new alert'},
    ])) { chat.events.add(e); }
    await t.pump(const Duration(milliseconds: 150));
    expect(session.messages.map((e) => e.text), isNot(contains('past 1')));
    expect(flying, ['now', 'new alert']);
    expect(alerts, ['new alert']);
  });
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

  testWidgets('gift bursts replace the same series and evict gifts before ordinary chat', (t) async {
    final source=_Chat();
    final s=ChatSession(() {},(_) {},capacity:6);
    addTearDown(() async {
      s.close();
      await source.events.close();
    });
    s.attach(RoomId('douyin','1'),source);
    void gift(String series,int count) {
      source.events.add(ChatEvent(ChatKind.gift,'gift',senderId:'a',id:'$series-$count',
          gift:GiftDetail(combo:series,count:count,name:'star')));
    }
    void text(String id)=>source.events.add(ChatEvent(ChatKind.text,id,id:id));
    List<String> ids()=>s.messages.map((e)=>e.id).toList();
    text('first');
    gift('a',1);
    gift('b',1);
    text('middle');
    gift('a',2);
    gift('a',3);
    gift('c',1);
    gift('d',1);
    await t.pump(const Duration(milliseconds:130));
    expect(ids(),['first','middle','a-3','c-1','d-1']);
    final held=s.holdList(s.messages);
    gift('a',4);
    text('last');
    gift('e',1);
    await t.pump(const Duration(milliseconds:130));
    expect(ids(),['first','middle','d-1','a-4','last','e-1']);
    expect(held[2]?.gift?.count,4);
    expect(held.unseen,2);
    source.events.add(const ChatEvent(ChatKind.deletion,'',id:'a-4'));
    expect(held[2],isNull);
    gift('a',5);
    await t.pump(const Duration(milliseconds:130));
    expect(held[2],isNull);
    expect(ids(),['first','middle','d-1','last','e-1','a-5']);
    s.attach(RoomId('douyin','2'),source);
    expect(held.remaining,isEmpty);
    expect(s.messages,isEmpty);
    gift('a',1);
    await t.pump(const Duration(milliseconds:130));
    expect(ids(),['a-1']);
  });

  testWidgets('CC detail copies fill pending and held rows without moving them', (t) async {
    final source=_Chat();
    final s=ChatSession(() {},(_) {},capacity:8);
    addTearDown(() async {
      s.close();
      await source.events.close();
    });
    s.attach(RoomId('cc','1'),source);
    void send({String label='',String recipient=''}) {
      source.events.add(ChatEvent(ChatKind.gift,'gift',senderId:'a',id:'delivery',
          gift:GiftDetail(combo:'batch',count:2,name:label,hasLabel:label.isNotEmpty,
              productId:'123',receiver:recipient,deliveryScope:'scope',perDelivery:true)));
    }
    send();
    source.events.add(const ChatEvent(ChatKind.text,'after'));
    send(label:'star');
    await t.pump(const Duration(milliseconds:130));
    final held=s.holdList(s.messages);
    expect(held[0]?.gift?.name,'star');
    expect(held[1]?.text,'after');
    send(label:'star',recipient:'host');
    await t.pump(const Duration(milliseconds:130));
    expect(s.messages.length,2);
    expect(s.messages.first.gift?.receiver,'host');
    expect(held[0]?.gift?.receiver,'host');
    expect(held[0]?.gift?.count,2);
    expect(held.unseen,0);
  });
}
