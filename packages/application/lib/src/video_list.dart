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
  VideoList(this.directory,this.changed);
  final VideoDirectory directory;
  final void Function() changed;
  final _loaded = <String,VideoListing>{};
  final _visited = <String>{};
  String site = 'bilibili', section = '', query = '';
  Map<String,String> sections = const {'':'热门'};
  VideoOrder order = VideoOrder.source;
  String? error, cursor;
  bool busy = false, _closed = false;
  int _request = 0;
  int get count => _loaded.length;
  VideoListing? operator [](String key) => _loaded[key];

  List<VideoListing> results() {
    final terms = query.trim().toLowerCase().split(RegExp(r'\s+')).where((v)=>v.isNotEmpty).toList();
    final rows = _loaded.values.indexed.where((entry) {
      final record = entry.$2;
      final content = (record.title+' '+record.author).toLowerCase();
      return terms.every(content.contains);
    }).toList();
    if (order != VideoOrder.source) {
      final descending = const {VideoOrder.longest,VideoOrder.recent,VideoOrder.authorReverse}.contains(order);
      int compare<T extends Comparable<dynamic>>(T? a,T? b) {
        if (a == null) return b == null ? 0 : 1;
        if (b == null) return -1;
        return descending ? b.compareTo(a) : a.compareTo(b);
      }
      rows.sort((a,b) {
        final x = a.$2, y = b.$2;
        final result = switch(order) {
          VideoOrder.author || VideoOrder.authorReverse => compare(
            x.author.isEmpty?null:x.author.toLowerCase(),y.author.isEmpty?null:y.author.toLowerCase()),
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
    final switched = platform != null && platform != site;
    if (platform != null && platform != site) {
      site = platform;
      sections = const {'':'热门'};
    }
    section = topic ?? (switched?'':section);
    _loaded.clear();
    _visited.clear();
    cursor = null;
    await _page(null,refresh:platform==null && topic==null);
  }

  Future<bool> more(String next,{bool replace=false}) async {
    if (_closed || busy || next != cursor) return false;
    return _page(next,replace:replace);
  }

  Future<bool> _page(String? next,{bool replace=false,bool refresh=false}) async {
    busy = true;
    error = null;
    final ticket = ++_request;
    changed();
    try {
      final data = await directory.videos(site,section,cursor:next,refresh:refresh);
      if (_closed || ticket != _request) return false;
      if (next != null) _visited.add(next);
      if (data.sections.containsKey(section)) sections = data.sections;
      final rows = <String,VideoListing>{
        for (final item in data.items)
          if (item.site==site && !_loaded.containsKey(item.key)) item.key:item,
      };
      if (replace && rows.isNotEmpty) _loaded.clear();
      _loaded.addAll(rows);
      cursor = rows.isEmpty || _loaded.length >= 2000 || _visited.contains(data.next) ? null : data.next;
      return true;
    } catch (e) {
      if (!_closed && ticket == _request) {
        error = e is Failure ? e.description : '视频列表暂时不可用，请稍后重试';
      }
      return false;
    } finally {
      if (!_closed && ticket == _request) {
        busy = false;
        changed();
      }
    }
  }

  void dispose() { _closed = true; _request++; }
}
