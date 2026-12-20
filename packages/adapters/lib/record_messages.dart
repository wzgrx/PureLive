part of 'recordings.dart';

/// XML for local players and external danmaku tools. The timestamps use the
/// monotonic capture clock. Only the event wall clock is written in Unix time.
String _xmlText(String value,{int limit=2048,bool compact=false}) {
  final b=StringBuffer();
  for (final r in value.runes.take(limit)) {
    if (r<32 && r!=9 && r!=10 && r!=13 || r>=0xd800 && r<=0xdfff ||
        r==0xfffe || r==0xffff) continue;
    if (compact && (r==32 || r==9 || r==10 || r==13)) {
      b.writeCharCode(160);
      continue;
    }
    switch (r) {
      case 38: b.write('&amp;');
      case 60: b.write('&lt;');
      case 62: b.write('&gt;');
      case 34: b.write('&quot;');
      case 39: b.write('&apos;');
      case 10: b.write('&#10;');
      case 13: b.write('&#13;');
      case 9: b.write('&#9;');
      default: b.writeCharCode(r);
    }
  }
  return b.toString();
}

String _timestamp(int milliseconds)=>(milliseconds/1000).toStringAsFixed(3);

String _recordText(ChatEvent event,int ms,int unix) {
  final who=event.senderId.isEmpty?event.author:event.senderId;
  final sender=who.hashCode.toUnsigned(32).toRadixString(16);
  final sent=event.sentAt?.millisecondsSinceEpoch;
  // Keep media time monotonic even if a source clock is late or incorrect.
  final time=sent!=null && (sent~/1000-unix).abs()<=86400?sent~/1000:unix;
  final data=[_timestamp(ms),1,25,event.color&0xffffff,time,0,sender,0].join(',');
  return '<d p="'+data+'" user="'+_xmlText(event.author,limit:192)+'">'+_xmlText(event.text)+'</d>\n';
}

String _recordHighlight(ChatEvent e,String platform,int ms,DateTime now) {
  // Simultaneous unnumbered Douyu purchases remain distinct. Their
  // provider start time still defines the paid duration in the archive.
  final start=e.estimatedStart??(platform=='douyu'?e.sentAt:null)??now;
  final seconds=(e.expiresAt?.difference(start).inMilliseconds??0).clamp(0,86400000);
  final args=StringBuffer('<sc ts="'+_timestamp(ms)+'" user="'+_xmlText(e.author,limit:192)+'"');
  if (platform=='bilibili' || platform=='douyu') {
    if (e.cents>0 && e.cents<=900719925474099) args.write(' price="'+(e.cents*10).toString()+'"');
  } else {
    final raw=e.gift?.total??e.amount;
    if (raw>0) args.write(' value="'+raw.toString()+'"');
  }
  args.write(' time="'+(seconds/1000).round().toString()+'"');
  if (e.priceLabel.isNotEmpty) {
    args.write(' pricetext="'+_xmlText(e.priceLabel,limit:96,compact:true)+'"');
  }
  return args.toString()+'>'+_xmlText(e.text)+'</sc>\n';
}

const _units=<String,(String,int)>{
  '元':('yuan',1000),'分':('fen',10),'金瓜子':('goldSeed',1),'银瓜子':('silverSeed',0),
  '钻':('diamond',100),'钻石':('diamond',100),'抖币':('douyinCoin',100),
  'AC币':('acCoin',100),'星币':('starCoin',10),'香蕉':('banana',0),'Bits':('bits',0),
  'Kicks':('kicks',0),'奶酪':('cheese',0),'星气球':('starBalloon',0),'爱心':('heart',0),
  '点':('point',0),'音符':('note',0),'红豆':('redBean',0),'六币':('sixCoin',0),
};

String _giftName(ChatEvent event) {
  final gift=event.gift!;
  if (gift.name.trim().isNotEmpty) return gift.name.trim();
  final words=event.text.replaceFirst(RegExp(r'^送出\s*'),'')
      .replaceFirst(RegExp(r'\s*×\s*\d+.*$',dotAll:true),'').trim();
  if (words.isNotEmpty && words.length<=160) return words;
  return gift.currency.isEmpty?'礼物':gift.currency;
}

String _recordGift(ChatEvent event,int ms,int count) {
  final gift=event.gift!;
  final name=_xmlText(_giftName(event),limit:160,compact:true);
  final who=_xmlText(event.author,limit:192);
  final line=StringBuffer('<gift ts="'+_timestamp(ms)+'" user="'+who+'" giftname="'+name+
      '" giftcount="'+count.toString()+'"');
  final piece=gift.unitPrice;
  // Some platforms report an exact whole-batch price, but no integral
  // unit price. Never attribute that amount to a partial or withdrawn row.
  if (piece==null && event.priceLabel.isNotEmpty && count==gift.count) {
    line.write(' pricetext="'+_xmlText(event.priceLabel,limit:96,compact:true)+'"');
  }
  if (piece!=null && piece>=0 && piece<=GiftDetail.maxExactCoins~/count) {
    final total=piece*count;
    final unit=_units[gift.currency];
    final factor=unit?.$2??0;
    if (total==0 || factor>0 && total<=GiftDetail.maxExactCoins~/factor) {
      line.write(' price="'+(total*factor).toString()+'"');
    }
    if (total>0) {
      line.write(' value="'+total.toString()+'" unit="'+(unit?.$1??'other')+'"');
      if (unit==null && gift.currency.isNotEmpty) {
        line.write(' currency="'+_xmlText(gift.currency,compact:true,limit:32)+'"');
      }
    }
  }
  return line.toString()+' />\n';
}

final class _RecordRow {
  _RecordRow(this.kind,this.at,this.body,ChatEvent event)
      :sender=event.senderId,delivery=event.id,
       weight=(body?.length??2304)+event.senderId.length+event.id.length;

  int weight;
  final ChatKind kind;
  final int at;
  final String sender,delivery;
  String? body;
  // Only pending XML rows retain provider IDs. Never write them to disk.
  Map<String,int>? _pieces;
  ChatEvent? _gift;
  int _units=0;

  int contribute(ChatEvent event,int delta) {
    _gift=event;
    _units+=delta;
    final key=event.id;
    if (key.isEmpty || key.length>512) return 0;
    final pieces=_pieces??=<String,int>{};
    final extra=pieces.containsKey(key)?0:key.length+48;
    pieces[key]=(pieces[key]??0)+delta;
    weight+=extra;
    return extra;
  }

  void settle() {
    body=_recordGift(_gift!,at,_units);
  }

  void supplement(ChatEvent update) {
    final previous=_gift;
    if (previous==null || update.id.isEmpty || _pieces?.containsKey(update.id)!=true) return;
    final filled=previous.fillGiftDetails(update);
    if (identical(previous,filled)) return;
    _gift=filled;
    if (body!=null) settle();
  }

  bool withdraw(ChatEvent command) {
    if (command.clearRoom) return true;
    if (command.gift?.seriesKey!=null) {
      final pending=_gift;
      return pending!=null && command.withdraws(pending);
    }
    if (command.id.isEmpty) return command.senderId.isNotEmpty && command.senderId==sender;
    if (_gift==null) return command.id==delivery;
    final units=_pieces?.remove(command.id);
    if (units==null) return false;
    weight-=command.id.length+48;
    _units-=units;
    if (_units<=0) return true;
    // This row may already have settled while an earlier combo kept the
    // queue open. Recompute its price and quantity before the next append.
    if (body!=null) settle();
    return false;
  }
}

final class _GiftRun {
  _GiftRun(this.last);
  int last;
  int total=0;
  _RecordRow? waiting;
  void settle() {
    waiting?.settle();
    waiting=null;
  }
}

/// Place an unfinished combo in its original position, then fill it once.
/// Busy rooms cannot hold an unlimited queue behind a long-running combo.
final class _TranscriptRows {
  _TranscriptRows(this.platform);
  final String platform;
  final _queue=ListQueue<_RecordRow>();
  final _runs=<(Object,String,String,String,String,int?),_GiftRun>{};
  int _weight=0;
  bool get heavy=>_queue.length>=2048 || _weight>=1048576;
  bool get full=>_queue.length>=4096 || _weight>=2097152;
  bool get empty=>_queue.isEmpty;
  void _append(_RecordRow row) {
    _queue.addLast(row);
    _weight+=row.weight;
  }

  void _withdraw(ChatEvent command) {
    final removed=<_RecordRow>{};
    _queue.removeWhere((row) {
      final before=row.weight;
      final drop=row.withdraw(command);
      _weight-=before-(drop?0:row.weight);
      if (!drop) return false;
      removed.add(row);
      return true;
    });
    if (removed.isEmpty) return;
    for (final run in _runs.values) {
      if (removed.contains(run.waiting)) run.waiting=null;
    }
    if (_queue.isEmpty) _weight=0;
  }

  void add(ChatEvent event,int ms,DateTime now) {
    switch (event.kind) {
      case ChatKind.deletion:
        _withdraw(event);
      case ChatKind.text:
        _append(_RecordRow(event.kind,ms,_recordText(event,ms,now.millisecondsSinceEpoch~/1000),event));
      case ChatKind.highlight:
        _append(_RecordRow(event.kind,ms,_recordHighlight(event,platform,ms,now),event));
      case ChatKind.gift:
        final detail=event.gift;
        if (detail==null) {
          // Text-only gift notices (for example Kuaishou) remain readable
          // without inventing a product, a count or a monetary value.
          _append(_RecordRow(ChatKind.text,ms,_recordText(event,ms,now.millisecondsSinceEpoch~/1000),event));
          return;
        }
        if (detail.count<=0 || detail.count>detail.quantityLimit) return;
        if (detail.detailsOnly) {
          // Also reach settled rows held behind an earlier pending combo.
          // Never recreate an already written or withdrawn delivery.
          for (final row in _queue) {
            if (row.kind==ChatKind.gift && row.sender==event.senderId) row.supplement(event);
          }
          return;
        }
        // Anonymous individual sends have no sound basis for combining.
        if (detail.combo.isEmpty && (detail.perDelivery ||
            detail.unitPrice==null && event.priceLabel.isNotEmpty ||
            event.senderId.isEmpty && event.author.isEmpty)) {
          // Keep a whole-batch quote on its own row. An identified delivery
          // can still be withdrawn until the pending row reaches disk.
          final row=_RecordRow(event.kind,ms,null,event);
          row.contribute(event,detail.count);
          row.settle();
          _append(row);
          return;
        }
        final running=detail.combo.isNotEmpty;
        final identity=running?(detail.seriesKey??detail.combo):event.senderId+'\u0000'+event.author;
        // A later notification may enrich the same series with its title,
        // recipient or price. Do not count the cumulative total again.
        final (Object,String,String,String,String,int?) key=running
            ? (identity,'','','',event.senderId,null) :
            (identity,_giftName(event),detail.receiver,detail.currency,detail.productId,detail.unitPrice);
        var run=_runs.remove(key);
        if (run!=null) {
          final gap=ms-run.last;
          if (gap>5000 || run.waiting!=null && ms-run.waiting!.at>=30000) run.settle();
          // Preserve both independent deliveries by starting a new XML
          // row before their combined count would lose precision.
          if (gap>GiftDetail.seriesGap.inMilliseconds ||
              !running && (gap>5000 || run.total>detail.quantityLimit-detail.count) ||
              running && !detail.summary && run.total>detail.count) {
            run.settle();
            run=null;
          }
        }
        run??=_GiftRun(ms);
        _runs[key]=run;
        if (_runs.length>256) _runs.remove(_runs.keys.first)?.settle();
        final value=running?detail.count:run.total+detail.count;
        if (value<=run.total) return;
        // A busy queue may have settled this group, or a filtered receipt
        // may never have reached this writer. Neither permits replaying
        // the previous total. Unresolved input retains the old counter path.
        final increase=value-run.total;
        final accepted=running?detail.seriesDelta:null;
        if (accepted!=null && accepted<=0) return;
        final delta=accepted!=null && accepted<increase?accepted:increase;
        run.last=ms;
        run.total=value;
        if (run.waiting==null) {
          final entry=_RecordRow(event.kind,ms,null,event);
          run.waiting=entry;
          _append(entry);
        }
        _weight+=run.waiting!.contribute(event,delta);
      default: return;
    }
  }

  ({String xml,int messages,int gifts,int highlights}) take(int ms,{required bool finish}) {
    final force=finish || heavy;
    _runs.removeWhere((_,run) {
      if (force || ms-run.last>=5000 || run.waiting!=null && ms-run.waiting!.at>=30000) run.settle();
      return finish || ms-run.last>GiftDetail.seriesGap.inMilliseconds;
    });
    final xml=StringBuffer();
    int messages=0,gifts=0,highlights=0;
    while (_queue.isNotEmpty && _queue.first.body!=null) {
      final row=_queue.removeFirst();
      _weight-=row.weight;
      xml.write(row.body);
      switch(row.kind) {
        case ChatKind.text: messages++;
        case ChatKind.gift: gifts++;
        case ChatKind.highlight: highlights++;
        default: break;
      }
    }
    if (_queue.isEmpty) _weight=0;
    return (xml:xml.toString(),messages:messages,gifts:gifts,highlights:highlights);
  }
}
