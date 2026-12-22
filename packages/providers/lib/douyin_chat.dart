part of 'astra_providers.dart';

class DouyinChat extends _ProgrammeChat {
  DouyinChat(this.site, this.sockets);
  final Douyin site;
  final CompressedSockets sockets;
  static final _random = Random.secure();
  late final String _visitor = ['7',3 + _random.nextInt(7),
      for (int i = 0; i < 17; i++) _random.nextInt(10)].join();

  // Webcast v2 uses a 12-byte checksum over the ordered public client fields.
  String _checksum(String stream, String user) {
    final fields = [
      'live_id=1','aid=6383','version_code=180800','webcast_sdk_version=1.0.15',
      'room_id=$stream','sub_room_id=','sub_channel_id=','did_rule=3',
      'user_unique_id=$user','device_platform=web','device_type=','ac=','identity=audience',
    ];
    final digest = md5.convert(md5.convert(utf8.encode(fields.join(','))).bytes).bytes;
    final seed = _random.nextInt(255);
    final payload = [1,0,1,14,69,63,digest[14],digest[15],seed];
    payload.add(payload.reduce((a,b) => a ^ b));
    final table = List.generate(256,(i) => i);
    void swap(int a, int b) {
      final value = table[a];
      table[a] = table[b];
      table[b] = value;
    }
    int j = 0;
    for (int i=0; i<256; i++) {
      j = (j + seed + table[i]) & 255;
      swap(i,j);
    }
    j = 0;
    final bytes = [64 + _random.nextInt(32),seed];
    for (int i=1;i<=payload.length;i++) {
      j = (j + table[i]) & 255;
      swap(i,j);
      bytes.add(payload[i-1] ^ table[(table[i] + table[j]) & 255]);
    }
    const standard = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    const alphabet = 'Dkdpgh4ZKsQB80/Mfvw36XI1R25+WUAlEi7NLboqYTOPuzmFjJnryx9HVGcaStCe';
    return base64Encode(bytes).split('').map((s) => alphabet[standard.indexOf(s)]).join();
  }

  Future<Duplex> _open(RoomId room, String key, void Function() ensureSubscribed) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final visitor = site._visitor ?? _visitor;
    final browser = site.headers['User-Agent']!;
    const origin = 'https://live.douyin.com';
    final fields = {
      'app_name':'douyin_web','version_code':'180800','webcast_sdk_version':'1.0.15',
      'update_version_code':'1.0.15','compress':'gzip','cursor':'h-1_t-$now' '_r-1_d-1_u-1',
      'host':origin,'aid':'6383','live_id':'1','did_rule':'3','debug':'false',
      'maxCacheMessageNumber':'20','endpoint':'live_pc','support_wrds':'1','im_path':'/webcast/im/fetch/',
      'user_unique_id':visitor,'device_platform':'web','cookie_enabled':'true',
      'screen_width':'1920','screen_height':'1080','browser_language':'zh-CN',
      'browser_platform':'Win32','browser_name':'Mozilla','browser_version':browser.replaceFirst('Mozilla/',''),
      'browser_online':'true','tz_name':'Asia/Shanghai','identity':'audience',
      'room_id':key,'need_persist_msg_count':'15','heartbeatDuration':'0',
      'signature':_checksum(key,visitor),
    };
    for (final edge in ['lq','hl']) {
      final uri = Uri(scheme:'wss',host:'webcast100-ws-web-$edge.douyin.com',
          path:'/webcast/im/push/v2/',queryParameters:fields);
      try {
        ensureSubscribed();
        return await sockets.guest(Uri.https('live.douyin.com','/'),uri,
            name:'ttwid',ensureSubscribed:ensureSubscribed,headers:{
          'Origin':origin, 'Referer':origin + '/' + room.value, 'User-Agent':browser,
        });
      } catch (error) {
        if (edge == 'hl' || error is Failure && error.kind != Problem.transport) rethrow;
      }
    }
    throw const Failure(Problem.transport,'抖音弹幕暂不可用');
  }

  static ChatEvent? _decode(_Packet envelope, String room) {
    final kind = envelope.text(1);
    if (kind != 'WebcastGiftMessage' && kind != 'WebcastChatMessage') return null;
    final event = _Packet(envelope.bytes(2) ?? const <int>[],limit:262144);
    final meta = event.field(1), from = meta.id(3);
    if (from.isNotEmpty && from != room) return null;
    final message = _firstLabel([meta.id(2),envelope.id(3)]);
    if (kind == 'WebcastChatMessage') {
      final text = event.text(3);
      if (text.isEmpty || text.length > 4096) return null;
      return ChatEvent(ChatKind.text,text,author:event.field(2).text(3),senderId:event.field(2).id(1),
          id:message.isEmpty ? '' : 'dy:msg:$message');
    }
    final gift = event.field(15), sender = event.field(7), group = event.id(11);
    final code = _firstLabel([gift.id(5),event.id(2)]);
    final name = gift.text(16).trim();
    if (name.length > 512 || name.isEmpty && code.isEmpty) return null;
    final count = [event.integer(5),event.integer(4),event.integer(6)]
        .whereType<int>().where((n) => n > 0).firstOrNull ?? 1;
    if (count > 1000000) return null;
    final unit = gift.integer(12);
    final icon = _webUrl(gift.field(1).text(1));
    final who = sender.id(1);
    final chain = group.isEmpty || who.isEmpty ? '' :
        ['dy',room,who,event.field(8).id(1),code,group].join(':');
    final label = name.isEmpty ? '礼物' : name;
    final extra = GiftDetail(name:label,count:count,combo:chain,receiver:event.field(8).text(3),
        icon:icon?.scheme == 'https' && ['douyinpic.com','byteimg.com','douyincdn.com','pstatp.com']
            .any((domain) => _atHost(icon!.host,domain)) ? icon : null,
        unitPrice:unit != null && unit >= 0 && unit <= 1000000000 ? unit : null, currency:'抖币');
    return ChatEvent(ChatKind.gift,'送出 $label × $count',author:sender.text(3),senderId:who,gift:extra,
      id:chain.isNotEmpty ? '$chain:$count' : message.isEmpty ? '' : 'dy:gift:$message');
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    final pulse = _Packet.encode({7:'hb'});
    String room='';
    return _byteEvents(
      connect:(ensureSubscribed) async {
        final current=await site.broadcast(id);
        ensureSubscribed();
        _matchShow(expected,current);
        room=current;
        return _open(id, room, ensureSubscribed);
      },
      start:(wire) => wire.write(pulse),
      connectedOnOpen:true,
      initialNotices:()=>_DouyinUpdates.initial(site.http,room),
      silence:const Duration(seconds:45),
      interval:const Duration(seconds:10),
      ping:(wire) => wire.write(pulse),
      ended:() => site._shows.forget(id,room),
      schedule:() => _FrameLane(_RoomWire.douyin,room,sockets.detachedCodec),
    );
  }

  static _Decoded _batch(Uint8List frame,String room,ChatInflaters codec) {
    final wrapper = _Packet(frame), raw = wrapper.bytes(8);
    if (raw == null || raw.isEmpty) return const _Decoded();
    final gzip = wrapper.text(6).toLowerCase() == 'gzip' ||
        raw.length >= 2 && raw[0] == 31 && raw[1] == 139;
    final payload = _Packet(gzip ? codec.gzipFrame(raw,4194304) : raw);
    final reply = payload.integer(9) == 1
        ? _Packet.encode({2:wrapper.integer(2) ?? 0,7:'ack',8:payload.bytes(5) ?? Uint8List(0)})
        : null;
    final messages = <ChatEvent>[];
    for (final item in payload.all(1).take(2048)) {
      try {
        final envelope=_Packet(item);
        final decoded=_decode(envelope,room);
        if (decoded!=null) {
          messages.add(decoded);
        } else {
          messages.addAll(_DouyinUpdates.read(envelope,room));
        }
      } on FormatException { continue; }
    }
    return _Decoded(messages:messages,replies:[if (reply!=null) reply]);
  }
}
