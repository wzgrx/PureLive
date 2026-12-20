import 'dart:async';
import 'dart:math' show Random;

import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog;
import 'automatic.dart';

part 'agenda_ends.dart';

enum AppointmentKind { daily, countdown, live }

/// Invoke once, synchronously around the player switch or Navigator.push.
/// Resource retirement happens before this point and never spends a plan.
typedef AgendaDelivery = bool Function(bool Function() present);
typedef _Observation = ({DateTime checked,Room room,int? profile});
typedef _Proposal = ({Appointment job,Room room,int? deadline,Object? policy});

/// A short per-room ledger. Neither a playlist address nor a stream key is
/// suitable as the identity of a broadcast. Only provider IDs are accepted.
typedef _Receipt=({int claimed,int started,List<String> broadcasts});
List<String> _history(Object? values) {
  if(values is! List) return const [];
  final ids=values.reversed.whereType<String>().where(Room.validOccurrence).take(16);
  return List.unmodifiable(ids.toSet().toList().reversed);
}

int _startOf(Room room,DateTime now) {
  final start=room.started;
  if (start==null || start.isAfter(now.add(const Duration(minutes:1)))) return 0;
  return start.millisecondsSinceEpoch>0 ? start.millisecondsSinceEpoch:0;
}

final class Appointment {
  const Appointment(this.room,this.kind,this.value,{this.enabled = true,this.claimed = 0,this.at = 0,
      this.slot = '',this.broadcasts=const [],this.localDay=0});
  final Room room;
  final AppointmentKind kind;
  final int value,claimed,at,localDay;
  final bool enabled;
  final String slot;
  final List<String> broadcasts;
  String get id => kind.name + '/' + room.id.key + (slot.isEmpty ? '' : '/' + slot);
  Appointment edit({bool? enabled,int? value,int? claimed,int? at,List<String>? broadcasts,int? localDay}) =>
      Appointment(room,kind,value ?? this.value,enabled:enabled ?? this.enabled,
        claimed:claimed ?? this.claimed,at:at ?? this.at,slot:slot,broadcasts:broadcasts??this.broadcasts,
        localDay:localDay??this.localDay);

  static int civil(DateTime time)=>time.year*10000+time.month*100+time.day;

  DateTime? deadline(DateTime now) {
    if(kind==AppointmentKind.live) return null;
    if(kind==AppointmentKind.countdown) return DateTime.fromMillisecondsSinceEpoch(value,isUtc:now.isUtc);
    DateTime on(int day)=>now.isUtc
        ? DateTime.utc(now.year,now.month,day,value~/60,value%60)
        : DateTime(now.year,now.month,day,value~/60,value%60);
    final today=on(now.day);
    // The grace interval for a 23:59 reminder straddles local midnight.
    if(today.isAfter(now) && now.hour==0 && now.minute<2 && value>=1438) {
      final yesterday=on(now.day-1);
      if(now.difference(yesterday)<=const Duration(minutes:2)) return yesterday;
    }
    return today;
  }

  bool consumed(DateTime occurrence) {
    if(kind!=AppointmentKind.daily) return claimed==occurrence.millisecondsSinceEpoch;
    if(localDay!=0) return localDay==civil(occurrence);
    if(claimed<=0 || claimed>8640000000000000) return false;
    return civil(DateTime.fromMillisecondsSinceEpoch(claimed,isUtc:occurrence.isUtc))==civil(occurrence);
  }

  Json get data => {
    if (slot.isNotEmpty) 'slot':slot,
    if (kind==AppointmentKind.daily && localDay!=0) 'localDay':localDay,
    if (kind==AppointmentKind.live && broadcasts.isNotEmpty) 'broadcasts':broadcasts,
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
      if (!(kind==AppointmentKind.live ? RoomQueue.channel(room) : RoomQueue.eligible(room))) return null;
      final slot = data['slot'];
      return Appointment(room,kind,value,enabled:data['enabled'] == true,
        slot:kind != AppointmentKind.live && slot is String && RegExp(r'^[a-f0-9]{32}$').hasMatch(slot) ? slot : '',
        claimed:data['claimed'] is int ? data['claimed'] as int : 0,
        at:data['at'] is int ? data['at'] as int : 0,
        localDay:kind==AppointmentKind.daily && data['localDay'] is int ? data['localDay'] as int:0,
        broadcasts:kind==AppointmentKind.live?_history(data['broadcasts']):const []);
    } on FormatException { return null; }
  }
}

// One saved tag can refer to the entire imported library. The editor's
// limit on explicit rules must not truncate its membership or receipts.
const _agendaReceiptLimit=100000;

/// Short-lived read view for a scan or dispatch. Never hold a second full
/// library in memory while the requests are in flight.
final class _AgendaDirectory {
  _AgendaDirectory(this.library);
  final Library library;
  Object? get _revision=>library is FollowListRevision
      ? (library as FollowListRevision).followListRevision:null;
  late final Object? version=_revision;
  late final rooms=library.favorites;
  late final labels=RoomOrdering.labels(library);
  bool get current=>version==null || version==_revision;
}

/// A foreground-only dispatcher. Persisted deadlines survive a restart,
/// while in-flight network responses are valid only for the same rules.
class WatchAgenda {
  WatchAgenda(this.library,this.catalog) { _load(); }

  final _tags=<String,bool>{};
  final _derived=<String,Appointment>{};
  final _claims=<String,_Receipt>{};
  Map<String,bool> get tagRules=>Map.unmodifiable(_tags);
  Iterable<Appointment> get _effective sync* {
    for(final job in _rules.values) {
      if(!_derived.containsKey(job.id)) yield _withLastEvent(job);
    }
    yield* _derived.values;
  }

  /// A single active subscription per room, including rooms selected by
  /// several tags and individual rules. Never expand tags into saved rules.
  Object? _membershipVersion;
  bool _refreshMembership(_AgendaDirectory directory) {
    final version=directory.version;
    if(version!=null && _membershipVersion==version) return true;
    final active={for(final e in _tags.entries) if(e.value) e.key};
    final next=<String,Appointment>{};
    if(active.isNotEmpty) {
      final labels=directory.labels;
      for(final room in directory.rooms) {
        if(!supports(room) ||
            labels[room.id.key]?.any(active.contains)!=true) continue;
        final id='live/'+room.id.key;
        final saved=_rules[id];
        if(saved?.enabled==true) continue;
        next[id]=_withLastEvent(Appointment(room,AppointmentKind.live,0,
            claimed:saved?.claimed??0,at:saved?.at??0,
            broadcasts:saved?.broadcasts??const []));
      }
    }
    // A second window edited the list between the labels and room reads.
    // Keep the previous generation intact and retry on the next tick.
    if(!directory.current) return false;
    for(final old in _derived.values) {
      if(next.containsKey(old.id) || _rules[old.id]?.enabled==true) continue;
      _pending.remove(old.id);
      _offline.remove(old.id);
      _checked.remove(old.room.id);
    }
    _derived..clear()..addAll(next);
    _membershipVersion=version;
    return true;
  }

  Appointment _withLastEvent(Appointment rule) {
    if(rule.kind!=AppointmentKind.live) return rule;
    final event=_claims[rule.id];
    if(event==null || event.claimed<=rule.claimed) return rule;
    return rule.edit(claimed:event.claimed,at:event.started,broadcasts:event.broadcasts);
  }

  void editTags(Iterable<String> labels,{bool? enabled}) =>
      edit(const [],tagChanges:{for(final label in labels) label:enabled});

  // The durable generation detects even pause -> resume with identical data.
  // The editor ticket also changes when a backup replaces the in-memory set.
  static const _versionKey='watchAgendaGeneration';
  static const _openedKey='watchLastOpened';
  late Json _saved;
  int _editorVersion=0;
  int get editorVersion=>_editorVersion;

  void _commitRules(Map<String,Appointment> rules,Map<String,bool> tags,
      {Map<String,_Receipt>? claims,int? openedAt,Json conditions=const {}}) {
    _offline.flush();
    final version=_saved[_versionKey];
    final updates=<String,Object?>{
      _versionKey:version is int && version>=0?version+1:1,
      _openedKey:openedAt??_saved[_openedKey],
      'watchAgenda':[
        for(final plan in rules.values) plan.data,
        for(final tag in tags.entries)
          {'kind':'tag','tagName':tag.key,'enabled':tag.value},
      ],
      'watchTagClaims':{if(tags.isNotEmpty)
        for(final e in (claims??_claims).entries)
          e.key:[e.value.claimed,e.value.started,if(e.value.broadcasts.isNotEmpty) e.value.broadcasts]},
    };
    if (!replacePreferenceGroup(library,{..._saved,...conditions},updates)) {
      // Do not dispatch or overwrite another window's more recent edit.
      _invalidateWork();
      scheduleMicrotask(() { if (!_disposed) reload(); });
      throw const Failure(Problem.cancelled,'观看计划已在其他窗口更新，请重新选择');
    }
    _saved=updates;
    _offline.advance(updates[_versionKey]);
    _editorVersion++;
  }

  void _load() {
    _derived.clear();
    _tags.clear();
    _claims.clear();
    _editorVersion++;
    _saved={for (final key in const ['watchAgenda','watchTagClaims',_versionKey,_openedKey])
        key:library.preference(key)};
    _offline.load(_saved[_versionKey]);
    final seen=_saved['watchTagClaims'];
    if(seen is Json) {
      for(final item in seen.entries.take(_agendaReceiptLimit)) {
        final times=item.value;
        if(item.key.startsWith('live/') && item.key.length<=256 && times is List &&
            (times.length==2 || times.length==3) && times[0] is int && times[1] is int) {
          _claims[item.key]=(claimed:times[0] as int,started:times[1] as int,
              broadcasts:times.length==3?_history(times[2]):const <String>[]);
        }
      }
    }
    final raw = _saved['watchAgenda'];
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
    _invalidateWork();
    catalog.statusChecks.detach();
    _firstObservation=null;
    _pending.clear();
    _checked.clear();
    _offline.flush();
    _profiles.clear();
    _rules.clear();
    _load();
    _changes.add(null);
    _arm();
  }

  final Library library;
  final Catalog catalog;
  Future<void> Function(Room,AgendaDelivery)? _dispatch;
  bool Function()? _canOpen;
  Object? _preparing;
  void attach({required bool Function(Room) dispatch,required bool Function() canOpen}) {
    attachGuarded(canOpen:canOpen,dispatch:(room,deliver) async {
      deliver(()=>dispatch(room));
    });
  }
  void attachGuarded({required Future<void> Function(Room,AgendaDelivery) dispatch,
      required bool Function() canOpen}) {
    _dispatch = dispatch;
    _canOpen = canOpen;
  }
  final _rules = <String,Appointment>{};
  final _pending = <String,_Observation>{};
  final _profiles=<String,int?>{};
  void _checkProfiles() {
    for(final site in _profiles.keys.toList()) {
      final profile=catalog.profileRevision?.call(site);
      if(profile==_profiles[site]) continue;
      _profiles[site]=profile;
      _pending.removeWhere((_,value)=>value.room.id.source==site);
      _checked.removeWhere((id,_)=>id.source==site);
      _offline.forgetSource(site);
    }
  }
  late final _offline=_ConfirmedEnds(library);
  // Throttle from completion, but arbitrate overlapping recorder, follow
  // and schedule samples by their issue time. An earlier slow response
  // cannot withdraw a later start or hide a later confirmed end.
  final _checked=<RoomId,({DateTime at,DateTime? issued})>{};
  final _changes = StreamController<void>.broadcast();
  Stream<void> get changes => _changes.stream;
  List<Appointment> get entries => List.unmodifiable(_rules.values);
  int _change = 0;
  int get revision => _change;
  bool _active = false, _disposed = false;
  int? _scanning;
  bool get _polling=>_scanning==_change;

  void _invalidateWork() {
    _membershipVersion=null;
    _change++;
    _preparing=null;
    _scanning=null;
  }
  Timer? _alarm, _poll, _windowPoll;

  /// Other desktop windows can change the very first plan while this
  /// instance has no polling jobs. Read just the generation, not all rules.
  bool _syncWindow() {
    if(_disposed || !_active) return false;
    try {
      if(library.preference(_versionKey)==_saved[_versionKey]) return false;
      reload();
      return true;
    } catch (_) {
      // A busy store cannot authorize a second window to issue a claim.
      return false;
    }
  }
  DateTime? _firstObservation;

  // A channel can be showing a finite recording when the user subscribes
  // or the app restarts. Keep checking that channel. A JD programme ID,
  // an archive selection and a time-shifted item are not reusable channels.
  bool supports(Room room) => RoomQueue.channel(room) && !room.lookupHint &&
      !room.fromArchive && room.timeshift==null && room.link?.scheme!='file' &&
      (!room.finitePlayback || room.huyaRecording || room.weiboReplay || room.baiduReplay) &&
      catalog.statusChecks.supports(room);
  static String _newSlot() {
    final rng=Random.secure();
    return List.generate(16,(_)=>rng.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  }

  /// Reusing a matching deadline preserves its local delivery receipt. A
  /// different time is an independent plan, even on the same broadcaster.
  List<Appointment> additions(Iterable<Room> rooms,AppointmentKind kind,int value) {
    final exact={
      for(final task in _rules.values)
        if(task.kind==kind && (kind==AppointmentKind.live || task.value==value)) task.room.id:task,
    };
    final picked=<RoomId,Appointment>{};
    for(final room in rooms) {
      if(picked.containsKey(room.id)) continue;
      final old=exact[room.id];
      if(old!=null) {
        picked[room.id]=old.edit(enabled:true);
        continue;
      }
      var plan=Appointment(room,kind,value);
      while(_rules.containsKey(plan.id)) {
        if(kind==AppointmentKind.live) break;
        plan=Appointment(room,kind,value,slot:_newSlot());
      }
      picked[room.id]=plan;
    }
    return picked.values.toList();
  }

  void reschedule(List<Appointment> plans,AppointmentKind kind,int value,{required int expectedVersion}) {
    if (plans.isEmpty || kind==AppointmentKind.live || plans.any((p)=>
        p.kind==AppointmentKind.live || !identical(_rules[p.id],p))) {
      throw const Failure(Problem.cancelled,'定时计划已更新，请重新选择');
    }
    if (value<0 || kind==AppointmentKind.daily && value>=1440 ||
        kind==AppointmentKind.countdown && value<=DateTime.now().millisecondsSinceEpoch) {
      throw const Failure(Problem.malformed,'请选择有效的时间');
    }
    final selected=plans.map((r)=>r.id).toSet();
    final reserved=_rules.keys.toSet()..removeAll(selected);
    final busy=<RoomId>{
      for(final other in _rules.values)
        if(!selected.contains(other.id) && other.kind==kind && other.value==value) other.room.id,
    };
    for(final item in plans) {
      if(!busy.add(item.room.id)) {
        throw const Failure(Problem.malformed,'同一直播间已有这个时间的计划，请分开修改或更换时间');
      }
    }
    final changed=<Appointment>[];
    // Daily and countdown rules can coexist on one room. Changing the type
    // must not overwrite an unselected appointment with the same room key.
    for (final old in plans) {
      var target=old.kind==kind && old.value==value?old:
          Appointment(old.room,kind,value,enabled:old.enabled,slot:old.slot);
      if (reserved.contains(target.id)) {
        do {
          target=Appointment(old.room,kind,value,enabled:old.enabled,slot:_newSlot());
        } while (reserved.contains(target.id));
      }
      reserved.add(target.id);
      changed.add(target);
    }
    edit(changed,discard:selected,expectedVersion:expectedVersion);
  }

  /// Replace only the live rules opened by this editor. Retained rules keep
  /// their activation state and last observed broadcast, including tag rules.
  void replaceLiveTargets({required Set<String> selected,required Set<String> keep,
      required List<Room> addRooms,required Set<String> addTags,required int expectedVersion}) {
    final known=<String>{
      for(final job in _rules.values) if(job.kind==AppointmentKind.live) job.id,
      for(final tag in _tags.keys) 'tag/'+tag,
    };
    if (selected.isEmpty || !known.containsAll(selected) || !selected.containsAll(keep) ||
        expectedVersion!=_editorVersion) {
      throw const Failure(Problem.cancelled,'开播插播目标已变化，请重新选择');
    }
    final discard=<String>{};
    final tagChanges=<String,bool?>{};
    final insert=<String,Appointment>{};
    for(final id in selected.difference(keep)) {
      if (id.startsWith('tag/')) {
        tagChanges[id.substring(4)]=null;
      } else {
        discard.add(id);
      }
    }
    for(final room in addRooms) {
      final plan=Appointment(room,AppointmentKind.live,0);
      if (known.contains(plan.id) || !supports(room)) {
        throw const Failure(Problem.cancelled,'所选直播间已配置或不支持开播检查');
      }
      insert[plan.id]=plan;
    }
    for(final tag in addTags) {
      if (_tags.containsKey(tag) || tag!=tag.trim() || tag.isEmpty || tag.length>80) {
        throw const Failure(Problem.cancelled,'标签已配置或名称无效');
      }
      tagChanges[tag]=true;
    }
    if (keep.isEmpty && insert.isEmpty && addTags.isEmpty) {
      throw const Failure(Problem.malformed,'请至少保留一个目标，或使用取消所选计划');
    }
    edit(insert.values,tagChanges:tagChanges,discard:discard,expectedVersion:expectedVersion);
  }

  void edit(Iterable<Appointment> values,{bool remove=false,int? expectedVersion,
      Set<String> discard=const {},Map<String,bool?> tagChanges=const {}}) {
    if (_disposed) return;
    if (expectedVersion!=null && expectedVersion!=_editorVersion) {
      throw const Failure(Problem.cancelled,'计划已更新，请重新选择后保存');
    }
    final tags={..._tags};
    for(final entry in tagChanges.entries) {
      final name=entry.key.trim();
      if(name.isEmpty || name.length>80) throw const Failure(Problem.unavailable,'标签名称无效');
      final enabled=entry.value;
      if(enabled==null) { tags.remove(name); } else { tags[name]=enabled; }
    }
    final next = {..._rules};
    for (final id in discard) {
      if (!next.containsKey(id)) {
        throw const Failure(Problem.cancelled,'插播目标已更新，请重新选择');
      }
      next.remove(id);
    }
    for (final item in values) {
      if (!(item.kind==AppointmentKind.live?supports(item.room):RoomQueue.eligible(item.room))) continue;
      if (remove) {
        next.remove(item.id);
      } else {
        next[item.id] = _withLastEvent(item);
      }
    }
    if (next.length+tags.length > 10000) throw const Failure(Problem.unavailable,'计划数量已达上限');
    // Changing from an explicit rule to a matching tag must not launch
    // the currently watched broadcast a second time. Carry its receipt
    // in the same transaction as the edit, including pause and removal.
    final receipts=<String,_Receipt>{};
    if(tags.isNotEmpty) {
      receipts.addAll(_claims);
      for(final task in _rules.values) {
        if(task.kind!=AppointmentKind.live || task.claimed<=0 ||
            (receipts[task.id]?.claimed??0)>=task.claimed) continue;
        receipts[task.id]=(claimed:task.claimed,started:task.at,broadcasts:task.broadcasts);
      }
      if(receipts.length>_agendaReceiptLimit) {
        final oldest=receipts.keys.toList()..sort((a,b)=>
            receipts[a]!.claimed.compareTo(receipts[b]!.claimed));
        for(final key in oldest.take(receipts.length-_agendaReceiptLimit)) { receipts.remove(key); }
      }
    } else if(_claims.isNotEmpty) {
      next.updateAll((_,rule)=>_withLastEvent(rule));
    }
    _commitRules(next,tags,claims:receipts);
    _tags..clear()..addAll(tags);
    _claims..clear()..addAll(receipts);
    for(final id in {...next.keys,..._rules.keys}) {
      if(identical(next[id],_rules[id])) continue;
      final item=next[id]??_rules[id]!;
      _pending.remove(id);
      _offline.remove(id);
      _checked.remove(item.room.id);
    }
    _rules..clear()..addAll(next);
    _invalidateWork();
    catalog.statusChecks.detach();
    if(!_disposed) _changes.add(null);
    _arm();
  }

  void foreground(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    _windowPoll?.cancel();
    _windowPoll=null;
    if(active) {
      _windowPoll=Timer.periodic(const Duration(seconds:30),(_)=>_syncWindow());
      if(_syncWindow()) return;
    }
    if (!active) {
      _offline.flush();
      _invalidateWork();
      catalog.statusChecks.detach();
      _firstObservation=null;
      _pending.clear();
      _checked.clear();
    }
    _arm();
  }

  void _arm() {
    _alarm?.cancel();
    _poll?.cancel();
    if (!_active || _disposed) return;
    final tagsActive=_tags.containsValue(true);
    if(!tagsActive && _derived.isNotEmpty) _refreshMembership(_AgendaDirectory(library));
    final enabled=_rules.values.where((r)=>r.enabled);
    if(enabled.isEmpty && !tagsActive) return;
    _alarm = Timer.periodic(const Duration(seconds:3),(_) => _due());
    if (tagsActive || enabled.any((v) => v.kind == AppointmentKind.live)) {
      _poll = Timer.periodic(const Duration(seconds:45),(_) => unawaited(_scan()));
      unawaited(_scan());
    }
    _due();
  }

  /// Capture the subscription at request start. A background recording
  /// can outlive this foreground, an account change or a rule edit.
  void Function(Room,DateTime)? beginMonitorObservation() {
    if (!_active || _disposed || _rules.isEmpty && _derived.isEmpty) return null;
    final revision=_change;
    return (room,issued)=>observed(room,revision,requested:issued);
  }

  /// A platform refresh can provide the same observation as a background
  /// poll. Editing or disabling a rule invalidates any outstanding answer.
  void observed(Room room,int revision,{DateTime? requested}) {
    if (_disposed || !_active || revision != _change) return;
    final id = 'live/' + room.id.key;
    final target=_derived[id]??_rules[id];
    if(target==null || !target.enabled) return;
    final now = DateTime.now();
    final site=room.id.source;
    final profile=catalog.profileRevision?.call(site);
    if(_profiles.containsKey(site) && _profiles[site]!=profile) _checkProfiles();
    _profiles[site]=profile;
    final issued=requested==null || requested.isAfter(now)?now:requested;
    final lastCheck=_checked[room.id]?.issued;
    if (lastCheck!=null && !lastCheck.isAfter(now) && !issued.isAfter(lastCheck)) return;
    final job=_withLastEvent(target);
    _checked[room.id]=(at:now,issued:issued);
    if (room.status==Broadcast.offline || room.status==Broadcast.replay ||
        room.listingNotice==ListingNotice.carousel) {
      _pending.remove(id);
      _offline.observe(job,now,profile);
      return;
    }
    if (room.status!=Broadcast.live || room.finitePlayback ||
        room.listingNotice!=null || !supports(room)) {
      _pending.remove(id);
      return;
    }
    final stamp=_startOf(room,now);
    final code=room.liveOccurrence;
    final restarted=_offline.restarted(job,now,profile);
    final known=code.isNotEmpty && job.broadcasts.contains(code);
    // Keep verified long gaps until navigation accepts the new show. A
    // short reconnect or a known simulcast must cancel that evidence.
    if (!restarted || known) _offline.remove(id);
    final changed=code.isNotEmpty && job.broadcasts.isNotEmpty && !known;
    final advanced=stamp>0 && stamp >= (job.at>0 ? job.at : job.claimed)+60000;
    // A known ID beats a corrected clock. A genuinely new ID can restart
    // within seconds without an intermediate offline poll.
    final newEvent=job.claimed==0 || !known && (restarted || changed || advanced);
    final waiting=_pending[id];
    if(waiting!=null) {
      final before=waiting.room.liveOccurrence;
      final priorStart=_startOf(waiting.room,now);
      if (before.isNotEmpty && code.isEmpty ||
          stamp>0 && priorStart>stamp && before!=code) return;
      // A more recent definitive sample of an already delivered show
      // withdraws a superseded offer, even while the player is releasing.
      if (known) {
        _pending.remove(id);
        return;
      }
    } else if(!newEvent) {
      // A provider can expose the ID only on its second reply. Remember
      // that ID without interrupting, or the NEXT genuine ID is lost too.
      if(code.isNotEmpty && job.broadcasts.isEmpty && job.claimed>0) {
        _learnOccurrence(job,code,stamp);
      }
      return;
    }
    if (_pending.isEmpty || _firstObservation==null || _firstObservation!.isAfter(now)) {
      _firstObservation = now;
    }
    _pending[id] = (checked:now,room:room,profile:profile);
  }

  Map<String,_Receipt> _receiptsFor(Appointment job) {
    final claims={..._claims};
    if(job.kind==AppointmentKind.live && _tags.isNotEmpty) {
      claims.remove(job.id);
      claims[job.id]=(claimed:job.claimed,started:job.at,broadcasts:job.broadcasts);
      if(claims.length>_agendaReceiptLimit) claims.remove(claims.keys.first);
    }
    return claims;
  }

  void _learnOccurrence(Appointment job,String code,int stamp) {
    final learned=job.edit(broadcasts:[code],at:job.at>0?job.at:stamp);
    final next={..._rules};
    final explicit=next[job.id];
    if(explicit!=null) next[job.id]=learned.edit(enabled:explicit.enabled);
    final claims=_receiptsFor(learned);
    try {
      _commitRules(next,_tags,claims:claims);
    } catch (_) {
      // Do not fail the rest of a batch for one stale room. A conflicting
      // editor schedules a reload, and a busy store gets another fresh poll.
      return;
    }
    if(explicit!=null) _rules[job.id]=next[job.id]!;
    if(_derived.containsKey(job.id)) _derived[job.id]=learned;
    _claims..clear()..addAll(claims);
    if(!_disposed) _changes.add(null);
  }

  Json _policy() {
    final saved=library.preference('roomLiveOpenPolicy');
    return saved is Json?saved:const <String,Object?>{};
  }

  // Use identical stable tiers for scheduling and final selection. A tag
  // outranks a keyword, including when several platforms answer out of order.
  List<List<Appointment>> _ordered(
      List<Appointment> jobs,Json policy,Room Function(Appointment) resolve,_AgendaDirectory directory) {
    final needle=(policy['keyword']??'').toString().trim().toLowerCase();
    final tag=(policy['priorityTag']??'').toString().trim();
    final labels=tag.isNotEmpty && jobs.isNotEmpty ? directory.labels : null;
    final tiers=List.generate(4,(_)=><Appointment>[]);
    for(final task in policy['order']=='reverse'?jobs.reversed:jobs) {
      final room=resolve(task);
      final tagged=labels?[room.id.key]?.contains(tag)==true;
      final matches=needle.isNotEmpty && (room.name+' '+room.title).toLowerCase().contains(needle);
      tiers[(tagged?0:2)+(matches?0:1)].add(task);
    }
    return tiers;
  }

  Future<void> _scan() async {
    if (_polling || _disposed || !_active) return;
    final ticket = _change;
    _checkProfiles();
    final now = DateTime.now();
    final directory=_AgendaDirectory(library);
    if(!_refreshMembership(directory)) return;
    final due = _effective.where((r) {
      final at = _checked[r.room.id]?.at;
      return r.enabled && r.kind == AppointmentKind.live &&
          (at == null || at.isAfter(now) || now.difference(at) >= const Duration(seconds:35));
    }).toList();
    if (due.isEmpty) return;
    _scanning=ticket;
    try {
      // Use the current card, including the provider's host identity. A tag
      // rule and a manual refresh can then join the same in-flight check.
      final explicit={for(final job in due) if(!_derived.containsKey(job.id)) job.room.id};
      final latest=<RoomId,Room>{
        if(explicit.isNotEmpty)
          for(final room in directory.rooms) if(explicit.contains(room.id)) room.id:room,
      };
      final previous={for(final job in due) job.room.id:_checked[job.room.id]};
      final limit=preferenceRules['maxConcurrentRefresh']!.normalize(
          library.preference('maxConcurrentRefresh')) as int;
      Room card(Appointment job)=>latest[job.room.id]??job.room;
      final tiers=_ordered(due,_policy(),card,directory);
      if(!directory.current) return;
      final stopped=<String>{};
      for(final group in tiers) {
        if(group.isEmpty || _disposed || !_active || ticket!=_change) continue;
        await catalog.statusChecks.refresh(group.map(card),monitor:true,
          parallel:limit.clamp(1,2),blockedSources:stopped,
          current:()=>!_disposed && ticket==_change && _active,
          wanted:(room)=>ticket==_change && _active && !_disposed,
          needsRead:(room)=>_checked[room.id]==previous[room.id],
          result:(input,fresh,_,requested) {
            if(fresh!=null) {
              observed(fresh,ticket,requested:requested);
            } else if (_checked[input.id]==previous[input.id]) {
              _checked[input.id]=(at:DateTime.now(),issued:previous[input.id]?.issued);
            }
          },
        );
      }
    } finally {
      // A resumed window or edited plan may already own a newer scan.
      // Its priority window must survive completion of the retired one.
      if (_scanning==ticket) _scanning=null;
    }
    if (ticket==_change) _due();
  }

  _Proposal? _choose(DateTime now,Map<String,Appointment> expired) {
    const tolerance = Duration(minutes:2);
    final directory=_AgendaDirectory(library);
    if(_pending.isNotEmpty) {
      _checkProfiles();
      _pending.removeWhere((_,event)=>event.checked.isAfter(now) ||
          now.difference(event.checked)>tolerance ||
          event.profile!=catalog.profileRevision?.call(event.room.id.source));
    }
    if(_pending.isEmpty) _firstObservation=null;
    if(_pending.isEmpty && !_rules.values.any((r)=>r.enabled && r.kind!=AppointmentKind.live)) return null;
    // Time appointments take precedence. Order an overdue group by actual
    // deadline, keeping the user's original order for identical deadlines.
    _Proposal? scheduled;
    for(final job in _rules.values) {
      if(!job.enabled || job.kind==AppointmentKind.live) continue;
      final due=job.deadline(now)!;
      if(due.isAfter(now) || job.consumed(due)) continue;
      if(job.kind==AppointmentKind.daily && due.hour*60+due.minute!=job.value) continue;
      if(now.difference(due)>tolerance) {
        if(job.kind==AppointmentKind.countdown) expired[job.id]=job.edit(enabled:false);
      } else if(scheduled==null || due.millisecondsSinceEpoch<scheduled.deadline!) {
        scheduled=(job:job,room:job.room,deadline:due.millisecondsSinceEpoch,policy:null);
      }
    }
    if(scheduled!=null) return scheduled;
    final began=_firstObservation;
    if(began==null || now.difference(began)<const Duration(milliseconds:900) ||
        _polling && now.difference(began)<const Duration(seconds:10)) return null;
    final raw=library.preference('roomLiveOpenPolicy');
    final policy=raw is Json?raw:const <String,Object?>{};
    final hold=policy['holdSeconds'] is int?(policy['holdSeconds'] as int).clamp(0,3600):30;
    final last=_saved[_openedKey];
    final elapsed=last is int?now.millisecondsSinceEpoch-last:null;
    final held=hold>0 && elapsed!=null && elapsed>=-60000 && elapsed<hold*1000;
    if(held) return null;
    if(_tags.containsValue(true) && !_refreshMembership(directory)) return null;
    final live=_effective.where((job)=>job.enabled && job.kind==AppointmentKind.live &&
        _pending.containsKey(job.id)).toList();
    final tiers=_ordered(live,policy,(job)=>_pending[job.id]!.room,directory);
    if(!directory.current) return null;
    for(final group in tiers) {
      if(group.isEmpty) continue;
      final job=group.first;
      return (job:job,room:_pending[job.id]!.room,deadline:null,policy:raw);
    }
    return null;
  }

  void _due() {
    if(_disposed || !_active || _preparing!=null || _canOpen?.call()!=true) return;
    final expired=<String,Appointment>{};
    final proposal=_choose(DateTime.now(),expired);
    if(expired.isNotEmpty) {
      final next={..._rules,...expired};
      try {
        _commitRules(next,_tags);
      } catch (_) {
        return;
      }
      _rules.addAll(expired);
      if(!_disposed) _changes.add(null);
    }
    if(proposal!=null) unawaited(_offer(proposal));
    _stopIfEmpty();
  }

  void _stopIfEmpty() {
    if(!_tags.containsValue(true) && !_rules.values.any((r)=>r.enabled)) {
      _alarm?.cancel();
      _poll?.cancel();
    }
  }

  Future<void> _offer(_Proposal proposal) async {
    final dispatch=_dispatch;
    if(dispatch==null) return;
    final token=Object(),revision=_change;
    _preparing=token;
    try {
      await dispatch(proposal.room,(present) {
        if(!identical(_preparing,token)) return false;
        try {
          if(_disposed || !_active || revision!=_change || _canOpen?.call()!=true) return false;
          // Music, wallpaper or a native player can take seconds to release.
          // Recheck the clock, account, membership, ordering and current room.
          final now=DateTime.now();
          final current=_choose(now,{});
          if(current==null || current.job.id!=proposal.job.id ||
              current.deadline!=proposal.deadline || !identical(current.room,proposal.room)) return false;
          return _deliver(current,now,present);
        } finally {
          // A successful route stays open until popped. Its lifetime must
          // not block later interruptions or release another attempt's token.
          if(identical(_preparing,token)) _preparing=null;
        }
      });
    } catch (_) {
      // Retirement failed before navigation. Leave the occurrence unspent.
    } finally {
      if(identical(_preparing,token)) _preparing=null;
    }
  }

  bool _deliver(_Proposal current,DateTime now,bool Function() present) {
    final item=current.job,room=current.room;
    final live=item.kind==AppointmentKind.live;
    final occurrence=live?room.liveOccurrence:'';
    final ids=occurrence.isEmpty?item.broadcasts:
        _history([...item.broadcasts.where((value)=>value!=occurrence),occurrence]);
    final fired=item.edit(enabled:item.kind!=AppointmentKind.countdown,
        claimed:current.deadline??now.millisecondsSinceEpoch,
        localDay:item.kind==AppointmentKind.daily?Appointment.civil(item.deadline(now)!):0,
        at:_startOf(room,now),broadcasts:ids);
    final derived=_derived.containsKey(item.id);
    final next={..._rules,if(!derived) item.id:fired};
    final claims=_receiptsFor(fired);
    final last=_saved[_openedKey];
    // No await between the cross-window compare-and-set and actual push.
    // Rejected navigation can roll back only the version it just acquired.
    _commitRules(next,_tags,claims:claims,openedAt:now.millisecondsSinceEpoch,
        conditions:{if(live) 'roomLiveOpenPolicy':current.policy});
    var accepted=false;
    try {
      accepted=present();
    } finally {
      if(!accepted) _commitRules(_rules,_tags,openedAt:last is int?last:0);
    }
    if(!accepted) return false;
    _rules..clear()..addAll(next);
    if(derived) _derived[item.id]=fired;
    _claims..clear()..addAll(claims);
    if (live) _offline.remove(item.id);
    _pending.remove(item.id);
    if(_pending.isEmpty) _firstObservation=null;
    if(!_disposed) _changes.add(null);
    _stopIfEmpty();
    return true;
  }

  void dispose() {
    _offline.flush();
    _invalidateWork();
    _dispatch = null;
    _preparing=null;
    _canOpen = null;
    _disposed = true;
    _active = false;
    _alarm?.cancel();
    _poll?.cancel();
    _windowPoll?.cancel();
    unawaited(_changes.close());
  }
}
