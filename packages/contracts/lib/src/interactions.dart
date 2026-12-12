part of '../astra_contracts.dart';

enum InteractionType { chat, gift, recharge, level, legacy }

/// Visible only on this client. Imported entries have no spending, growth
/// or playback side effects, and never contain a session cookie or media URL.
class InteractionRecord {
  const InteractionRecord(this.key,this.at,this.type,{
    this.platform = '',this.roomId = '',this.label = '',this.text = '',
    this.gift = '',this.quantity = 0,this.points = 0,this.style = const {},
  });
  final String key,platform,roomId,label,text,gift;
  final DateTime at;
  final InteractionType type;
  final int quantity,points;
  final Json style;

  Json get data => {
    'eventKey':key,'at':at.millisecondsSinceEpoch,'kind':type.name,
    if (platform.isNotEmpty) 'platform':platform,
    if (roomId.isNotEmpty) 'roomId':roomId,
    if (label.isNotEmpty) 'roomName':label,
    if (text.isNotEmpty) 'text':text,
    if (gift.isNotEmpty) 'giftId':gift,
    if (quantity != 0) 'count':quantity,
    if (points != 0) 'coins':points,
    if (style.isNotEmpty) 'style':jsonEncode(style),
  };

  static Json cleanStyle(Object? raw) {
    if (raw is String && raw.length <= 4096) {
      try { raw = jsonDecode(raw); } on FormatException { return const {}; }
    }
    if (raw is! Json) return const {};
    final style = <String,Object?>{};
    for (final entry in raw.entries) {
      final key = entry.key.replaceFirst(RegExp(r'^localInteraction\.'),'');
      if (!key.startsWith('danmaku')) continue;
      final value = preferenceRules['localInteraction.' + key]?.read(entry.value);
      if (value != null && (value is! String || value.length < 80)) style[key] = value;
    }
    return style;
  }

  static InteractionRecord? parse(Json row,String fallback) {
    String field(String key,[int limit = 256]) {
      final raw = row[key];
      return raw is String && raw.length <= limit && !raw.contains('\u0000') ? raw : '';
    }
    int number(String key) => row[key] is int ? (row[key] as int).clamp(0,9007199254740991) : 0;
    final timestamp = number('at');
    final type = InteractionType.values.asNameMap()[field('kind')];
    if (timestamp <= 0 || type == null ||
        timestamp > DateTime.now().add(const Duration(days:1)).millisecondsSinceEpoch) return null;
    final text = field('text',2048);
    final id = field('giftId',80);
    if (type == InteractionType.gift && !RegExp(r'^[a-zA-Z0-9_.-]{1,80}$').hasMatch(id) ||
        (type == InteractionType.chat || type == InteractionType.legacy) && text.trim().isEmpty) return null;
    final source = field('platform',48).toLowerCase();
    final rid = field('roomId');
    final inRoom = RegExp(r'^[a-z0-9_.-]+$').hasMatch(source) &&
        !const {'direct','file','iptv','replay'}.contains(source) &&
        rid.isNotEmpty && !RegExp(r'[/?\\#]').hasMatch(rid);
    final inputKey = field('eventKey',96);
    return InteractionRecord(
      RegExp(r'^[a-zA-Z0-9_.-]{1,96}$').hasMatch(inputKey) ? inputKey : fallback,
      DateTime.fromMillisecondsSinceEpoch(timestamp),type,
      text:text,gift:id,quantity:number('count'),points:number('coins'),
      platform:inRoom ? source : '',roomId:inRoom ? rid : '',label:inRoom ? field('roomName') : '',
      style:cleanStyle(row['style']),
    );
  }
}

abstract interface class InteractionJournal {
  List<InteractionRecord> records({RoomId? room,int limit = 2000});
  void commitInteraction(Json preferences,Iterable<InteractionRecord> records);
  void clearInteractions();
}
