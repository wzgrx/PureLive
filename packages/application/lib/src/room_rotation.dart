import 'dart:async';
import 'dart:math' show Random;

import 'package:astra_contracts/astra_contracts.dart';

import 'automatic.dart' show PageChannels, RoomQueue;

/// A linked group is a session-only source. A normal rotation rereads the
/// separate queue. No group member is copied into savedRoomQueue.
final class RotationPlan {
  RotationPlan({required this.seconds,required this.shuffled,Iterable<Room> related=const []})
      : page=null,group=List.unmodifiable(related) {
    if(seconds<5 || seconds>86400) throw RangeError.range(seconds,5,86400);
  }

  factory RotationPlan.saved(Library store)=>RotationPlan(
    seconds:preferenceRules['roomRotationSeconds']!.normalize(store.preference('roomRotationSeconds')) as int,
    shuffled:store.preference('roomRotationOrder')=='shuffled');

  RotationPlan.forPage(Library store,PageChannels source)
      : page=source,seconds=RotationPlan.saved(store).seconds,shuffled=source.shuffled,group=const [] {
    if(!source.timed || source.length<2) throw ArgumentError('Invalid rotation page');
  }

  final PageChannels? page;
  final int seconds;
  final bool shuffled;
  final List<Room> group;
  bool get linked=>group.isNotEmpty;

  static bool eligible(Room item)=>RoomQueue.eligible(item) && !item.finitePlayback &&
      item.listingNotice!=ListingNotice.carousel && !item.lookupHint;

  List<Room> resolve(Library store) {
    if(page case final source?) return source.rooms;
    if(!linked) return RoomQueue(store).read().where(eligible).toList();
    // A removed anchor ends the association. Never silently start rotating
    // a different group that happens to contain the same current room.
    final anchor=group.first;
    final current={for(final row in store.related(anchor.id)) row.id:row};
    if(!group.skip(1).any((item)=>current.containsKey(item.id))) return const [];
    final result=<Room>[if(eligible(anchor)) anchor];
    for(final row in group.skip(1)) {
      final fresh=current.remove(row.id);
      if(fresh!=null && eligible(fresh)) result.add(fresh);
    }
    result.addAll(current.values.where(eligible));
    return result;
  }
}

enum RotationPhase { playing, failed, held, suspended }
enum RotationEnd { insufficient, allFailed, unavailable }

/// Accumulate visible playback using a monotonic clock. A picker, paused
/// decoder, covered page or background interval cannot consume this budget.
/// Only the room identity starts a new turn, never a line or decoder change.
final class RoomRotation {
  RoomRotation(this.plan,{required this.read,required this.sample,
      required this.open,required this.finish,this.playing,Random? random}):_random=random??Random();
  final RotationPlan plan;
  final List<Room> Function() read;
  final Room? Function()? playing;
  final (RoomId,RotationPhase) Function() sample;
  final void Function(Room) open;
  final void Function(RotationEnd) finish;
  final Random _random;
  final _visited=<RoomId>{},_failed=<RoomId>{};
  final _channels=<RoomId,RoomId>{};
  final _watch=Stopwatch();
  Timer? _timer;
  RoomId? _owner;
  bool _cancelled=false,_switching=false;
  RotationPhase _phase=RotationPhase.suspended;

  // The saved queue retains the entry number only. Learn a short number's
  // actual channel from this session, never from a name or a second site.
  void _learnChannel() {
    final active=playing?.call();
    if (active==null || active.lookupHint || active.finitePlayback) return;
    final channel=active.chatRoom;
    if (channel==active.id) {
      if (active.facts?.channel==active.id.value || active.redHostVerified) _channels.remove(active.id);
      return;
    }
    if (_channels[active.id]==channel) return;
    _channels[active.id]=channel;
    if (_visited.remove(active.id)) _visited.add(channel);
    if (_failed.remove(active.id)) _failed.add(channel);
  }

  RoomId _key(Room item) {
    final channel=item.chatRoom;
    return channel==item.id?_channels[item.id]??channel:channel;
  }

  bool sameChannel(Room a,Room b)=>a.id==b.id || _key(a)==_key(b);

  List<Room> choices() {
    _learnChannel();
    final rows=read();
    final members=rows.map((r)=>r.id).toSet();
    _channels.removeWhere((id,_)=>id!=_owner && !members.contains(id));
    final seen=<RoomId>{},entries=<RoomId>{};
    return [for (final row in rows) if (entries.add(row.id) && seen.add(_key(row))) row];
  }

  // A manual choice may be a new broadcast on the same stable key. It
  // gets a full turn and supersedes the old deadline and failure round.
  void manualChoice() {
    _timer?.cancel();
    _timer=null;
    _watch..stop()..reset();
    _owner=null;
    _switching=false;
    _visited.clear();
    _failed.clear();
  }

  void cancel() {
    _cancelled=true;
    _timer?.cancel();
    _timer=null;
    _watch.stop();
  }

  void _stop(RotationEnd reason) {
    cancel();
    finish(reason);
  }

  void observe() {
    if(_cancelled) return;
    final (id,phase)=sample();
    _learnChannel();
    final moved=_owner!=id;
    if (!moved && _switching) return;
    if(!moved && phase==_phase && _timer!=null) return;
    _timer?.cancel();
    _timer=null;
    if(moved) {
      _switching=false;
      _owner=id;
      _visited.add(_channels[id]??id);
      _watch.reset();
    }
    _phase=phase;
    if(phase==RotationPhase.suspended || phase==RotationPhase.held) {
      _watch.stop();
      // A covered sheet or an input gesture may finish independently
      // of the player. Background suspension always waits for a wake.
      if(phase==RotationPhase.held) _timer=Timer(const Duration(seconds:1),_tick);
      return;
    }
    if(phase==RotationPhase.playing) {
      _failed.clear();
      _watch.start();
    } else {
      _watch.stop();
    }
    final remaining=phase==RotationPhase.failed
        ?const Duration(seconds:3):Duration(seconds:plan.seconds)-_watch.elapsed;
    _timer=Timer(remaining.isNegative?Duration.zero:remaining,_tick);
  }

  void _tick() {
    _timer=null;
    if(_cancelled) return;
    final (id,phase)=sample();
    if(id!=_owner || phase!=_phase || phase==RotationPhase.suspended || phase==RotationPhase.held) {
      observe();
      return;
    }
    if(phase==RotationPhase.playing && _watch.elapsed<Duration(seconds:plan.seconds)) {
      observe();
      return;
    }
    final List<Room> rooms;
    try { rooms=choices(); }
    catch (_) { _stop(RotationEnd.unavailable);return; }
    if(rooms.length<2) { _stop(RotationEnd.insufficient);return; }
    final current=_channels[id]??id;
    final ids=rooms.map(_key).toSet();
    _visited.retainWhere(ids.contains);
    _failed.retainWhere(ids.contains);
    if(phase==RotationPhase.failed) _failed.add(current);
    bool allowed(Room r)=>r.id!=id && _key(r)!=current && !_failed.contains(_key(r));
    final available=rooms.where(allowed).toList();
    if(available.isEmpty) { _stop(RotationEnd.allFailed);return; }
    final Room target;
    if(plan.shuffled) {
      if(available.every((r)=>_visited.contains(_key(r)))) _visited..clear()..add(current);
      available.removeWhere((r)=>_visited.contains(_key(r)));
      target=available[_random.nextInt(available.length)];
    } else {
      final at=rooms.indexWhere((r)=>r.id==id || _key(r)==current);
      target=Iterable.generate(rooms.length,(i)=>rooms[(at+1+i)%rooms.length])
          .firstWhere(allowed);
    }
    // Keep the timer disarmed while the next owner takes over. The next
    // observation is driven by the session, even if opening ends in failure.
    _watch..stop()..reset();
    _phase=RotationPhase.suspended;
    _switching=true;
    open(target);
  }
}
