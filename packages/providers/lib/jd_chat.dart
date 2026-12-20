part of 'astra_providers.dart';

/// Optional published client parameters for a registered JD public player.
/// Builds without this integration keep the existing isolated page reader.
/// Never put personal credentials or server-only keys in a client build.
final class JdPublicRegistration {
  const JdPublicRegistration(this.appId,this._codec,this._iv);
  const JdPublicRegistration.fromBuild()
      :appId=const String.fromEnvironment('JD_LIVE_PUBLIC_APP_ID'),
       _codec=const String.fromEnvironment('JD_LIVE_PUBLIC_CODEC'),
       _iv=const String.fromEnvironment('JD_LIVE_PUBLIC_IV');

  final String appId,_codec,_iv;
  bool get configured=>RegExp(r'^[a-zA-Z0-9._-]{1,80}$').hasMatch(appId) &&
      utf8.encode(_codec).length==16 && utf8.encode(_iv).length==16;

  // The registered format specifies CBC with a fixed IV and PKCS7 padding.
  // This is the guest form codec only. HTTPS is responsible for transport.
  static final _cipher=AesCbc.with128bits(macAlgorithm:MacAlgorithm.empty);
  Future<Uint8List> _form(String broadcast) async {
    final stamp=DateTime.now().millisecondsSinceEpoch;
    final random=Random.secure();
    final payload=jsonEncode({
      'appId':appId,'secretKey':_codec,'groupId':broadcast,'clientType':'m',
      'timestamp':stamp,'origin':-100,'encryptPin':true,
      'random':List.generate(6,(_)=>random.nextInt(10)).join(),
    });
    final box=await _cipher.encrypt(utf8.encode(payload),
        secretKey:SecretKey(utf8.encode(_codec)),nonce:utf8.encode(_iv));
    final body=jsonEncode({'appId':appId,'content':base64Encode(box.cipherText)});
    return utf8.encode(Uri(queryParameters:{
      'loginType':'2','appid':'h5-live','functionId':'liveauth',
      'body':body,'t':stamp.toString(),
    }).query);
  }
}

/// One grant opens exactly one connection. Neither a grant nor its URL
/// belongs to a room, a saved playlist, a chat message or a diagnostic.
final class _JdChannel {
  _JdChannel(this.address,this.binaryMask);
  final Uri address;
  final String binaryMask;
  static const failed=Failure(Problem.transport,'弹幕连接已断开',joinRetryLimit:7);

  static _JdChannel read(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length>65536) throw failed;
    final root=jsonDecode(utf8.decode(bytes));
    if (root is! Json || root['code']!=0) throw failed;
    final data=root['data'];
    if (data is! Json) throw failed;
    final link=data['liveUrl'],ticket=data['token'],mask=data['msgMaskKey'];
    if (link is! String || link.length>2048 || ticket is! String ||
        ticket.isEmpty || ticket.length>8192 || RegExp(r'[\s#&\x00-\x1f\x7f]').hasMatch(ticket) ||
        mask!=null && (mask is! String || mask.length>512)) throw failed;
    final base=Uri.tryParse(link.trim());
    if (base==null || base.scheme!='wss' || base.userInfo.isNotEmpty ||
        base.hasQuery || base.hasFragment || base.hasPort && base.port!=443 ||
        (base.host!='jd.com' && !base.host.endsWith('.jd.com')) ||
        !RegExp(r'^[a-z0-9.-]+$').hasMatch(base.host)) throw failed;
    return _JdChannel(base.replace(queryParameters:{'token':ticket}),mask is String?mask:'');
  }
}

final class JdLiveMessages extends PageComments {
  JdLiveMessages(JdLive source,PublicLivePages pages,this._sockets,this._registration)
      :super(source,pages);
  final Sockets _sockets;
  final JdPublicRegistration _registration;

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    if (expected!=null && (expected.channel.isNotEmpty && expected.channel!=id.value ||
        expected.occurrence.isNotEmpty && expected.occurrence!=id.value)) {
      return Stream.error(const Failure(Problem.offline,'直播场次已变化，请刷新房间'));
    }
    final source=site as JdLive;
    final key=id.value;
    // The site can be read by a player, a recorder or a follow refresh.
    // Observe only confirmed changes for this liveId, never list cards,
    // playlist errors, transport failures or the status of a different shop.
    late final StreamController<ChatEvent> output;
    StreamSubscription<ChatEvent>? subscription;
    late int seen;
    var owner=expected?.anchor??'';
    bool retired=false;
    final profile=source._profileVersion;
    late final void Function(int,Room) observe;
    Future<void> release() async {
      final watchers=source._chatObservers[key];
      watchers?.remove(observe);
      if (watchers?.isEmpty==true) source._chatObservers.remove(key);
      final closing=subscription;
      subscription=null;
      try { await closing?.cancel(); } catch (_) {}
    }
    void retire(Failure reason) {
      if (retired || output.isClosed) return;
      retired=true;
      output.addError(reason);
      unawaited(output.close());
      unawaited(release());
    }
    bool current() {
      if (source._profileVersion==profile) return !retired && !output.isClosed;
      retire(const Failure(Problem.cancelled,'账号已更改，请刷新房间'));
      return false;
    }
    observe=(order,room) {
      if (!current() || order<=seen || room.id!=id) return;
      seen=order;
      final changed=owner.isNotEmpty && room.userId.isNotEmpty && owner!=room.userId;
      final restricted=room.listingNotice==ListingNotice.restricted;
      if (restricted) {
        retire(const Failure(Problem.unsupported,'回放和专属直播没有公开聊天'));
      } else if (changed || room.status==Broadcast.offline || room.status==Broadcast.replay) {
        retire(const Failure(Problem.offline,'直播场次已变化，请刷新房间'));
      } else if (room.facts?.paused==true) {
        // Match the initial connection rule. A pause is retryable and
        // must not be announced as the end of the shop's programme.
        retire(Failure(Problem.unavailable,'主播已暂停直播',roomDetails:room));
      } else if (owner.isEmpty && room.status==Broadcast.live) {
        owner=room.userId;
      }
    };
    output=StreamController<ChatEvent>(
      onListen:(){
        if (!current()) return;
        seen=source._observation;
        source._chatObservers.putIfAbsent(key,()=> <void Function(int,Room)>{}).add(observe);
        try {
          subscription=_feed(id,expected).listen((event) {
            if (current()) output.add(event);
          },onError:(Object error,StackTrace stack) {
            if (current()) output.addError(error,stack);
          },onDone:(){
            if (!output.isClosed) unawaited(output.close());
            unawaited(release());
          });
        } catch (error,stack) {
          output.addError(error,stack);
          unawaited(output.close());
          unawaited(release());
        }
      },
      onCancel:release,
      onPause:()=>subscription?.pause(),onResume:(){ if (current()) subscription?.resume(); },
    );
    // A paused consumer may already have old messages in its dispatch queue.
    return output.stream.where((_)=>!retired && source._profileVersion==profile);
  }

  Stream<ChatEvent> _feed(RoomId id,ChatBroadcast? expected) {
    final Object web=site.http;
    if (!_registration.configured || web is! PublicBinaryPoster) {
      return super._listenBound(id,expected);
    }
    final profile=site._profileVersion;
    late ChatBroadcast programme;
    String mask='';
    void current() {
      if (site._profileVersion!=profile) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    }
    return _textEvents(
      connect:(subscribed) async {
        final initial=await _current(id,expected,profile,0);
        subscribed();
        current();
        programme=_binding(initial,expected);
        if (programme.occurrence.isNotEmpty && programme.occurrence!=id.value) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        final form=await _registration._form(id.value);
        subscribed();
        current();
        final _JdChannel grant;
        try {
          final reply=await web.postBinary(Uri.https('api.m.jd.com','/api'),form,
              headers:{...site.headers,'Content-Type':'application/x-www-form-urlencoded'},
              maxBytes:65536,timeout:const Duration(seconds:10));
          grant=_JdChannel.read(reply);
        } catch (_) {
          throw _JdChannel.failed;
        }
        subscribed();
        current();
        mask=grant.binaryMask;
        try {
          return await _sockets.dial(grant.address,headers:{
            'Origin':'https://lives.jd.com',
            if (site.headers['User-Agent'] case final agent?) 'User-Agent':agent,
          });
        } catch (_) {
          // The system socket error can include the full request URI.
          throw _JdChannel.failed;
        }
      },
      // This endpoint pushes without a client join frame. Sending a
      // visitor announcement is unnecessary and changes the public room.
      start:(_) {current();},
      connectedOnOpen:true,
      silent:const Duration(seconds:200),
      incoming:(wire)=>_incoming(wire,mask),
      binary:(_,data) {
        current();
        return _events(programme,data);
      },
      ended:(){mask='';},
    );
  }

  // The negotiated mask only applies to binary messages. A single socket
  // can alternate between text and binary, so preserve the frame type.
  static Stream<List<int>> _incoming(TextDuplex wire,String mask) {
    if (mask.isEmpty) return wire.frames;
    if (wire is! MessageDuplex) throw _JdChannel.failed;
    return wire.messages.map<List<int>>((message) {
      if (message is String) return message.length<=262144?utf8.encode(message):const <int>[];
      if (message is! List<int> || message.length>262144) return const <int>[];
      final raw=Uint8List(message.length);
      for (var i=0;i<raw.length;i++) {
        raw[i]=message[i]^mask.codeUnitAt(i%mask.length);
      }
      return raw;
    });
  }

  static int? _audience(Object? raw) {
    if (raw is String && !RegExp(r'^[0-9]{1,13}$').hasMatch(raw.trim())) return null;
    return raw is String || raw is int?Room.count(raw):null;
  }

  static Iterable<ChatEvent> _events(ChatBroadcast programme,List<int> data) sync* {
    if (data.isEmpty || data.length>262144) return;
    final Object? root;
    try {
      root=jsonDecode(utf8.decode(data));
    } on FormatException {
      return;
    }
    if (root is! Json) return;
    final body=root['body'];
    if (body is! Json) return;
    final group=body['groupid'];
    // Unlike an embedded page, this connection is bound to one explicit
    // broadcast at open time. A missing group is allowed only on this path.
    if (group!=null && (group is! int && group is! String ||
        group.toString().trim()!=programme.room.value)) return;
    if (root['type']=='get_statistics_result') {
      for (final (field,label) in const [('current_viewer','在线观众'),('total_viwer','累计看过')]) {
        final count=_audience(body[field]);
        if (count!=null) yield ChatEvent(ChatKind.audience,label,amount:count);
      }
      return;
    }
    if (root['type']!='chat_group_message') return;
    final type=body['type'];
    if (type=='stop_live_broadcast') throw const Failure(Problem.offline,'主播已下播');
    if (type!='anchor_send_message' && type!='viewer_send_message') return;
    final author=_map(root['from'])['pinmd5'];
    final event=PublicComment.read(programme,{
      'show':programme.room.value,'anchor':type=='anchor_send_message','explicit':true,
      'id':root['id'],'sent':root['datetime'],'author':body['nickName'],'text':body['content'],
      if (author is String && RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(author.trim())) 'user':author,
    });
    if (event!=null) yield event;
  }
}
