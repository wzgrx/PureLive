part of 'conversation.dart';

/// The next operation is an identity, not just a timestamp. A late tap on
/// "cancel" cannot consume a different operation that replaced it.
enum ChatAction { manual, retry, countdown, daily, periodic }

final class ChatPlan {
  const ChatPlan(this.action,this.at);
  final ChatAction action;
  final DateTime at;
}

/// Scoped to the current library. The UI never receives the room identifier,
/// message body, request URL or transport arguments through this registry.
final class ChatConnections {
  ChatConnections._();
  static final _scopes=Expando<ChatConnections>();
  static ChatConnections of(Library store)=>_scopes[store]??=ChatConnections._();
  final _sessions=<ChatSession,ChatConnection>{};
  int _ordinal=0;
  List<ChatConnection> get active=>List.unmodifiable(_sessions.values);

  void _attach(ChatSession chat,String platform) {
    _sessions[chat]=ChatConnection._(this,chat,platform,++_ordinal);
  }

  void _detach(ChatSession chat)=>_sessions.remove(chat);
  void preferencesChanged(String key) {
    for(final entry in active) {
      if(entry.current) entry._session.refreshPolicy(key);
    }
  }
}

final class ChatConnection {
  ChatConnection._(this._scope,this._session,this.platform,this.number);
  final ChatConnections _scope;
  final ChatSession _session;
  final String platform;
  final int number;
  bool get current=>identical(_scope._sessions[_session],this);
  ChatStatus get status=>current?_session.state:ChatStatus.idle;
  DateTime? get messageAt=>current?_session.lastEvent:null;
  DateTime? get activityAt=>current?_session.lastActivity:null;
  int get attempts=>current?_session.attempts:0;
  int get limit=>_session.policy.tries;
  int get received=>_session.sessionCount.arrived;
  int get listed=>_session.sessionCount.admitted;
  int get blocked=>_session.sessionCount.blocked;
  int get overflow=>_session.sessionCount.queueOverflow;
  int get trimmed=>_session.sessionCount.burstTrimmed;
  int get giftLimited=>_session.sessionCount.giftThrottled;
  bool get paused=>current && _session._terminal;
  ChatPlan? get next=>current?_session.pendingAction:null;
  void reconnect() { if(current) _session.connect(); }
  void cancel(ChatPlan plan) { if(current) _session.cancelNext(plan); }
}

/// One alarm per chat, including multi-view. Periodic refresh, daily time
/// and the session countdown retain independent deadlines across retries.
final class _ChatSchedule {
  _ChatSchedule(this.chat);
  final ChatSession chat;
  ChatPolicy get policy=>chat.policy;
  final _plans=<ChatAction,ChatPlan>{};
  Timer? _alarm;
  bool _countdownDone=false;
  int? _dailyDone;
  Duration? _zone;
  int _alarmId=0;
  ChatPlan? get next {
    ChatPlan? first;
    for(final p in _plans.values) {
      if(first==null || p.at.isBefore(first.at) ||
          p.at==first.at && p.action.index<first.action.index) first=p;
    }
    return first;
  }
  DateTime? get retryAt=>_plans[ChatAction.retry]?.at;

  void _set(ChatAction kind,DateTime at)=>_plans[kind]=ChatPlan(kind,at);
  static int _day(DateTime date)=>date.year*10000+date.month*100+date.day;

  DateTime _daily(DateTime now) {
    _zone=DateTime.now().timeZoneOffset;
    final minute=policy.daily!;
    final today=DateTime(now.year,now.month,now.day,minute~/60,minute%60);
    if(today.isAfter(now) && _dailyDone!=_day(now)) return today;
    return DateTime(now.year,now.month,now.day+1,minute~/60,minute%60);
  }

  void _disarm() {
    ++_alarmId;
    _alarm?.cancel();
    _alarm=null;
  }
  void clear({bool newSession=false}) {
    _disarm();
    _plans.clear();
    if(newSession) {
      _countdownDone=false;
      _dailyDone=null;
    }
  }

  void configure({String? changed}) {
    if(chat._closed || chat._room==null || chat._terminal) {
      clear();
      return;
    }
    final now=DateTime.now();
    if(changed?.contains('Countdown')==true) _countdownDone=false;
    void plan(ChatAction action,int? amount,String group) {
      if(amount==null) {
        _plans.remove(action);
      } else if(!_plans.containsKey(action) || changed?.contains(group)==true) {
        _set(action,action==ChatAction.daily?_daily(now):now.add(Duration(seconds:amount)));
      }
    }
    plan(ChatAction.periodic,policy.periodic,'Periodic');
    plan(ChatAction.countdown,_countdownDone?null:policy.countdown,'Countdown');
    plan(ChatAction.daily,policy.daily,'Daily');
    if(!policy.auto || chat.attempts>=policy.tries) {
      _plans.remove(ChatAction.retry);
    } else if (retryAt!=null && (changed=='danmakuConnectionRetrySeconds' ||
        changed=='danmakuConnectionManaged')) {
      _set(ChatAction.retry,now.add(_retryDelay));
    }
    _arm();
  }

  Duration get _retryDelay=>Duration(seconds:policy.managed?policy.delay:
      (policy.delay << chat.attempts.clamp(0,8)).clamp(1,300));

  void failed() {
    if(chat._terminal) {
      clear();
      return;
    }
    if(policy.auto && chat.attempts<policy.tries && !_plans.containsKey(ChatAction.manual)) {
      _set(ChatAction.retry,DateTime.now().add(_retryDelay));
    }
    _arm();
  }
  void started() {
    _plans.remove(ChatAction.retry);
    _plans.remove(ChatAction.manual);
    // Preferences may have been restored while this connection was active.
    // Drop plans whose duration is no longer configured before rearming.
    configure();
  }
  void request() {
    // Repeated presses during startup coalesce. A stuck connection may be
    // replaced after the initial startup window instead of waiting forever.
    if(!_plans.containsKey(ChatAction.manual)) {
      _set(ChatAction.manual,DateTime.now().add(const Duration(seconds:1)));
      _arm();
    }
  }
  void _arm() {
    _disarm();
    final action=next;
    if(chat._closed || chat._room==null || action==null) return;
    final token=_alarmId;
    final wait=action.at.difference(DateTime.now());
    // Recheck local time after clock or time-zone changes, including sleep.
    _alarm=Timer(wait>const Duration(minutes:1)?const Duration(minutes:1):wait,(){
      if(token==_alarmId) chat._wakePlans();
    });
  }

  void _consume(ChatPlan plan,DateTime now,{bool skip=false}) {
    _plans.remove(plan.action);
    switch(plan.action) {
      case ChatAction.periodic:
        final period=policy.periodic;
        if(period==null)break;
        final anchor=skip && plan.at.isAfter(now)?plan.at:now;
        _set(plan.action,anchor.add(Duration(seconds:period)));
      case ChatAction.daily:
        if(policy.daily==null)break;
        _dailyDone=_day(plan.at);
        final base=plan.at.isAfter(now)?plan.at:now;
        _set(plan.action,_daily(base));
      case ChatAction.countdown:
        _countdownDone=true;
      case ChatAction.retry:
      case ChatAction.manual:
        break;
    }
  }
  void cancel(ChatPlan displayed) {
    if(!identical(next,displayed))return;
    _consume(displayed,DateTime.now(),skip:true);
    if(displayed.action==ChatAction.retry && chat.state==ChatStatus.reconnecting) {
      chat.state=ChatStatus.unavailable;
    }
    _arm();
    chat.refresh();
  }

  void wake() {
    if(chat._closed || chat._room==null)return;
    final now=DateTime.now();
    final daily=_plans[ChatAction.daily];
    if(daily!=null && policy.daily!=null && _zone!=now.timeZoneOffset && daily.at.isAfter(now)) {
      _set(ChatAction.daily,_daily(now));
    }
    final due=_plans.values.where((p)=>!p.at.isAfter(now)).toList();
    if(due.isEmpty) { _arm();return; }
    if(chat.state==ChatStatus.starting && !chat._readyToReplace) {
      _disarm();
      final token=_alarmId;
      _alarm=Timer(const Duration(seconds:1),(){
        if(token==_alarmId) chat._wakePlans();
      });
      return;
    }
    bool launch=false,retry=false;
    for(final p in due) {
      _consume(p,now);
      if(p.action==ChatAction.daily && now.difference(p.at)>const Duration(minutes:1)) continue;
      if(p.action==ChatAction.retry) {
        if(!policy.auto || chat.attempts>=policy.tries)continue;
        retry=true;
      }
      launch=true;
    }
    if(!launch) { _arm();chat.refresh();return; }
    // Multiple due reasons share a single subscription. Cancelling a planned
    // retry or refreshing before its due time never uses the retry budget.
    if(retry)chat._attempts++;
    chat._connect(retry);
  }
}
