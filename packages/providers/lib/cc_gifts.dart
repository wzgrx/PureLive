part of 'astra_providers.dart';

/// A small observation window per connection. No global catalog is implied.
/// Only distinct, receiver-checked notifications can confirm a missing label.
/// A specific value always wins; conflicts disable reuse for that field.
final class _CcGiftBook {
  // The public notice can literally say "礼物". Keep it as display text
  // when nothing else is known, but allow a fuller delivery to name it.
  static bool named(String sku,String title) =>
      title.isNotEmpty && title!='礼物' && title!='礼物 '+sku;

  final _items=<String,_CcGiftObservation>{};
  // Provider summaries may omit the sender, receiver or gift artwork after
  // the first delivery. Only reuse explicit fields from this run; never
  // elevate these to evidence for a different combo or another connection.
  final _combos=<String,_CcCombo>{};
  final _deliveries=<String,_CcDelivery>{};
  late final _clock=Stopwatch()..start();

  _CcCaption? caption({required String chain,required String scope,required String batch,required int count,
      required String sku,required String serial,required String title,
      required String sender,required String receiver,required Uri? icon}) {
    final explicit=named(sku,title);
    final now=_clock.elapsedMilliseconds;
    final gap=GiftDetail.deliveryGap.inMilliseconds;
    // Moving a serial to its newly reported batch does not renew the run.
    // After a move, insertion order alone is no longer an expiry order.
    _CcCombo? active(String key) {
      final entry=_combos[key];
      if (entry==null || now-entry.run.last<=gap) return entry;
      _combos.remove(key);
      return null;
    }
    final previous=serial.isEmpty?null:_deliveries[serial];
    var earlier=active(chain);
    if (previous!=null) {
      final original=previous.run;
      if (scope!=original.scope ||
          previous.batch.isNotEmpty && batch.isNotEmpty && previous.batch!=batch ||
          previous.sender.isNotEmpty && sender.isNotEmpty && previous.sender!=sender ||
          !original.evicted && now-original.last>gap) return null;
      final origin=active(original.chain);
      // Capacity eviction alone does not prove expiry. Let the room or
      // recording check its own history without learning from this copy.
      if (origin==null || !identical(origin.run,original)) {
        final known=describe(sku,'',title,icon);
        return (name:known.name,sender:sender,receiver:receiver,icon:known.icon);
      }
      // Never take over an occupied batch. A copy with no batch keeps
      // the verified association of its original delivery.
      if (original.chain!=chain && previous.batch.isEmpty && batch.isNotEmpty && earlier==null) {
        _combos.remove(original.chain);
        original.chain=chain;
      }
      earlier=origin;
    }
    final known=describe(sku,serial,title,icon);
    if (chain.isEmpty) {
      return (name:known.name,sender:sender,receiver:receiver,icon:known.icon);
    }
    final details=earlier?.fields;
    final author=sender.isNotEmpty?sender:previous?.sender??'';
    final fields=(
      name:explicit?title:details?.name??'',
      sender:author.isEmpty?details?.sender??'':author,
      receiver:receiver.isEmpty?details?.receiver??'':receiver,
      icon:icon!=null && !icon.hasQuery && !icon.hasFragment?icon:details?.icon,
    );
    // A distinct delivery of the same quantity extends the run. A second
    // copy from the other service may only fill missing fields.
    final grows=previous==null || count>previous.count;
    final run=earlier?.run??_CcRun(scope,chain,now);
    if (serial.isNotEmpty) {
      if (grows) _deliveries.remove(serial);
      // A nickname inherited from another send is display context only.
      // Recording it against this serial would reject a later, fuller copy
      // (including a larger quantity) as a conflicting sender.
      _deliveries[serial]=(run:run,count:previous!=null && previous.count>count?previous.count:count,
        batch:batch.isNotEmpty?batch:previous?.batch??'',sender:author);
      if (_deliveries.length>1024) _deliveries.remove(_deliveries.keys.first);
    }
    if (grows) {
      _combos.remove(run.chain);
      run.last=now;
    }
    if (previous!=null && earlier!=null) {
      // Earlier serials can fill holes, but cannot overwrite the latest
      // sender, recipient or artwork even if the quantity was corrected.
      final saved=earlier.fields;
      _combos[run.chain]=_CcCombo(run,(
        name:saved.name.isEmpty?fields.name:saved.name,
        sender:saved.sender.isEmpty?fields.sender:saved.sender,
        receiver:saved.receiver.isEmpty?fields.receiver:saved.receiver,
        icon:saved.icon??fields.icon,
      ));
    } else {
      _combos[run.chain]=_CcCombo(run,fields);
    }
    if (_combos.length>256) {
      final removed=_combos.remove(_combos.keys.first)!.run;
      removed.evicted=now-removed.last<=gap;
    }
    // ChatReceipts also checks a serial's sender before merging the visible
    // series. It retains the last displayed nickname when this one is absent.
    return (name:fields.name.isEmpty?known.name:fields.name,
      sender:serial.isEmpty?fields.sender:author,
      receiver:fields.receiver,icon:icon??fields.icon??known.icon);
  }

  static final _product=RegExp(r'^[1-9][0-9]{0,19}$');
  // A public sale ID can be a string. Display a plain identifier like the
  // original gift fallback, without learning a catalog entry for that code.
  static final _displayCode=RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$');

  ({String name,Uri? icon}) describe(String sku,String serial,String label,Uri? icon) {
    final numbered=_product.hasMatch(sku);
    final fallback=sku!='0' && _displayCode.hasMatch(sku)?'礼物 '+sku:'礼物';
    if (!numbered) return (name:label.isEmpty?fallback:label,icon:icon);
    final explicit=named(sku,label);
    var item=_items[sku];
    final artwork=icon!=null && !icon.hasQuery && !icon.hasFragment?icon:null;
    if (serial.isNotEmpty && (explicit || artwork!=null)) {
      if (item==null && _items.length>=256) _items.remove(_items.keys.first);
      item=_items.putIfAbsent(sku,_CcGiftObservation.new);
      if (explicit) item.name.observe(serial,label);
      if (artwork!=null) item.icon.observe(serial,artwork);
    }
    return (name:explicit?label:item?.name.confirmed??(label.isEmpty?fallback:label),
        icon:icon??item?.icon.confirmed);
  }
}

typedef _CcCaption=({String name,String sender,String receiver,Uri? icon});
typedef _CcDelivery=({_CcRun run,int count,String batch,String sender});

// Retain the shared clock with a serial, not the group's pictures or
// labels. A genuine follow-up send advances all its siblings together.
final class _CcRun {
  _CcRun(this.scope,this.chain,this.last);
  final String scope;
  String chain;
  int last;
  bool evicted=false;
}

final class _CcCombo {
  const _CcCombo(this.run,this.fields);
  final _CcRun run;
  final _CcCaption fields;
}

final class _CcGiftObservation {
  final name=_CcAgreement<String>();
  final icon=_CcAgreement<Uri>();
}

final class _CcAgreement<T extends Object> {
  T? _first,confirmed;
  String? _serial;
  bool _conflict=false;

  void observe(String serial,T value) {
    if (_conflict) return;
    if (_first==null) {
      _first=value;
      _serial=serial;
    } else if (_first!=value) {
      _conflict=true;
      _first=null;
      _serial=null;
      confirmed=null;
    } else if (_serial!=serial) {
      confirmed=value;
      _serial=null;
    }
  }
}
