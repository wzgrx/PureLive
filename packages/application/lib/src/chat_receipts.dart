import 'package:astra_contracts/astra_contracts.dart';

/// Count only explicit rejections. A heartbeat, a replayed message or a
/// socket opening is not a confirmed channel join. Each player and recording
/// owns its own counter across retries, even when they share a provider.
final class ChatJoinBudget {
  int _refused=0;
  void reset()=>_refused=0;
  bool exhausted(Failure failure) {
    final limit=failure.joinRetryLimit;
    if (limit==null) return false;
    return ++_refused>limit;
  }
}

typedef _GiftReceipt=({_Series series,int quantity,String batch,String sender});

/// One room or recording owns a window across its reconnects. Do not use a
/// global cache: IDs and combo numbers may be reused by another broadcast.
final class ChatReceipts {
  ChatReceipts({required this.capacity,required this.maxSeries});

  /// The number of visible rows is a UI limit. A single CC batch, or a
  /// rebuilt visitor list, can outlive the 60 rows shown in a wall cell.
  /// Keep IDs across reconnects without expanding rows or active series.
  factory ChatReceipts.forSession(String source,int visible) {
    final window=visible*4;
    final extended=source=='cc' || source=='jdlive' || source=='tiktok';
    return ChatReceipts(capacity:extended && window<1024?1024:window,maxSeries:visible);
  }
  final int capacity,maxSeries;
  final _clock=Stopwatch()..start();
  final _received=<(ChatKind,String),_GiftReceipt?>{};
  // A burst of ordinary chat must not evict an individual send while its
  // combo is still active. Keep this separate window bounded as well.
  final _deliveries=<(ChatKind,String),_GiftReceipt?>{};
  final _withdrawn=<String>{};
  final _running=<(String,String),_Series>{};
  // Window pressure may drop a hot entry before its provider stops
  // publishing cumulative values. Retain its existing receipt (no copy)
  // for at most the receipt window, including runs without delivery IDs.
  final _recent=<(String,String),_Series>{};

  _Series? _lookup((String,String) key)=>_running[key]??_recent[key];

  void _forget((String,String) key) {
    _running.remove(key);
    _recent.remove(key);
  }

  void _track((String,String) key,_Series series,int now) {
    _forget(key);
    _running[key]=series;
    if (_running.length<=maxSeries) return;
    final oldest=_running.keys.first;
    final prior=_running.remove(oldest)!;
    // Moving a late batch into this index must not prolong its lifetime.
    bool expired(_Series s)=>now-s.last>(s.perDelivery || s.reported!=null
        ?GiftDetail.deliveryGap:GiftDetail.seriesGap).inMilliseconds;
    while (_recent.isNotEmpty && expired(_recent.values.first)) {
      _recent.remove(_recent.keys.first);
    }
    if (!expired(prior)) _recent[oldest]=prior;
    if (_recent.length>capacity) _recent.remove(_recent.keys.first);
  }
  int _serial=0;

  void clear() {
    _received.clear();
    _deliveries.clear();
    _withdrawn.clear();
    _running.clear();
    _recent.clear();
    _serial=0;
    _clock.reset();
  }

  void _remember((ChatKind,String) key,_Series? entry,[int quantity=0,String batch='',String sender='']) {
    if (key.$2.isEmpty) return;
    final window=entry?.perDelivery==true?_deliveries:_received;
    window.remove(key);
    window[key]=entry==null?null:(series:entry,quantity:quantity,batch:batch,sender:sender);
    if (window.length>capacity) window.remove(window.keys.first);
  }

  // A withdrawal can precede the delivery (or its larger combo update)
  // during reconnection. Retain IDs only within this programme's window.
  // A sender-level clear never bans future messages from the same user.
  void withdraw(ChatEvent command) {
    if (command.kind!=ChatKind.deletion) return;
    final id=command.id;
    if (id.isNotEmpty && id.length<=512) {
      _withdrawn.remove(id);
      _withdrawn.add(id);
      if (_withdrawn.length>capacity) _withdrawn.remove(_withdrawn.first);
    }
    if (command.clearRoom) {
      _running.clear();
      _recent.clear();
    } else if (id.isEmpty && command.senderId.isNotEmpty) {
      _running.removeWhere((key,_)=>key.$1==command.senderId);
      _recent.removeWhere((key,_)=>key.$1==command.senderId);
    }
    // A single delivery can be one of several IDs in a running series.
    // Preserve its highest count so older updates cannot restart it.
  }

  ChatEvent? accept(ChatEvent event) {
    if (event.id.isNotEmpty && _withdrawn.contains(event.id)) return null;
    final id=(event.kind,event.id);
    final receipt=event.kind==ChatKind.gift?(_deliveries[id]??_received[id]):null;
    final seen=event.id.isNotEmpty && (receipt!=null || _received.containsKey(id));
    final gift=event.gift;
    if (event.kind!=ChatKind.gift || gift==null || gift.combo.isEmpty || event.replayed) {
      if (seen) return null;
      _remember(id,null);
      return event;
    }

    final counter=gift.comboTotal;
    // Both Xiaohongshu gift presentations may report the same transaction.
    // Check it before interpreting a lower counter as a fresh series.
    if (counter!=null && seen) return null;
    final now=_clock.elapsedMilliseconds;
    var identity=(event.senderId,gift.combo);
    final previous=receipt?.series;
    final knownBatch=receipt?.batch??'';
    final knownSender=receipt?.sender??'';
    final batch=gift.batch.isEmpty?knownBatch:gift.batch;
    final sender=event.author.isEmpty?knownSender:event.author;
    final batchAdded=gift.perDelivery && seen && knownBatch.isEmpty && gift.batch.isNotEmpty;
    if (gift.count<=0 || gift.count>gift.quantityLimit) return null;
    // A fuller copy of the same delivery can supply the previously missing
    // batch. Do not merge two explicit batches or different products. Keep
    // the display key stable for the list, overlay and in-flight transcript.
    if (seen && gift.perDelivery) {
      if (previous==null || previous.product!=gift.productId || previous.scope!=gift.deliveryScope ||
          knownBatch.isNotEmpty && knownBatch!=batch ||
          knownSender.isNotEmpty && knownSender!=sender ||
          previous.lookup!=gift.combo && gift.deliveryScope.isEmpty ||
          !identical(_lookup((event.senderId,previous.lookup)),previous) ||
          now-previous.last>GiftDetail.deliveryGap.inMilliseconds) return null;
      if (batchAdded && previous.deliveries==1 && previous.batch.isEmpty) {
        final occupied=_lookup(identity);
        if (previous.lookup!=gift.combo &&
            (occupied==null || now-occupied.last>GiftDetail.deliveryGap.inMilliseconds)) {
          _forget((event.senderId,previous.lookup));
          previous.lookup=gift.combo;
          _track(identity,previous,now);
        }
        previous.batch=batch;
      }
      // A serial already in a separate line never takes over an occupied
      // batch, even if its own quantity grows after that batch expires.
      identity=(event.senderId,previous.lookup);
    }
    final prior=_lookup(identity);
    final gap=gift.perDelivery || counter!=null?GiftDetail.deliveryGap:GiftDetail.seriesGap;
    final previousCounter=prior?.reported;
    final restarted=counter!=null && previousCounter!=null && event.id.isNotEmpty &&
        counter<=previousCounter;
    final active=prior==null || restarted || now-prior.last>gap.inMilliseconds ? null : prior;
    if (active!=null && active.perDelivery!=gift.perDelivery) return null;
    if (gift.perDelivery && active!=null && (active.scope!=gift.deliveryScope ||
        active.product!=gift.productId ||
        active.batch.isNotEmpty && batch.isNotEmpty && active.batch!=batch)) return null;
    // The same delivery can be updated with a larger cumulative total. An
    // ID from an earlier series must not revive it or update the new one.
    if (seen && (active==null || !identical(previous,active))) return null;
    final series=active ?? _Series(++_serial,now,gift);
    final int units;
    if (counter!=null) {
      // The counter can include sends made before joining. A whole-series
      // total or an unidentified delivery must not be added a second time.
      final sum=counter==gift.count || event.id.isEmpty?gift.count:series.highest+gift.count;
      // A platform counter can include the current transaction. Never
      // discard that exact counter when inferring a larger sum overflows.
      units=counter>sum || sum>gift.quantityLimit?counter:sum;
    } else {
      // A larger copy of the same CC delivery contributes its delta.
      units=gift.perDelivery?series.highest+gift.count-(receipt?.quantity??0):gift.count;
    }
    if (units>gift.quantityLimit) return null;
    if (units<=series.highest) {
      if (gift.perDelivery) {
        if (receipt==null) return null;
        // Even when an anonymous sender keeps the same lookup key, the
        // first known batch belongs to this serial. A correction cannot
        // replace its high-water mark or keep the five-second window alive.
        if (batchAdded || knownSender!=sender) {
          _deliveries[id]=(series:series,quantity:receipt.quantity,batch:batch,sender:sender);
        }
        if (!batchAdded && !series.needsDetails(event,gift)) return null;
        return series.delivery(event,gift,batch,amend:true);
      }
      // An out-of-order summary is still a known delivery if replayed later.
      _remember(id,series);
      return null;
    }
    if (!seen) series.deliveries++;
    series.reported=counter;
    final delta=units-series.highest;
    series.highest=units;
    series.last=now;
    _track(identity,series,now);
    _remember(id,series,gift.count,batch,gift.perDelivery?sender:'');
    // The list, flying gift timer and XML writer now refer to exactly this
    // run, even if a later run uses the same sender and provider combo key.
    if (gift.perDelivery) return series.delivery(event,gift,batch,delta:delta,correction:seen);
    final label=counter==null || units==gift.count?event.text:'送出 '+gift.name+' ×'+units.toString();
    return event.withGift(gift.inSeries(series.number,total:units,seriesKey:series.displayKey,seriesDelta:delta),label);
  }
}

final class _Series {
  _Series(this.number,this.last,GiftDetail first)
      :stable=first.combo,lookup=first.combo,batch=first.batch,scope=first.deliveryScope,
       product=first.productId,perDelivery=first.perDelivery;
  final bool perDelivery;
  final Object displayKey=Object();
  final int number;
  final String stable,scope,product;
  String lookup,batch;
  int last;
  int? reported;
  int highest=0,deliveries=0;
  bool _explicit=false,_shownIcon=false;
  String _title='',_sender='',_recipient='';
  Uri? _icon;

  // A temporary image on an earlier receipt may no longer be present on
  // the displayed one. Only a reusable image can complete a later receipt.
  bool needsDetails(ChatEvent event,GiftDetail gift) {
    final icon=gift.icon;
    return _sender.isEmpty && event.author.isNotEmpty ||
        _recipient.isEmpty && gift.receiver.isNotEmpty ||
        _title.isEmpty && !gift.unnamed || !_explicit && gift.hasLabel && gift.name.isNotEmpty ||
        _icon==null && icon!=null && (!_shownIcon || !icon.hasQuery && !icon.hasFragment);
  }

  ChatEvent delivery(ChatEvent event,GiftDetail gift,String batchId,{int delta=0,bool amend=false,bool correction=false}) {
    // Only this active run survives a transport reconnect. No product
    // dictionary or temporary artwork URL crosses that boundary.
    final fillOnly=amend || correction;
    if (gift.hasLabel && (!fillOnly || !_explicit || _title.isEmpty) && gift.name.isNotEmpty) {
      _explicit=true;
      _title=gift.name;
    } else if (!gift.unnamed && _title.isEmpty) {
      _title=gift.name;
    }
    if (event.author.isNotEmpty && (_sender.isEmpty || !fillOnly)) _sender=event.author;
    if (gift.receiver.isNotEmpty && (_recipient.isEmpty || !fillOnly)) _recipient=gift.receiver;
    final icon=gift.icon;
    if (icon!=null && !icon.hasQuery && !icon.hasFragment && (_icon==null || !fillOnly)) _icon=icon;
    final title=_title.isEmpty?gift.name:_title;
    final merged=gift.inSeries(number,total:highest,amend:amend,stable:stable,
        seriesKey:displayKey,seriesDelta:delta,resolvedBatch:batchId,title:title,recipient:_recipient,
        artwork:fillOnly?(_icon??icon):(icon??_icon),explicitTitle:_explicit);
    _shownIcon=merged.icon!=null || amend && _shownIcon;
    return event.withGift(merged,'送出 '+title+' ×'+highest.toString(),sender:_sender);
  }
}
