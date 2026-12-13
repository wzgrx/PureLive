import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';
import 'chat_filter.dart';
import 'chat_stats.dart';

enum ChatStatus { idle, starting, active, reconnecting, unavailable }

/// Owns a room's chat independently of its rotating media URLs.
class ChatSession {
  ChatSession(this.refresh, this.show, {this.capacity = 300, this.flyGifts, this.filter, this.showEvent,this.retract,Library? preferences}) : policy = ChatPolicy(preferences) {
    policy.reload();
    if (capacity < 1) throw ArgumentError.value(capacity);
  }
  final void Function() refresh;
  final void Function(String) show;
  final int capacity;
  final ChatPolicy policy;
  final sessionCount = MessageCount(DateTime.now());
  MessageCount? measuring;
  DateTime? lastEvent,retryAt,_startedAt;
  int _anonymous = 0;
  int get attempts => _attempts;
  Timer? _silence,_scheduled;
  final _plans = <String,DateTime>{};
  bool _usedCountdown = false, _terminal = false;
  DateTime? get nextPlan {
    if (_plans.isEmpty) return retryAt;
    final times = [..._plans.values,?retryAt]..sort();
    return times.first;
  }

  DateTime _tomorrow(DateTime now,int minute) {
    final today = DateTime(now.year,now.month,now.day,minute ~/ 60,minute%60);
    return today.isAfter(now) ? today :
        DateTime(now.year,now.month,now.day+1,minute ~/ 60,minute%60);
  }

  void _schedule({String? changed}) {
    _scheduled?.cancel();
    if (!policy.managed || _closed || _terminal || _room == null) {
      _plans.clear();
      return;
    }
    final now = DateTime.now();
    void set(String key,int? value) {
      if (value == null) { _plans.remove(key); return; }
      if (_plans.containsKey(key) && changed != null && !changed.contains(key)) return;
      _plans[key] = key == 'Daily' ? _tomorrow(now,value) : now.add(Duration(seconds:value));
    }
    set('Periodic',policy.periodic);
    set('Countdown',_usedCountdown ? null : policy.countdown);
    set('Daily',policy.daily);
    _armPlans();
  }

  void _armPlans() {
    _scheduled?.cancel();
    if (_closed || _terminal || _room == null || _plans.isEmpty) return;
    final next = (_plans.values.toList()..sort()).first;
    _scheduled = Timer(next.difference(DateTime.now()),_wakePlans);
  }

  void _wakePlans() {
    if (_closed || _terminal || _room == null) return;
    final now = DateTime.now();
    bool due = false;
    for (final entry in _plans.entries.toList()) {
      if (entry.value.isAfter(now)) continue;
      if (entry.key == 'Daily' && now.difference(entry.value) > const Duration(minutes:1)) {
        _plans[entry.key] = _tomorrow(now,policy.daily!);
        continue;
      }
      if (state == ChatStatus.starting || state == ChatStatus.reconnecting) {
        _scheduled = Timer(const Duration(seconds:2),_wakePlans);
        return;
      }
      _plans.remove(entry.key);
      if (entry.key == 'Countdown') _usedCountdown = true;
      due = true;
    }
    _schedule(changed:'fired');
    if (due) connect();
  }
  void Function(Object)? _endNow;
  void _scheduleWatchdog() {
    _silence?.cancel();
    if (!policy.auto || policy.idle <= 0 || _closed || _endNow == null) return;
    _silence = Timer.periodic(const Duration(seconds:10),(_) {
      final when = lastEvent ?? _startedAt;
      if (when == null || DateTime.now().difference(when).inSeconds < policy.idle) return;
      _endNow?.call(const Failure(Problem.transport,'已达到设置的无消息时长'));
    });
  }

  void refreshPolicy([String? changed]) {
    policy.reload();
    if (changed?.contains("Countdown") == true) _usedCountdown = false;
    _schedule(changed:changed);
    _scheduleWatchdog();
    if ((!policy.auto || _attempts > policy.tries) && state == ChatStatus.reconnecting) {
      _retry?.cancel();
      retryAt = null;
      state = ChatStatus.unavailable;
    }
    refresh();
  }

  void _count(ChatEvent e,bool blocked) {
    if (e.kind == ChatKind.local || e.kind == ChatKind.system) return;
    final at = DateTime.now();
    sessionCount.received(e,at,filtered:blocked);
    measuring?.received(e,at,filtered:blocked);
  }
  final ChatFilter? filter;
  final void Function(ChatEvent)? showEvent;
  final void Function(ChatEvent)? retract;
  void _fly(ChatEvent event) {
    final rich = showEvent;
    if (rich == null) { show(event.text); } else { rich(event); }
  }
  final bool Function()? flyGifts;
  final _giftWindow=ListQueue<Duration>();
  final _giftClock=Stopwatch();
  final _summaries=<(String,String),({ChatEvent last,Duration at,int shown})>{};
  Timer? _giftTimer;

  void clearFlyingGifts() {
    _giftTimer?.cancel();
    _giftTimer=null;
    _summaries.clear();
    _giftWindow.clear();
    _giftClock..stop()..reset();
  }

  bool _sendGift(ChatEvent event,Duration now) {
    while (_giftWindow.isNotEmpty && now-_giftWindow.first>=const Duration(seconds:1)) {
      _giftWindow.removeFirst();
    }
    if (_giftWindow.length>=3 || event.text.length>300 || event.gift==null ||
        event.gift!.tier==GiftTier.regular) return false;
    _giftWindow.addLast(now);
    _fly(event);
    return true;
  }

  void _giftFlight(ChatEvent event) {
    if (flyGifts?.call()!=true) {
      if (_giftClock.isRunning) clearFlyingGifts();
      return;
    }
    final gift=event.gift;
    if (gift==null || gift.tier==GiftTier.regular) return;
    if (!_giftClock.isRunning) _giftClock.start();
    final now=_giftClock.elapsed;
    if (gift.combo.isEmpty) {
      _sendGift(event,now);
      return;
    }
    final key=(event.senderId,gift.combo);
    final previous=_summaries.remove(key);
    var shown=previous?.shown??0;
    if (shown==0 && _sendGift(event,now)) shown=gift.count;
    _summaries[key]=(last:event,at:now,shown:shown);
    if (_summaries.length>256) _summaries.remove(_summaries.keys.first);
    _giftTimer??=Timer.periodic(const Duration(seconds:1),(_) {
      if (_closed || flyGifts?.call()!=true) {clearFlyingGifts();return;}
      final time=_giftClock.elapsed;
      final due=_summaries.keys.where((id)=>time-_summaries[id]!.at>=const Duration(seconds:5)).toList();
      for (final id in due) {
        final pending=_summaries.remove(id);
        if (pending==null || pending.last.gift!.count<=pending.shown) continue;
        _sendGift(pending.last,time);
      }
      if (_summaries.isEmpty) { _giftTimer?.cancel(); _giftTimer=null; }
    });
  }
  final _seen = <(ChatKind,String)>{};
  final _combos = <(String,String),int>{};
  final messages = ListQueue<ChatEvent>();
  final audience = <String,int>{};
  Map<String,int> audienceFor(RoomId room) => _room==room ? audience : const <String,int>{};
  final _bulletins=<BulletinField,RoomBulletin>{};
  final _changes=StreamController<void>.broadcast();
  Stream<void> get bulletinChanges => _changes.stream;
  bool hasBulletin(RoomId room) =>
      _room==room && _bulletins.values.any((event)=>event.value.isNotEmpty);
  void _clearNews() {
    if (_bulletins.isNotEmpty && !_closed) _changes.add(null);
    _bulletins.clear();
    _broadcast=null;
  }
  String? _broadcast;
  String bulletin(RoomId room,BulletinField field) =>
      _room==room ? _bulletins[field]?.value??'' : '';

  void _receiveNotice(RoomBulletin event) {
    if (event.broadcast.isEmpty || event.version<0 || event.value.length>8192) return;
    _broadcast??=event.broadcast;
    if (_broadcast!=event.broadcast) return;
    final prior=_bulletins[event.field];
    if (prior!=null) {
      // A late initial list may fill an absent section, but must not overwrite
      // or resurrect one that a live update has already changed or removed.
      if (event.initial && !prior.initial) return;
      if (prior.initial==event.initial && prior.version>event.version) return;
      if (prior.initial==event.initial && prior.version==event.version && prior.value==event.value) return;
    }
    _bulletins[event.field]=event;
    _changes.add(null);
    _drain??=Timer(const Duration(milliseconds:85),_flush);
  }

  final highlights = <String, ChatEvent>{};
  final readHighlights = <String>{};
  bool get includeMembership => policy.store?.preference('superChatIncludesMembership')!=false;

  void setMembership(bool enabled) {
    policy.setting('superChatIncludesMembership',enabled);
    if (!enabled) {
      highlights.removeWhere((key,message) {
        if (!message.membership) return false;
        readHighlights.remove(key);
        return true;
      });
    }
    refresh();
  }

  void _keepCard(ChatEvent event) {
    final key = event.id.isEmpty ? 'private-no-id-'+(++_anonymous).toString() : event.id;
    highlights.putIfAbsent(key,()=>event);
    while (highlights.length>500) {
      final oldest=highlights.keys.first;
      readHighlights.remove(oldest);
      highlights.remove(oldest);
    }
  }
  RoomId? _retained;
  final _buffer = ListQueue<ChatEvent>();
  ChatStatus state = ChatStatus.idle;
  Timer? _drain, _retry;
  int _attempts = 0, _generation = 0;
  StreamSubscription<ChatEvent>? _listen;
  RoomId? _room;
  LiveChat? _service;
  bool _closed = false;
  String? reason;

  void attach(RoomId room, LiveChat service) {
    if (_closed || _room == room) return;
    _room = room;
    _service = service;
    if (_retained != room) _usedCountdown = false;
    _terminal = false;
    policy.reload();
    _schedule();
    _attempts = 0;
    _buffer.clear();
    clearFlyingGifts();
    if (_retained != room) {
      _seen.clear();
      _combos.clear();
      audience.clear();
      filter?.counts.clear();
      messages.removeWhere((e) => e.kind != ChatKind.local);
      highlights.clear();
      readHighlights.clear();
      _retained = room;
    }
    connect();
  }

  void connect() => _connect(false);

  void _connect(bool retrying) {
    if (_closed || _room == null || _service == null) return;
    if (!retrying) {
      _attempts = 0;
      if (_terminal) { _terminal = false; _schedule(); }
    }
    policy.reload();
    retryAt = null;
    _silence?.cancel();
    _startedAt = DateTime.now();
    lastEvent = null;
    _retry?.cancel();
    final token = ++_generation;
    _listen?.cancel();
    _clearNews();
    state = ChatStatus.starting;
    reason = null;
    refresh();
    void ended(Object error) {
      if (_closed || token != _generation) return;
      ++_generation;
      _endNow = null;
      _silence?.cancel();
      _listen?.cancel();
      reason = error is Failure ? error.description : '连接已结束';
      _terminal = error is Failure &&
          {Problem.login, Problem.throttled, Problem.unsupported, Problem.offline}.contains(error.kind);
      if (_terminal) _schedule();
      if (_terminal || !policy.auto || _attempts >= policy.tries) {
        state = ChatStatus.unavailable;
      } else {
        state = ChatStatus.reconnecting;
        final delay = Duration(seconds:policy.managed ? policy.delay : (policy.delay << _attempts.clamp(0,8)).clamp(1,300));
        _attempts++;
        retryAt = DateTime.now().add(delay);
        _retry = Timer(delay,() => _connect(true));
      }
      refresh();
    }

    _endNow = ended;
    _scheduleWatchdog();
    try {
      _listen = _service!
          .listen(_room!)
          .listen(
            (e) {
              if (token != _generation || _closed) return;
              if (e.bulletin case final patch?) {
                _receiveNotice(patch);
                return;
              }
              lastEvent = DateTime.now();
              switch (e.kind) {
                case ChatKind.waiting:
                  reason = e.text;
                  refresh();
                  return;
                case ChatKind.audience:
                  if (e.amount >= 0 && e.text.isNotEmpty && audience[e.text] != e.amount) {
                    audience[e.text] = e.amount;
                    _drain ??= Timer(const Duration(milliseconds:85),_flush);
                  }
                  return;
                case ChatKind.connected:
                  state = ChatStatus.active;
                  reason = null;
                  refresh();
                  return;
                case ChatKind.deletion:
                  if (e.id.isEmpty && e.senderId.isEmpty && !e.clearRoom) return;
                  retract?.call(e);
                  highlights.removeWhere((key,item) {
                    if (!e.withdraws(item)) return false;
                    readHighlights.remove(key);
                    return true;
                  });
                  messages.removeWhere(e.withdraws);
                  _buffer.removeWhere(e.withdraws);
                  _summaries.removeWhere((_,v)=>e.withdraws(v.last));
                  refresh();
                  return;
                case ChatKind.highlight:
                  if (e.id.isNotEmpty && highlights.containsKey(e.id)) return;
                  if (e.text.trim().isEmpty) return;
                  _keepCard(e);
                  break;
                default:
                  break;
              }
              if (e.text.isEmpty) return;
              if (e.id.isNotEmpty && (e.kind == ChatKind.gift || e.kind == ChatKind.text || e.membership)) {
                if (!_seen.add((e.kind,e.id))) return;
                if (_seen.length > capacity * 4) _seen.remove(_seen.first);
              }
              if (filter?.accepts(e) == false) {
                _count(e,true);
                _attempts = 0;
                _drain ??= Timer(const Duration(milliseconds: 125),_flush);
                return;
              }
              if (e.membership && includeMembership) _keepCard(e);
              final gift = e.gift;
              if (gift != null && gift.combo.isNotEmpty) {
                final key=(e.senderId,gift.combo);
                if ((_combos[key] ?? 0) >= gift.count) return;
                _combos.remove(key);
                _combos[key] = gift.count;
                if (_combos.length > capacity) _combos.remove(_combos.keys.first);
                _buffer.removeWhere((old) => old.senderId==e.senderId && old.gift?.combo==gift.combo);
              }
              _attempts = 0;
              _count(e,false);
              if (_buffer.length >= capacity) _buffer.removeFirst();
              _buffer.add(e);
              _drain ??= Timer(const Duration(milliseconds: 85), _flush);
            },
            onError: ended,
            onDone: () => ended(const Failure(Problem.transport, '弹幕连接已断开')),
          );
    } catch (e) {
      ended(e);
    }
  }

  void _flush() {
    _drain = null;
    if (_closed) return;
    final visible = <ChatEvent>[];
    while (_buffer.isNotEmpty) {
      final e = _buffer.removeFirst();
      _retain(e);
      if (e.kind != ChatKind.system && e.kind != ChatKind.local) {
        final at = DateTime.now();
        sessionCount.listed(e,at);
        measuring?.listed(e,at);
      }
      if (e.kind==ChatKind.gift) { _giftFlight(e); continue; }
      if (e.kind != ChatKind.system && e.text.length <= 300) visible.add(e);
    }
    for (final message in visible.skip(visible.length > 6 ? visible.length - 6 : 0)) {
      _fly(message);
    }
    refresh();
  }

  void _retain(ChatEvent e) {
    final combo = e.gift?.combo;
    if (combo != null && combo.isNotEmpty) messages.removeWhere((old) => old.senderId==e.senderId && old.gift?.combo==combo);
    while (messages.length >= capacity) {
      messages.removeFirst();
    }
    messages.add(e);
  }

  void reapply() {
    if (_closed || filter == null) return;
    messages.removeWhere((event) => !filter!.existing(event));
    _buffer.removeWhere((event) => !filter!.existing(event));
    _summaries.removeWhere((_,v)=>!filter!.existing(v.last));
    refresh();
  }

  void addPrivate(ChatEvent event,{bool overlay = true}) {
    if (_closed || event.kind != ChatKind.local) return;
    if (event.id.isNotEmpty) messages.removeWhere((e) => e.kind == ChatKind.local && e.id == event.id);
    _retain(event);
    if (overlay) _fly(event);
    refresh();
  }

  void local(String text) {
    if (_closed || text.trim().isEmpty) return;
    final event = ChatEvent(ChatKind.local,text,author:'我 · 本地');
    _retain(event);
    _fly(event);
    refresh();
  }

  void suspend() {
    if (_closed) return;
    _generation++;
    _scheduled?.cancel();
    _plans.clear();
    _silence?.cancel();
    _endNow = null;
    retryAt = null;
    _drain?.cancel();
    _drain = null;
    _retry?.cancel();
    _listen?.cancel();
    _listen = null;
    _buffer.clear();
    clearFlyingGifts();
    _service = null;
    _room = null;
    _clearNews();
    state = ChatStatus.idle;
  }

  void close() {
    _closed = true;
    _generation++;
    _scheduled?.cancel();
    _plans.clear();
    _silence?.cancel();
    _endNow = null;
    retryAt = null;
    _drain?.cancel();
    _retry?.cancel();
    _listen?.cancel();
    messages.clear();
    _clearNews();
    unawaited(_changes.close());
    highlights.clear();
    readHighlights.clear();
    _buffer.clear();
    clearFlyingGifts();
  }
}
