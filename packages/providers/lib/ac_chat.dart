part of 'astra_providers.dart';

typedef _AcGuest = ({String uid,String did,String ticket,String security});
typedef _AcAccess = ({_AcGuest guest, DateTime created,String live,String attach,List<String> tickets});

class AcMessages extends _ProgrammeChat {
  AcMessages(this.site,this.sockets,this.gunzip);
  final AcFun site;
  final Sockets sockets;
  final List<int> Function(Uint8List) gunzip;
  final _products = <String,(DateTime,Map<String,Json>)>{};

  Future<Map<String,Json>> _icons(_AcAccess access) async {
    final previous = _products[access.live];
    if (previous != null && DateTime.now().difference(previous.$1) <
        Duration(minutes:previous.$2.isEmpty ? 5 : 30)) return previous.$2;
    final visitor = access.guest;
    final catalog = <String,Json>{};
    try {
      final raw = await site.http.read(Uri.https('api.kuaishouzt.com','/rest/zt/live/web/gift/list',{
        'subBiz':'mainApp','kpn':'ACFUN_APP','kpf':'PC_WEB','userId':visitor.uid,
        'did':visitor.did,'acfun.api.visitor_st':visitor.ticket,
      }),headers:site.headers,form:{'visitorId':visitor.uid,'liveId':access.live});
      final root = _map(_looseJson(raw));
      if (_number(root['result']) == 1) {
        for (final row in _rows(_map(root['data'])['giftList']).take(1024)) {
          final id = _str(row['giftId']);
          if (id.isEmpty) continue;
          catalog[id] = {for (final k in const ['giftName','giftPrice','payWalletType']) k:row[k],
            'icon':_chatImage(row['webpPicList'] ?? row['pngPicList'],const ['acfun.cn','aixifan.com','kwimgs.com'])};
        }
      }
    } catch (_) {}
    _products.remove(access.live);
    if (_products.length >= 16) _products.remove(_products.keys.first);
    _products[access.live] = (DateTime.now(),catalog);
    return catalog;
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    Duplex? wire;
    Timer? clock,deadline;
    StreamSubscription<void>? events;
    bool ended = false;
    late final StreamController<ChatEvent> out;
    Future<void> close([Object? why]) async {
      if (ended) return;
      ended = true;
      deadline?.cancel();
      clock?.cancel();
      if (why != null) out.addError(why is Failure ? why : const Failure(Problem.transport,'AcFun 聊天连接已断开'));
      unawaited(out.close());
      try { await events?.cancel(); } catch (_) {}
      try { await wire?.close(); } catch (_) {}
    }
    Future<void> begin() async {
      try {
        if (id.source!=site.id || !site.valid(id.value)) {
          throw const Failure(Problem.malformed,'AcFun 主播编号无效');
        }
        final access = await site.forChat(id);
        _matchShow(expected,access.live,owner:id.value);
        if (ended) return;
        final session = _AcLink(access,gunzip);
        unawaited(_icons(access).then<void>((icons) { if (!ended) session.catalog=icons; }));
        final client = await sockets.dial(Uri.parse('wss://link.xiatou.com/'),headers:{
          'User-Agent':site.headers['User-Agent']!,'Origin':'https://' + site.home,
        });
        if (ended) { await client.close(); return; }
        wire = client;
        deadline = Timer(const Duration(seconds:16),() => unawaited(close(
          const Failure(Problem.transport,'AcFun 未确认聊天会话'))));
        void heartbeat() {
          clock?.cancel();
          clock = Timer.periodic(Duration(milliseconds:session.interval),(_) async {
            if (ended) return;
            try { await session.ping(client); } catch (e) { await close(e); }
          });
        }
        void emit(ChatEvent msg) {
          if (ended) return;
          if (msg.kind == ChatKind.connected) {
            deadline?.cancel();
            heartbeat();
          }
          out.add(msg);
        }
        // The register answer supplies the session for subsequent frames.
        // Keep decoding strictly serial even when the platform delivers a burst.
        events = client.frames.timeout(const Duration(seconds:65))
          .asyncMap<void>((bytes) async {
            if (ended) return;
            try { await session.read(client,bytes,emit); }
            on FormatException { if (!session.joined) rethrow; }
          })
          .listen(null,onError:(Object e) => unawaited(close(e)),cancelOnError:true,
            onDone:() => unawaited(close(const Failure(Problem.transport,'AcFun 连接已结束'))));
        await session.register(client);
      } catch (e) { await close(e); }
    }
    out = StreamController<ChatEvent>(onListen:() => unawaited(begin()),onCancel:() => close(),
      onPause:() => events?.pause(),onResume:() => events?.resume());
    return out.stream;
  }
}

class _AcLink {
  _AcLink(this.access,this.gunzip) : initial = base64Decode(access.guest.security),
      uid = int.parse(access.guest.uid) {
    if (initial.length != 16 || uid <= 0) throw const Failure(Problem.unavailable,'访客会话不完整');
  }
  final _AcAccess access;
  final List<int> Function(Uint8List) gunzip;
  final Uint8List initial;
  final int uid;
  static const interactive = 'Global.ZtLiveInteractive.CsCmd';
  static final cipher = AesCbc.with128bits(macAlgorithm:MacAlgorithm.empty);
  final _rng = Random.secure();
  Uint8List? session;
  int serial = 1,identity = 0,interval = 10000,beats = 0,seat = 0;
  bool joined = false;
  Map<String,Json> catalog = const {};

  Future<void> _write(Duplex socket,String name,Uint8List? payload,{int? answer}) async {
    final start = name == 'Basic.Register';
    final key = start ? initial : session;
    if (key == null) throw const FormatException();
    final index = answer == null ? serial++ : serial;
    final record = _Packet.encode({1:name,2:index,3:1,if (payload != null) 4:payload,9:'mainApp'});
    final info = _Packet.encode({
      1:13,2:uid,3:identity,7:record.length,8:start ? 1 : 2,
      if (start) 9:_Packet.encode({1:1,2:access.guest.ticket}),10:answer ?? index,12:'ACFUN_APP',
    });
    final nonce = List.generate(16,(_) => _rng.nextInt(256));
    final sealed = await cipher.encrypt(record,secretKey:SecretKey(key),nonce:nonce);
    final header = ByteData(12)..setUint32(0,0xabcd0001)..setUint32(4,info.length)
        ..setUint32(8,nonce.length+sealed.cipherText.length);
    socket.write((BytesBuilder(copy:false)..add(header.buffer.asUint8List())..add(info)
        ..add(nonce)..add(sealed.cipherText)).takeBytes());
  }

  Future<void> register(Duplex socket) => _write(socket,'Basic.Register',_Packet.encode({
    1:_Packet.encode({1:'link-sdk',4:'1.2.1'}),
    2:_Packet.encode({1:6,3:'h5',5:access.guest.did}),
    4:1,5:1,8:0,11:_Packet.encode({1:'ACFUN_APP',2:'PC_WEB',4:uid,5:access.guest.did}),
  }));

  Future<void> _keep(Duplex wire) => _write(wire,'Basic.KeepAlive',_Packet.encode({1:1,2:1}));
  Future<void> _room(Duplex wire,String task,Map<int,Object> data) =>
      _write(wire,interactive,_Packet.encode({1:task,2:_Packet.encode(data),3:access.tickets[seat],4:access.live}));
  Future<void> _enter(Duplex wire) => _room(wire,'ZtLiveCsEnterRoom',
      {1:0,2:seat,4:access.attach,5:'kwai-acfun-live-link'});
  Future<void> ping(Duplex wire) async {
    if (!joined) throw const Failure(Problem.transport,'未收到场次应答');
    await _room(wire,'ZtLiveCsHeartbeat',{1:DateTime.now().millisecondsSinceEpoch,2:beats++});
    if (beats%5 == 0) await _keep(wire);
  }

  Future<void> _renew(Duplex wire) async {
    if (++seat >= access.tickets.length) throw const Failure(Problem.transport,'需要重新获取房间会话');
    joined = false;
    await _enter(wire);
  }

  Future<void> read(Duplex wire,List<int> raw,void Function(ChatEvent) emit) async {
    if (raw.length < 12 || raw.length > 4194304) return;
    final data = raw is Uint8List ? raw : Uint8List.fromList(raw);
    final prefix = ByteData.sublistView(data);
    final cut = 12+prefix.getUint32(4);
    if (prefix.getUint32(0) != 0xabcd0001 || cut + prefix.getUint32(8) != data.length) return;
    final meta = _Packet(Uint8List.sublistView(data,12,cut));
    final mode = meta.integer(8) ?? 0;
    List<int> payload = Uint8List.sublistView(data,cut);
    if (mode != 0) {
      final key = mode == 1 ? initial : mode == 2 ? session : null;
      if (key == null || payload.length < 32 || payload.length%16 != 0) return;
      final message = SecretBox(payload.sublist(16),nonce:payload.sublist(0,16),mac:Mac.empty);
      payload = await cipher.decrypt(message,secretKey:SecretKey(key));
    }
    final answer = _Packet(payload);
    final cmd = answer.text(1);
    if (cmd.startsWith('Push.')) {
      await _write(wire,cmd,null,answer:meta.integer(10) ?? 0);
    } else if ((answer.integer(3) ?? 0) != 0) {
      throw const Failure(Problem.transport,'访客连接需要更新');
    }
    final reply = answer.field(4);
    switch (cmd) {
      case 'Basic.Register':
        final secret = reply.bytes(2);
        if (secret == null || secret.length != 16) throw const Failure(Problem.unavailable,'AcFun 未提供弹幕会话');
        session = Uint8List.fromList(secret);
        identity = reply.integer(3) ?? 0;
        await _keep(wire);
        await _enter(wire);
      case interactive:
        final status = reply.integer(2) ?? 0;
        if (const {2,3,4,7}.contains(status)) {
          await _renew(wire);
        } else if (status != 0) {
          throw const Failure(Problem.unavailable,'聊天室当前不可用');
        } else if (!joined && reply.text(1) == 'ZtLiveCsEnterRoomAck') {
          final delay = reply.field(4).integer(1) ?? 0;
          if (delay > 0) interval = delay.clamp(2000,30000);
          joined = true;
          emit(const ChatEvent(ChatKind.connected,'已连接'));
        }
      case 'Push.ZtLiveInteractive.Message':
        final type = reply.text(1);
        if (type == 'ZtLiveScTicketInvalid') {
          await _renew(wire);
          return;
        }
        final bytes = reply.bytes(3);
        if (bytes == null) return;
        final signal = _Packet(reply.integer(2) == 2 ? gunzip(bytes) : bytes);
        if (type == 'ZtLiveScStatusChanged' && const {1,2,4}.contains(signal.integer(1))) {
          throw const Failure(Problem.transport,'AcFun 直播状态已变化');
        }
        if (!joined || !const {'ZtLiveScActionSignal','ZtLiveScStateSignal'}.contains(type)) return;
        for (final item in signal.all(1).take(1024)) {
          final group = _Packet(item);
          final name = group.text(1);
          for (final body in group.all(2).take(1024)) {
            try {
              final event = _event(name,_Packet(body));
              if (event != null) emit(event);
            } on FormatException { continue; }
          }
        }
    }
  }

  ChatEvent? _event(String name,_Packet row) {
    if (name == 'CommonStateSignalDisplayInfo') {
      final count = RegExp(r'^(\d+(?:\.\d+)?)([亿万]?)').firstMatch(row.text(1).replaceAll(',',''));
      if (count == null) return null;
      final number = double.tryParse(count[1]!);
      if (number == null || !number.isFinite || number > 10000000000) return null;
      final unit = switch (count[2]) {'亿' => 100000000,'万' => 10000,_ => 1};
      return ChatEvent(ChatKind.audience,'在线观众',amount:(number*unit).round());
    }
    if (name == 'CommonActionSignalComment') {
      final message = row.text(1);
      if (message.trim().isEmpty || message.length > 8192) return null;
      final user = row.field(3);
      return ChatEvent(ChatKind.text,message,author:user.text(2),senderId:user.id(1));
    }
    final fruit = name == 'AcfunActionSignalThrowBanana';
    if (!fruit && name != 'CommonActionSignalGift') return null;
    final user = row.field(1);
    final sku = fruit ? '1' : row.id(3);
    if (sku.isEmpty) return null;
    final product = catalog[sku];
    final units = (row.integer(fruit ? 2 : 4) ?? 1).clamp(1,1000000);
    final chain = fruit ? '' : row.text(7);
    final total = units * (chain.isEmpty ? 1 : (row.integer(5) ?? 1).clamp(1,100000));
    final banana = fruit || sku == '1' || _number(product?['payWalletType']) == 2;
    final label = _firstLabel([product?['giftName'],banana ? '香蕉' : '礼物 $sku']);
    final uid = user.id(1);
    final price = int.tryParse(_str(product?['giftPrice']));
    return ChatEvent(ChatKind.gift,'送出 $label ×$total',senderId:uid,author:user.text(2),
      gift:GiftDetail(name:label,count:total,combo:chain.isEmpty ? '' : '$uid/$sku/$chain',
        unitPrice:price != null && price >= 0 ? price : null,
        currency:banana ? '香蕉' : 'AC币',icon:product?['icon'] as Uri?));
  }
}
