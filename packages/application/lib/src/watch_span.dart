import 'package:astra_contracts/astra_contracts.dart';

/// Never infer a close from the next room opened. A start and a stop belong
/// together only if source, opaque room key and playback session all agree.
typedef RoomVisitSpan=({DateTime? start,DateTime? stop});

Map<RoomId,RoomVisitSpan> latestWatchSpans(RoomJournalKeys index,
    Iterable<RecentVisit> visits,List<WatchObservation> events) {
  if (events.isEmpty) return const {};
  final latest=<(String,String),WatchObservation>{};
  final starts=<(String,String,String),DateTime>{};
  for (final item in events) {
    final key=(item.platform,item.roomHash);
    final prior=latest[key];
    if (prior==null || item.at.isAfter(prior.at) ||
        item.at==prior.at && item.stopped && !prior.stopped) latest[key]=item;
    if (!item.stopped) starts[(item.platform,item.roomHash,item.session)]=item.at;
  }
  final results=<RoomId,RoomVisitSpan>{};
  for (final visit in visits) {
    final id=visit.room.id;
    final hash=index.observationKey(id);
    final legacy=latest[(id.source,hash)];
    final origin=WatchObservation.origin(id);
    final bySite=origin==null || origin==id.source?null:latest[(origin,hash)];
    final event=bySite!=null && (legacy==null || !bySite.at.isBefore(legacy.at))?bySite:legacy;
    if (event==null) continue;
    final stop=event.stopped?event.at.toLocal():null;
    final start=starts[(event.platform,hash,event.session)]?.toLocal();
    if (start!=null && stop!=null && (stop.isBefore(start) ||
        stop.difference(start)>const Duration(days:366))) continue;
    final seen=visit.seen;
    // If a later visit wasn't journalled, leave its own timestamp intact.
    if (seen!=null && (start??stop)!.isBefore(seen)) continue;
    results[id]=(start:start,stop:stop);
  }
  return results;
}
