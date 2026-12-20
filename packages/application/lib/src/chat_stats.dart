import 'package:astra_contracts/astra_contracts.dart';

/// A prospective window does not retain the full text of high volume chat.
final class MessageCount {
  MessageCount(this.start,{this.end,String keyword = ''}): filter = keyword.trim().toLowerCase();
  // Choose the current local interval when already inside it (including
  // yesterday's overnight interval), otherwise the next one. Never backfill.
  factory MessageCount.interval(DateTime now,{required int startMinute,
      required int endMinute,String keyword=''}) {
    if (startMinute<0 || startMinute>=1440 || endMinute<0 || endMinute>=1440) {
      throw ArgumentError('统计时间超出范围');
    }
    DateTime local(int days,int minute)=>DateTime(
        now.year,now.month,now.day+days,minute~/60,minute%60);
    final across=endMinute<=startMinute;
    for (final day in [-1,0,1,2]) {
      final begin=local(day,startMinute);
      final finish=local(day+(across?1:0),endMinute);
      if (finish.isAfter(now) && finish.isAfter(begin)) {
        return MessageCount(begin.isAfter(now)?begin:now,end:finish,keyword:keyword);
      }
    }
    throw StateError('本地时间段无效');
  }

  final DateTime start;
  DateTime? end;
  final String filter;
  int arrived = 0, admitted = 0, blocked = 0;
  int queueOverflow=0,burstTrimmed=0,giftThrottled=0;
  void giftLimited(ChatEvent item,DateTime at) {
    if (within(at) && _match(item)) giftThrottled++;
  }

  /// Count only explicit local losses, never infer a network loss from
  /// differences between these counters or from withdrawn/merged messages.
  void omitted(ChatEvent item,DateTime at,{required bool beforeList}) {
    if(item.kind==ChatKind.local || item.kind==ChatKind.system ||
        !within(at) || !_match(item))return;
    if(beforeList) { queueOverflow++; } else { burstTrimmed++; }
  }
  final Map<ChatKind,int> byKind = {};
  bool within(DateTime now) => !now.isBefore(start) && (end == null || now.isBefore(end!));
  bool _match(ChatEvent item) => !item.replayed &&
      (item.kind==ChatKind.text || item.kind==ChatKind.gift || item.kind==ChatKind.highlight) &&
      (filter.isEmpty || item.text.toLowerCase().contains(filter) || item.author.toLowerCase().contains(filter));

  void received(ChatEvent item,DateTime now,{required bool filtered}) {
    if (!within(now) || !_match(item)) return;
    arrived++;
    if (filtered) blocked++;
    byKind.update(item.kind,(n) => n+1,ifAbsent:() => 1);
  }
  void listed(ChatEvent item,DateTime now) {
    if (within(now) && _match(item)) admitted++;
  }
}

class ChatPolicy {
  ChatPolicy(this.store);
  final Library? store;
  bool auto = true,managed = false;
  int? periodic,countdown,daily;
  void setting(String name,Object value) {
    store?.setPreference(name,value);
    reload();
  }
  int tries = 4, delay = 2, idle = 0;
  void reload() {
    int read(String key,int fallback,int min,int max) {
      final value = store?.preference(key);
      return value is int ? value.clamp(min,max) : fallback;
    }
    managed = store?.preference('danmakuConnectionManaged') == true;
    auto = managed ? store?.preference('danmakuConnectionRetryEnabled') == true : true;
    tries = managed ? read('danmakuConnectionRetryCount',3,1,20) : 4;
    delay = managed ? read('danmakuConnectionRetrySeconds',15,5,300) : 2;
    periodic = managed && store?.preference('danmakuConnectionPeriodicEnabled') == true
        ? read('danmakuConnectionPeriodicSeconds',600,60,86400) : null;
    countdown = managed && store?.preference('danmakuConnectionCountdownEnabled') == true
        ? read('danmakuConnectionCountdownSeconds',600,10,86400) : null;
    daily = managed && store?.preference('danmakuConnectionDailyEnabled') == true
        ? read('danmakuConnectionDailyMinute',0,0,1439) : null;
    idle = managed && store?.preference('chat.checkQuiet') == true ? read('chat.quietSeconds',180,60,1800) : 0;
  }
}
