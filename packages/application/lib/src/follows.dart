import 'package:astra_contracts/astra_contracts.dart';

import '../astra_application.dart' show Catalog;

/// Only explicit platform status changes a card. An incomplete response
/// leaves the card intact until its own metadata request succeeds.
final class FollowRefresh {
  FollowRefresh(this.catalog, this.library);
  final Catalog catalog;
  final Library library;
  int _epoch = 0;
  int total=0,completed=0;
  final _retry=<RoomId>{};
  Set<RoomId> get retryable=>Set.unmodifiable(_retry);
  int get retryableCount=>_retry.length;
  void dismissFailures()=>_retry.clear();
  void cancel() {
    _epoch++;
    total=completed=0;
  }

  Future<({int updated, int pending})> run({Set<RoomId>? only,void Function()? changed,void Function(Room)? observed,void Function(Room,DateTime)? sample,
      bool Function(RoomId)? wanted,void Function(RoomId,bool)? settled}) async {
    final ticket = ++_epoch;
    final store=library;
    final guards=<RoomId,bool Function(Room)>{};
    final Iterable<Room> selection;
    final guarded=store is FollowReader;
    if (guarded) {
      selection=(store as FollowReader).readForRefresh(only).map((entry) {
        if (!const {'iptv','direct'}.contains(entry.room.id.source)) guards[entry.room.id]=entry.apply;
        return entry.room;
      });
    } else {
      selection=store.favorites.where((room)=>only==null || only.contains(room.id));
    }
    // Building a large SQLite snapshot can take longer than a TV frame
    // before any network request is issued. Yield between chunks and do
    // not dispatch a scan superseded by a page request during preparation.
    final targets=<Room>[];
    final slice=Stopwatch()..start();
    var inspected=0;
    for (final room in selection) {
      if (!const {'iptv','direct'}.contains(room.id.source)) targets.add(room);
      if (++inspected%32==0 && slice.elapsedMilliseconds>=8) {
        await Future<void>.delayed(Duration.zero);
        if (ticket!=_epoch) return (updated:0,pending:0);
        slice.reset();
      }
    }
    total=targets.length;
    completed=0;
    // An automatic pass can yield to a page before it reaches a previous
    // failure. Clear it only after a new result for that room, never on
    // starting a broad request which may be retired halfway through.
    _retry.removeWhere((id)=>!library.follows(id));
    int updated=0,pending=0,skipped=0;
    final last=Stopwatch()..start();
    void report({bool force=false}) {
      if (ticket!=_epoch) return;
      completed=updated+pending+skipped;
      if (!force && last.elapsedMilliseconds<220) return;
      last.reset();
      changed?.call();
    }
    if(total>0) report(force:true);
    final parallel=preferenceRules['maxConcurrentRefresh']!.normalize(
        library.preference('maxConcurrentRefresh')) as int;
    final writer=store is FollowCommit?store as FollowCommit:null;
    final staged=<({Room fresh,DateTime? requested,bool Function(Room) apply})>[];
    void publish(Room room,DateTime? requested) {
      _retry.remove(room.id);
      updated++;
      settled?.call(room.id,true);
      observed?.call(room);
      if (requested!=null) sample?.call(room,requested);
    }
    void flush() {
      if(staged.isEmpty) return;
      final accepted=<(Room,DateTime?)>[];
      void apply() {
        for(final row in staged) {
          if(row.apply(row.fresh)) {
            accepted.add((row.fresh,row.requested));
          } else {
            skipped++;
          }
        }
      }
      try {
        if(ticket!=_epoch) return;
        if(staged.length==1 || writer==null) {
          apply();
        } else {
          writer.commitRefresh(apply);
        }
      } finally {
        staged.clear();
      }
      for(final (fresh,requested) in accepted) {
        if(ticket!=_epoch) return;
        publish(fresh,requested);
      }
      report();
    }
    await catalog.statusChecks.refresh(targets,
      flushResults:flush,
      parallel:parallel,
      current:()=>ticket==_epoch,
      wanted:(room)=>library.follows(room.id) && (wanted?.call(room.id)??true),
      skipped:(room) { guards.remove(room.id);skipped++;report(); },
      result:(original,fresh,canRetry,requested) {
        final guard=guards.remove(original.id);
        if (guarded && guard==null) return;
        if(fresh==null) {
          pending++;
          settled?.call(original.id,false);
          if (canRetry) {
            _retry.add(original.id);
          } else {
            _retry.remove(original.id);
          }
        } else {
          if (guard!=null) {
            staged.add((fresh:fresh,requested:requested,apply:guard));
            return;
          }
          library.refreshRoom(fresh);
          publish(fresh,requested);
        }
        report();
      },
    );
    if(ticket==_epoch && total>0) report(force:true);
    return (updated: updated, pending: pending);
  }
}
