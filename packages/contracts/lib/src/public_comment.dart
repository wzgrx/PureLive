part of '../astra_contracts.dart';

/// The public-page host and its subscribers must agree on which projected
/// entries are actually messages. Never treat a counter, an old snapshot,
/// an empty name alone, or a product card as a subscription confirmation.
abstract final class PublicComment {
  static final _digits=RegExp(r'^[1-9]\d{0,24}$');
  static final _sender=RegExp(r'^[a-zA-Z0-9_-]{1,96}$');
  static final _controls=RegExp(r'[\x00-\x1f\x7f]');

  static String _field(Object? input,int limit) {
    if (input is! String || input.length>limit*2) return '';
    final value=input.trim();
    if (value.length>limit && value.runes.length>limit) return '';
    return value;
  }

  static String _key(Object? raw,bool shortVideo) {
    final key=_field(raw,150);
    if (key.isEmpty || key=='0' || _controls.hasMatch(key)) return '';
    return shortVideo && _digits.hasMatch(key)?'tiktok:'+key:key;
  }

  /// Direct confirmations name a single programme. A rendered counter or
  /// a mounted list is not a delivery. JD uses the broadcast itself as its
  /// room number. TikTok keeps a stable presenter and rotates broadcasts.
  static bool confirmsDelivery(String site,String room,String? occurrence,Json page) {
    final view=page['view'],show=page['broadcast'];
    if (page['room']!=room || page['site']!=site || view is! int || view<=0) return false;
    if (site=='jdlive') {
      return page['kind']=='ready' && _digits.hasMatch(room) &&
          (occurrence==null || occurrence.isEmpty || occurrence==room) &&
          page['entered']==room && show==room;
    }
    return site=='tiktok' && (page['kind']=='ready' || page['kind']=='serverClosed') &&
        occurrence!=null && _digits.hasMatch(occurrence) && page['entered']==occurrence &&
        (show==null || show=='' || show==occurrence);
  }

  static ChatEvent? read(ChatBroadcast programme,Json item) {
    final source=programme.room.source;
    final shortVideo=source=='tiktok';
    if (!shortVideo && source!='jdlive') return null;
    final actual=item['show'];
    if (actual!=null && actual!='' && (actual is! String || !_digits.hasMatch(actual) ||
        programme.occurrence.isNotEmpty && actual!=programme.occurrence ||
        !shortVideo && actual!=programme.room.value)) return null;
    final key=_key(item['id'],shortVideo);
    if (item['removed']==true) {
      return key.isEmpty?null:ChatEvent(ChatKind.deletion,'',id:key);
    }
    final broadcaster=!shortVideo && item['anchor']==true;
    final name=_field(item['author'],shortVideo?256:160);
    final body=_field(item['text'],shortVideo?8192:2048);
    if (body.isEmpty || name.isEmpty && !broadcaster && item['explicit']!=true) return null;
    final user=_field(item['user'],96);
    final valid=user!='0' && (shortVideo?_digits:_sender).hasMatch(user);
    final stamp=item['sent'];
    final sent=stamp is int && stamp>0 && stamp<=8640000000000000
        ?DateTime.fromMillisecondsSinceEpoch(stamp,isUtc:true):null;
    return ChatEvent(ChatKind.text,body,author:broadcaster?'主播':name,
        senderId:broadcaster?programme.anchor:valid?user:'',id:key,
        sentAt:sent,replayed:item['history']==true);
  }
}
