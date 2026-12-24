part of '../astra_presentation.dart';

/// A wall borrows the library order until the viewer chooses another one.
/// Neither the follow list nor the order used by automatic turns is edited.
final class _WallOrdering {
  _WallOrdering(this.store);
  final Library store;
  final _choices=<String,RoomOrder>{};

  static String? scope(String name)=>switch(name) {
    '关注'=>'favorites','历史记录'=>'history','热门'=>'popular',
    '分区' || '关注的分区'=>'category',_=>null,
  };

  List<Room> sorted(String name,List<Room> items) {
    final list=scope(name);
    if (list==null) return items;
    return RoomOrdering.read(store).sorted(store,list,items,overrideOrder:_choices[list]);
  }

  Future<bool> choose(BuildContext context,bool tv,String name) async {
    final list=scope(name);
    if (list==null) return false;
    final current=_choices[list]??RoomOrdering.read(store).order(list);
    final options=RoomOrder.values.where((order)=>
        order!=RoomOrder.manual || list!='favorites').toList();
    final choice=await _systemChoice(context,tv,ClientWords.of(context,'排序'),[
      for (final mode in options) ClientWords.of(context,
        mode==RoomOrder.legacy && list=='history'?'最近观看':mode.title),
    ],selected:math.max(0,options.indexOf(current)));
    if (choice==null || !context.mounted) return false;
    _choices[list]=options[choice];
    return true;
  }
}

/// One reader per picker. Pages from another source or profile never enter
/// this list. Only explicit requests for more advance its cursor.
final class _WallDirectory {
  _WallDirectory(this.s,this.site,this.area):language=_feedLanguage(site),account=s.catalog.profileRevision?.call(site.id);
  final _FeedLanguage language;
  final Services s;
  final Source site;
  final _AreaLink? area;
  final int? account;
  final _rooms=<RoomId,Room>{};
  final _revisions=ListingPageState();
  RoomQuery? _reader;
  int _page=0;
  bool more=true;
  String get title=>area==null?site.title:site.title+' · '+area!.title;
  bool get _sameAccount=>account==s.catalog.profileRevision?.call(site.id);
  bool get current=>_sameAccount && language==_feedLanguage(site);
  String get staleMessage=>_sameAccount?'语言已切换，请重新刷新':'账号已更改，请刷新列表';
  List<Room> get rooms {
    final include=s.library.preference('showUnplayableInDiscover')==true;
    return [for (final room in _rooms.values) if (include || room.listingNotice==null) room];
  }

  // Keep the current scroll anchor when a page arrives. Refresh existing
  // cards in place and only sort new rooms, in both wall pickers.
  List<Room> append(Iterable<Room> previous,List<Room> all,_WallOrdering order,String name) {
    final remaining={for (final room in all) room.id:room};
    return [
      for (final old in previous) if (remaining.remove(old.id) case final updated?) updated,
      ...order.sorted(name,remaining.values.toList()),
    ];
  }

  Future<void> loadPage()=>next().timeout(Duration(seconds:site.id=='tiktok'?32:20));

  Future<void> next() async {
    if (!current) throw Failure(Problem.cancelled,staleMessage);
    if (!more) return;
    final target=site,segment=area;
    final number=_page+1;
    final List<Room> received;
    bool? continuation;
    if (target is PagedRoomDirectory) {
      final fetch=_reader??=target.openDirectory(area:segment?.route);
      final result=await fetch(number);
      received=result.rooms;
      continuation=result.more;
    } else {
      received=segment==null?await target.browse(page:number):
          await segment.site.area(segment.route,number);
    }
    if (!current) throw Failure(Problem.cancelled,staleMessage);
    var inserted=false;
    for (final room in received) {
      if (room.id.source!=site.id || room.lookupHint) continue;
      final entry=segment!=null && room.areaId.isEmpty
          ?room.inArea(segment.route,segment.title):room;
      if (target is ListingRevisions) {
        final update=_revisions.accept(target,_rooms[room.id],entry);
        if (update==null) {
          _rooms.remove(room.id);
        } else {
          if (!_rooms.containsKey(room.id)) inserted=true;
          _rooms[room.id]=update;
        }
      } else {
        final prior=_rooms[room.id];
        if (prior==null) {
          inserted=true;
          _rooms[room.id]=entry;
        } else if (entry.userId.isNotEmpty && entry.userId==prior.userId &&
            entry.liveOccurrence.isNotEmpty && entry.liveOccurrence==prior.liveOccurrence) {
          _rooms[room.id]=entry;
        }
      }
    }
    _page=number;
    more=continuation??inserted;
  }
}

extension _WallDirectoryPick on _WallChooserState {
  Future<T?> _pickPage<T>(Widget page)=>Navigator.push<T>(context,
      MaterialPageRoute<T>(builder:(_)=>page));

  Future<void> _pickSource(String name) async {
    // The previous reader can finish while choosing a platform. Cancelling
    // the platform picker should leave that existing list intact.
    final ticket=generation;
    bool current()=>mounted && ticket==generation;
    final service=widget.s;
    final Source site;
    _AreaLink? area;
    if (name=='关注的分区') {
      final saved=_AreaShelf(service).read().where((item)=>item.address.officialPage==null).toList();
      if (saved.isEmpty) {
        notice(context,ClientWords.of(context,'还没有关注的分区'));
        return;
      }
      final result=await _pickPage<_AreaLink>(_FallbackPicker(service,saved:saved,forWall:true));
      if (!current() || result==null) return;
      site=result.site;
      area=result;
    } else {
      final result=await _pickPage<Source>(_FallbackPicker(service,areaSites:name=='分区',forWall:true));
      if (!current() || result==null) return;
      site=result;
      if (name=='分区') {
        if (result is! AreaSource) return;
        area=await _pickPage<_AreaLink>(_FallbackPicker(service,site:result,forWall:true));
        if (!current() || area==null) return;
      }
    }
    ++generation;
    waiting=false;
    final direct=area?.target;
    if (direct!=null) {_return(direct,fromDirectory:false);return;}
    final source=_WallDirectory(service,site,area);
    _updateView(() {
      if (directory!=null) entries.remove(category);
      directory=source;
      category=name;
      query.clear();
      entries[name]=const [];
      _visible=const [];
    });
    await _nextPage();
  }

  Future<void> _nextPage({bool refresh=false}) async {
    final previous=directory;
    if (previous==null || waiting) return;
    final ticket=++generation;
    final source=refresh || !previous.current || _needsFreshPage
        ?_WallDirectory(widget.s,previous.site,previous.area):previous;
    bool current()=>mounted && generation==ticket && identical(directory,source);
    _updateView(() {
      directory=source;
      _failedLink=null;
      _pendingLink=null;
      _needsFreshPage=false;
      if (source!=previous) {entries[category]=const [];_visible=const [];}
      waiting=true;
      error=null;
    });
    try {
      // TikTok's page reader may wait 28 seconds for a complete response.
      await source.loadPage();
      if (!current()) return;
      if (!source.current) throw Failure(Problem.cancelled,source.staleMessage);
      final all=entries[category]=source.rooms;
      _visible=source.append(_visible,all,widget.ordering,category);
    } on TimeoutException {
      if (!current()) return;
      // An outstanding fetch owns its reader until it returns. Replace
      // the reader before retry, never submit the same cursor concurrently.
      _needsFreshPage=true;
      error='暂时无法读取直播列表，请检查网络';
    } catch (e) {
      if (!current()) return;
      if (!source.current) {
        _needsFreshPage=true;
        _visible=entries[category]=const [];
      }
      error=e is Failure?e.description:'暂时无法读取直播列表，请检查网络';
    } finally {
      if (mounted && generation==ticket) _updateView(()=>waiting=false);
    }
  }
}
