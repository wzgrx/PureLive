part of 'astra_providers.dart';

class RedChat extends _ProgrammeChat {
  RedChat(this.visitor,{this.presence});
  final PublicLivePages visitor;
  final bool Function()? presence;

  static String _text(Object? value,int maxLength) {
    if (value is! String || value.length>maxLength) return '';
    return value.trim();
  }

  static String _id(Object? value,{int limit=160}) {
    final id=_text(value,limit);
    return id=='0' || RegExp(r'[\x00-\x1f\x7f]').hasMatch(id)?'':id;
  }

  static int? _integer(Object? value) {
    final parsed=value is int?value:
        value is String && RegExp(r'^\d{1,16}$').hasMatch(value)?int.tryParse(value):null;
    return parsed!=null && parsed>=0 && parsed<=GiftDetail.maxExactCoins?parsed:null;
  }

  static DateTime? _sentAt(Object? value) {
    final millis=_integer(value);
    return millis==null || millis>8640000000000000?null:
        DateTime.fromMillisecondsSinceEpoch(millis,isUtc:true);
  }

  @override
  Stream<ChatEvent> _listenBound(RoomId id,ChatBroadcast? expected) {
    if (id.source!='xiaohongshu' || !RedLiveLink.valid(id.value)) {
      throw const Failure(Problem.malformed,'无效的小红书场次');
    }
    _matchShow(expected,id.value);
    if (expected?.replay==true) throw const Failure(Problem.offline,'直播场次已变化，请刷新房间');
    bool ready=false;
    final latest=<String,int>{};
    final names=<String,String>{};
    final notices=<String>{};
    void remember(Object? rawId,Object? rawName) {
      final sender=_id(rawId),name=_text(rawName,512);
      if (sender.isEmpty || name.isEmpty) return;
      names.remove(sender);
      if (names.length>=512) names.remove(names.keys.first);
      names[sender]=name;
    }
    return visitor.messages(id.value).expand<ChatEvent>((frame) sync* {
      if (frame['room']!=id.value || frame['kind']!='chat') return;
      final rawEvents=frame['events'];
      if (rawEvents is! List || rawEvents.length>256) return;
      final events=_rows(rawEvents);
      if (events.isEmpty) return;
      if (!ready) {
        ready=true;
        yield const ChatEvent(ChatKind.connected,'已连接');
      }
      // A like may precede a join in the same packet. Only use explicit
      // names from this subscription. Never use a previous host's cache.
      for (final row in events) {
        remember(row['viewer'],row['viewerName']);
        remember(row['sender'],row['author']);
      }
      final showPresence=presence?.call()==true;
      for (final event in events) {
        if (event['type']=='refresh') {
          for (final (key,label) in const [('online','在线观众'),('total','累计看过')]) {
            final value=Room.count(event[key]);
            if (value!=null && value!=latest[key]) {
              latest[key]=value;
              yield ChatEvent(ChatKind.audience,label,amount:value);
            }
          }
          continue;
        }
        final sender=_id(event['sender']);
        final supplied=_text(event['author'],512);
        final author=supplied.isNotEmpty?supplied:names[sender]??'';
        final level=_integer(event['level']);
        final rank=level!=null && level>0 && level<=9999?level:null;
        final label=rank==null?'':_text(event['badge'],128);
        final key=_id(event['id']);
        final message=key.isEmpty?'':'xhs:$key';
        final sentAt=_sentAt(event['sentAt']);
        switch (event['type']) {
          case 'text':
            final text=event['text'];
            if (text is! String || text.length>8192 || text.trim().isEmpty) continue;
            yield ChatEvent(ChatKind.text,text,author:author,senderId:sender,
              badge:label,fansLevel:rank,id:message,sentAt:sentAt);
          case 'gift_comment' || 'gift_dock_and_effect':
            final name=_text(event['name'],512);
            if (name.isEmpty) continue;
            final price=_integer(event['price']);
            final sent=_integer(event['count']);
            final quantity=sent==null || sent<1?1:sent;
            final batch=_id(event['combo'],limit:1024),sku=_id(event['product']);
            final cumulative=_integer(event['total']);
            // Keep this transaction's quantity distinct from the running
            // counter until both the list and recorder have deduplicated it.
            // The running counter has a tighter bound than the quantity of
            // one gift. A bad summary must not suppress a valid transaction.
            final counted=batch.isNotEmpty && sender.isNotEmpty && cumulative!=null &&
                cumulative>0 && cumulative<=1000000;
            final combo=counted?'xhs:'+jsonEncode([id.value,sender,sku.isEmpty?name:sku,batch]):'';
            final icon=_chatImage(event['icon'],const ['xhscdn.com','xiaohongshu.com']);
            yield ChatEvent(ChatKind.gift,'送出 $name × $quantity',author:author,senderId:sender,
              badge:label,fansLevel:rank,id:message,sentAt:sentAt,
              gift:GiftDetail(name:name,count:quantity,currency:'平台币',combo:combo,
                comboTotal:counted?cumulative:null,productId:sku,
                icon:icon!=null && !icon.hasQuery && !icon.hasFragment?icon:null,
                unitPrice:price));
          default:
            if (!showPresence) continue;
            final action=switch(event['type']) {
              'audience_join_v2'=>'来了','praise'=>'为主播点赞了',
              'follow_emcee'=>'关注了主播','join_fans_group'=>'加入粉丝团',
              'light'=>'潜水观看直播',_=>'',
            };
            if (action.isEmpty) continue;
            final stamp=_id(event['occurred']);
            final at=RegExp(r'^[1-9]\d{0,15}$').hasMatch(stamp)?stamp:'';
            // A packet id can be shared by several viewers and actions.
            // A repeated sentence alone never proves a duplicate.
            final notice=sender.isNotEmpty && (key.isNotEmpty || at.isNotEmpty)
                ? 'xhs:presence:'+jsonEncode([event['type'],sender,key,at]):'';
            if (notice.isNotEmpty) {
              if (!notices.add(notice)) continue;
              if (notices.length>512) notices.remove(notices.first);
            }
            yield ChatEvent(ChatKind.system,action,author:author,senderId:sender,id:notice,
              badge:label,fansLevel:rank,sentAt:sentAt);
        }
      }
    });
  }
}
