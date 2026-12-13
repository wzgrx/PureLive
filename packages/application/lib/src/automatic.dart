import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show Catalog, Stage, WatchSession;

final class QueuePreview {
  QueuePreview(this.rooms,this.existing,this.repeated,this.unsupported);
  final List<Room> rooms;
  final int existing,repeated,unsupported;
  int get excess=>(existing+rooms.length-RoomQueue.limit).clamp(0,1000000).toInt();
  String get summary=>[
    '新增 '+rooms.length.toString()+' 间',
    if(repeated>0) '已跳过 '+repeated.toString()+' 个重复房间',
    if(unsupported>0) '不支持 '+unsupported.toString()+' 间',
  ].join(' · ');
}

class RoomQueue {
  RoomQueue(this.library);
  final Library library;
  static const key = 'savedRoomQueue';
  static const limit=100;
  Object? _version;
  List<Room> _previous=const [];

  List<Room> read() {
    final raw = _version=library.preference(key);
    final result = <RoomId,Room>{};
    if(raw is List) {
      // Read pre-limit queues in full. They can be reordered or reduced.
      for(final item in raw.whereType<Json>().take(10000)) {
        try {
          final room=Room.read(item);
          if(eligible(room)) result.putIfAbsent(room.id,()=>room);
        } on FormatException { continue; }
      }
    }
    _previous=result.values.toList(growable:false);
    return List.of(_previous);
  }

  static bool eligible(Room room) =>
      !const {'direct','file','iptv','replay'}.contains(room.id.source) &&
      room.id.value.length <= 128 && !room.id.value.contains('://') &&
      !room.id.value.contains('?') && room.status != Broadcast.replay;

  QueuePreview preview(Iterable<Room> candidates) {
    final current=read();
    final known=current.map((r)=>r.id).toSet();
    final additions=<Room>[];
    int repeated=0,unsupported=0;
    for(final room in candidates) {
      if(!eligible(room) || !RelatedChange.supports(room.id)) { unsupported++; continue; }
      if(!known.add(room.id)) { repeated++;continue; }
      additions.add(room);
    }
    return QueuePreview(List.unmodifiable(additions),current.length,repeated,unsupported);
  }

  void replace(Iterable<Room> candidates) {
    final seen=<RoomId>{};
    final rooms=candidates.where((r)=>eligible(r) && seen.add(r.id)).toList();
    final before=_previous.map((r)=>r.id).toSet();
    if(rooms.length>limit && seen.any((id)=>!before.contains(id))) {
      throw FormatException('轮播列表上限为 100 间，请减少 '+(rooms.length-limit).toString()+' 间');
    }
    final encoded=<Json>[for(final room in rooms) {
      'platform':room.id.source,'roomId':room.id.value,
      'nick':room.name,'title':room.title,
      if(room.userId.isNotEmpty) 'userId':room.userId,
    }];
    final store=library;
    if(store is QueueWriter) {
      (store as QueueWriter).saveQueue(encoded,expected:_version);
    } else {
      store.setPreference(key,encoded);
    }
    _previous=rooms;
    _version=encoded;
  }

  QueuePreview add(Iterable<Room> rooms) {
    final result=preview(rooms);
    if(result.rooms.isNotEmpty) replace([..._previous,...result.rooms]);
    return result;
  }
}

/// Owns a single cell, not a decoder. The caller retains the controller when
/// an automatic switch creates the next player and resets it for manual choices.
final class AutoAdvance {
  AutoAdvance(this.catalog,this.library,{
    required this.canMove,required this.replace,required this.occupied,
    required this.exhausted,
  });
  final Catalog catalog;
  final Library library;
  final bool Function() canMove;
  final bool Function(Room) occupied;
  final void Function(Room) replace;
  final void Function() exhausted;
  final _seen = <RoomId>{};
  Timer? _wait, _healthy;
  WatchSession? _current;
  int _epoch = 0, _refresh = 0;
  bool _closed = false, _checking = false, _done = false;
  bool get enabled => library.preference('autoSwitchLiveFollows') == true;

  void reset() {
    _epoch++;
    _wait?.cancel();
    _healthy?.cancel();
    _seen.clear();
    _checking = false;
    _done = false;
    _refresh = 0;
  }

  void dispose() {
    _closed = true;
    reset();
    _current = null;
  }

  void observe(WatchSession session) {
    if (_closed) return;
    if (_current != session) {
      _epoch++;
      _wait?.cancel();
      _healthy?.cancel();
      _current = session;
      _checking = false;
    }
    if (session.stage == Stage.playing) {
      _wait?.cancel();
      if (_seen.isNotEmpty && _healthy?.isActive != true) {
        _healthy = Timer(const Duration(seconds:30),reset);
      }
      return;
    }
    _healthy?.cancel();
    if (session.stage != Stage.failed) {
      _wait?.cancel();
      if (_checking) { _epoch++; _checking = false; }
      return;
    }
    if (_done || _checking || _wait?.isActive == true || !enabled) return;
    final room = session.room;
    if (room == null || !RoomQueue.eligible(room)) return;
    if (!const {Problem.transport,Problem.decoder,Problem.offline,Problem.unavailable}
        .contains(session.problem?.kind)) return;
    final turn = _epoch;
    _wait = Timer(Duration(seconds:_refresh == 1 ? 3 : 1),() {
      if (_closed || turn != _epoch || session.stage != Stage.failed || !enabled) return;
      if (!canMove()) return;
      _seen.add(room.id);
      if (_refresh < 2) {
        _refresh++;
        unawaited(session.retry());
        return;
      }
      unawaited(_find(session,turn));
    });
  }

  Future<List<Room>> _secondary() async {
    final value = library.preference('autoSwitchFallback');
    if (value is! Json) return [];
    if (value['mode'] == 'queue') return RoomQueue(library).read();
    final id = value['platform'];
    if (id is! String) return [];
    final provider = catalog.all.where((v) => v.id == id).firstOrNull;
    if (provider == null) return [];
    if (value['mode'] == 'popular' && provider.capabilities.contains(Capability.directory)) {
      return provider.browse();
    }
    final selection = value['area'];
    if (value['mode'] == 'category' && provider is AreaSource && selection is Json &&
        selection['platform'] == id && selection['areaId'] is String) {
      final code = selection['areaId'] as String;
      if (RegExp(r'^[\w,.-]{1,96}$').hasMatch(code)) return provider.area(code,1);
    }
    return [];
  }

  Future<void> _find(WatchSession owner,int turn) async {
    _checking = true;
    bool valid() => !_closed && _epoch == turn && owner == _current &&
        owner.stage == Stage.failed && canMove() && enabled;
    try {
      final maximum = preferenceRules['autoSwitchCandidateLimit']!.normalize(
          library.preference('autoSwitchCandidateLimit')) as int;
      final probeAll = library.preference('autoSwitchProbeAllFollows') == true;
      final failedSites = <String>{};
      for (final secondary in [false,true]) {
        if (!valid()) return;
        final pool = secondary
            ? await _secondary().timeout(const Duration(seconds:12))
            : library.favorites;
        final position = pool.indexWhere((r) => r.id == owner.room?.id);
        final prefs = RoomOrdering.read(library);
        final preference = secondary ? prefs.secondary : prefs.primary;
        final cycle = <Room>[
          for (int step=1;step<=pool.length;step++) pool[(position + step) % pool.length],
        ];
        final ranked = preference.prioritize(cycle,library,prefs.special);
        int probed = 0;
        for (final candidate in ranked) {
          if (!valid()) return;
          if (secondary && candidate.listingNotice!=null) continue;
          if (!RoomQueue.eligible(candidate) || occupied(candidate) || _seen.contains(candidate.id) ||
              failedSites.contains(candidate.id.source) ||
              !secondary && !probeAll && candidate.status != Broadcast.live) continue;
          if (maximum != 0 && probed >= maximum) break;
          final provider = catalog.all.where((v) => v.id == candidate.id.source).firstOrNull;
          if (provider is! StatusSource) continue;
          probed++;
          Room fresh;
          try {
            fresh = await (provider as StatusSource).status(candidate).timeout(const Duration(seconds:10));
          } on Failure catch (error) {
            if (error.kind == Problem.throttled || error.kind == Problem.login) {
              failedSites.add(candidate.id.source);
            }
            continue;
          } catch (_) {
            continue;
          }
          // A dialog can suspend the scan during the status request. A
          // discarded result must not consume the candidate on resume.
          if (!valid()) return;
          _seen.add(candidate.id);
          if (fresh.id != candidate.id || fresh.status != Broadcast.live || occupied(fresh)) continue;
          if (!secondary && !library.follows(candidate.id)) continue;
          if (secondary && _usesQueue && !RoomQueue(library).read().any((r) => r.id == fresh.id)) continue;
          // The candidate was reserved before committing to the switch.
          _refresh = 0;
          _checking = false;
          replace(fresh);
          return;
        }
      }
      if (valid()) { _done = true; exhausted(); }
    } catch (_) {
      if (valid()) { _done = true; exhausted(); }
    } finally {
      if (_epoch == turn) _checking = false;
    }
  }

  bool get _usesQueue {
    final fallback = library.preference('autoSwitchFallback');
    return fallback is Json && fallback['mode'] == 'queue';
  }
}
