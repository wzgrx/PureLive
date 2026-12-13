import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog;
import 'automatic.dart';

enum AppointmentKind { daily, countdown, live }

final class Appointment {
  const Appointment(this.room,this.kind,this.value,{this.enabled = true,this.claimed = 0,this.at = 0,this.slot = ''});
  final Room room;
  final AppointmentKind kind;
  final int value,claimed,at;
  final bool enabled;
  final String slot;
  String get id => kind.name + '/' + room.id.key + (slot.isEmpty ? '' : '/' + slot);
  Appointment edit({bool? enabled,int? value,int? claimed,int? at}) =>
      Appointment(room,kind,value ?? this.value,enabled:enabled ?? this.enabled,
        claimed:claimed ?? this.claimed,at:at ?? this.at,slot:slot);

  DateTime? deadline(DateTime now) => switch (kind) {
    AppointmentKind.daily => DateTime(now.year,now.month,now.day,value ~/ 60,value % 60),
    AppointmentKind.countdown => DateTime.fromMillisecondsSinceEpoch(value),
    AppointmentKind.live => null,
  };

  Json get data => {
    if (slot.isNotEmpty) 'slot':slot,
    'kind':kind.name,'value':value,'enabled':enabled,'claimed':claimed,'at':at,
    'room':{'platform':room.id.source,'roomId':room.id.value,
      'nick':room.name,'title':room.title,if (room.userId.isNotEmpty) 'userId':room.userId},
  };

  static Appointment? read(Json data) {
    final name = data['kind'], raw = data['room'], value = data['value'];
    if (name is! String || raw is! Json || value is! int || value < 0) return null;
    final kind = AppointmentKind.values.asNameMap()[name];
    if (kind == null || kind == AppointmentKind.daily && value >= 1440 ||
        kind == AppointmentKind.countdown && value > 8640000000000000) return null;
    try {
      final room = Room.read(raw);
      if (!RoomQueue.eligible(room)) return null;
      final slot = data['slot'];
      return Appointment(room,kind,value,enabled:data['enabled'] == true,
        slot:kind != AppointmentKind.live && slot is String && RegExp(r'^[a-f0-9]{32}$').hasMatch(slot) ? slot : '',
        claimed:data['claimed'] is int ? data['claimed'] as int : 0,
        at:data['at'] is int ? data['at'] as int : 0);
    } on FormatException { return null; }
  }
}

/// A foreground-only dispatcher. Persisted deadlines survive a restart,
/// while in-flight network responses are valid only for the same rules.
class WatchAgenda {
  WatchAgenda(this.library,this.catalog) { _load(); }

  final _tags=<String,bool>{};
  final _derived=<String,Appointment>{};
  final _claims=<String,(int,int)>{};
  Map<String,bool> get tagRules=>Map.unmodifiable(_tags);
  Iterable<Appointment> get _effective sync* {
    for(final job in _rules.values) {
      if(!_derived.containsKey(job.id)) yield job;
    }
    yield* _derived.values;
  }

  /// A single active subscription per room, including rooms selected by
  /// several tags and individual rules. Never expand tags into saved rules.
  void _refreshMembership() {
    final active={for(final e in _tags.entries) if(e.value) e.key};
    final next=<String,Appointment>{};
    if(active.isNotEmpty) {
      final labels=RoomOrdering.labels(library);
      for(final room in library.favorites) {
        if(next.length>=10000) break;
        if(!RoomQueue.eligible(room) || !supports(room) ||
            labels[room.id.key]?.any(active.contains)!=true) continue;
        final id='live/'+room.id.key;
        final saved=_rules[id];
        if(saved?.enabled==true) continue;
        next[id]=_withLastEvent(Appointment(room,AppointmentKind.live,0,
            claimed:saved?.claimed??0,at:saved?.at??0));
      }
    }
    for(final old in _derived.values) {
      if(next.containsKey(old.id) || _rules[old.id]?.enabled==true) continue;
      _pending.remove(old.id);
      _offline.remove(old.id);
      _checked.remove(old.room.id);
    }
    _derived..clear()..addAll(next);
  }

  Appointment _withLastEvent(Appointment rule) {
    if(rule.kind!=AppointmentKind.live) return rule;
    final event=_claims[rule.id];
    if(event==null || event.$1<=rule.claimed) return rule;
    return rule.edit(claimed:event.$1,at:event.$2);
  }

  void editTags(Iterable<String> labels,{bool? enabled}) =>
      edit(const [],tagChanges:{for(final label in labels) label:enabled});

  void _commitRules(Map<String,Appointment> rules,Map<String,bool> tags) {
    savePreferenceGroup(library,{
      'watchAgenda':[
        for(final plan in rules.values) plan.data,
        for(final tag in tags.entries)
          {'kind':'tag','tagName':tag.key,'enabled':tag.value},
      ],
      'watchTagClaims':{if(tags.isNotEmpty)
        for(final e in _claims.entries) e.key:[e.value.$1,e.value.$2]},
    });
  }

  void _load() {
    _derived.clear();
    _tags.clear();
    _claims.clear();
    final seen=library.preference('watchTagClaims');
    if(seen is Json) {
      for(final item in seen.entries.take(10000)) {
        final times=item.value;
        if(item.key.startsWith('live/') && item.key.length<=256 && times is List &&
            times.length==2 && times[0] is int && times[1] is int) {
          _claims[item.key]=(times[0] as int,times[1] as int);
        }
      }
    }
    final raw = library.preference('watchAgenda');
    if (raw is List) {
      for (final item in raw.whereType<Json>().take(10000)) {
        final label=item['tagName'];
        if(item['kind']=='tag' && label is String && label.trim().isNotEmpty && label.length<=80) {
          _tags[label.trim()]=item['enabled']==true;
          continue;
        }
        final rule = Appointment.read(item);
        if (rule != null) _rules[rule.id] = rule;
      }
    }
  }
  void reload() {
    if (_disposed) return;
    _change++;
    _pending.clear();
    _checked.clear();
    _offline.clear();
    _rules.clear();
    _load();
    _changes.add(null);
    _arm();
  }

  final Library library;
  final Catalog catalog;
  bool Function(Room)? _dispatch;
  bool Function()? _canOpen;
  void attach({required bool Function(Room) dispatch,required bool Function() canOpen}) {
    _dispatch = dispatch;
    _canOpen = canOpen;
  }
  final _rules = <String,Appointment>{};
  final _pending = <String,(DateTime,Room)>{};
  final _offline = <String,DateTime>{};
  final _checked = <RoomId,DateTime>{};
  final _recent = <String,DateTime>{};
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  List<Appointment> get entries => List.unmodifiable(_rules.values);
  int _change = 0;
  int get revision => _change;
  bool _active = false, _disposed = false, _polling = false;
  Timer? _alarm, _poll;
  DateTime? _heldUntil;
  DateTime? _firstObservation;

  bool supports(Room room) => catalog.all.any((s) => s.id == room.id.source && s is StatusSource);
  void _store() {
    _commitRules(_rules,_tags);
    if (!_disposed) _changes.add(null);
  }

  void edit(Iterable<Appointment> values,{bool remove=false,
      Map<String,bool?> tagChanges=const {}}) {
    if(_disposed) return;
    final tags={..._tags};
    for(final entry in tagChanges.entries) {
      final name=entry.key.trim();
      if(name.isEmpty || name.length>80) throw const Failure(Problem.unavailable,'标签名称无效');
      final enabled=entry.value;
      if(enabled==null) { tags.remove(name); } else { tags[name]=enabled; }
    }
    final next = {..._rules};
    for (final item in values) {
      if (!RoomQueue.eligible(item.room)) continue;
      if (remove) {
        next.remove(item.id);
      } else {
        next[item.id] = _withLastEvent(item);
      }
    }
    if (next.length+tags.length > 10000) throw const Failure(Problem.unavailable,'计划数量已达上限');
    if(tags.isEmpty && _claims.isNotEmpty) {
      next.updateAll((_,rule)=>_withLastEvent(rule));
    }
    _commitRules(next,tags);
    _tags..clear()..addAll(tags);
    if(tags.isEmpty) _claims.clear();
    for(final id in {...next.keys,..._rules.keys}) {
      if(identical(next[id],_rules[id])) continue;
      final item=next[id]??_rules[id]!;
      _pending.remove(id);
      _offline.remove(id);
      _checked.remove(item.room.id);
    }
    _rules..clear()..addAll(next);
    _change++;
    if(!_disposed) _changes.add(null);
    _arm();
  }

  void foreground(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    if (!active) _change++;
    if (!active) {
      _pending.clear();
      _checked.clear();
    }
    _arm();
  }

  void _arm() {
    _alarm?.cancel();
    _poll?.cancel();
    if (!_active || _disposed) return;
    _refreshMembership();
    final tagsActive=_tags.containsValue(true);
    final enabled=_effective.where((r)=>r.enabled);
    if(enabled.isEmpty && !tagsActive) return;
    _alarm = Timer.periodic(const Duration(seconds:3),(_) => _due());
    if (tagsActive || enabled.any((v) => v.kind == AppointmentKind.live)) {
      _poll = Timer.periodic(const Duration(seconds:45),(_) => unawaited(_scan()));
      unawaited(_scan());
    }
    _due();
  }

  /// A platform refresh can provide the same observation as a background
  /// poll. Editing or disabling a rule invalidates any outstanding answer.
  void observed(Room room,int revision) {
    if (_disposed || !_active || revision != _change) return;
    final id = 'live/' + room.id.key;
    final target=_derived[id]??_rules[id];
    if(target==null || !target.enabled) return;
    final job=_withLastEvent(target);
    final now = DateTime.now();
    _checked[room.id] = now;
    if (room.status == Broadcast.offline) {
      _pending.remove(id);
      _offline.putIfAbsent(id,() => now);
      return;
    }
    if (room.status != Broadcast.live) {
      _pending.remove(id);
      return;
    }
    final began = room.started;
    final stamp = began != null && began.isBefore(now.add(const Duration(minutes:1)))
        ? began.millisecondsSinceEpoch : 0;
    final old = _offline.remove(id);
    final restarted = old != null && now.difference(old) >= const Duration(minutes:2);
    if (job.claimed == 0 || restarted || stamp > 0 && stamp >= (job.at > 0 ? job.at : job.claimed) + 60000) {
      if (_pending.isEmpty) _firstObservation = now;
      _pending[id] = (now,room);
    }
  }

  Future<void> _scan() async {
    if (_polling || _disposed || !_active) return;
    final ticket = _change;
    final now = DateTime.now();
    _refreshMembership();
    final due = _effective.where((r) {
      final at = _checked[r.room.id];
      return r.enabled && r.kind == AppointmentKind.live &&
          (at == null || now.difference(at) >= const Duration(seconds:35));
    }).toList();
    if (due.isEmpty) return;
    _polling = true;
    final iterator = due.iterator;
    final stopped = <String>{};
    Future<void> worker() async {
      while (!_disposed && ticket == _change && _active && iterator.moveNext()) {
        final room = iterator.current.room;
        if (stopped.contains(room.id.source)) continue;
        final site = catalog.all.where((s) => s.id == room.id.source).firstOrNull;
        if (site is! StatusSource) continue;
        _checked[room.id] = DateTime.now();
        try {
          final fresh = await (site as StatusSource).status(room).timeout(const Duration(seconds:9));
          if (room.id == fresh.id) observed(fresh,ticket);
        } on Failure catch (e) {
          if (e.kind == Problem.throttled || e.kind == Problem.login) stopped.add(room.id.source);
        } catch (_) {}
      }
    }
    try {
      await Future.wait([worker(),worker()]);
      if (ticket == _change) { _polling = false; _due(); }
    } finally {
      _polling = false;
      if (!_disposed && _active && ticket != _change) unawaited(_scan());
    }
  }

  void _due() {
    if (_disposed || !_active) return;
    final now = DateTime.now();
    const tolerance = Duration(minutes:2);
    _pending.removeWhere((_,event) => now.difference(event.$1) > tolerance);
    _recent.removeWhere((_,at) => now.difference(at) > tolerance);
    if (_canOpen?.call() != true || (_heldUntil?.isAfter(now) ?? false)) return;
    if (_pending.isEmpty && !_rules.values.any((r) => r.enabled && r.kind != AppointmentKind.live)) return;
    final saved = library.preference('roomLiveOpenPolicy');
    final policy = saved is Json ? saved : const <String,Object?>{};
    final hold = policy['holdSeconds'] is int ? (policy['holdSeconds'] as int).clamp(0,3600) : 30;
    final daily = <Appointment>[];
    final live = <Appointment>[];
    bool updated = false;
    if(_pending.isNotEmpty && _tags.containsValue(true)) _refreshMembership();
    for (final job in _effective.toList()) {
      if (!job.enabled) continue;
      final due = job.deadline(now);
      if (due == null) {
        final began = _firstObservation;
        if (began != null && now.difference(began) >= const Duration(milliseconds:900) &&
            (!_polling || now.difference(began) >= const Duration(seconds:10)) &&
            _pending.containsKey(job.id)) live.add(job);
      } else if (!due.isAfter(now) && job.claimed != due.millisecondsSinceEpoch) {
        if (now.difference(due) <= tolerance) {
          daily.add(job);
        } else if (job.kind == AppointmentKind.countdown) {
          _rules[job.id] = job.edit(enabled:false);
          updated = true;
        }
      }
    }
    final keyword = (policy['keyword'] ?? '').toString().trim().toLowerCase();
    final tag = (policy['priorityTag'] ?? '').toString().trim();
    final labels = tag.isNotEmpty && live.isNotEmpty && library is FollowNotes
        ? (library as FollowNotes).loadFollowNotes().labels : null;
    final order = policy['order'] == 'reverse' ? live.reversed : live;
    final priority = <Appointment>[], rest = <Appointment>[];
    for (final item in order) {
      final room = _pending[item.id]!.$2;
      final preferred = tag.isNotEmpty && (labels == null ? library.tagsFor(room.id).contains(tag) : labels[room.id.key]?.contains(tag) == true) ||
          keyword.isNotEmpty && (room.name + ' ' + room.title).toLowerCase().contains(keyword);
      (preferred ? priority : rest).add(item);
    }
    for (final item in [...daily,...priority,...rest]) {
      final room = _pending[item.id]?.$2 ?? item.room;
      final eventId = item.id;
      if (_recent.containsKey(eventId) && item.kind == AppointmentKind.live) continue;
      if (_dispatch?.call(room) != true) break;
      _recent[eventId] = now;
      _pending.remove(item.id);
      final fired=item.edit(enabled:item.kind!=AppointmentKind.countdown,
          claimed:item.deadline(now)?.millisecondsSinceEpoch??now.millisecondsSinceEpoch,
          at:room.started?.millisecondsSinceEpoch??0);
      if(_derived.containsKey(item.id)) {
        _derived[item.id]=fired;
      } else {
        _rules[item.id]=fired;
      }
      if(item.kind==AppointmentKind.live && _tags.isNotEmpty) {
        _claims.remove(item.id);
        _claims[item.id]=(fired.claimed,fired.at);
        if(_claims.length>10000) _claims.remove(_claims.keys.first);
      }
      _heldUntil = now.add(Duration(seconds:hold));
      updated = true;
      break;
    }
    if (updated) _store();
    if (!_tags.containsValue(true) && !_rules.values.any((r) => r.enabled)) { _alarm?.cancel(); _poll?.cancel(); }
  }

  void dispose() {
    _change++;
    _dispatch = null;
    _canOpen = null;
    _disposed = true;
    _active = false;
    _alarm?.cancel();
    _poll?.cancel();
    unawaited(_changes.close());
  }
}
