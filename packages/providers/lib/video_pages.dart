part of 'astra_providers.dart';

/// A loaded public page belongs to one browser. Changing a filter must not
/// splice page 2 of a newer page (or a different shelf) into an older list.
final class _VideoSnapshot {
  _VideoSnapshot(this.site,this.sequence,_VideoSections source)
      :created=DateTime.now(),sections=Map.unmodifiable({
        for (final e in source.entries)
          e.key:(label:e.value.label,items:List<VideoListing>.unmodifiable(e.value.items))
      });
  final String site;
  final int sequence;
  final DateTime created;
  final _VideoSections sections;

  bool get fresh {
    final age=DateTime.now().difference(created);
    return !age.isNegative && age<const Duration(minutes:2);
  }

  String _cursor(String shelf,int offset) =>
      _identity(jsonEncode([site,sequence,shelf])).substring(0,24)+':'+offset.toString();

  VideoBatch page(String requested,String? cursor,{bool allowFallback=false}) {
    final useFirst=requested.isEmpty || allowFallback && !sections.containsKey(requested);
    final key=useFirst && sections.isNotEmpty?sections.keys.first:requested;
    final shelf=sections[key];
    if (shelf==null) throw const Failure(Problem.unavailable,'当前分类已变化，请刷新');
    final items=shelf.items;
    final limit=site=='youtube'?20:24;
    int offset=0;
    if (cursor!=null) {
      offset=int.tryParse(cursor.split(':').last)??-1;
      if (offset<=0 || offset>=items.length || offset%limit!=0 || cursor!=_cursor(key,offset)) {
        throw const Failure(Problem.unavailable,'当前分类已变化，请刷新');
      }
    }
    final end=min(offset+limit,items.length);
    return VideoBatch(items.sublist(offset,end),section:key,
        next:end<items.length?_cursor(key,end):null,
        sections:{for (final e in sections.entries) e.key:e.value.label});
  }
}

final class _VideoBrowser implements VideoDirectory {
  _VideoBrowser(this.archive);
  final ReplayArchive archive;
  late final _douyu=_DouyuVideoCatalog(archive);
  static int _serial=0;
  final _pending=<String,int>{};
  final _snapshots=<String,_VideoSnapshot>{};
  final _sequences=<String,({String topic,int epoch,Map<String,String> issued})>{};

  // Ordinary numbered APIs and Kwai return short numeric cursors shared
  // across unrelated categories. Expose only continuations issued by this
  // browser, and retain intermediate cursors for a failed multi-page read.
  Future<VideoBatch> _numbered(String site,String topic,String? cursor,Duration timeout) async {
    const stale=Failure(Problem.unavailable,'当前分类已变化，请刷新');
    final previous=_sequences[site];
    final position=cursor==null?null:previous?.issued[cursor];
    if (cursor!=null && (previous?.topic!=topic || position==null || _pending.containsKey(site))) {
      throw stale;
    }
    final ticket=++_serial;
    _pending[site]=ticket;
    try {
      final data=await archive._catalog(site,topic,position).timeout(timeout);
      if (_pending[site]!=ticket) throw stale;
      final active=cursor==null?(topic:topic,epoch:ticket,issued:<String,String>{}):previous!;
      final raw=data.next;
      String? next;
      if (raw!=null && raw!=position && active.issued.length<500) {
        next='page:'+active.epoch.toString()+':'+raw;
        active.issued[next]=raw;
      }
      _sequences[site]=active;
      return VideoBatch(data.items,section:data.section,sections:data.sections,next:next);
    } finally {
      if (_pending[site]==ticket) _pending.remove(site);
    }
  }

  @override
  Future<VideoBatch> videos(String site,String section,{String? cursor,bool refresh=false}) async {
    if (section.length>160 || (cursor?.length??0)>100 || refresh && cursor!=null) {
      throw const Failure(Problem.malformed,'视频分类或页码无效');
    }
    const timeout=Duration(seconds:32);
    if (site=='douyu') {
      return _douyu.videos(section,cursor:cursor,refresh:refresh).timeout(timeout);
    }
    if (site!='youtube' && !_publicHosts.containsKey(site)) {
      return _numbered(site,section,cursor,timeout);
    }
    final previous=_snapshots[site];
    // Reading the remainder of a shelf never issues a fresh page request.
    if (cursor!=null) {
      if (previous==null) throw const Failure(Problem.unavailable,'当前分类已变化，请刷新');
      return previous.page(section,cursor);
    }
    final ticket=++_serial;
    _pending[site]=ticket;
    try {
      if (!refresh && previous!=null && previous.fresh) return previous.page(section,null);
      final sections=await (switch (site) {
        'youtube'=>archive._youtubeVideos(),
        _=>archive._listedVideos(site),
      }).timeout(timeout);
      if (_pending[site]!=ticket) throw const Failure(Problem.unavailable,'当前分类已变化，请刷新');
      final snapshot=_VideoSnapshot(site,ticket,sections);
      final data=snapshot.page(section,null,
          allowFallback:refresh || previous?.sections.containsKey(section)==true);
      _snapshots[site]=snapshot;
      return data;
    } finally {
      if (_pending[site]==ticket) _pending.remove(site);
    }
  }
}
