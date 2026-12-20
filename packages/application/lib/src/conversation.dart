import 'dart:async';
import 'dart:collection';

import 'package:astra_contracts/astra_contracts.dart';
import 'chat_filter.dart';
import 'chat_receipts.dart';
import 'chat_stats.dart';
import 'lanes.dart' show flightQueueLifetime;

part 'chat_connection.dart';
part 'chat_scrollback.dart';

enum ChatStatus { idle, starting, active, reconnecting, unavailable }

typedef _BufferedChat=({ChatEvent event,DateTime at,int receivedUs,MessageCount? window});

/// Maintain a small index alongside each bounded transcript. Most incoming
/// sends belong to *new* series. In particular, checking the burst limit
/// must not walk every ordinary chat row for each discarded gift.
final class _ChatRows<T extends Object> {
  _ChatRows(this.capacity,this.giftLimit,this.eventOf);
  final int capacity,giftLimit;
  final ChatEvent Function(T) eventOf;
  final rows=ListQueue<T>();
  final _series=<(String,Object)>{};
  int _gifts=0;

  bool contains((String,Object) key)=>_series.contains(key);

  void _forget(T row) {
    final event=eventOf(row);
    if (event.kind==ChatKind.gift) _gifts--;
    final key=ChatSession._giftKey(event);
    if (key!=null) _series.remove(key);
  }

  T removeFirst() {
    final row=rows.removeFirst();
    _forget(row);
    return row;
  }

  void removeWhere(bool Function(T) matches) {
    rows.removeWhere((row) {
      if (!matches(row)) return false;
      _forget(row);
      return true;
    });
  }

  void clear() {
    rows.clear();
    _series.clear();
    _gifts=0;
  }

  // A coalesced update moves to the tail but is not a dropped message.
  // Return only an actual capacity eviction for the omission counters.
  T? append(T row) {
    final event=eventOf(row);
    final key=ChatSession._giftKey(event);
    if (key!=null && _series.contains(key)) {
      if (ChatSession._giftKey(eventOf(rows.last))==key) {
        _forget(rows.removeLast());
      } else {
        removeWhere((old)=>ChatSession._giftKey(eventOf(old))==key);
      }
    }
    T? evicted;
    if (event.kind==ChatKind.gift && _gifts>=giftLimit) {
      final oldest=rows.firstWhere((item)=>eventOf(item).kind==ChatKind.gift);
      rows.remove(oldest);
      _forget(oldest);
      evicted=oldest;
    } else if (rows.length>=capacity) {
      evicted=removeFirst();
    }
    rows.addLast(row);
    if (event.kind==ChatKind.gift) _gifts++;
    if (key!=null) _series.add(key);
    return evicted;
  }

  // Amend only metadata. Never reorder an existing row or change its key.
  void supplement((String,Object) key,T Function(T) fill) {
    if (!_series.contains(key)) return;
    if (ChatSession._giftKey(eventOf(rows.last))==key) {
      final replaced=fill(rows.last);
      rows.removeLast();
      rows.addLast(replaced);
      return;
    }
    for (var left=rows.length;left>0;left--) {
      final row=rows.removeFirst();
      rows.addLast(ChatSession._giftKey(eventOf(row))==key?fill(row):row);
    }
  }
}

/// Owns a room's chat independently of its rotating media URLs.
class ChatSession {
  ChatSession(this.refresh, this.show, {this.capacity = 300, this.flyGifts, this.listGift, this.filter, this.showEvent,this.showQueued,this.onHighlight,this.retract,this.discardHistory,this.refilterHistory,Library? preferences,Stream<String>? profileChanges}) : policy = ChatPolicy(preferences) {
    policy.reload();
    if (capacity < 1) throw ArgumentError.value(capacity);
    _profileEvents=profileChanges?.listen(_profileChanged);
  }
  final void Function() refresh;
  final void Function(String) show;
  final int capacity;
  final ChatPolicy policy;
  MessageCount _sessionCount=MessageCount(DateTime.now());
  MessageCount get sessionCount=>_sessionCount;
  MessageCount? measuring;
  // Decoded chat and transport activity are separate signals. Counts,
  // handshakes, room notices and local posts never impersonate a message.
  DateTime? lastEvent,lastActivity;
  int _anonymous = 0;
  int get attempts => _attempts;
  Timer? _silence;
  bool _terminal=false;
  final _joins=ChatJoinBudget();
  final _opening=Stopwatch(),_quiet=Stopwatch();
  bool get _readyToReplace=>!_opening.isRunning || _opening.elapsed>=const Duration(seconds:30);
  late final _maintenance=_ChatSchedule(this);
  late final ChatConnections? _scope=policy.store==null?null:ChatConnections.of(policy.store!);
  ChatConnection? get connection=>_scope?._sessions[this];
  DateTime? get retryAt=>_maintenance.retryAt;
  ChatPlan? get pendingAction=>_maintenance.next;
  DateTime? get nextPlan=>pendingAction?.at;
  void cancelNext(ChatPlan displayed)=>_maintenance.cancel(displayed);
  void _wakePlans()=>_maintenance.wake();

  void Function(Object)? _endNow;
  void _scheduleWatchdog() {
    _silence?.cancel();
    if (!policy.auto || policy.idle<=0 || _closed || _terminal || _endNow==null) return;
    final generation=_generation;
    // Do not allocate a new timer for every chat event in a busy room.
    void check() {
      if (_closed || generation!=_generation || _endNow==null || policy.idle<=0) return;
      final remaining=Duration(seconds:policy.idle)-_quiet.elapsed;
      if (remaining>Duration.zero) {
        _silence=Timer(remaining,check);
      } else {
        _endNow?.call(const Failure(Problem.transport,'已达到设置的无消息时长'));
      }
    }
    _silence=Timer(Duration(seconds:policy.idle)-_quiet.elapsed,check);
  }

  void refreshPolicy([String? changed]) {
    if(_closed)return;
    final managed=policy.managed;
    policy.reload();
    if (managed!=policy.managed) _attempts=0;
    _maintenance.configure(changed:changed);
    if(state==ChatStatus.reconnecting && retryAt==null) state=ChatStatus.unavailable;
    _scheduleWatchdog();
    refresh();
  }

  void _count(ChatEvent e,bool blocked,DateTime at) {
    if (e.kind == ChatKind.local || e.kind == ChatKind.system) return;
    sessionCount.received(e,at,filtered:blocked);
    measuring?.received(e,at,filtered:blocked);
  }
  final ChatFilter? filter;
  final void Function(ChatEvent)? showEvent;
  final void Function(ChatEvent,Duration queuedFor)? showQueued;
  /// Receives accepted live highlights before flight limits or list batching.
  /// A synthesized card deadline can make card a copy of source.
  final void Function(ChatEvent source, ChatEvent card)? onHighlight;
  final void Function(ChatEvent)? retract;
  final void Function()? discardHistory;
  final void Function(bool Function(ChatEvent))? refilterHistory;
  void _fly(ChatEvent event,{int? receivedUs}) {
    final timed=showQueued;
    if (timed!=null) {
      final age=receivedUs==null?Duration.zero:Duration(microseconds:_listClock.elapsedMicroseconds-receivedUs);
      timed(event,age);
      return;
    }
    final rich = showEvent;
    if (rich == null) { show(event.text); } else { rich(event); }
  }
  /// A feed can hide gifts without disabling flight or transcript capture.
  final bool Function(ChatEvent)? listGift;
  final _newGifts=ListQueue<int>();
  final _historyGifts=ListQueue<int>();
  final _listClock=Stopwatch()..start();
  int get _giftCapacity=>(capacity~/2).clamp(1,150).toInt();

  // A batch label can arrive late and a combo number can be reused after
  // a programme change. All three consumers follow the accepted series.
  static (String,Object)? _giftKey(ChatEvent event) {
    final gift=event.gift;
    if (gift==null || gift.combo.isEmpty) return null;
    return (event.senderId,gift.seriesKey??gift.combo);
  }

  bool _admitGift(ChatEvent event,DateTime at) {
    if (listGift?.call(event)==false) return false;
    final gift=event.gift;
    if (gift!=null && gift.tier!=GiftTier.regular) return true;
    final now=_listClock.elapsedMilliseconds;
    // A catch-up page must not spend the quota for the first live gifts.
    final arrivals=event.replayed?_historyGifts:_newGifts;
    while (arrivals.isNotEmpty && now-arrivals.first>=1000) { arrivals.removeFirst(); }
    final key=_giftKey(event);
    if (key!=null && (_buffer.contains(key) || _listed.contains(key))) return true;
    if (arrivals.length>=10) {
      if (!event.replayed) {
        sessionCount.giftLimited(event,at);
        measuring?.giftLimited(event,at);
      }
      return false;
    }
    arrivals.add(now);
    return true;
  }

  void _removeBlockedRun(ChatEvent event) {
    final removal=event.rejectedGiftRun;
    if (removal==null) return;
    final remove=removal.withdraws;
    retract?.call(removal);
    for (final reader in _readers) { reader._remove(remove); }
    _listed.removeWhere(remove);
    _buffer.removeWhere((row)=>remove(row.event));
    _summaries.remove(_giftKey(event));
    _drain??=Timer(const Duration(milliseconds:85),_flush);
  }

  void _supplement(ChatEvent update) {
    final key=_giftKey(update);
    if (key==null) return;
    if (filter?.existing(update)==false) {
      _removeBlockedRun(update);
      return;
    }
    var changed=false;
    ChatEvent fill(ChatEvent prior) {
      // A newer total can still be queued while the old one remains on
      // screen. Never apply its metadata to that earlier snapshot.
      if (prior.gift?.count!=update.gift!.count) return prior;
      final next=prior.fillGiftDetails(update);
      if (!identical(prior,next)) changed=true;
      return next;
    }
    // A held transcript must retain the same order, timestamps and IDs.
    _listed.supplement(key,fill);
    _buffer.supplement(key,(row) {
      final next=fill(row.event);
      return identical(row.event,next)?row:(event:next,at:row.at,receivedUs:row.receivedUs,window:row.window);
    });
    for (final reader in _readers) { reader._supplement(key,fill); }
    final pending=_summaries[key];
    if (pending!=null) _summaries[key]=(last:fill(pending.last),at:pending.at,shown:pending.shown);
    if (changed) _drain??=Timer(const Duration(milliseconds:85),_flush);
  }

  final bool Function()? flyGifts;
  final _giftWindow=ListQueue<Duration>();
  final _giftClock=Stopwatch();
  final _summaries=<(String,Object),({ChatEvent last,Duration at,int shown})>{};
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
    final key=_giftKey(event);
    if (key==null) {
      _sendGift(event,now);
      return;
    }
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
        // The intentional five-second merge is not transport latency.
        // A suspended event loop must not replay an old summary on resume.
        final lateBy=time-pending.at-const Duration(seconds:5);
        if (lateBy<=flightQueueLifetime) _sendGift(pending.last,time);
      }
      if (_summaries.isEmpty) { _giftTimer?.cancel(); _giftTimer=null; }
    });
  }
  late ChatReceipts _receipts=ChatReceipts.forSession('',capacity);
  late final _listed=_ChatRows<ChatEvent>(capacity,_giftCapacity,(event)=>event);
  ListQueue<ChatEvent> get messages=>_listed.rows;
  int _listEpoch=0;
  int get listEpoch=>_listEpoch;
  final _readers=<ChatScrollback>{};
  ChatScrollback holdList(Iterable<ChatEvent> displayed) {
    final view=ChatScrollback._(this,displayed,capacity);
    if (_closed) {
      view.release();
    } else {
      _readers.add(view);
    }
    return view;
  }

  void _releaseReaders() {
    for (final reader in _readers.toList()) { reader.release(); }
  }
  final audience = <String,int>{};
  final _expiredMetrics=<String>{};
  bool metricExpired(RoomId room,String label)=>_room==room && _expiredMetrics.contains(label);

  void _expirePublicMetrics() {
    // These values were observed on the retired connection. Do not keep
    // a stale VIP count or substitute the older directory snapshot.
    _expiredMetrics.addAll(audience.keys);
    audience.clear();
  }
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
  // A sheet can outlive a withdrawal, the 500-row eviction window, or
  // even a new programme that reuses the same provider message id.
  void markCards(Iterable<(String,ChatEvent)> cards,{required bool read}) {
    if (_closed) return;
    var changed=false;
    for (final (key,event) in cards) {
      if (!identical(highlights[key],event)) continue;
      final updated=read?readHighlights.add(key):readHighlights.remove(key);
      changed=updated || changed;
    }
    if (changed) refresh();
  }
  // #294: current cards and this viewing session's older cards partition
  // the same bounded map. A reconnect does not create a second archive.
  static const highlightLimit = 500;
  Timer? _nextExpiry;
  DateTime? _armedExpiry;

  bool isCurrentCard(ChatEvent event, DateTime now) =>
      event.expiresAt?.isAfter(now) ?? true;

  bool get hasEarlierCards {
    final now = DateTime.now();
    return highlights.values.any((event) => !isCurrentCard(event, now));
  }

  void _scheduleCardExpiry() {
    final now = DateTime.now();
    DateTime? first;
    for (final card in highlights.values) {
      final end = card.expiresAt;
      if (end != null && end.isAfter(now) &&
          (first == null || end.isBefore(first))) first = end;
    }
    if (first == _armedExpiry) return;
    _nextExpiry?.cancel();
    _armedExpiry = first;
    if (first == null || _closed) return;
    _nextExpiry = Timer(first.difference(now) + const Duration(milliseconds: 1), () {
      _armedExpiry = null;
      if (_closed) return;
      _scheduleCardExpiry();
      refresh();
    });
  }

  void _discardCards() {
    _nextExpiry?.cancel();
    _nextExpiry = null;
    _armedExpiry = null;
    highlights.clear();
    readHighlights.clear();
  }

  bool get includeMembership => policy.store?.preference('superChatIncludesMembership')!=false;

  void setMembership(bool enabled) {
    policy.setting('superChatIncludesMembership',enabled);
    if (!enabled) {
      highlights.removeWhere((key,message) {
        if (!message.membership) return false;
        readHighlights.remove(key);
        return true;
      });
      _scheduleCardExpiry();
    }
    refresh();
  }

  // A membership's display time may depend on the price. Use this estimate
  // only for expiry, never for the displayed or aggregated amounts.
  static ChatEvent _timedCard(ChatEvent event,DateTime received) {
    if (event.expiresAt!=null) return event;
    final stamp=event.estimatedStart;
    final begin=stamp!=null && !stamp.isAfter(received)?stamp:received;
    final estimate=event.gift?.estimatedYuan??0;
    final minutes=!event.membership?1:switch(estimate) {
      >=2000=>120,>=1000=>60,>=500=>30,>=100=>5,>=50=>2,_=>1,
    };
    return event.withCardDeadline(begin.add(Duration(minutes:minutes)));
  }

  void _keepCard(ChatEvent event,DateTime received) {
    final key = event.id.isEmpty ? 'private-no-id-'+(++_anonymous).toString() :
        event.membership?'membership:'+event.id:event.id;
    if (highlights.containsKey(key)) return;
    final card = _timedCard(event, received);
    highlights[key] = card;
    while (highlights.length > highlightLimit) {
      final oldest=highlights.keys.first;
      readHighlights.remove(oldest);
      highlights.remove(oldest);
    }
    _scheduleCardExpiry();
    if (!event.replayed && event.kind == ChatKind.highlight) {
      onHighlight?.call(event, card);
    }
  }
  RoomId? _retained;
  // Buffered rows belong to the measurement that received them. A flush
  // after the end of a window must not move a message to the next window.
  late final _buffer=_ChatRows<_BufferedChat>(capacity,_giftCapacity,(row)=>row.event);
  void _omitted(_BufferedChat row,{required bool beforeList}) {
    sessionCount.omitted(row.event,row.at,beforeList:beforeList);
    row.window?.omitted(row.event,row.at,beforeList:beforeList);
  }
  ChatStatus state = ChatStatus.idle;
  Timer? _drain;
  int _attempts = 0, _generation = 0;
  StreamSubscription<ChatEvent>? _listen;
  RoomId? _room;
  LiveChat? _service;
  bool _closed = false;
  String? reason;

  DateTime? _streamStarted;
  String _occurrence='';
  bool _carousel=false;

  ChatBroadcast? _target;

  StreamSubscription<String>? _profileEvents;

  void _resetRemote(String source,{required bool retractVisible}) {
    _listEpoch++;
    if (retractVisible) {
      const clear=ChatEvent(ChatKind.deletion,'',clearRoom:true);
      retract?.call(clear);
      refilterHistory?.call(clear.withdraws);
    }
    _releaseReaders();
    _sessionCount=MessageCount(DateTime.now());
    measuring=null;
    _receipts=ChatReceipts.forSession(source,capacity);
    _newGifts.clear();
    _historyGifts.clear();
    audience.clear();
    _expiredMetrics.clear();
    filter?.counts.clear();
    _listed.removeWhere((e) => e.kind != ChatKind.local);
    _discardCards();
  }

  void _profileChanged(String site) {
    if (_closed || _retained?.source!=site) return;
    final room=_room,source=_service,target=_target;
    final started=_streamStarted,carousel=_carousel;
    // Retire the old reader synchronously, including pending retries, queued
    // batches and rewind overlays. Do not wake a previously suspended room.
    suspend();
    _joins.reset();
    _resetRemote(site,retractVisible:true);
    if (room!=null && source!=null) {
      attach(room,source,started:started,carousel:carousel,target:target,occurrence:_occurrence);
    } else if (!_closed) {
      refresh();
    }
  }

  void attach(RoomId room, LiveChat service,{DateTime? started,bool carousel=false,
      ChatBroadcast? target,String occurrence=''}) {
    if (_closed) return;
    // A room-only chat provider does not bind a ChatBroadcast. Prefer two
    // explicit programme IDs over catalogue times. A missing value alone is
    // never a reason to erase history on a line change or reconnect.
    final haveIds=_occurrence.isNotEmpty && occurrence.isNotEmpty;
    final newProgramme=haveIds?_occurrence!=occurrence:
        _streamStarted!=null && started!=null && !_streamStarted!.isAtSameMomentAs(started);
    final replacement=_retained==room && (_target!=target || _carousel!=carousel ||
        target==null && newProgramme);
    final freshSession=_retained!=room || replacement;
    if (freshSession) _joins.reset();
    if (freshSession || occurrence.isNotEmpty) _occurrence=occurrence;
    if (freshSession || started!=null) _streamStarted=started;
    _carousel=carousel;
    if (!freshSession && _room==room && identical(_service,service)) return;
    _target=target;
    _maintenance.clear(newSession:freshSession);
    _room = room;
    _service = service;
    _terminal = false;
    _attempts = 0;
    lastEvent=null;
    lastActivity=null;
    _scope?._attach(this,room.source);
    _buffer.clear();
    clearFlyingGifts();
    if (freshSession) {
      // Also retire already rendered text and any delayed rewind queue when
      // a new broadcast starts without changing the public room number.
      discardHistory?.call();
      _resetRemote(room.source,retractVisible:_retained!=null);
      _retained = room;
    }
    _connect(false);
  }

  void connect() {
    if (_closed || _room==null) return;
    if(state==ChatStatus.starting && !_readyToReplace) {
      _maintenance.request();
      refresh();
      return;
    }
    _connect(false);
  }

  void _retireListener() {
    final previous=_listen;
    _listen=null;
    previous?.cancel().ignore();
  }

  void _connect(bool retrying) {
    if (_closed || _room == null || _service == null) return;
    final managed=policy.managed;
    policy.reload();
    if (managed!=policy.managed || !retrying && !policy.managed) _attempts=0;
    _maintenance.started();
    _silence?.cancel();
    _opening..reset()..start();
    _quiet..reset()..start();
    final token = ++_generation;
    _retireListener();
    _expirePublicMetrics();
    _clearNews();
    state = ChatStatus.starting;
    reason = null;
    refresh();
    void ended(Object error) {
      if (_closed || token != _generation) return;
      ++_generation;
      _endNow = null;
      _silence?.cancel();
      _retireListener();
      _expirePublicMetrics();
      _opening.stop();
      _quiet.stop();
      reason=error is Failure?error.description:'连接已结束';
      // A manual retry after a terminal response must actually reconnect
      // before any automatic actions may be resumed.
      if (error is Failure) {
        final exhausted=_joins.exhausted(error);
        _terminal=_terminal || exhausted ||
            {Problem.login,Problem.throttled,Problem.unsupported,Problem.offline}.contains(error.kind);
      }
      _maintenance.failed();
      state=retryAt==null?ChatStatus.unavailable:ChatStatus.reconnecting;
      refresh();
    }

    void ready() {
      _opening.stop();
      if (_terminal) {
        _terminal=false;
        _maintenance.configure();
        _scheduleWatchdog();
      }
      state=ChatStatus.active;
      reason=null;
    }

    if (_closed || token!=_generation) return;
    _endNow = ended;
    _scheduleWatchdog();
    try {
      final subscription = _service!
          .openChat(_room!,_target)
          .listen(
            (e) {
              if (token != _generation || _closed) return;
              final received=DateTime.now();
              lastActivity=received;
              if (e.bulletin case final patch?) {
                _receiveNotice(patch);
                return;
              }
              switch (e.kind) {
                case ChatKind.waiting:
                  // A remounted chat list may only contain history. Remove
                  // the old connected indicator until a fresh message lands.
                  _opening.stop();
                  state=ChatStatus.starting;
                  reason = e.text;
                  refresh();
                  return;
                case ChatKind.audience:
                  if (e.text.isEmpty) return;
                  // The audience strip and the statistics page sample once
                  // per second. A counter is not an incoming transcript row.
                  if (e.clearAudience) {
                    audience.remove(e.text);
                    _expiredMetrics.add(e.text);
                  } else if (e.amount >= 0 && audience[e.text] != e.amount) {
                    _expiredMetrics.remove(e.text);
                    audience[e.text] = e.amount;
                  }
                  return;
                case ChatKind.connected:
                  _joins.reset();
                  ready();
                  refresh();
                  return;
                case ChatKind.deletion:
                  if (e.id.isEmpty && e.senderId.isEmpty && !e.clearRoom) return;
                  _receipts.withdraw(e);
                  retract?.call(e);
                  highlights.removeWhere((key,item) {
                    if (!e.withdraws(item)) return false;
                    readHighlights.remove(key);
                    return true;
                  });
                  _scheduleCardExpiry();
                  for (final reader in _readers) { reader._remove(e.withdraws); }
                  _listed.removeWhere(e.withdraws);
                  _buffer.removeWhere((row)=>e.withdraws(row.event));
                  _summaries.removeWhere((_,v)=>e.withdraws(v.last));
                  refresh();
                  return;
                case ChatKind.highlight:
                  if (e.id.isNotEmpty ? highlights.containsKey(e.id)
                      : e.estimatedStart != null && highlights.values.any(e.sameHighlight)) return;
                  if (e.text.trim().isEmpty) return;
                  break;
                default:
                  break;
              }
              if (e.text.isEmpty) return;
              if (e.kind==ChatKind.gift || e.kind==ChatKind.text ||
                  e.kind==ChatKind.highlight || e.membership || e.attributedNotice && e.id.isNotEmpty) {
                final accepted=_receipts.accept(e);
                if (accepted==null) return;
                if (accepted.gift?.detailsOnly==true) {
                  _supplement(accepted);
                  return;
                }
                e=accepted;
              }
              if (e.replayed) {
                // A provider can resend an active highlighted message when
                // joining. Keep it in the session, but not as a new arrival.
                if (filter?.existing(e)==false) return;
                if(e.kind==ChatKind.highlight || e.membership && includeMembership) _keepCard(e,received);
                if (e.kind!=ChatKind.gift || _admitGift(e,received)) _retain(e);
                _drain??=Timer(const Duration(milliseconds:85),_flush);
                return;
              }
              if (e.kind!=ChatKind.system && e.kind!=ChatKind.local) {
                if (state!=ChatStatus.active) ready();
                lastEvent=received;
                _quiet.reset();
                if (!policy.managed) _attempts=0;
              }
              if (filter?.accepts(e) == false) {
                if (e.kind==ChatKind.gift) _removeBlockedRun(e);
                _count(e,true,received);
                _drain ??= Timer(const Duration(milliseconds: 125),_flush);
                return;
              }
              if (e.kind == ChatKind.highlight || (e.membership && includeMembership)) _keepCard(e,received);
              _count(e,false,received);
              if (e.kind==ChatKind.gift) {
                // The transcript collapses a burst to its latest delivery.
                // Record the first qualifying count before that coalescing,
                // even when the list is hidden or its own quota is full.
                _giftFlight(e);
                if (!_admitGift(e,received)) {
                  _drain??=Timer(const Duration(milliseconds:125),_flush);
                  return;
                }
              }
              final evicted=_buffer.append((event:e,at:received,
                  receivedUs:_listClock.elapsedMicroseconds,window:measuring));
              if (evicted!=null) _omitted(evicted,beforeList:true);
              _drain ??= Timer(const Duration(milliseconds: 85), _flush);
            },
            onError: ended,
            onDone: () => ended(const Failure(Problem.transport, '弹幕连接已断开')),
          );
      if(_closed || token!=_generation) {
        subscription.cancel().ignore();
      } else {
        _listen=subscription;
      }
    } catch (e) {
      ended(e);
    }
  }

  void _flush() {
    _drain = null;
    if (_closed) return;
    // A timer scheduled before an app stall can run seconds late. Keep
    // the complete transcript, but do not turn an expired batch into a
    // fresh volley. Server timestamps and wall-clock changes are irrelevant.
    final nowUs=_listClock.elapsedMicroseconds;
    final visible=<_BufferedChat>[];
    while (_buffer.rows.isNotEmpty) {
      final row = _buffer.removeFirst();
      final e=row.event;
      if (e.kind==ChatKind.gift && listGift?.call(e)==false) continue;
      _retain(e);
      if (e.kind != ChatKind.system && e.kind != ChatKind.local) {
        sessionCount.listed(e,row.at);
        row.window?.listed(e,row.at);
      }
      if (e.kind==ChatKind.gift) continue;
      if (e.kind != ChatKind.system && e.text.length<=300) {
        final priority=e.kind==ChatKind.highlight || e.kind==ChatKind.local;
        final lifetime=flightQueueLifetime.inMicroseconds*(priority?2:1);
        if (nowUs-row.receivedUs>lifetime) {
          _omitted(row,beforeList:false);
          continue;
        }
        if (visible.length==6) {
          // Preserve admission order while limiting work to six rows.
          // Ordinary traffic must not displace every paid message in a
          // mixed batch before the renderer sees its priority queue.
          final oldest=visible.indexWhere((item)=>item.event.kind!=ChatKind.highlight &&
              item.event.kind!=ChatKind.local);
          if (oldest<0 && !priority) {
            _omitted(row,beforeList:false);
            continue;
          }
          _omitted(visible.removeAt(oldest<0?0:oldest),beforeList:false);
        }
        visible.add(row);
      }
    }
    for (final row in visible) {
      if(_closed)break;
      _fly(row.event,receivedUs:row.receivedUs);
    }
    refresh();
  }

  void _retain(ChatEvent e) {
    final series=_giftKey(e);
    for (final reader in _readers) { reader._incoming(e,series); }
    _listed.append(e);
  }

  void reapply() {
    if (_closed || filter == null) return;
    refilterHistory?.call((event) => !filter!.existing(event));
    for (final reader in _readers) { reader._remove((event)=>!filter!.existing(event)); }
    _listed.removeWhere((event) => !filter!.existing(event));
    highlights.removeWhere((key,event) {
      if (!event.attributedNotice || filter!.existing(event)) return false;
      readHighlights.remove(key);
      return true;
    });
    _scheduleCardExpiry();
    _buffer.removeWhere((row) => !filter!.existing(row.event));
    _summaries.removeWhere((_,v)=>!filter!.existing(v.last));
    refresh();
  }

  void addPrivate(ChatEvent event,{bool overlay = true}) {
    if (_closed || event.kind != ChatKind.local) return;
    if (event.id.isNotEmpty) _listed.removeWhere((e) => e.kind == ChatKind.local && e.id == event.id);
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
    discardHistory?.call();
    _generation++;
    _scope?._detach(this);
    _maintenance.clear();
    _opening.stop();
    _quiet.stop();
    _silence?.cancel();
    _endNow = null;
    _drain?.cancel();
    _drain = null;
    lastActivity=lastEvent=null;
    reason=null;
    _retireListener();
    _buffer.clear();
    clearFlyingGifts();
    _expirePublicMetrics();
    _service = null;
    _room = null;
    _clearNews();
    state = ChatStatus.idle;
  }

  void close() {
    _closed = true;
    unawaited(_profileEvents?.cancel());
    _profileEvents=null;
    discardHistory?.call();
    _generation++;
    _scope?._detach(this);
    _maintenance.clear();
    _opening.stop();
    _quiet.stop();
    _silence?.cancel();
    _endNow = null;
    _drain?.cancel();
    _retireListener();
    _expirePublicMetrics();
    _room=null;
    _service=null;
    _target=null;
    state=ChatStatus.idle;
    _releaseReaders();
    _listed.clear();
    _newGifts.clear();
    _historyGifts.clear();
    _listClock.stop();
    _receipts.clear();
    _clearNews();
    unawaited(_changes.close());
    _discardCards();
    _buffer.clear();
    clearFlyingGifts();
  }
}
