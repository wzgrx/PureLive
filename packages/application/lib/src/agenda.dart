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

  void _load() {
    final raw = library.preference('watchAgenda');
    if (raw is List) {
      for (final item in raw.whereType<Json>().take(10000)) {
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
    library.setPreference('watchAgenda',_rules.values.map((e) => e.data).toList());
    if (!_disposed) _changes.add(null);
  }

  void edit(Iterable<Appointment> values,{bool remove = false}) {
    final next = {..._rules};
    for (final item in values) {
      if (!RoomQueue.eligible(item.room)) continue;
      if (remove) {
        next.remove(item.id);
      } else {
        next[item.id] = item;
      }
      _pending.remove(item.id);
      _offline.remove(item.id);
      _checked.remove(item.room.id);
    }
    if (next.length > 10000) throw const Failure(Problem.unavailable,'计划数量已达上限');
    _rules..clear()..addAll(next);
    _change++;
    _store();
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
    final enabled = _rules.values.where((r) => r.enabled);
    if (enabled.isEmpty) return;
    _alarm = Timer.periodic(const Duration(seconds:3),(_) => _due());
    if (enabled.any((v) => v.kind == AppointmentKind.live)) {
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
    final job = _rules[id];
    if (job == null || !job.enabled) return;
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
    final due = entries.where((r) {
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
    for (final job in entries) {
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
      _rules[item.id] = item.edit(
        enabled:item.kind != AppointmentKind.countdown,
        claimed:item.deadline(now)?.millisecondsSinceEpoch ?? now.millisecondsSinceEpoch,
        at:room.started?.millisecondsSinceEpoch ?? 0,
      );
      _heldUntil = now.add(Duration(seconds:hold));
      updated = true;
      break;
    }
    if (updated) _store();
    if (!_rules.values.any((r) => r.enabled)) { _alarm?.cancel(); _poll?.cancel(); }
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
