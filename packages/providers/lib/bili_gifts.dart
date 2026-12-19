part of 'astra_providers.dart';

/// A gift send adds a quantity. COMBO_SEND is the total already sent.
/// Fold both here so the room, statistics and recorder see the same sequence.
final class _BiliBatches {
  final _clock=Stopwatch()..start();
  final _seen=<String>{};
  final _history=<(String,String),({int last,int serial,ChatEvent event})>{};
  int _serial=0;

  Iterable<ChatEvent> accept(ChatEvent incoming) sync* {
    final gift=incoming.gift;
    if (incoming.kind!=ChatKind.gift || gift==null || gift.batch.isEmpty) {
      yield incoming;
      return;
    }
    if (incoming.id.isNotEmpty) {
      if (!_seen.add(incoming.id)) return;
      if (_seen.length>4096) _seen.remove(_seen.first);
    }
    final now=_clock.elapsedMilliseconds;
    final key=(gift.batch,gift.name);
    final previous=_history[key];
    final prior=previous?.event;
    final detail=prior?.gift;
    final join=previous!=null && prior!=null && detail!=null &&
        now-previous.last<=(gift.summary?15000:5000) &&
        (incoming.senderId.isEmpty || prior.senderId.isEmpty || incoming.senderId==prior.senderId) &&
        (gift.receiver.isEmpty || detail.receiver.isEmpty || gift.receiver==detail.receiver);
    if (join && gift.summary && gift.count<=(detail?.count??0)) return;
    final total=join && !gift.summary?(detail?.count??0)+gift.count:gift.count;
    if (total>0x7fffffff) return;
    final seq=join && previous!=null?previous.serial:++_serial;
    final base=join && prior!=null && (gift.summary || incoming.author.isEmpty)?prior:incoming;
    final value=GiftDetail(name:gift.name,count:total,
      combo:'bili/'+gift.batch+'/'+seq.toString(),summary:gift.summary,
      receiver:gift.receiver.isNotEmpty?gift.receiver:join?detail?.receiver??'':'',
      icon:gift.icon??(join?detail?.icon:null),
      currency:gift.currency.isNotEmpty?gift.currency:join?detail?.currency??'':'',
      unitPrice:gift.unitPrice??(join?detail?.unitPrice:null));
    // A late summary with an increased count is its own delivery. Do not
    // reuse the send's transaction id, or the delta would be discarded.
    final event=base.withGift(value,'送出 '+gift.name+' ×'+total.toString(),id:incoming.id);
    _history.remove(key);
    _history[key]=(last:now,serial:seq,event:event);
    if (_history.length>256) _history.remove(_history.keys.first);
    yield event;
  }
}

ChatEvent? _biliGift(String command,Json data) {
  final summary=command=='COMBO_SEND';
  final encoded=data['pb'];
  String title='',batch='',author='',sender='',coin='',transaction='',receiver='';
  int count=0;
  int? unit,amount,rank;
  String badge='';
  BadgePalette? colors;
  Object? image;
  if (command=='SEND_GIFT_V2' && encoded is String && encoded.isNotEmpty) {
    if (encoded.length>349528) return null;
    try {
      final packet=_Packet(base64Decode(encoded),limit:262144);
      final gift=packet.field(10),profile=packet.field(15);
      final medal=packet.field(8),rich=profile.field(3);
      title=gift.text(2).trim();
      count=gift.integer(3)??0;
      coin=gift.text(8);
      transaction=gift.text(9);
      batch=gift.text(12).trim();
      unit=gift.integer(5);
      amount=gift.integer(7);
      image=gift.field(35).text(1);
      receiver=gift.field(29).text(1).trim();
      author=_firstLabel([packet.text(2),profile.field(2).text(1)]);
      sender=packet.id(1);
      badge=_firstLabel([medal.text(6),rich.text(1)]);
      rank=medal.integer(5)??rich.integer(2);
    } on FormatException {
      return null;
    }
  } else {
    final profile=_map(data['sender_uinfo']);
    final medal=BiliChat._medal([profile,data['uinfo']],gift:data['medal_info']);
    title=_firstLabel([data['giftName'],data['gift_name']]);
    count=_number(data[summary?'total_num':'num']??(summary?0:1));
    batch=_str(data['batch_combo_id']).trim();
    transaction=summary?'':_str(data['tid']);
    sender=_str(data['uid']);
    author=_firstLabel([data['uname'],data['name'],data['username'],_map(profile['base'])['name']]);
    coin=_str(data['coin_type']);
    unit=summary?null:int.tryParse(_str(data['price']));
    amount=int.tryParse(_str(data[summary?'combo_total_coin':'total_coin']));
    receiver=_str(_map(data['receive_user_info'])['uname']).trim();
    image=_map(data['gift_info'])['img_basic'];
    rank=medal.rank;
    badge=medal.name;
    colors=medal.colors;
  }
  if (count<1 || count>1000000 || title.isEmpty || title.length>160 || batch.length>192) return null;
  if (batch=='0') batch='';
  if (summary && batch.isEmpty) return null;
  if (unit==null && amount!=null && amount>=0 && amount%count==0) unit=amount~/count;
  if (unit!=null && unit<0) unit=null;
  if (sender=='0') sender='';
  return ChatEvent(ChatKind.gift,'送出 '+title+' ×'+count.toString(),
    id:transaction.isEmpty || transaction=='0' || transaction.length>160?'':'gift:'+transaction,
    senderId:sender,author:author,badge:badge,badgePalette:colors,
    fansLevel:rank!=null && rank>0?rank:null,
    gift:GiftDetail(name:title,count:count,batch:batch,summary:summary,receiver:receiver,
      icon:_chatImage(image,const ['hdslb.com','biliimg.com','bilibili.com']),
      currency:coin=='gold'?'金瓜子':coin=='silver'?'银瓜子':'',unitPrice:unit));
}
