part of 'astra_media.dart';

/// Native property values are copied while the owning player is live. Never
/// keep an mpv_node, an address or a model derived from a previous open.
final class _PacketWindow {
  _PacketWindow(int budgetMiB):limit=budgetMiB.clamp(256,8192)*1024*1024;
  final int limit;
  Timer? timer;
  bool closed=false, capped=false, sampling=false;
  int? bytes;
  int missing=0;

  Future<void> configure(NativePlayer backend,PlaybackCapacity size) async {
    for (final e in {
      'cache':'yes','demuxer-max-bytes':size.forwardBytes.toString(),
      'demuxer-max-back-bytes':size.backBytes.toString(),
      'cache-secs':'86400','cache-on-disk':'yes',
    }.entries) {
      if (closed) return;
      await backend.setProperty(e.key,e.value);
    }
  }

  void start(NativePlayer backend,void Function() budgetFailure) {
    if (closed) return;
    timer=Timer.periodic(const Duration(seconds:1),(_) async {
      if (closed || sampling) return;
      sampling=true;
      try {
        int? allocated;
        try {
          allocated=int.tryParse(await backend.getProperty('demuxer-cache-state/file-cache-bytes'));
        } catch (_) {}
        if(closed) return;
        if (allocated==null || allocated<0) {
          if (++missing<3) return;
        } else {
          missing=0;
          bytes=allocated;
          final reserve=(limit~/12).clamp(8*1024*1024,96*1024*1024);
          if(allocated<limit-reserve) return;
        }
        timer?.cancel();
        // Stop future disk writes before the sampled target is reached.
        // Existing packets remain readable until mpv releases this media.
        try {
          await backend.setProperty('cache-on-disk','no');
          if (closed) return;
          final state=await backend.getProperty('cache-on-disk');
          if (closed) return;
          if (state!='no' && state!='false' && state!='0') {
            budgetFailure();
          } else {
            capped=true;
          }
        } catch (_) { if(!closed) budgetFailure(); }
      } finally { sampling=false; }
    });
  }

  static libmpv.mpv_node? _field(libmpv.mpv_node map,String name) {
    if (map.format!=libmpv.mpv_format.MPV_FORMAT_NODE_MAP || map.u.list==nullptr) return null;
    final entries=map.u.list.ref;
    if(entries.num<1 || entries.num>256 || entries.keys==nullptr || entries.values==nullptr) return null;
    for(int i=0;i<entries.num;i++) {
      final key=entries.keys[i];
      if(key!=nullptr && key.cast<Utf8>().toDartString()==name) return entries.values[i];
    }
    return null;
  }

  static double? _seconds(libmpv.mpv_node entry,String key) {
    final value=_field(entry,key);
    if (value==null) return null;
    final n=switch(value.format) {
      libmpv.mpv_format.MPV_FORMAT_DOUBLE=>value.u.double_,
      libmpv.mpv_format.MPV_FORMAT_INT64=>value.u.int64.toDouble(),
      _=>double.nan,
    };
    return n.isFinite && n>=0 && n<=604800 ? n:null;
  }

  LiveWindow? read(NativePlayer player,Duration now) {
    if (closed) return null;
    final range=rangeAt(player,now);
    if (range==null) return null;
    return LiveWindow(range.first,now,range.edge,bytes:bytes,limit:limit,
        capped:capped,mediaTime:now);
  }

  // The demuxer can have packets well beyond its last complete, seekable
  // GOP. Live rewind and paused archive loads need the actual range.
  static ({Duration first,Duration edge})? rangeAt(NativePlayer player,Duration target,
      {Duration? archiveBuffer}) {
    if (player.disposed || player.ctx==nullptr) return null;
    final name='demuxer-cache-state'.toNativeUtf8();
    final node=calloc<libmpv.mpv_node>();
    var owns=false;
    try {
      final rc=player.mpv.mpv_get_property(player.ctx,name.cast(),
          libmpv.mpv_format.MPV_FORMAT_NODE,node.cast());
      if (rc<0) return null;
      owns=true;
      final ranges=_field(node.ref,'seekable-ranges');
      if(ranges==null || ranges.format!=libmpv.mpv_format.MPV_FORMAT_NODE_ARRAY ||
          ranges.u.list==nullptr) return null;
      final list=ranges.u.list.ref;
      if(list.num<1 || list.num>512 || list.values==nullptr) return null;
      final eof=archiveBuffer==null?null:_field(node.ref,'eof');
      final ended=eof!=null && eof.format==libmpv.mpv_format.MPV_FORMAT_FLAG && eof.u.flag!=0;
      const margin=Duration(milliseconds:250);
      ({Duration first,Duration edge})? best, boundary;
      for(int i=0;i<list.num;i++) {
        final item=list.values[i];
        final a=_seconds(item,'start'),b=_seconds(item,'end');
        if(a==null || b==null) continue;
        final first=Duration(milliseconds:(a*1000).ceil());
        final edge=Duration(milliseconds:(b*1000).floor());
        if (first<=target && target<=edge) {
          if (archiveBuffer==null && !LiveWindow(first,target,edge).valid) continue;
          if (best==null || edge>best.edge) best=(first:first,edge:edge);
        } else if (archiveBuffer!=null && edge>first && first<=margin) {
          // An indexed window may begin a fraction after zero or end a
          // frame before EOF or a PTS wrap. Never round a live rewind or skip
          // across a gap just because the next GOP is still downloading.
          final tail=target-edge;
          final gap=archiveBuffer-edge>const Duration(seconds:30);
          if (target<first || (tail>Duration.zero && tail<=margin && (ended || gap))) {
            if (boundary==null || edge>boundary.edge) boundary=(first:first,edge:edge);
          }
        }
      }
      return best ?? boundary;
    } finally {
      if (owns) player.mpv.mpv_free_node_contents(node.cast());
      calloc.free(node);
      malloc.free(name);
    }
  }

  void dispose() {
    closed=true;
    timer?.cancel();
  }
}
