import 'dart:async';
import 'package:astra_contracts/astra_contracts.dart';

enum LookupOrder {
  smart('智能排序'),platform('平台顺序'),audience('观众优先'),followers('粉丝优先'),
  name('主播名 A–Z'),reverseName('主播名 Z–A');
  const LookupOrder(this.label);
  final String label;
}

/// Lifetime is one submitted search or directory reader. A short ID with
/// conflicting owners stays excluded even if a third page repeats one owner.
final class ListingPageState {
  final _ambiguous=<RoomId>{};
  void reset()=>_ambiguous.clear();
  Room? accept(ListingRevisions site,Room? previous,Room incoming,{bool search=false}) {
    if (_ambiguous.contains(incoming.id)) return null;
    if (previous==null) return incoming;
    final update=site.reviseListing(previous,incoming,search:search);
    if (update==null || update.id!=incoming.id) {
      _ambiguous.add(incoming.id);
      return null;
    }
    return update;
  }
}

typedef _LookupPage = ({List<HostMatch> rows, bool? more});

String _language(Source site) => site is LocalizedDirectory ? site.catalogLanguage : '';

final class _Cursor {
  _Cursor(this.site,this.account) : language = _language(site);
  String language;
  Completer<void>? retired;
  void retire() {
    final signal = retired;
    retired = null;
    if (signal != null && !signal.isCompleted) signal.complete();
  }
  final revisions=ListingPageState();
  int account;
  final Source site;
  RoomQuery? reader;
  int page=0,duplicates=0;
  bool more=true;
  Failure? error;
}

/// A failed provider keeps its cursor. Other providers can continue paging
/// while the user independently retries that source or changes the query.
final class LiveLookup {
  LiveLookup(this.changed,{required this.ensureChannels,this.profileRevision});
  final int Function(String)? profileRevision;
  int _profile(String site)=>profileRevision?.call(site)??0;

  void _restart(_Cursor slot) {
    final source=slot.site.id;
    slot.revisions.reset();
    slot
      ..account=_profile(source)
      ..language=_language(slot.site)
      ..page=0
      ..duplicates=0
      ..reader=null
      ..more=true
      ..error=null;
    _sorted = null;
    _matches.removeWhere((key,_)=>key.source==source);
    _hints.removeWhere((key,_)=>key.source==source);
  }
  final void Function() changed;
  final Future<void> Function() ensureChannels;
  final _cursors=<String,_Cursor>{};
  final _matches=<RoomId,HostMatch>{};
  final _hints=<RoomId,Room>{};
  bool get hasAddresses=>_hints.isNotEmpty;
  List<Room> get addresses=>[
    for(final id in _cursors.keys)
      for(final hint in _hints.values) if(hint.id.source==id) hint,
  ];
  // Only retain the last sort, independent of the UI's text and tag filters.
  ({LookupOrder order, bool offline, List<Room> rows})? _sorted;
  int _revision=0;
  bool hosts=false;
  String word='';
  int pending=0;
  bool get busy=>pending>0;
  bool get hasMore=>_cursors.values.any((slot)=>slot.more && slot.error==null);
  Map<String,Failure> get failures=>{
    for(final slot in _cursors.values) if(slot.error case final error?) slot.site.id:error,
  };
  // Drop the reader itself so an outstanding request cannot publish rows
  // after an account switch. Other providers keep their results and cursors.
  bool invalidateSite(String site) =>
      _invalidate(site, const Failure(Problem.cancelled,'账号已更改，请刷新列表'));

  Set<String> invalidateLanguages() {
    final changed = <String>{
      for (final slot in _cursors.values)
        if (slot.language != _language(slot.site)) slot.site.id,
    };
    for (final site in changed) {
      _invalidate(site, const Failure(Problem.cancelled,'语言已切换，请重新刷新'));
    }
    return changed;
  }

  bool _invalidate(String site, Failure reason) {
    final old=_cursors[site];
    if (old==null) return false;
    old.retire();
    _sorted = null;
    _cursors[site]=_Cursor(old.site,_profile(site))..error=reason;
    _matches.removeWhere((key,_)=>key.source==site);
    _hints.removeWhere((key,_)=>key.source==site);
    return true;
  }

  int get sources=>_cursors.length;
  int get size=>_matches.length;
  int? followers(RoomId id)=>_matches[id]?.followers;
  String description(RoomId id)=>_matches[id]?.description??'';
  bool Function()? _scopeCurrent;
  bool _scopeExpired=false;
  bool get scopeExpired=>_scopeExpired;

  // A queued page belongs to the exact set of providers the viewer chose.
  // Retire all readers together so late completions cannot re-populate a
  // search after another window has changed that set.
  bool checkScope() {
    final check=_scopeCurrent;
    if (check==null) return !_scopeExpired;
    try {
      if (check()) return true;
    } catch (_) {
      // Do not dispatch a keyword if the current selection cannot be read.
    }
    reset();
    _scopeExpired=true;
    changed();
    return false;
  }

  void reset() {
    _scopeCurrent=null;
    _scopeExpired=false;
    _revision++;
    for (final slot in _cursors.values) { slot.retire(); }
    _sorted = null;
    _cursors.clear();
    _matches.clear();
    _hints.clear();
    word='';
    pending=0;
  }

  Future<void> start(String input,Iterable<Source> sites,{required bool streamers,bool localOnly=false,
      bool Function()? scopeCurrent}) {
    reset();
    _scopeCurrent=scopeCurrent;
    hosts=streamers;
    word=input.trim();
    for(final site in sites) {
      if(hosts?site is HostSearch:site.capabilities.contains(Capability.search)) {
        final cursor=_cursors[site.id]=_Cursor(site,_profile(site.id));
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
        if (!checkScope()) return;
        final slot=jobs[index++];
        final site=slot.site;
        if (!identical(slot,_cursors[site.id])) {
          pending--;
          changed();
          continue;
        }
        if (slot.account!=_profile(site.id) || slot.language!=_language(site)) _restart(slot);
        final page=slot.page+1;
        final retired=Completer<void>();
        slot.retired=retired;
        try {
          // Release this worker immediately on a profile/locale switch.
          // Future.any still observes a late failure from the original read.
          final result=await Future.any<_LookupPage?>([
            _fetch(slot,query,page,searchingHosts),
            retired.future.then<_LookupPage?>((_)=>null),
          ]).timeout(const Duration(seconds:12));
          if(ticket!=_revision || !checkScope()) return;
          if (slot.language!=_language(site)) {
            throw const Failure(Problem.cancelled,'语言已切换，请重新刷新');
          }
          if (result==null || !identical(slot,_cursors[site.id]) || slot.account!=_profile(site.id)) {
            throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
          }
          final pageItems=result.rows;
          final additions=<RoomId>{};
          if (pageItems.isNotEmpty) _sorted=null;
          for(final hit in pageItems) {
            if(hit.room.id.source!=site.id) continue;
            if(hit.room.lookupHint) {
              if(!searchingHosts && !_matches.containsKey(hit.room.id)) {
                _hints[hit.room.id]=hit.room;
              }
              continue;
            }
            if (!_matches.containsKey(hit.room.id)) additions.add(hit.room.id);
            _hints.remove(hit.room.id);
            if (site is ListingRevisions) {
              final id=hit.room.id;
              final update=slot.revisions.accept(site,_matches[id]?.room,hit.room,search:true);
              if (update==null) {
                _matches.remove(id);
              } else {
                _matches[id]=identical(update,hit.room)?hit:HostMatch.fromRoom(update);
              }
            } else {
              _matches.putIfAbsent(hit.room.id,()=>hit);
            }
          }
          slot.page=page;
          slot.error=null;
          slot.duplicates=additions.any(_matches.containsKey)?0:slot.duplicates+1;
          // Explicit continuation belongs to the unfiltered provider feed.
          // An empty match page must still expose the next-page action.
          slot.more=result.more??(pageItems.any((hit)=>hit.room.id.source==site.id && !hit.room.lookupHint) &&
              slot.duplicates<2 &&
              !const {'tiktok','bigo','looklive'}.contains(site.id) &&
              (site.id!='iptv' || pageItems.length==50));
        } catch(error) {
          if(ticket!=_revision || !checkScope()) return;
          if (identical(slot,_cursors[site.id])) {
            if (slot.account!=_profile(site.id) || slot.language!=_language(site) ||
                error is Failure && error.kind==Problem.cancelled) {
              _restart(slot);
            }
            slot.error=error is Failure?error:error is FormatException?
                const Failure(Problem.malformed,'平台结果格式发生变化'):
                Failure(Problem.transport,error is TimeoutException?'搜索超时':'未能连接该平台');
          }
        } finally {
          slot.retire();
        }
        if(ticket!=_revision) return;
        pending--;
        changed();
      }
    }
    await Future.wait([consume(),if(jobs.length>1)consume()]);
  }

  Future<_LookupPage> _fetch(
      _Cursor slot,String query,int page,bool streamers) async {
    final site=slot.site;
    if (site is ScopedPresenterLookup) {
      final revision=_revision,account=slot.account;
      slot.reader??=site.openRoomSearch(query,current:()=>
          revision==_revision && identical(_cursors[site.id],slot) &&
          account==_profile(site.id));
    } else if (streamers && site is PagedHostSearch) {
      slot.reader??=site.openHostSearch(query);
    } else if (streamers) {
      return (rows:await (site as HostSearch).findHosts(query,page:page),more:null);
    } else if (site is PagedRoomSearch) {
      slot.reader??=site.openRoomSearch(query);
    }
    final read=slot.reader;
    if (read!=null) {
      final batch=await read(page);
      return (rows:batch.rooms.map(HostMatch.fromRoom).toList(growable:false),more:batch.more);
    }
    if(site.id=='iptv') {
      final ticket=_revision;
      await ensureChannels();
      if (ticket!=_revision || !checkScope()) throw const Failure(Problem.cancelled,'搜索范围已变化，请重新搜索。');
    }
    final rooms=await site.browse(keyword:query,page:page);
    return (rows:rooms.map(HostMatch.fromRoom).toList(growable:false),more:null);
  }

  static int _compareAudience(Room a,Room b,int platformOrder) {
    if (a.status!=Broadcast.live || b.status!=Broadcast.live) return 0;
    if (a.online!=null || b.online!=null) return (b.online??-1).compareTo(a.online??-1);
    final both=a.popularity!=null && b.popularity!=null;
    if (!both) return (b.popularity??-1).compareTo(a.popularity??-1);
    return platformOrder!=0?platformOrder:b.popularity!.compareTo(a.popularity!);
  }

  List<Room> sorted(LookupOrder order,{required bool offline}) {
    final last=_sorted;
    if (last!=null && last.order==order && last.offline==offline) return last.rows;
    final ranks={for(final item in _cursors.keys.indexed) item.$2:item.$1};
    final index={for(final item in _matches.keys.indexed) item.$2:item.$1};
    int state(Room r)=>switch(r.status) {
      Broadcast.live=>0,Broadcast.replay=>1,Broadcast.offline=>3,_=>2,
    };
    final rows=[for(final match in _matches.values)
      if(offline || match.room.status!=Broadcast.offline) match.room];
    final byName=order==LookupOrder.name || order==LookupOrder.reverseName;
    final names=<RoomId,String?>{
      if (byName) for (final row in rows) row.id:DisplayOrder.key(row.name),
    };
    rows.sort((a,b) {
      final phase=state(a).compareTo(state(b));
      if(phase!=0) return phase;
      if (byName) {
        final value=DisplayOrder.compare(names[a.id],names[b.id],descending:order==LookupOrder.reverseName);
        return value!=0?value:index[a.id]!.compareTo(index[b.id]!);
      }
      final platform=ranks[a.id.source]!.compareTo(ranks[b.id.source]!);
      // Never equate platform-specific heat with concurrent viewers. Missing
      // data trails a real zero. Offline snapshots do not enter this ranking.
      final crowd=_compareAudience(a,b,platform);
      final fans=(followers(b.id)??-1).compareTo(followers(a.id)??-1);
      final fields=switch(order) {
        LookupOrder.name || LookupOrder.reverseName=>const <int>[],
        LookupOrder.platform=>[platform,crowd,fans],
        LookupOrder.followers=>[fans,crowd,platform],
        LookupOrder.audience=>[crowd,platform,fans],
        LookupOrder.smart=>[crowd,fans,platform],
      };
      for(final field in fields) { if(field!=0) return field; }
      return index[a.id]!.compareTo(index[b.id]!);
    });
    final snapshot=List<Room>.unmodifiable(rows);
    _sorted=(order:order,offline:offline,rows:snapshot);
    return snapshot;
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
