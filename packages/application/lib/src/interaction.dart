import 'dart:async';
import 'dart:convert';
import 'package:astra_contracts/astra_contracts.dart';

part 'local_catalog.dart';

final class LocalItem {
  const LocalItem(this.id,this.name,this.picture,this.cost,this.argb);
  final String id,name,picture;
  final int cost,argb;
  String get caption => picture + ' ' + name;
  static List<LocalItem> forSource(String platform) => [
    ...?_items[platform],..._items['generic']!,
  ];
  static LocalItem? lookup(String id) => _items.values.expand((r) => r).where((g) => g.id == id).firstOrNull;
  static String unit(String platform) => _units[platform] ?? '本地币';
  static Iterable<String> get platforms => _items.keys;
}

class LocalInteraction {
  LocalInteraction(this.library): journal = library as InteractionJournal;
  final Library library;
  final InteractionJournal journal;
  static const _prefix = 'localInteraction.';
  static int _serial = 0;
  static String _key() => DateTime.now().microsecondsSinceEpoch.toString() + '-' + (++_serial).toString();
  Object read(String key) => preferenceRules[_prefix + key]!.normalize(library.preference(_prefix + key));
  void configure(Json prefs) => journal.commitInteraction(prefs,const []);
  bool get enabled => read('enabled') == true;
  int get coins => read('coins') as int;
  int get xp => read('experience') as int;
  int get level => 1 + xp ~/ 500;
  List<String> get phrases => (read('phrases') as List).whereType<String>().toList();
  List<String> get recent => journal.records().where((r) => r.type == InteractionType.chat)
      .map((e) => e.text).toSet().take(5).toList();
  static const titles = {'listener':'听众','night_owl':'夜猫子','supporter':'应援者','guardian':'守护者'};
  String get nickname {
    final name = read('userName').toString().trim();
    return name.isEmpty ? '我' : name;
  }
  Json get style => {for (final key in preferenceRules.keys)
    if (key.startsWith(_prefix + 'danmaku')) key.substring(_prefix.length):read(key.substring(_prefix.length))};
  static String day(DateTime time) => time.toLocal().toIso8601String().substring(0,10);

  Json _today(DateTime now) {
    final raw = read('growthDay');
    if (raw is String && raw.isNotEmpty) {
      try {
        final saved = jsonDecode(raw);
        if (saved is Json && saved['day'] == day(now)) {
          int number(String key,int limit) => saved[key] is int ? (saved[key] as int).clamp(0,limit) : 0;
          return {'day':day(now),'checkedIn':saved['checkedIn'] == true,
            'watchedMs':number('watchedMs',86400000),'chatExp':number('chatExp',50),
            'watchExp':number('watchExp',300)};
        }
      } on FormatException { /* Older versions stored a date without counters. */ }
    }
    return {'day':day(now),'checkedIn':false,'watchedMs':0,'chatExp':0,'watchExp':0};
  }
  Json get today => _today(DateTime.now());

  InteractionRecord _record(InteractionType kind,Room? room,DateTime at,{String? id,
      String text = '',String gift = '',int count = 0,int points = 0,Json style = const {}}) {
    final safe = room != null && !const {'direct','file','replay','iptv'}.contains(room.id.source) &&
        room.id.value.length <= 256 && !RegExp(r'[/?\\#]').hasMatch(room.id.value);
    return InteractionRecord(id ?? _key(),at,kind,
      platform:safe ? room.id.source : '',roomId:safe ? room.id.value : '',
      label:safe && room.name.length <= 256 ? room.name : '',text:text,gift:gift,
      quantity:count,points:points,style:style);
  }

  void _award(Room? room,DateTime at,{int experience = 0,int credit = 0,Json? state,
      InteractionRecord? event}) {
    final before = xp, after = before + experience;
    if (coins + credit < 0) throw const Failure(Problem.unavailable,'本地币不足，请先增加余额');
    final entries = [
      ?event,
      if (after ~/ 500 > before ~/ 500) _record(InteractionType.level,room,at,count:1 + after ~/ 500),
    ];
    journal.commitInteraction({
      if (state != null) 'growthDay':jsonEncode(state),
      if (experience != 0) 'experience':after,
      if (credit != 0) 'coins':coins + credit,
    },entries);
  }

  void addCredit(int value) {
    if (!enabled || !const {500,2000,10000}.contains(value)) return;
    final now = DateTime.now();
    _award(null,now,credit:value,event:_record(InteractionType.recharge,null,now,points:value));
  }

  Room? _watching;
  Timer? _timer;
  DateTime? _since;

  void watching(Room? room) {
    if (_watching?.id == room?.id) return;
    _timer?.cancel();
    _tick();
    _watching = room;
    _since = null;
    if (room == null) return;
    _since = DateTime.now();
    _tick();
    _timer = Timer.periodic(const Duration(minutes:1),(_) => _tick());
  }

  void _tick() {
    // A full disk must not interrupt playback or cause a reward to be counted twice.
    try {
      _settle();
    } catch (_) {
      _since = DateTime.now();
    }
  }

  void _settle() {
    final room = _watching;
    final from = _since, now = DateTime.now();
    if (room == null || from == null) return;
    _since = now;
    if (!enabled || read('growthEnabled') != true) return;
    final gap = now.difference(from);
    if (gap.isNegative || gap > const Duration(minutes:5)) {
      _count(room,now,0);
    } else if (day(from) != day(now)) {
      final start = DateTime(now.year,now.month,now.day);
      _count(room,from,start.difference(from).inMilliseconds);
      _count(room,now,now.difference(start).inMilliseconds);
    } else {
      _count(room,now,gap.inMilliseconds);
    }
  }

  void _count(Room room,DateTime at,int milliseconds) {
    final state = _today(at);
    final checkIn = state['checkedIn'] != true;
    final watched = ((state['watchedMs'] as int) + milliseconds).clamp(0,86400000);
    final earned = (watched ~/ 600000 * 10).clamp(state['watchExp'] as int,300);
    final delta = earned - (state['watchExp'] as int);
    state['watchedMs'] = watched;
    state['watchExp'] = earned;
    state['checkedIn'] = true;
    _award(room,at,experience:delta + (checkIn ? 20 : 0),credit:delta * 2 + (checkIn ? 100 : 0),state:state);
  }

  InteractionRecord chat(Room room,String text) {
    final message = text.trim();
    if (!enabled || message.isEmpty || message.length > 2048) throw const Failure(Problem.unavailable,'请检查本地弹幕内容');
    final at = DateTime.now();
    final event = _record(InteractionType.chat,room,at,text:message,style:style);
    final state = _today(at);
    final earns = read('growthEnabled') == true && (state['chatExp'] as int) < 50;
    if (earns) state['chatExp'] = (state['chatExp'] as int) + 1;
    _award(room,at,experience:earns ? 1 : 0,state:earns ? state : null,event:event);
    return event;
  }

  InteractionRecord? _combo;
  DateTime? _last;
  RoomId? _comboRoom;
  void endCombo() { _combo = null; _last = null; _comboRoom = null; }
  void clear() { endCombo(); journal.clearInteractions(); }

  InteractionRecord sendGift(Room room,LocalItem item,int count) {
    if (!enabled || !const {1,10,66,520}.contains(count) ||
        !LocalItem.forSource(room.id.source).contains(item)) {
      throw const Failure(Problem.unsupported,'请重新选择本地礼物');
    }
    final now = DateTime.now(), previous = _combo, last = _last;
    final joined = previous != null && previous.gift == item.id && _comboRoom == room.id &&
        last != null && !now.isBefore(last) && now.difference(last) < const Duration(seconds:3);
    final total = count + (joined ? previous.quantity : 0);
    final record = _record(InteractionType.gift,room,joined ? previous.at : now,
      id:joined ? previous.key : null,gift:item.id,count:total,points:total * item.cost);
    _award(room,now,experience:item.cost * count,credit:-item.cost * count,event:record);
    _combo = record;
    _last = now;
    _comboRoom = room.id;
    return record;
  }

  String description(InteractionRecord record) => switch (record.type) {
    InteractionType.chat || InteractionType.legacy => record.text,
    InteractionType.gift => '送出 ' + (LocalItem.lookup(record.gift)?.caption ?? record.gift) + ' ×' + record.quantity.toString(),
    InteractionType.recharge => '增加 ' + record.points.toString() + ' 本地币',
    InteractionType.level => '升至 Lv.' + record.quantity.toString(),
  };

  ChatEvent display(InteractionRecord record,{bool earlier = false}) => ChatEvent(
    ChatKind.local,description(record),id:record.key,
    // Keep the nickname verbatim. The client labels the message in its
    // current language, including when the room restores earlier messages.
    author:nickname,replayed:earlier,
    color:LocalItem.lookup(record.gift)?.argb ?? (record.style['danmakuColor'] as int? ?? 0xffffff),
    userLevel:read('showLevelBadge') == true ? level : null,
    badge:read('showPlatformBadge') == true ? (titles[read('title')] ?? '') : '',
    localStyle:record.style,
  );

  Iterable<ChatEvent> restore(Room room) {
    if (!enabled || read('replayOnEnter') != true) return const [];
    final now = DateTime.now();
    final cutoff = now.subtract(const Duration(hours:24));
    return journal.records(room:room.id).where((e) => e.type == InteractionType.chat &&
        e.at.isAfter(cutoff) && e.at.isBefore(now)).take(20).toList().reversed.map((e) => display(e,earlier:true));
  }

  String exportRecords() => jsonEncode({'backupVersion':4,'settingsIncluded':false,
    'localEvents':{'events':[for (final item in journal.records()) item.data]}});
  void dispose() => watching(null);
}
