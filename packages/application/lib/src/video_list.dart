import 'package:astra_contracts/astra_contracts.dart';

enum VideoOrder {
  source('平台顺序'), recent('最新发布'), oldest('最早发布'), longest('时长从长到短'),
  shortest('时长从短到长'), author('作者名称升序'), authorReverse('作者名称降序');
  const VideoOrder(this.title);
  final String title;
}

/// Source order and paging always remain intact. Sort is a projection over
/// loaded, deduplicated rows, with unknown metadata last in either direction.
final class VideoList {
  VideoList(VideoDirectory source,this.changed)
      :_factory=source is ScopedVideoDirectory?source:null,
       _directory=source is ScopedVideoDirectory?source.openVideoDirectory():source;
  final ScopedVideoDirectory? _factory;
  VideoDirectory _directory;
  VideoDirectory get directory=>_directory;
  final void Function() changed;
  final _loaded = <String,VideoListing>{};
  final _visited = <String>{};
  final _seen = <String>{};
  String site = 'bilibili', section = '', query = '';
  Map<String,String> sections = const {'':'热门'};
  VideoOrder order = VideoOrder.source;
  String? error, cursor;
  bool busy = false, _closed = false;
  int _request = 0;
  int _selectionEpoch=0;
  bool _replacing=false;

  /// The player may wait for music or a video wallpaper to release its
  /// decoder. Appending a page keeps existing selections valid. Starting a
  /// refresh invalidates them even if it later returns the same public ID.
  bool Function() admission(VideoListing item) {
    final epoch=_selectionEpoch;
    return ()=>!_closed && !_replacing && epoch==_selectionEpoch &&
        identical(_loaded[item.key],item) && _matches(item,_terms());
  }

  List<String> _terms()=>query.trim().toLowerCase().split(RegExp(r'\s+')).where((v)=>v.isNotEmpty).toList();
  bool _matches(VideoListing item,List<String> terms) {
    if (terms.isEmpty) return true;
    final content=(item.title+' '+item.author).toLowerCase();
    return terms.every(content.contains);
  }
  int get count => _loaded.length;
  VideoListing? operator [](String key) => _loaded[key];

  List<VideoListing> results() {
    final terms=_terms();
    final rows=_loaded.values.indexed.where((entry)=>_matches(entry.$2,terms)).toList();
    if (order==VideoOrder.author || order==VideoOrder.authorReverse) {
      return DisplayOrder.sorted<VideoListing>(rows.map((row)=>row.$2),(v)=>v.author,
          descending:order==VideoOrder.authorReverse);
    }
    if (order != VideoOrder.source) {
      final descending = order==VideoOrder.longest || order==VideoOrder.recent;
      int compare<T extends Comparable<dynamic>>(T? a,T? b) {
        if (a == null) return b == null ? 0 : 1;
        if (b == null) return -1;
        return descending ? b.compareTo(a) : a.compareTo(b);
      }
      rows.sort((a,b) {
        final x = a.$2, y = b.$2;
        final result = switch(order) {
          VideoOrder.longest || VideoOrder.shortest => compare(
            x.length==Duration.zero?null:x.length,y.length==Duration.zero?null:y.length),
          _ => compare(x.published,y.published),
        };
        return result == 0 ? a.$1.compareTo(b.$1) : result;
      });
    }
    return rows.map((e)=>e.$2).toList(growable:false);
  }

  Future<void> choose({String? platform,String? topic}) async {
    if (_closed) return;
    final switched=platform!=null && platform!=site;
    final target=topic??(switched?'':section);
    if (platform!=null && platform!=site) {
      site=platform;
      sections=const {'':'热门'};
    }
    if (switched || target!=section) {
      query='';
      _loaded.clear();
      _visited.clear();
      _seen.clear();
      cursor=null;
    }
    section=target;
    await _page(null,refresh:platform==null && topic==null);
  }

  Future<bool> more(String next,{bool replace=false}) async {
    if (_closed || busy || next!=cursor) return false;
    return _page(next,replace:replace);
  }

  /// Null means that the browser moved on or the operation failed. A
  /// single-page refresh can succeed and still show the same set of videos.
  Future<bool?> nextBatch() async {
    if (_closed || busy) return null;
    final before=_loaded.keys.toSet();
    final next=cursor;
    if (!await _page(next,refresh:next==null,replace:true)) return null;
    return _loaded.isNotEmpty && (before.length!=_loaded.length || !before.containsAll(_loaded.keys));
  }

  Future<bool> _page(String? next,{bool replace=false,bool refresh=false}) async {
    busy=true;
    error=null;
    final ticket=++_request;
    _replacing=next==null || replace;
    if (_replacing) _selectionEpoch++;
    final platform=site,topic=section;
    changed();
    try {
      if (_closed || ticket!=_request) return false;
      final first=next==null;
      // A duplicate-only first page can require two more reads. Do not
      // invalidate the displayed shelf’s cursors if those reads fail.
      final directory=refresh && first && _loaded.isNotEmpty?
          (_factory?.openVideoDirectory()??_directory):_directory;
      final rows=<String,VideoListing>{};
      final scanned=<String>{};
      var following=next;
      var selected=topic;
      var labels=sections;
      // A pinned row may be the only result on a page. Follow at most
      // three pages per action, staging cursor changes until the last
      // request succeeds so a failed retry starts at the original cursor.
      for (var attempt=0;attempt<3;attempt++) {
        final page=following;
        if (page!=null) scanned.add(page);
        final data=await directory.videos(platform,selected,cursor:page,
            refresh:refresh && page==null);
        if (_closed || ticket!=_request) return false;
        if (page==null && data.section!=null && data.sections.containsKey(data.section)) {
          selected=data.section!;
        }
        if (data.sections.containsKey(selected)) labels=data.sections;
        for (final item in data.items) {
          if (item.site!=platform || item.id.trim().isEmpty) continue;
          if (!first && _seen.contains(item.key)) continue;
          if (first && replace && selected==topic && _loaded.containsKey(item.key)) continue;
          rows.putIfAbsent(item.key,()=>item);
          if (rows.length+(first?0:_seen.length)>=2000) break;
        }
        following=data.next;
        if (following==null || following.isEmpty || scanned.contains(following) ||
            !first && _visited.contains(following) ||
            scanned.length+(first?0:_visited.length)>=500 ||
            rows.length+(first?0:_seen.length)>=2000) {
          following=null;
        }
        if (rows.isNotEmpty || following==null) break;
      }
      // Empty or duplicate-only batches must not blank a usable shelf.
      // A provider may give a refreshed snapshot new continuation keys.
      if (first) {
        _visited.clear();
        _seen.clear();
        if (rows.isEmpty && _loaded.isNotEmpty && selected==topic) {
          _seen.addAll(_loaded.keys);
        } else {
          _loaded.clear();
        }
      } else if (replace && rows.isNotEmpty) {
        _loaded.clear();
      }
      _directory=directory;
      section=selected;
      sections=labels;
      _visited.addAll(scanned);
      _loaded.addAll(rows);
      _seen.addAll(rows.keys);
      cursor=_seen.length>=2000?null:following;
      return true;
    } catch (e) {
      if (!_closed && ticket==_request) {
        error=e is Failure?e.description:'视频列表暂时不可用，请稍后重试';
      }
      return false;
    } finally {
      if (!_closed && ticket==_request) {
        busy=false;
        _replacing=false;
        changed();
      }
    }
  }

  void dispose() { _closed = true; _request++; }
}
