import 'dart:async';
import 'package:astra_contracts/astra_contracts.dart';

enum LookupOrder {
  smart('智能排序'),platform('平台顺序'),audience('观众优先'),followers('粉丝优先'),
  name('主播名 A–Z'),reverseName('主播名 Z–A');
  const LookupOrder(this.label);
  final String label;
}

final class _Cursor {
  _Cursor(this.site);
  final Source site;
  int page=0,duplicates=0;
  bool more=true;
  Failure? error;
}

/// A failed provider keeps its cursor. Other providers can continue paging
/// while the user independently retries that source or changes the query.
final class LiveLookup {
  LiveLookup(this.changed,{required this.ensureChannels});
  final void Function() changed;
  final Future<void> Function() ensureChannels;
  final _cursors=<String,_Cursor>{};
  final _matches=<RoomId,HostMatch>{};
  final _hints=<RoomId,Room>{};
  List<Room> get addresses=>[
    for(final id in _cursors.keys)
      for(final hint in _hints.values) if(hint.id.source==id) hint,
  ];
  int _revision=0;
  bool hosts=false;
  String word='';
  int pending=0;
  bool get busy=>pending>0;
  bool get hasMore=>_cursors.values.any((slot)=>slot.more && slot.error==null);
  Map<String,Failure> get failures=>{
    for(final slot in _cursors.values) if(slot.error case final error?) slot.site.id:error,
  };
  int get sources=>_cursors.length;
  int get size=>_matches.length;
  int? followers(RoomId id)=>_matches[id]?.followers;
  void reset() {
    _revision++;
    _cursors.clear();
    _matches.clear();
    _hints.clear();
    word='';
    pending=0;
  }

  Future<void> start(String input,Iterable<Source> sites,{required bool streamers,bool localOnly=false}) {
    reset();
    hosts=streamers;
    word=input.trim();
    for(final site in sites) {
      if(hosts?site is HostSearch:site.capabilities.contains(Capability.search)) {
        final cursor=_cursors[site.id]=_Cursor(site);
        if(localOnly && site.id!='iptv') {
          cursor.error=const Failure(Problem.transport,'设备离线，恢复连接后可重试');
        }
      }
    }
    return next();
  }

  Future<void> next({bool retry=false,String? only}) async {
    if(busy || word.isEmpty) return;
    final jobs=_cursors.values.where((slot)=>
        (only==null || slot.site.id==only) &&
        (retry?slot.error!=null:slot.more && slot.error==null)).toList();
    if(jobs.isEmpty) return;
    final ticket=_revision;
    final query=word;
    final searchingHosts=hosts;
    pending=jobs.length;
    changed();
    int index=0;
    Future<void> consume() async {
      while(ticket==_revision && index<jobs.length) {
        final slot=jobs[index++];
        final page=slot.page+1;
        final site=slot.site;
        try {
          final pageItems=await _fetch(site,query,page,searchingHosts)
              .timeout(const Duration(seconds:12));
          if(ticket!=_revision) return;
          final count=_matches.length;
          for(final hit in pageItems) {
            if(hit.room.id.source!=site.id) continue;
            if(hit.room.lookupHint) {
              if(!searchingHosts && !_matches.containsKey(hit.room.id)) {
                _hints[hit.room.id]=hit.room;
              }
              continue;
            }
            _hints.remove(hit.room.id);
            _matches.putIfAbsent(hit.room.id,()=>hit);
          }
          slot.page=page;
          slot.error=null;
          slot.duplicates=count==_matches.length?slot.duplicates+1:0;
          slot.more=pageItems.any((hit)=>!hit.room.lookupHint) && slot.duplicates<2 &&
              !const {'kick','tiktok','bigo','weibo','baidulive','sixroom','looklive','17live'}.contains(site.id) &&
              (site.id!='iptv' || pageItems.length==50);
        } catch(error) {
          if(ticket!=_revision) return;
          slot.error=error is Failure?error:error is FormatException?
              const Failure(Problem.malformed,'平台结果格式发生变化'):
              Failure(Problem.transport,error is TimeoutException?'搜索超时':'未能连接该平台');
        }
        if(ticket!=_revision) return;
        pending--;
        changed();
      }
    }
    await Future.wait([consume(),if(jobs.length>1)consume()]);
  }

  Future<List<HostMatch>> _fetch(Source site,String query,int page,bool streamers) async {
    if(streamers) return (site as HostSearch).findHosts(query,page:page);
    if(site.id=='iptv') await ensureChannels();
    final rooms=await site.browse(keyword:query,page:page);
    return [for(final room in rooms) HostMatch(room)];
  }

  List<Room> sorted(LookupOrder order,{required bool offline}) {
    final ranks={for(final item in _cursors.keys.indexed) item.$2:item.$1};
    final index={for(final item in _matches.keys.indexed) item.$2:item.$1};
    int state(Room r)=>switch(r.status) {
      Broadcast.live=>0,Broadcast.replay=>1,Broadcast.offline=>3,_=>2,
    };
    final rows=[for(final match in _matches.values)
      if(offline || match.room.status!=Broadcast.offline) match.room];
    return rows..sort((a,b) {
      final phase=state(a).compareTo(state(b));
      if(phase!=0) return phase;
      final platform=ranks[a.id.source]!.compareTo(ranks[b.id.source]!);
      final crowd=(b.online??b.popularity??-1).compareTo(a.online??a.popularity??-1);
      final fans=(followers(b.id)??-1).compareTo(followers(a.id)??-1);
      final byName=a.name.toLowerCase().compareTo(b.name.toLowerCase());
      final fields=switch(order) {
        LookupOrder.name=>[byName],LookupOrder.reverseName=>[-byName],
        LookupOrder.platform=>[platform,crowd,fans],
        LookupOrder.followers=>[fans,crowd,platform],
        LookupOrder.audience=>[crowd,platform,fans],
        LookupOrder.smart=>[crowd,fans,platform],
      };
      for(final field in fields) { if(field!=0) return field; }
      return index[a.id]!.compareTo(index[b.id]!);
    });
  }
}

/// Keep web search explicit. The input is encoded as a single component
/// and the destination is selected locally, never supplied by room metadata.
Uri? searchPage(String source,String keyword) {
  final value=keyword.trim();
  if(value.isEmpty || value.length>200 || value.contains('://')) return null;
  final term=Uri.encodeComponent(value);
  final url=switch(source) {
    'bilibili'=>'https://search.bilibili.com/live?keyword='+term,
    'douyu'=>'https://www.douyu.com/search?kw='+term,
    'huya'=>'https://www.huya.com/search?hsk='+term,
    'douyin'=>'https://www.douyin.com/search/'+term+'?type=live',
    'kuaishou'=>'https://live.kuaishou.com/search?keyword='+term,
    'cc'=>'https://cc.163.com/search/all/?query='+term+'&only=all',
    'twitch'=>'https://www.twitch.tv/search?term='+term,
    'soop'=>'https://www.sooplive.com/?szKeyword='+term,
    'yy'=>'https://www.yy.com/search-'+term,
    'acfun'=>'https://www.acfun.cn/search?keyword='+term+'&type=user',
    'picarto'=>'https://picarto.tv/search?q='+term,
    'twitcasting'=>'https://twitcasting.tv/search/text/?tw_search_query='+term,
    'niconico'=>'https://live.nicovideo.jp/search?keyword='+term+'&status=onair',
    'kilakila'=>'https://live.kilakila.cn/aboutus/serach/kw/'+term,
    _=>null,
  };
  return url==null?null:Uri.parse(url);
}
