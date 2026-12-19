import 'dart:async';
import 'dart:math' as math;

import 'package:astra_contracts/astra_contracts.dart';

import 'automatic.dart';
import 'status_checks.dart';

typedef _Move = ({int slot,Room? room,int cost});

/// Compute one whole wall before moving a decoder. A replacement can use a
/// different rotating cell's room only if that cell also gets a destination.
abstract final class WallTurn {
  static bool channel(Room room)=>room.timeshift==null &&
      (room.id.source=='iptv' ? !room.finitePlayback : RoomQueue.channel(room));

  static List<Room> order(WallRule rule,Iterable<Room> pool,Room? from) {
    final all=<RoomId,Room>{};
    final keys=<RoomId>{};
    for (final room in pool) {
      if (!channel(room) || !keys.add(room.id)) continue;
      all.putIfAbsent(room.chatRoom,()=>room);
    }
    final rooms=all.values.toList();
    if (rooms.isEmpty) return const [];
    if (rule.order==WallOrder.shuffled) rooms.shuffle();
    final step=rule.order==WallOrder.reverse?-1:1;
    final current=rooms.indexWhere((r)=>r.chatRoom==from?.chatRoom || r.id==from?.id);
    final start=rule.order==WallOrder.shuffled?0:
        current<0?(step<0?rooms.length-1:0):current+step;
    final result=<Room>[];
    for (int i=0;i<rooms.length;i++) {
      final room=rooms[(start+i*step)%rooms.length];
      if (room.id!=from?.id && room.chatRoom!=from?.chatRoom) result.add(room);
    }
    return result;
  }

  /// One verification per identity for the entire turn. Fresh data belongs
  /// only to this invocation. A failed platform may not block other sources.
  static Future<Map<int,Room>> resolve({
    required RoomStatusChecks checks,
    required Map<int,Room?> current,
    required Map<int,List<Room>> candidates,
    required Map<RoomId,Room> playing,
    required bool Function() active,
    required bool Function(Room) occupied,
    required bool Function(int,Room) stillListed,
    required bool Function(int,Room) fromDirectory,
  }) async {
    if (!active() || current.isEmpty || current.length>9) return const {};
    final fresh=<RoomId,Room>{};
    final blocked=<String>{};
    final requested=<RoomId>{};
    final deadline=Stopwatch()..start();
    bool probing()=>active() && deadline.elapsedMilliseconds<10500;
    // Saved queues hold the entry key, while a decoder may have learned
    // a different full room number. Both identify this running cell. An
    // explicit new channel must never be routed through the old decoder.
    final byEntry={for (final room in playing.values) room.id:room};
    Room? resident(Room room)=>playing[room.chatRoom]??
        (room.chatRoom==room.id?byEntry[room.id]:null);
    final pools=<int,List<Room>>{};
    for (final slot in current.keys) {
      pools[slot]=[
        for (final r in candidates[slot]??const <Room>[])
          if (channel(r) && !occupied(r) && (r.id.source=='iptv' ||
              checks.supports(r) || resident(r)!=null ||
              fromDirectory(slot,r) && r.status==Broadcast.live)) r,
      ];
    }
    Room? live(int slot,Room r) {
      final result=resident(r)??fresh[r.id];
      if (result!=null && !result.finitePlayback && !occupied(result) &&
          !result.lookupHint && result.listingNotice==null &&
          result.status!=Broadcast.offline && result.status!=Broadcast.replay) return result;
      // IPTV channel lists are device-local. Directory-only providers must
      // have returned a live, unrestricted entry during this turn.
      if (r.listingNotice!=null || r.lookupHint) return null;
      if (r.id.source=='iptv') return r.status==Broadcast.offline || r.status==Broadcast.replay?null:r;
      if (!checks.supports(r) && fromDirectory(slot,r) && r.status==Broadcast.live) return r;
      return null;
    }
    final cursors={for (final i in current.keys) i:0};
    final inspected={for (final slot in current.keys) slot:0};
    final usable={for (final slot in current.keys) slot:<RoomId,Room>{}};
    Map<int,Room> matches() {
      for (final entry in pools.entries) {
        final slot=entry.key;
        final found=usable[slot]!;
        final previous=current[slot];
        // Each candidate is inspected once, including when the final batch
        // hit the deadline. Never rescan thousands of offline rooms per page.
        while (inspected[slot]!<cursors[slot]! && found.length<current.length) {
          final at=inspected[slot]!;
          inspected[slot]=at+1;
          final candidate=entry.value[at];
          final room=live(slot,candidate);
          if (room==null || room.id==previous?.id || room.chatRoom==previous?.chatRoom ||
              !stillListed(slot,candidate)) continue;
          found.putIfAbsent(room.chatRoom,()=>room);
        }
      }
      return assign(current,{for (final e in usable.entries) e.key:e.value.values.toList()});
    }

    // Interleave slots so one long list cannot consume the whole request
    // budget. Probe additional pages only when a cell still has no match.
    var choices=<int,Room>{};
    while (probing()) {
      final batch=<Room>[];
      for (final entry in pools.entries) {
        if (usable[entry.key]!.length>=current.length) {
          cursors[entry.key]=entry.value.length;
          continue;
        }
        var cursor=cursors[entry.key]!;
        var visited=0;
        while (cursor<entry.value.length && visited<math.max(4,current.length)) {
          final room=entry.value[cursor++];
          if (blocked.contains(room.id.source)) continue;
          visited++;
          if (resident(room)!=null || !checks.supports(room) ||
              !requested.add(room.id)) continue;
          batch.add(room);
        }
        cursors[entry.key]=cursor;
      }
      if (batch.isNotEmpty) {
        final remaining=10500-deadline.elapsedMilliseconds;
        if (remaining<=0) break;
        try {
          await checks.refresh(batch,parallel:3,monitor:true,current:probing,
            wanted:(r)=>!occupied(r),blockedSources:blocked,
            result:(input,value,_,_) {
              if (probing() && value!=null && value.id==input.id &&
                  value.status==Broadcast.live && !value.lookupHint && value.listingNotice==null) {
                fresh[input.id]=value;
              }
            }).timeout(Duration(milliseconds:remaining));
        } on TimeoutException {
          // Keep already verified, unrelated rooms when one source is slow.
          break;
        }
      }
      if (!active()) return const {};
      choices=matches();
      if (choices.length==current.length ||
          pools.entries.every((e)=>cursors[e.key]!>=e.value.length)) return choices;
    }
    if (!active()) return const {};
    // Running channels, IPTV and answers already verified for another
    // cell need no request. A timed-out prefix cannot hide these later
    // choices. Keep the original order and do not issue any more probes.
    for (final entry in pools.entries) { cursors[entry.key]=entry.value.length; }
    return matches();
  }

  // Minimise unchanged slots first, then total distance in each user's list.
  // Each step considers one distinct chat room. With at most nine cells this
  // needs <=512 masks, including private "stay empty" choices for empty cells.
  static Map<int,Room> assign(Map<int,Room?> current,Map<int,List<Room>> options) {
    final slots=current.keys.toList()..sort();
    final n=slots.length;
    if (n==0 || n>9) return const {};
    final groups=<Object,List<_Move>>{};
    final stay=n*n+1;
    for (var i=0;i<n;i++) {
      final slot=slots[i];
      final previous=current[slot];
      final seen=<RoomId>{};
      for (final room in options[slot]??const <Room>[]) {
        if (room.id==previous?.id || room.chatRoom==previous?.chatRoom || !seen.add(room.chatRoom)) continue;
        (groups[room.chatRoom]??=[]).add((slot:i,room:room,cost:seen.length-1));
        if (seen.length>=n) break;
      }
      (groups[previous?.chatRoom??slot]??=[]).add((slot:i,room:null,cost:stay));
    }
    final limit=1<<n;
    final costs=List.filled(limit,1<<30)..[0]=0;
    final paths=List<_TurnPath?>.filled(limit,null);
    for (final group in groups.values) {
      for (var mask=limit-2;mask>=0;mask--) {
        if (costs[mask]==(1<<30)) continue;
        for (final move in group) {
          final bit=1<<move.slot;
          if ((mask&bit)!=0) continue;
          final next=mask|bit;
          final cost=costs[mask]+move.cost;
          if (cost>=costs[next]) continue;
          costs[next]=cost;
          paths[next]=_TurnPath(paths[mask],move);
        }
      }
    }
    final selected=<int,Room>{};
    var path=paths.last;
    while (path!=null) {
      final move=path.move,room=move.room;
      if (room!=null) selected[slots[move.slot]]=room;
      path=path.previous;
    }
    return selected;
  }
}

final class _TurnPath {
  const _TurnPath(this.previous,this.move);
  final _TurnPath? previous;
  final _Move move;
}
