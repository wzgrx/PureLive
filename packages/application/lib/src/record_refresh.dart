part of 'recorder.dart';

typedef _RecordSource = ({
  Room room,Line line,StreamInfo? media,int? revision,String codec,String quality,
});

/// One bounded look-ahead per active writer. A healthy direct connection
/// keeps running. Only a reconnect can consume the cached result. HLS can
/// additionally adopt an exact in-place update after checking the timeline.
final class _RecordRefresh {
  Timer? _timer;
  int _generation=0;
  _RecordSource? _ready;
  DateTime? _preparedAt;

  void clear({bool keep=false}) {
    _generation++;
    _timer?.cancel();
    _timer=null;
    if (!keep) {
      _ready=null;
      _preparedAt=null;
    }
  }

  _RecordSource? consume(Recorder jobs,RecordTask task,int? profile) {
    final item=_ready,at=_preparedAt;
    clear();
    if (item==null || at==null || profile!=item.revision || !jobs.policy.retry ||
        item.codec!=jobs.policy.codec || item.quality!=(task.quality??jobs.policy.quality) ||
        item.line.fragmentsOnly || item.line.hlsPair!=null && jobs.archive is! PairedHlsArchive ||
        !FreshLine.sameShow(task.room,item.room)) return null;
    final now=DateTime.now();
    if (at.isAfter(now) || item.line.validity?.expired(now)==true ||
        FreshLine.due(item.line,now) ||
        item.line.validity==null && now.difference(at)>const Duration(seconds:30)) return null;
    return item;
  }

  void arm(Recorder jobs,RecordTask task,int ticket,_RecordSource source,CaptureHandle writer) {
    clear();
    final room=source.room,line=source.line,media=source.media;
    final until=line.validity;
    if (until==null || room.finitePlayback || line.lease!=null || line.carousel!=null ||
        room.id!=task.room.id || media?.carousel!=null || !const {'http','https'}.contains(line.uri.scheme)) return;
    final revision=_generation;
    bool current() {
      if (_generation!=revision || !jobs._owns(task,ticket) || jobs._draining || jobs._systemHold ||
          !identical(writer,task._handle) || task.phase!=RecordPhase.recording) return false;
      try {
        return source.revision==jobs.catalog.profileRevision?.call(room.id.source) &&
            jobs.policy.retry && source.codec==jobs.policy.codec &&
            source.quality==(task.quality??jobs.policy.quality);
      } catch (_) {
        return false;
      }
    }

    void schedule(DateTime due,{bool first=false,int misses=0}) {
      if (!current()) return;
      final delay=due.difference(DateTime.now());
      final floor=Duration(seconds:first?3:30);
      const maximum=Duration(days:1);
      _timer=Timer(delay>maximum?maximum:delay<floor?floor:delay,() async {
        if (!current()) return;
        if (due.isAfter(DateTime.now())) {
          schedule(due,first:first,misses:misses);
          return;
        }
        StreamInfo? fetched;
        try {
          final provider=jobs.catalog.lookup(room.id.source,Capability.playback);
          final replacement=await FreshLine.fetch(provider,room,line,source.codec,
              before:media,recovering:true);
          fetched=replacement;
          if (!current()) return;
          final now=DateTime.now();
          final prior=line.hlsPair;
          // A paired manifest can keep its public URL and rotate just one
          // track. Compare the entire delivery before ranking replacements.
          final previous=_ready?.line;
          final exclude={line.deliveryKey,
            if (previous!=null && FreshLine.due(previous,now)) previous.deliveryKey};
          final picked=FreshLine.match(room,line,replacement,now,before:media,
              exact:prior!=null,failed:exclude);
          if (picked!=null && !FreshLine.due(picked.line,now)) {
            _ready=(room:replacement.room,line:picked.line,media:replacement,
                revision:source.revision,codec:source.codec,quality:source.quality);
            _preparedAt=now;
            if (writer is RenewableCapture) {
              final exact=FreshLine.match(room,line,replacement,now,before:media,failed:exclude);
              if (exact!=null && !FreshLine.due(exact.line,now) && exact.line.canContinueCapture(line)) {
                (writer as RenewableCapture).offerRecording(exact.line,current);
              }
            }
            final expiry=picked.line.validity;
            if (expiry!=null) schedule(expiry.refreshAt.subtract(const Duration(seconds:5)));
            return;
          }
        } catch (_) {
          // A provider can be briefly unavailable while the original is healthy.
        } finally {
          // FreshLine.match never selects a leased input. A late reply or
          // an unselected alternative must not keep a local reader alive.
          FreshLine.abandonUnused(fetched);
        }
        if (current() && misses<2) {
          schedule(DateTime.now().add(Duration(seconds:30*(misses+1))),misses:misses+1);
        }
      });
    }
    schedule(until.refreshAt.subtract(const Duration(seconds:5)),first:true);
  }
}
