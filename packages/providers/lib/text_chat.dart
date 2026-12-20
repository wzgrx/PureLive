part of 'astra_providers.dart';

/// Closing the subscription tears down waiting sockets as well as active ones.
/// Chat reconnect policy lives in Conversation, separate from the media lease.
Stream<ChatEvent> _textEvents({
  required _ChatConnect connect,
  required void Function(TextDuplex) start,
  bool connectedOnOpen = false,
  Stream<List<int>> Function(TextDuplex)? incoming,
  Iterable<ChatEvent> Function(TextDuplex,String)? decode,
  Iterable<ChatEvent> Function(TextDuplex,List<int>)? binary,
  Duration? after,
  void Function(TextDuplex)? join,
  // Sources pairing multiple frames can deliver a bounded, delayed event.
  // Their timers belong to this subscription and must be disposed in ended.
  void Function(void Function(ChatEvent))? bindEmitter,
  // A provider may observe the end of this exact programme on a second
  // request, even while the handshake is waiting or the wire is silent.
  void Function(void Function(Failure))? bindTerminal,
  void Function()? ended,
  bool Function()? replaceAfterFrame,
  Duration silent = const Duration(minutes:7),
  Duration? interval,
  void Function(TextDuplex)? tick,
}) {
  late final StreamController<ChatEvent> output;
  StreamSubscription<List<int>>? subscription;
  Duplex? socket;
  Timer? timer, delayed, replacement;
  final sinceMove=Stopwatch();
  bool done = false;
  Future<void> finish([Object? error]) async {
    if (done) return;
    done = true;
    try { ended?.call(); } catch (_) {}
    replacement?.cancel();
    timer?.cancel();
    delayed?.cancel();
    if (error != null && !output.isClosed) {
      output.addError(error is Failure ? error : const Failure(Problem.transport,'弹幕连接已中断'));
    }
    unawaited(output.close());
    final input=subscription, wire=socket;
    subscription=null;
    socket=null;
    await _retireChatSocket(input,wire);
  }
  Future<void> begin() async {
    try {
      final wire = await connect(() {
        if (done) throw const Failure(Problem.cancelled,'已取消');
      });
      if (done) { await _retireChatSocket(null,wire); return; }
      socket = wire;
      if (wire is! TextDuplex) throw const Failure(Problem.unsupported,'当前连接不支持文字消息');
      bindEmitter?.call((event) {
        if (output.hasListener && !output.isClosed) output.add(event);
      });
      final delivery=incoming?.call(wire)??wire.frames;
      subscription = delivery.timeout(silent).listen((data) {
        if (done || !identical(socket,wire)) return;
        try {
          if (data.length > 2097152) throw const FormatException('消息过大');
          final events = binary != null ? binary(wire,data) : decode!(wire,utf8.decode(data,allowMalformed:true));
          for (final event in events) {
            if (done) break;
            output.add(event);
          }
          if (!done && replaceAfterFrame?.call()==true) {
            // Twitch may request a quiet move once per ten seconds. On a
            // second request let Conversation apply its ordinary retry policy
            // after all events in the frame, instead of appearing connected
            // while no socket is open.
            if (sinceMove.isRunning && sinceMove.elapsed<const Duration(seconds:10)) {
              unawaited(finish(const Failure(Problem.transport,'弹幕连接已中断')));
              return;
            }
            // Keep the outer subscription and delayed notices.
            // Detach synchronously so its close cannot end the replacement.
            final old=subscription;
            subscription=null;
            socket=null;
            timer?.cancel();
            delayed?.cancel();
            unawaited(() async {
              await _retireChatSocket(old,wire);
              if (done) return;
              replacement=Timer(Duration.zero,(){
                if (done) return;
                sinceMove..reset()..start();
                unawaited(begin());
              });
            }());
          }
        } catch (e) { unawaited(finish(e)); }
      },onDone:(){
        if (identical(socket,wire)) unawaited(finish(const Failure(Problem.transport,'弹幕连接已结束')));
      },onError:(Object e) {
        if (identical(socket,wire)) unawaited(finish(e));
      },cancelOnError:true);
      if (done || !identical(socket,wire)) {
        final stale=subscription;
        subscription=null;
        await _retireChatSocket(stale,null);
        return;
      }
      if (output.isPaused) subscription?.pause();
      start(wire);
      if (done || !identical(socket,wire)) return;
      if (join != null && after != null) {
        delayed = Timer(after, () {
          try { if (!done && identical(socket,wire)) join(wire); } catch (e) { unawaited(finish(e)); }
        });
      }
      if (connectedOnOpen) output.add(const ChatEvent(ChatKind.connected,'已连接'));
      if (interval != null && tick != null) {
        timer = Timer.periodic(interval, (_) {
          try { if (!done && identical(socket,wire)) tick(wire); } catch (e) { unawaited(finish(e)); }
        });
      }
    } catch (e) { await finish(e); }
  }
  output = StreamController<ChatEvent>(
    onListen:() {
      bindTerminal?.call((error)=>unawaited(finish(error)));
      if (!done) unawaited(begin());
    },onCancel:() => finish(),
    onPause:() => subscription?.pause(),onResume:() => subscription?.resume(),
  );
  return output.stream;
}

/// One IRC subscription owns these short-lived notices. A community gift can
/// arrive as one summary plus individual recipient notices, in either order.
/// Hold only the latter. Chat text and emotes are never delayed.
final class _TwitchCommunity {
  final _watch=Stopwatch()..start();
  final _announced=<(String,String),({int until,int remaining})>{};
  final _pending=<Timer,((String,String),ChatEvent)>{};
  final _seen=<String>{};
  void Function(ChatEvent)? emit;

  bool show(String kind,Map<String,String> tags,ChatEvent event) {
    final summary=kind=='submysterygift' || kind=='anonsubmysterygift';
    if (!summary && kind!='subgift' && kind!='anonsubgift') return true;
    final id=tags['msg-param-community-gift-id']?.trim()??'';
    if (id.isEmpty || id.length>128) return true;
    final key=(_firstLabel([tags['source-room-id'],tags['room-id']]),id);
    if (event.id.isNotEmpty) {
      if (!_seen.add(event.id)) return false;
      if (_seen.length>2048) _seen.remove(_seen.first);
    }
    final now=_watch.elapsedMilliseconds;
    _announced.removeWhere((_,entry)=>entry.until<=now);
    final current=_announced[key];
    if (summary) {
      if (current!=null) return false;
      var left=_number(tags['msg-param-mass-gift-count']).clamp(1,1000000).toInt();
      for (final timer in _pending.keys.toList()) {
        if (_pending[timer]?.$1!=key) continue;
        timer.cancel();
        _pending.remove(timer);
        if (left>0) left--;
      }
      _announced[key]=(until:now+60000,remaining:left);
      if (_announced.length>256) _announced.remove(_announced.keys.first);
      return true;
    }
    if (current!=null && current.remaining>0) {
      _announced[key]=(until:current.until,remaining:current.remaining-1);
      return false;
    }
    // An unusually large burst degrades to immediate notices, never an
    // unbounded set of timers. Late summaries cannot retract delivered rows.
    if (_pending.length>=256) return true;
    late final Timer timer;
    timer=Timer(const Duration(seconds:2),(){
      final held=_pending.remove(timer);
      if (held!=null) emit?.call(held.$2);
    });
    _pending[timer]=(key,event);
    return false;
  }

  void withdraw(ChatEvent command) {
    _pending.removeWhere((timer,row) {
      if (!command.withdraws(row.$2)) return false;
      timer.cancel();
      return true;
    });
    if (command.clearRoom) _announced.clear();
  }

  void close() {
    emit=null;
    for (final timer in _pending.keys) {timer.cancel();}
    _pending.clear();
    _announced.clear();
    _seen.clear();
    _watch.stop();
  }
}

/// Read-only IRC. No user-entered text ever goes to a remote channel.
class TwitchChat extends _ProgrammeChat {
  TwitchChat(this.sockets,{this.site,this.access});
  final TwitchChatAccess? access;
  @override
  ChatBroadcast address(Room playback)=>(
    room:playback.chatRoom,channel:playback.id.value.toLowerCase(),
    anchor:playback.facts?.anchorId??'',occurrence:playback.streamOccurrence,
    started:playback.streamOccurrence.isEmpty?playback.started:null,replay:playback.status==Broadcast.replay,
  );
  static final _line=RegExp(r'^:([^ ]+) +([A-Z]+)(?: +([^ :][^ ]*))?(?: +:(.*))?$',dotAll:true);
  static final _action=RegExp(r'^\x01ACTION(?: (.*?))?\x01?$',dotAll:true);
  static final _hexColor=RegExp(r'^#?([0-9A-Fa-f]{1,8})$');
  static final _decimalTime=RegExp(r'^[+-]?[0-9]+$');
  static final _globalNotice=RegExp(r'^(?::[^ ]+ +)?NOTICE +\*(?: +:.*)?$',dotAll:true);
  static int _anonymousBits=0;
  static const _memberships={'sub','resub','extendsub','subgift','anonsubgift',
    'submysterygift','anonsubmysterygift','giftpaidupgrade','anongiftpaidupgrade',
    'primepaidupgrade','communitypayforward','standardpayforward'};
  final Twitch? site;
  final Sockets sockets;

  String _unescape(String value) => value.replaceAllMapped(RegExp(r'\\(.|$)',dotAll:true), (m) =>
      switch (m[1]) { 's' => ' ', ':' => ';', 'r' || 'n' => ' ', _ => m[1]! });

  // IRC offsets address Unicode scalars in the original words, after the
  // ACTION wrapper. Only move the resulting UTF-16 ranges after trimming
  // USERNOTICE words. The separate system-msg never owns those ranges.
  List<ChatEmote> _pictures(String words,String body,String? tag) {
    final images=_ircPictures(words,tag);
    if (images.isEmpty || body==words) return images;
    final start=words.length-words.trimLeft().length;
    return [for (final image in images)
      if (image.start>=start && image.end<=start+body.length)
        ChatEmote(image.start-start,image.end-start,image.url)];
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    final auth=access;
    if (auth==null) return _readRoom(id,expected);
    // Only the message subscription changes. Recorder offsets, decoder,
    // selected quality and guest profiles stay owned by the outer session.
    late final StreamController<ChatEvent> out;
    StreamSubscription<bool>? changes;
    StreamSubscription<ChatEvent>? input;
    var generation=0;
    Future<void> restart(bool denied) async {
      final current=++generation;
      final old=input;
      input=null;
      if (old!=null) {
        try { await old.cancel().timeout(const Duration(seconds:2)); } catch (_) {}
      }
      if (current!=generation || out.isClosed || !out.hasListener) return;
      if (denied) out.add(const ChatEvent(ChatKind.system,'Twitch 弹幕授权已失效，已切回访客模式',interfaceNotice:true));
      try {
        input=_readRoom(id,expected).listen((event) {
          if (generation==current && !out.isClosed) out.add(event);
        },onError:(Object error){
          if (generation==current && !out.isClosed) out.addError(error);
        },onDone:(){
          if (generation==current) unawaited(out.close());
        });
        if (out.isPaused) input?.pause();
      } catch (error) {
        if (generation!=current || out.isClosed) return;
        out.addError(error);
        unawaited(out.close());
      }
    }
    out=StreamController<ChatEvent>(
      onListen:() {
        changes=auth.changes.listen((denied)=>unawaited(restart(denied)));
        unawaited(restart(false));
      },
      onPause:()=>input?.pause(),onResume:()=>input?.resume(),
      onCancel:() async {
        generation++;
        await changes?.cancel();
        await input?.cancel();
      },
    );
    return out.stream;
  }

  Stream<ChatEvent> _readRoom(RoomId id,ChatBroadcast? expected) {
    final login = id.value.toLowerCase();
    if (id.source != 'twitch' || !RegExp(r'^[a-z0-9_]{1,25}$').hasMatch(login)) {
      throw const Failure(Problem.malformed,'频道标识无效');
    }
    final channel = '#' + login;
    final random=Random.secure();
    bool joined = false;
    final community=_TwitchCommunity();
    var moving=false,firstWire=true,guestNotice=false,guestOnly=false;
    TwitchChatReader? signed;
    String roomNumber='';
    Future<Duplex> connect(void Function() ensureSubscribed) async {
      final source=site;
      if (expected!=null && source!=null) {
        if (expected.channel.isNotEmpty && expected.channel.toLowerCase()!=login) {
          throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
        }
        // A simultaneous quality change or second player may have left a
        // new hint for this room. A server move still needs a live check.
        final owner=firstWire?source._takePlayer(expected):null;
        firstWire=false;
        if (owner!=null) {
          roomNumber=owner;
        } else {
          final current=await source._programme(id);
          _matchShow(expected,current.room.streamOccurrence,owner:current.owner);
          if (roomNumber.isNotEmpty && roomNumber!=current.owner ||
              expected.replay!=(current.room.status==Broadcast.replay) ||
              expected.occurrence.isEmpty && expected.started!=null &&
              current.room.started!=expected.started) {
            throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
          }
          roomNumber=current.owner;
        }
      }
      signed=null;
      guestNotice=guestOnly;
      ensureSubscribed();
      try {
        if (!guestOnly) signed=await access?.prepare();
      } catch (_) {
        guestNotice=true;
      }
      ensureSubscribed();
      return sockets.dial(Uri.parse('wss://irc-ws.chat.twitch.tv/'),
          headers:{'Origin':'https://www.twitch.tv'});
    }
    return _textEvents(
      connect:connect,
      // Count inbound frames (including PONG), not just visible chat. The
      // wire owns its timer so a RECONNECT cannot keep pinging the old one.
      interval:const Duration(seconds:40),
      tick:(wire)=>wire.sendText('PING :tmi.twitch.tv'),
      silent:const Duration(seconds:120),
      bindEmitter:(send){community.emit=send;},
      ended:(){community.close();},
      replaceAfterFrame:(){
        final requested=moving;
        moving=false;
        return requested;
      },
      start:(wire) {
        joined=false;
        wire.sendText('CAP REQ :twitch.tv/tags twitch.tv/commands');
        final prepared=signed;
        signed=prepared?.identify(wire);
        if (signed==null) {
          if (prepared!=null) guestNotice=true;
          wire.sendText('NICK justinfan'+(1000+random.nextInt(99000)).toString());
          if (guestNotice) community.emit?.call(
              const ChatEvent(ChatKind.system,'Twitch 弹幕授权暂不可用，当前为访客模式',interfaceNotice:true));
        }
        wire.sendText('JOIN $channel');
      },
      decode:(wire,text) sync* {
        for (var line in const LineSplitter().convert(text)) {
          line=line.trim();
          if (line=='PING' || line.startsWith('PING ')) {
            wire.sendText('PONG' + line.substring(4));
            continue;
          }
          final tags = <String,String>{};
          if (line.startsWith('@')) {
            final cut = line.indexOf(' ');
            if (cut < 1) continue;
            for (final part in line.substring(1,cut).split(';')) {
              final eq = part.indexOf('=');
              if (eq > 0) tags[part.substring(0,eq)] = _unescape(part.substring(eq + 1));
              if (eq<0 && part.isNotEmpty) tags[part]='';
            }
            line = line.substring(cut + 1).trimLeft();
          }
          // After the optional tags, inspect the command itself. Text
          // inside a PRIVMSG can never refuse a login. Some servers omit
          // the prefix on a global NOTICE before accepting the join.
          if (signed!=null && !joined && _globalNotice.hasMatch(line)) {
            final reason=line.toLowerCase();
            final refused=reason.contains('login authentication failed') ||
                reason.contains('improperly formatted auth') || reason.contains('login unsuccessful');
            if (!refused || !signed!.refused()) {
              // Unknown global notices can be temporary. Use a guest for
              // this connection only and keep the approved device grant.
              guestOnly=true;
              moving=true;
            }
            return;
          }
          if (line=='RECONNECT') {
            moving=true;
            continue;
          }
          final match = _line.firstMatch(line);
          if (match == null) continue;
          final event = match[2], where = match[3], content = match[4] ?? '';
          if (event=='RECONNECT') {
            moving=true;
            continue;
          }
          if (where?.toLowerCase() != channel) continue;
          // source-room-id can point to another streamer during shared
          // chat. Only room-id identifies the channel receiving the line.
          final number=tags['room-id'];
          if (number!=null && number.isNotEmpty && roomNumber.isNotEmpty && number!=roomNumber) {
            if (event=='ROOMSTATE') throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
            continue;
          }
          // Twitch reports milliseconds even for small timestamps. An
          // out-of-range numeric value invalidates only this IRC line,
          // including any destructive clear it would otherwise carry.
          final rawTime=tags['tmi-sent-ts']?.trim()??'';
          final stamp=int.tryParse(rawTime,radix:10);
          if (stamp==null?_decimalTime.hasMatch(rawTime):
              stamp < -8640000000000000 || stamp > 8640000000000000) continue;
          final sentAt=stamp==null?null:DateTime.fromMillisecondsSinceEpoch(stamp);
          if (!joined && const {'JOIN','USERSTATE','ROOMSTATE','PRIVMSG','USERNOTICE'}.contains(event)) {
            joined = true;
            yield const ChatEvent(ChatKind.connected,'已连接');
          }
          final sender=tags['user-id']?.trim()??'';
          final message=tags['id']?.trim()??'';
          if (event=='CLEARMSG' || event=='CLEARCHAT') {
            final target=tags['target-msg-id']?.trim()??'';
            final user=tags['target-user-id']?.trim()??'';
            if (event=='CLEARMSG' && target.isEmpty) continue;
            // A colon with an empty parameter is not the server's clear-all
            // command. It may be a malformed timeout of a single viewer.
            if (event=='CLEARCHAT' && user.isEmpty && (match[4]!=null ||
                tags.containsKey('target-user-id') || tags.containsKey('ban-duration'))) continue;
            final removal=event=='CLEARMSG'?ChatEvent(ChatKind.deletion,'',id:target,sentAt:sentAt):
                ChatEvent(ChatKind.deletion,'',senderId:user,clearRoom:user.isEmpty,sentAt:sentAt);
            community.withdraw(removal);
            yield removal;
            continue;
          }
          if (event!='PRIVMSG' && event!='USERNOTICE') continue;
          final notice=event=='USERNOTICE';
          final name=_firstLabel([tags['display-name'],tags['login'],
              if (!notice && match[1]!.contains('!')) match[1]!.split('!').first]);
          final author=name.isEmpty?'Twitch':name;
          final action=_action.firstMatch(content);
          final words=action==null?content:action[1]??'';
          final body=notice?words.trim():words;
          if (notice) {
            final kind=tags['msg-id']=='sharedchatnotice'?
                tags['source-msg-id']??'':tags['msg-id']??'';
            final announcement=kind=='announcement';
            final label=announcement?body:tags['system-msg']?.trim()??'';
            if (label.isNotEmpty) {
              final subscription=_memberships.contains(kind);
              final system=ChatEvent(ChatKind.system,label,id:message,
                  author:name,senderId:sender,membership:subscription,
                  emotes:announcement?_pictures(words,body,tags['emotes']):const [],
                  sentAt:sentAt,estimatedStart:subscription?sentAt:null);
              if (community.show(kind,tags,system)) yield system;
            }
            if (announcement) continue;
          }
          if (body.trim().isEmpty) continue;
          final hex=_hexColor.firstMatch(tags['color']?.trim()??'')?[1];
          final color=hex==null?0xffffff:int.parse(hex,radix:16)&0xffffff;
          // A cheer and its message are independently filterable. Their
          // common server id lets one withdrawal remove both presentations.
          final bits=notice?0:_number(tags['bits']);
          if (bits>0 && bits<=0x7fffffff) {
            final combo=message.isNotEmpty?'bits:'+message:
                sender.isNotEmpty && stamp!=null && stamp>0?'bits.at:'+jsonEncode([sender,stamp]):
                'bits.local.'+(++_anonymousBits).toString();
            yield ChatEvent(ChatKind.gift,'送出 Bits ×'+bits.toString(),author:author,
                gift:GiftDetail(name:'Bits',count:bits,unitPrice:1,currency:'Bits',combo:combo),
                senderId:sender,amount:bits,id:message,color:color,sentAt:sentAt);
          }
          yield ChatEvent(ChatKind.text,body,author:author,senderId:sender,
              id:message,color:color,sentAt:sentAt,emotes:_pictures(words,body,tags['emotes']));
        }
      },
    );
  }
}
