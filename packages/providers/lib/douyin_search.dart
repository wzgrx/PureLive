part of 'astra_providers.dart';

/// Keep the selected catalogue for the lifetime of a submitted keyword.
/// The two search feeds and the public category feed use different offsets.
final class _DouyinSearch {
  _DouyinSearch(this.site,this.q);
  final Douyin site;
  final String q;
  String? _feed;
  Map<String,({String label,int page})>? _remaining;

  static bool? continuation(Json doc)=>switch (_str(doc['has_more']??doc['hasMore'])) {
    '1' || 'true'=>true,
    '0' || 'false'=>false,
    _=>null,
  };

  Future<RoomSearchPage> load(int page,void Function() current) async {
    if (q.isEmpty || page<1) return _noHits;
    final direct=site.recognize(q);
    if (direct!=null || Douyin._digits.hasMatch(q)) {
      if (page!=1) return _noHits;
      final room=await site.resolveSharedRoom(direct??site.stub(q));
      current();
      return (rooms:[room],more:false);
    }
    final categories=_remaining;
    if (categories!=null) return _partitions(categories,current);

    const login=Failure(Problem.login,'抖音要求登录后直搜。可粘贴直播分享链接或输入房间号');
    const paths=['/aweme/v1/web/live/search/','/aweme/v1/web/general/search/stream/'];
    Failure? reason;
    var answered=false;
    for (final path in paths) {
      if (_feed!=null && path!=_feed) continue;
      current();
      try {
        final body=await site.http.read(Uri.https('www.douyin.com',path,{
          'aid':'6383','device_platform':'webapp','channel':'channel_pc_web',
          'search_channel':'aweme_live','keyword':q,'offset':((page-1)*30).toString(),
          'count':'30','os_version':'10',
          if (path.contains('/live/')) ...{
            'list_type':'single','search_source':'switch_tab',
            'need_filter_settings':'1','query_correct_type':'1',
          },
        }),headers:{...site.headers,'Referer':'https://www.douyin.com/search/'+
            Uri.encodeComponent(q)+'?source=switch_tab&type=live'},maxBytes:4194304);
        current();
        final hits=<RoomId,Room>{};
        var count=0,hasList=false;
        bool? more;
        for (final doc in site._documents(body)) {
          final code=_number(doc['status_code']);
          if (code==2483 || code==20003) throw login;
          if (code!=0) throw const Failure(Problem.unavailable,'抖音搜索暂时不可用，请粘贴房间链接');
          more=continuation(doc)??more;
          final data=doc['data'];
          if (data is! List) continue;
          count+=data.length;
          hasList=true;
          for (final row in data.whereType<Json>().take(100)) {
            final room=site._result(row);
            if (room!=null && site.valid(room.id.value)) hits[room.id]=room;
          }
        }
        if (!hasList) throw const Failure(Problem.malformed,'抖音未返回有效的搜索列表');
        answered=true;
        if (hits.isNotEmpty || _feed!=null || more==true) {
          _feed=path;
          return (rooms:hits.values.toList(),more:more??(count>=30));
        }
      } on Failure catch (error) {
        current();
        if (error.kind==Problem.cancelled || _feed!=null) rethrow;
        if (error.kind==Problem.login || error.kind==Problem.throttled) {
          reason=error;
          break;
        }
        reason??=error;
      } catch (_) {
        current();
        const failure=Failure(Problem.transport,'抖音搜索连接或响应异常，可粘贴房间链接');
        if (_feed!=null) throw failure;
        reason??=failure;
      }
    }

    // A topic can yield useful rooms when a guest name search is unavailable.
    // Do not report a guest restriction as a successful zero-result search.
    try {
      final names=await site.searchAreas(q);
      current();
      final key=q.toLowerCase();
      final matched=names.entries.where((e)=>e.value.toLowerCase().contains(key)).take(3);
      final batch=await _partitions({
        for (final entry in matched) entry.key:(label:entry.value,page:page),
      },current);
      if (batch.rooms.isNotEmpty || batch.more) return batch;
    } on Failure catch (error) {
      current();
      if (error.kind==Problem.cancelled) rethrow;
      reason??=error;
    } catch (_) {
      current();
      reason??=const Failure(Problem.unavailable,'抖音分区搜索未响应');
    }
    if (!answered && reason!=null) {
      _remaining=null;
      throw reason;
    }
    return _noHits;
  }

  Future<RoomSearchPage> _partitions(Map<String,({String label,int page})> input,
      void Function() current) async {
    final next=<String,({String label,int page})>{};
    final hits=<RoomId,Room>{};
    Failure? failure;
    var answered=false;
    for (final entry in input.entries) {
      current();
      final cursor=entry.value;
      try {
        final batch=await site._partitionPage(entry.key,cursor.page,current:current);
        current();
        answered=true;
        for (final room in batch.rooms) {
          hits.putIfAbsent(room.id,()=>room.areaId.isEmpty?room.inArea(entry.key,cursor.label):room);
        }
        if (batch.more) next[entry.key]=(label:cursor.label,page:cursor.page+1);
      } on Failure catch (error) {
        current();
        if (error.kind==Problem.cancelled) rethrow;
        failure??=error;
        if (error.kind==Problem.throttled) break;
      } catch (_) {
        current();
        failure??=const Failure(Problem.unavailable,'抖音分区暂时不可用');
      }
    }
    if (!answered && failure!=null) throw failure;
    current();
    _remaining=next;
    return (rooms:hits.values.toList(),more:next.isNotEmpty);
  }
}
