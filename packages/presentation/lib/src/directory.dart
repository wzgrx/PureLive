part of '../astra_presentation.dart';

String? _roomStatusLabel(Room room) {
  if (room.status==Broadcast.offline && room.facts?.upcoming==true) return '开播预告';
  if (room.status==Broadcast.unknown && room.facts?.paused==true) return '已暂停';
  if (room.id.source=='jdlive' && room.status==Broadcast.offline && room.facts!=null) return '直播已结束';
  if (room.status==Broadcast.replay && room.listingNotice==ListingNotice.noRecording) {
    return ListingNotice.noRecording.label;
  }
  return null;
}

RoomGridSpec _directoryGrid(BuildContext context,Services service,double available) {
  final scale=MediaQuery.textScalerOf(context);
  final compact=available<600;
  final target=_targetCardWidth(context,service);
  final style=_styleFor(context,service);
  final gap=_metric(service.library,'crossAxisSpacing').clamp(0.0,available*.12).toDouble();
  return RoomGridSpec(available:available,divider:RoomGridSpec.fold(context,available),tileTarget:target??(compact?152:225),
      captionHeight:style.caption(scale),compact:style.compact,
      gap:gap,vertical:_metric(service.library,'mainAxisSpacing'),
      padding:const EdgeInsets.fromLTRB(12,10,12,24),
      readability:math.max(1.0,scale.scale(14)/18),maxColumns:target==null?7:14);
}

class _RoomList extends StatelessWidget {
  const _RoomList(
    this.rooms,
    this.open, {
    required this.services,
    super.key,
    this.next,
    this.order,
    this.searchResults=false,
    this.scrollKey,
    this.busy = false,
  });
  final bool searchResults;
  final Key? scrollKey;
  final Services services;
  final List<Room> rooms;
  final RoomOrder? order;
  final _RoomOpen open;
  final VoidCallback? next;
  final bool busy;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final style=_styleFor(context,services);
      final audience=_cardAudience(context,services.library);
      final spec=_directoryGrid(context,services,box.maxWidth);
      final width=spec.width;
      final preview = (width * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(180,640);
      final names={for(final site in services.catalog.all) site.id:site.title};
      return NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.depth==0 && n.metrics.axis==Axis.vertical && n.metrics.extentAfter < 260 &&
              n is ScrollUpdateNotification && (n.scrollDelta??0)>0 &&
              !busy)
            next?.call();
          return false;
        },
        child: GridView.builder(
          key:scrollKey,
          physics:scrollKey==null?null:const AlwaysScrollableScrollPhysics(),
          padding:spec.padding,
          itemCount: rooms.length + (next == null ? 0 : 1),
          gridDelegate:spec.layout,
          itemBuilder: (context, index) {
            if (index == rooms.length)
              return Center(
                child: busy
                    ? const AstraActivity()
                    : TextButton(onPressed: next, child: const AstraText('加载更多')),
              );
            final r = rooms[index];
            final area = _AreaLink.fromRoom(services,r);
            final room=FollowRoom(id:r.id.key,host:r.name,title:r.title,
                platform:names[r.id.source]??r.id.source,
                statusKnown:r.status!=Broadcast.unknown,statusLabel:_roomStatusLabel(r),channelRerun:r.channelRerun,
                lane:switch (r.status) {
                  Broadcast.replay=>FollowLane.recorded,Broadcast.offline=>FollowLane.offline,
                  _=>FollowLane.live,
                },
                audience:audience.caption(r,order:order),elapsed:_elapsedFor(r),startedAt:r.started,
                visibleAvatar:_portraitImage(services.covers,r.avatar,28),
                visibleCover:_VisibleCover(services.covers,r.cover,preview,allowRetry:true,refreshable:r.status==Broadcast.live));
            Future<void> details() async {
              _RelatedOrigin? group;
              final next=await _details(context,services,r,onGroup:(v)=>group=v);
              if(next!=null && context.mounted) await open(next,origin:group);
            }
            return _RoomFocus(key:ValueKey(r.id.key),tv:services.televisionLayout,
                first:index%spec.columns==0,details:details,child:GestureDetector(
              onLongPress:details,onSecondaryTap:details,
              child:FollowRoomCard(room:room,onTap:()=>open(r),style:style,
                // A CC search result may carry followers but no heat.
                // This label never enters live ranking or start alerts.
                fallbackFollowers:searchResults && r.id.source=='cc' &&
                    r.online==null && r.popularity==null?r.facts?.followers:null,
                group:area?.title??r.group,followed:FollowIdentity.followed(services.library,r),
                notice:r.listingNotice==null || r.listingNotice==ListingNotice.noRecording
                    ?null:ClientWords.of(context,r.listingNotice!.label),
                onGroup:area==null?null:()=>_visitArea(context,services,area,open))));
          },
        ),
      );
    },
  );
}

/// One recovery surface for the home feed, category browser, TV and wall
/// picker. Produce the official address locally, never from error text.
// Preserve the current skeleton for a normal visit. During a long public
// directory load, allow opening the same category without cancelling the
// in-flight query, submitting a second read or moving keyboard focus.
class _TikDirectoryPending extends StatefulWidget {
  const _TikDirectoryPending(this.s,this.placeholder,{this.category='',this.areas=false});
  final Services s;
  final Widget placeholder;
  final String category;
  final bool areas;
  @override
  State<_TikDirectoryPending> createState()=>_TikDirectoryPendingState();
}

class _TikDirectoryPendingState extends State<_TikDirectoryPending> {
  Timer? _timer;
  bool _slow=false;
  void _start() {
    _timer?.cancel();
    _slow=false;
    _timer=Timer(const Duration(seconds:4),(){
      if (mounted) setState(()=>_slow=true);
    });
  }
  @override void initState() { super.initState();_start(); }
  @override void didUpdateWidget(_TikDirectoryPending old) {
    super.didUpdateWidget(old);
    if (widget.category!=old.category || widget.areas!=old.areas || widget.s!=old.s) _start();
  }
  @override void dispose() { _timer?.cancel();super.dispose(); }
  @override Widget build(BuildContext context)=>!_slow?widget.placeholder:
      _TikDirectoryRecovery.loading(widget.s,widget.areas?'正在加载分区':'正在加载直播间',category:widget.category);
}

class _TikDirectoryRecovery extends StatefulWidget {
  const _TikDirectoryRecovery(this.s,this.reason,VoidCallback action,{this.category=''}):retry=action;
  const _TikDirectoryRecovery.loading(this.s,this.reason,{required this.category}):retry=null;
  final Services s;
  final String reason,category;
  final VoidCallback? retry;

  @override
  State<_TikDirectoryRecovery> createState()=>_TikDirectoryRecoveryState();
}

class _TikDirectoryRecoveryState extends State<_TikDirectoryRecovery> {
  bool _opening=false;
  Future<void> _visit() async {
    final category=widget.category;
    final page=TikTokLiveLink.directory(category);
    if (page==null || _opening) return;
    final service=widget.s;
    _opening=true;
    try {
      if (!service.televisionLayout || service.qr==null) {
        try {
          if (await service.visitTikTokDirectory?.call(category)==true) return;
        } catch (_) { /* Offer the exact public URL below. */ }
      }
      if (!mounted || widget.category!=category || ModalRoute.isCurrentOf(context)==false) return;
      await _publicAddressFallback(context,service,page);
    } finally { _opening=false; }
  }

  @override
  Widget build(BuildContext context) {
    final tv=widget.s.televisionLayout;
    final show=TikTokLiveLink.directory(widget.category)!=null;
    final retry=widget.retry;
    return Center(child:SingleChildScrollView(primary:false,padding:const EdgeInsets.all(16),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          if (retry==null) ...[
            const ExcludeSemantics(child:AstraActivity()),
            const SizedBox(height:12),
          ],
          Semantics(liveRegion:true,child:AstraText(widget.reason,textAlign:TextAlign.center,
            style:tv?_tvMenuDetail(context):null)),
          const SizedBox(height:12),
          if (tv) ...[
            if (retry!=null) _TvRow('重试',retry,autofocus:true,firstInPane:true,
                translate:true,icon:AstraIcons.refresh),
            if (show) _TvRow('在网页打开',_visit,translate:true,firstInPane:retry==null,icon:Icons.open_in_browser),
          ] else Wrap(spacing:12,runSpacing:6,alignment:WrapAlignment.center,children:[
            if (retry!=null) FilledButton.tonalIcon(onPressed:retry,icon:const Icon(AstraIcons.refresh),
              label:const AstraText('重试')),
            if (show) TextButton.icon(onPressed:_visit,icon:const Icon(Icons.open_in_browser),
              label:const AstraText('在网页打开')),
          ]),
        ]))));
  }
}

// A recommendation feed, a category and a keyword lookup can cover
// different sets of rooms. The count row keeps its original focus target.
// Its statistics dialog also explains the scope when the subtitle is clipped.
const _directoryCoverage=<String,(String,String)>{
  '17live':(
    '这里是 17LIVE 官网日本区的推荐直播，不是全部直播。',
    '关键词优先返回当前在播的房间',
  ),
  'baidulive':(
    '这里是百度直播官网的推荐直播。',
    '按房间号或当前推荐列表匹配',
  ),
  'bigo':(
    '这里是 Bigo Live 官网推荐的一部分直播，不是全部直播。',
    '按房间号或当前推荐列表匹配',
  ),
  'chzzk':(
    '这里是 CHZZK 官方的热门直播；主播允许时才显示在线人数。',
    '这里是 CHZZK 官方的热门直播，可以继续往下翻；主播允许时才显示在线人数。搜索能找到开播和未开播的频道。',
  ),
  'fc2live':(
    '这里是 FC2 Live 当前公开直播的一部分。',
    '这里是 FC2 Live 当前公开的一般向直播，不是全部直播；分类和关键词搜索都在这些直播里筛选。输入频道号或粘贴直播间链接也能找到未开播的房间。',
  ),
  'inke':(
    '这里是映客官网的精选直播，不是全部直播；少数直播间没有公开的播放地址。',
    '按房间号或当前推荐列表匹配',
  ),
  'jdlive':(
    '这里是京东直播官网的精选直播。',
    '按编号或当前目录搜索，可继续加载下一页',
  ),
  'kilakila':(
    '这里是克拉克拉官网的热门和萌星推荐，不是全部直播。',
    '这里是克拉克拉官网的热门和萌星推荐，不是全部直播；只能看公开的免费直播。关注记的是主播，搜索可以输入主播号、主页链接或昵称。',
  ),
  'kugoulive':(
    '这里是酷狗直播官网的推荐直播。',
    '酷狗直播的推荐和分类都来自官网，可以继续往下翻。搜索能找到开播和未开播的主播，输入房间号或粘贴酷狗直播链接可以直接打开。',
  ),
  'liveme':(
    '这里是 LiveMe 官网的热门直播。',
    '这里是 LiveMe 官网的热门直播，可以继续往下翻；搜索也能找到未开播的主播。',
  ),
  'looklive':(
    '这里是 LOOK 直播官网的视频和语音推荐。',
    '按房间号或当前推荐列表匹配',
  ),
  'niconico':(
    '这里是 niconico 综合分类里最近开始的直播，不是全站排行。',
    '默认是综合分类里最近开始的直播，不是全站排行，可以切换分类；关键词搜索只列出正在直播的节目。',
  ),
  'pandalive':(
    '这里是 PandaTV 官网的公开直播。',
    '这里是 PandaTV 官网的公开直播，可以继续往下翻。搜索会找正在直播的标题和主播，也会找未开播的主播；输入频道 ID 或粘贴直播间链接也可以。',
  ),
  'showroom':(
    '这里是 SHOWROOM 当前在播的直播；人数是本场累计观看，不是实时在线。',
    '这里是 SHOWROOM 当前在播的直播，按官网的分类显示，分类和搜索用的是同一份列表。人数是本场累计观看，不是实时在线。直播间链接也能查到未开播的房间。',
  ),
  'sixroom':(
    '这里是六间房大厅当前在播的直播。',
    '搜索直播间和主播，结果可能包含未开播的主播',
  ),
  'steambroadcast':(
    '这里是 Steam 社区的热门直播。',
    '按 Steam 编号、个人主页或热门直播搜索',
  ),
  'tiktok':(
    '这里展示当前可用的游客直播列表，刷新可获取新内容；也可输入用户名或直播链接。',
    '这里展示当前可用的游客直播列表，刷新可获取新内容；也可输入用户名或直播链接。',
  ),
  'weibo':(
    '按场次编号、直播链接、短链或推荐主播昵称搜索',
    '按场次编号、直播链接、短链或推荐主播昵称搜索',
  ),
  'xiaohongshu':(
    '可按分类浏览公开直播，也可以搜索房间号或粘贴直播分享链接。关注仅保留这一场直播，主播下次开播需要重新导入。',
    '可按分类浏览公开直播，也可以搜索房间号或粘贴直播分享链接。关注仅保留这一场直播，主播下次开播需要重新导入。',
  ),
  'youtube':(
    '这里是 YouTube 的直播推荐；要看某个频道，可在搜索里输入频道名、@账号或粘贴链接。',
    '支持热门直播、当前直播分区和关键词搜索；各分区独立翻页。',
  ),
};

String? _directoryExplanation(BuildContext context,String source,{required bool category,
    bool full=false}) {
  final note=_directoryCoverage[source];
  if (note==null) return null;
  final (popular,details)=note;
  final words=ClientWords.of(context,category || full?details:popular);
  // A recommendation describes the default page, not a selected subcategory.
  if (!full || category || !const {'17live','baidulive','bigo','inke','jdlive','looklive','sixroom','steambroadcast'}.contains(source)) return words;
  return ClientWords.of(context,popular)+'\n'+words;
}

String _catalogLanguage(Source? site)=>site is LocalizedDirectory?site.catalogLanguage:'';
typedef _FeedLanguage=({String locale,String filter});
_FeedLanguage _feedLanguage(Source? site)=>(locale:_catalogLanguage(site),
    filter:site is LocalizedDirectory?site.broadcastFilter:'');

final _broadcastVersions=Expando<ValueNotifier<int>>();
ValueNotifier<int> _broadcastVersion(Library store)=>_broadcastVersions[store]??=ValueNotifier(0);

// Home tabs are rebuilt. Retain completed popular pages with their cursor.
// An area owns its grid until the route is popped. Opening the same area
// again must check the current network and start a fresh directory.
final class _DirectoryVisits {
  static final _clients=Expando<_DirectoryVisits>();
  static _DirectoryVisits of(Services s)=>_clients[s]??=_DirectoryVisits();
  String? popular,preferred;
  final entries=<String,({
    List<Room> rooms,List<RoomId> previous,int page,bool more,bool withoutCards,
    RoomQuery? reader,ListingPageState revisions,int? account,_FeedLanguage language,
    String filter,KeywordScope field,RoomOrder order,_DirectoryPageRange range,
  })>{};
}

class _Browser extends StatefulWidget {
  const _Browser(this.s, this.open, {super.key, this.area,this.channelHeader})
      : assert(area==null || channelHeader==null);
  final Widget Function(Widget controls)? channelHeader;
  final Services s;
  final _RoomOpen open;
  final _AreaLink? area;
  @override
  State<_Browser> createState() => _BrowserState();
}

// All visible directories observe the same persisted opt-out. A temporary
// dismissal is scoped to this list and survives automatic page appends.
final _noticeVersions=Expando<ValueNotifier<int>>();
ValueNotifier<int> _noticeVersion(Library store)=>_noticeVersions[store]??=ValueNotifier(0);

mixin _MobilePath<T extends StatefulWidget> on State<T> {
  StreamSubscription<DataPath>? _pathEvents;
  AppLifecycleListener? _pathLifecycle;
  StreamSubscription<String>? _accountEvents;
  VoidCallback? _onReturn;
  bool _visibleRoute=false,_postedReturn=false;

  void _observeAccounts(Catalog catalog,void Function(String) changed,{VoidCallback? onResume}) {
    _accountEvents=catalog.profileChanges?.listen((site) {
      if (mounted) changed(site);
    });
    _pathLifecycle=AppLifecycleListener(onResume:() async {
      if (mounted && _visibleRoute) onResume?.call();
      _resumeDirectory();
      if (_pathEvents==null) return;
      final before=_events,stamp=_check;
      final path=await catalog.network();
      if (mounted && before==_events && stamp==_check) _onPath(path);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visibleRoute=ModalRoute.isCurrentOf(context)!=false && TickerMode.valuesOf(context).enabled;
    _resumeDirectory();
  }

  void _whenVisible(VoidCallback action) {
    _onReturn=action;
    _resumeDirectory();
  }

  void _resumeDirectory() {
    if (!_visibleRoute || _onReturn==null || _postedReturn) return;
    _postedReturn=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _postedReturn=false;
      if (!mounted || !_visibleRoute || ModalRoute.isCurrentOf(context)==false ||
          !TickerMode.valuesOf(context).enabled || WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
      final action=_onReturn;
      _onReturn=null;
      action?.call();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }
  DataPath? _path;
  int _check=0,_events=0;
  bool _dismissed=false;
  VoidCallback? _retryOnline;

  void _clearPath() {
    _onReturn=null;
    _check++;
    _path=null;
    _dismissed=false;
    _retryOnline=null;
  }

  void _onPath(DataPath next) {
    if (!mounted) return;
    _events++;
    _latestEvent=next;
    final previous=_path;
    if (previous==null || previous==next) return;
    setState((){
      _path=next;
      _dismissed=false;
    });
    if (previous==DataPath.offline) {
      final retry=_retryOnline;
      _retryOnline=null;
      if (retry!=null) _whenVisible(retry);
    }
  }

  Future<DataPath> _checkPath(Catalog catalog,{bool reset=true}) async {
    if (reset) _dismissed=false;
    _onReturn=null;
    _retryOnline=null;
    final ticket=++_check;
    final events=_events;
    final stream=catalog.dataPaths;
    if (stream!=null && _pathEvents==null) {
      _pathEvents=stream.listen(_onPath,onError:(Object _) {});
    }
    final detected=await catalog.network();
    if (!mounted || ticket!=_check) return detected;
    final path=_events==events ? detected : _latestEvent??detected;
    if (path!=_path || reset) setState((){
      if (path!=_path) _dismissed=false;
      _path=path;
    });
    return path;
  }

  DataPath? _latestEvent;
  Widget _mobileNotice(Library store)=>ValueListenableBuilder<int>(
    valueListenable:_noticeVersion(store),
    builder:(context,_,child) {
      if (_path!=DataPath.mobile || _dismissed || store.preference('showCellularWarning')==false) {
        return const SizedBox.shrink();
      }
      return Semantics(liveRegion:true,child:Material(key:const ValueKey('mobile-data-notice'),
        color:Theme.of(context).colorScheme.secondaryContainer,child:Row(children:[
          const SizedBox(width:12),
          const Expanded(child:AstraText('正在使用移动数据',maxLines:2,overflow:TextOverflow.ellipsis)),
          Flexible(child:TextButton(key:const ValueKey('mobile-data-never'),onPressed:(){
            try {
              store.setPreference('showCellularWarning',false);
              _noticeVersion(store).value++;
            } catch (_) {
              notice(context,ClientWords.of(context,'操作未完成，请稍后重试'));
            }
          },child:const AstraText('不再显示',maxLines:2,overflow:TextOverflow.ellipsis))),
          IconButton(tooltip:ClientWords.of(context,'仅关闭本次提醒'),
            onPressed:()=>setState(()=>_dismissed=true),icon:const Icon(Icons.close)),
        ])));
    });

  @override
  void dispose() {
    _check++;
    _pathLifecycle?.dispose();
    _onReturn=null;
    unawaited(_accountEvents?.cancel());
    unawaited(_pathEvents?.cancel());
    super.dispose();
  }
}

class _BrowserState extends State<_Browser> with _MobilePath<_Browser> {
  var source = 'bilibili';
  String _filter = '';
  KeywordScope _field=KeywordScope.all;
  bool available(Source s)=>s.capabilities.contains(Capability.directory);
  List<Source> _availableSites(_SiteOrder order) {
    final sites=order.visible.where(available).toList();
    return sites.isEmpty ? widget.s.catalog.all.where(available).toList() : sites;
  }
  @override
  void didUpdateWidget(_Browser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.area!=null || widget.channelHeader!=null) return;
    final order=_SiteOrder(widget.s);
    if (!order.shown.contains(source) && order.preferred.isNotEmpty) {
      switchSource(order.preferred);
    }
  }

  void switchSource(String id) {
    if (!mounted || id==source || widget.area!=null || widget.channelHeader!=null ||
        !_SiteOrder(widget.s).shown.contains(id)) return;
    _rememberFeed();
    _clearPath();
    epoch++;
    busy=false;
    _pendingPlaylist=false;
    _playlistKey=null;
    _filter='';
    _field=KeywordScope.all;
    _clearFeed();
    source=id;
    _visits.popular=id;
    if (_restoreFeed()) {
      setState(() {});
    } else {
      unawaited(load());
    }
  }
  List<Room> rooms = [];
  late final _visits=_DirectoryVisits.of(widget.s);
  var _statsPage=_DirectoryPageRange();
  RoomOrder _lastOrder=RoomOrder.legacy;
  bool _retryAppend=false;
  bool get _popular=>source!='iptv' && widget.area==null && widget.channelHeader==null;

  _FeedLanguage? _feedLocale;
  _FeedLanguage get _currentLanguage=>_feedLanguage(widget.area?.site??
      widget.s.catalog.all.where((item)=>item.id==source).firstOrNull);
  late final _broadcasts=_broadcastVersion(widget.s.library);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    Localizations.maybeLocaleOf(context);
    _checkLanguage();
  }

  void _checkLanguage() {
    if (_feedLocale==null || _feedLocale==_currentLanguage) return;
    _invalidateFeed(source,'语言已切换，请重新刷新');
  }

  void _rememberFeed() {
    if (!_popular || page==0 || _feedLocale!=_currentLanguage ||
        _account!=widget.s.catalog.profileRevision?.call(source)) return;
    final saved=_visits.entries;
    saved.remove(source);
    if (saved.length>=6) saved.remove(saved.keys.first);
    saved[source]=(rooms:rooms,previous:_previous,page:page,more:more,
      withoutCards:_pageWithoutCards,reader:_reader,revisions:_pageRevisions,account:_account,language:_feedLocale!,
      filter:_filter,field:_field,order:_lastOrder,range:_statsPage);
  }

  bool _restoreFeed() {
    if (!_popular) return false;
    final saved=_visits.entries.remove(source);
    if (saved==null || saved.language!=_currentLanguage || saved.account!=widget.s.catalog.profileRevision?.call(source)) return false;
    _feedLocale=saved.language;
    rooms=saved.rooms;
    page=saved.page;
    more=saved.more;
    _account=saved.account;
    _reader=saved.reader;
    _pageRevisions=saved.revisions;
    _pageWithoutCards=saved.withoutCards;
    _filter=saved.filter;
    _field=saved.field;
    _lastOrder=saved.order;
    if (saved.order==RoomOrdering.read(widget.s.library).order(_scope)) {
      _previous=saved.previous;
      _statsPage=saved.range;
    }
    unawaited(_checkPath(widget.s.catalog));
    return true;
  }

  void _clearFeed() {
    _temporary=false;
    _reorder();
    page=0;
    _reader=null;
    _pageRevisions=ListingPageState();
    _account=null;
    _pageWithoutCards=false;
    rooms=[];
    more=true;
    _retryAppend=false;
    needsAccount=false;
    error=null;
  }
  StreamSubscription<void>? _playlistUpdates;
  bool _pendingPlaylist=false;
  String? _playlistKey;

  // A guide import does not change the set of live rooms. Read local
  // channels only when their catalogue changes, never start a second sync.
  void _reloadStations() {
    final guide=widget.s.guide;
    if (!mounted || source!='iptv' || widget.area!=null || guide is! PlaylistNavigation) return;
    if (busy) {_pendingPlaylist=true;return;}
    try {
      final listings=guide as PlaylistNavigation;
      final key=listings.popular;
      final rows=listings.listFor(key);
      final same=key==_playlistKey;
      final pages=math.max(1,math.min(same?page:1,(rows.length+49)~/50));
      setState(() {
        _playlistKey=key;
        _pageWithoutCards=false;
        if (!same) _reorder();
        final shown=rows.take(pages*50).toList();
        if (_previous.isNotEmpty) {
          final ids=shown.map((r)=>r.id).toSet();
          _previous=_previous.where(ids.contains).toList();
        }
        rooms=shown;
        page=pages;
        more=rows.length>shown.length;
        error=null;
      });
    } catch (_) {
      if (mounted) setState(()=>error='频道列表暂时不可用，请检查播放列表');
    }
  }
  List<RoomId> _previous = const [];
  bool _temporary=false;
  bool get _includeMarked => _temporary || widget.s.library.preference('showUnplayableInDiscover')==true;
  void _toggleMarked() => setState(() {
    _temporary=!_temporary;
    _reorder();
  });
  int _revision=0;
  void _reorder() {
    _previous=const [];
    _statsPage=_DirectoryPageRange();
    _revision++;
  }
  String get _scope => widget.area!=null?'category':'popular';

  List<Room> _results(RoomOrdering prefs) {
    final needle=_filter.trim().toLowerCase(),store=widget.s.library;
    final extra=needle.isNotEmpty && _field==KeywordScope.all;
    final tags=extra ? RoomOrdering.labels(store) : const <String,List<String>>{};
    final sources=extra ? {for(final s in widget.s.catalog.all) s.id:s.title} : const <String,String>{};
    final include=_includeMarked;
    final visible=include?rooms:rooms.where((r)=>r.listingNotice==null).toList();
    final candidates=needle.isEmpty ? visible : visible.where((r) =>
      _field.text(r,extra:[sources[r.id.source]??'',...?tags[r.id.key]]).contains(needle)).toList();
    if (_previous.isEmpty || prefs.order(_scope)==RoomOrder.legacy) {
      return prefs.sorted(store,_scope,candidates);
    }
    // Once a provider cursor advances, keep the rooms already shown in place.
    // Only sort newcomers until the user applies a new filter, order or reload.
    final byId={for(final room in candidates) room.id:room};
    final prefix=[for(final id in _previous) if (byId.remove(id) case final room?) room];
    return [...prefix,...prefs.sorted(store,_scope,byId.values.toList())];
  }
  bool needsAccount=false;
  String? error;
  int epoch = 0, page = 0;
  RoomQuery? _reader;
  var _pageRevisions=ListingPageState();
  int? _account;
  bool _pageWithoutCards=false;
  bool busy = false, more = true;
  @override
  void initState() {
    super.initState();
    final order=_SiteOrder(widget.s);
    _broadcasts.addListener(_checkLanguage);
    _observeAccounts(widget.s.catalog,_accountChanged);
    final candidates=_availableSites(order);
    source=candidates.any((v)=>v.id==order.preferred) ? order.preferred :
        (candidates.firstOrNull?.id??source);
    if (widget.area != null) source = widget.area!.site.id;
    if (widget.channelHeader!=null) source='iptv';
    if (widget.area==null && widget.channelHeader==null) {
      final last=_visits.popular;
      if (_visits.preferred==order.preferred && last!=null && candidates.any((s)=>s.id==last)) {
        source=last;
      }
      _visits.preferred=order.preferred;
      _visits.popular=source;
    }
    final updates=widget.s.guide;
    if (updates is PlaylistEvents && widget.area==null) {
      _playlistUpdates=(updates as PlaylistEvents).playlistChanges.listen((_)=>_reloadStations());
    }
    if (!_restoreFeed()) unawaited(load());
  }

  @override
  void dispose() {
    _broadcasts.removeListener(_checkLanguage);
    _rememberFeed();
    unawaited(_playlistUpdates?.cancel());
    epoch++;
    super.dispose();
  }

  void _accountChanged(String site)=>_invalidateFeed(site,'账号已更改，请刷新列表');

  void _invalidateFeed(String site,String reason) {
    _visits.entries.remove(site);
    if (site!=source || source=='iptv') return;
    final revision=++epoch;
    _clearPath();
    setState(() {
      busy=false;
      _clearFeed();
      _feedLocale=_currentLanguage;
      error=reason;
    });
    _whenVisible(() {
      if (revision==epoch && source==site && !busy) unawaited(load());
    });
  }

  Future<void> _openLogin() async {
    final target=source,stamp=epoch;
    if (busy || !needsAccount) return;
    await widget.s.manageSite(context,target);
    if (!mounted || epoch!=stamp || source!=target || ModalRoute.isCurrentOf(context)==false) return;
    await load(append:_retryAppend,retry:true);
  }

  Widget _accountPrompt() {
    final tv=widget.s.televisionLayout;
    final title=(widget.s.accountSites[source]??_siteTitle(widget.s,source))+' 需要登录';
    void retry()=>load(append:_retryAppend,retry:true);
    return Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:8),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(title,style:Theme.of(context).textTheme.titleMedium),
        Text(error!,maxLines:3,overflow:TextOverflow.ellipsis),
        if(tv) ...[
          _TvRow('前往登录',_openLogin,translate:true,icon:Icons.person_outline,autofocus:rooms.isEmpty),
          _TvRow('重试',retry,translate:true,icon:AstraIcons.refresh),
        ] else OverflowBar(spacing:12,children:[
          TextButton(onPressed:retry,child:const AstraText('重试')),
          FilledButton(onPressed:_openLogin,child:const AstraText('前往登录')),
        ]),
      ]));
  }

  Future<void> load({bool append = false,bool retry = false}) async {
    if (!mounted || busy || append && !more && !retry) return;
    final account=widget.s.catalog.profileRevision?.call(source);
    final language=_currentLanguage;
    final changed=_account!=account || _feedLocale!=language;
    if (append && changed) append=false;
    final token = ++epoch;
    setState(() {
      // A refresh has a separate first-page transaction. A failed read
      // leaves the prior page, cursor, order and scroll position intact.
      if (changed) _clearFeed();
      _feedLocale=language;
      error = null;
      needsAccount=false;
      busy = true;
    });
    final requested = append?page+1:1;
    try {
      final route=await _checkPath(widget.s.catalog,reset:!append);
      if (!mounted || token!=epoch) return;
      if (language!=_currentLanguage) return;
      if (route==DataPath.offline && source!='iptv') {
        _retryOnline=(){
          if (mounted && token==epoch && !busy && widget.s.catalog.profileRevision?.call(source)==account) {
            unawaited(load(append:_retryAppend,retry:true));
          }
        };
        throw const Failure(Problem.transport,'设备当前离线，恢复连接后请重试');
      }
      if (source == 'iptv' && widget.area == null) {
        await widget.s.guide.ensureChannels();
        if (!mounted || token != epoch) return;
      }
      final guide=widget.s.guide;
      if (source=='iptv' && widget.area==null && guide is PlaylistNavigation) {
        final key=(guide as PlaylistNavigation).popular;
        if (append && key!=_playlistKey) {
          _pendingPlaylist=true;
          return;
        }
        _playlistKey=key;
      }
      final area=widget.area;
      final site=area?.site??widget.s.catalog.lookup(source,Capability.directory);
      final read=site is PagedRoomDirectory
          ? ((append?_reader:null)??site.openDirectory(area:area?.route)):null;
      final List<Room> batch;
      bool? continuation;
      if (read!=null) {
        final slice=await read(requested);
        batch=slice.rooms;
        continuation=slice.more;
      } else {
        batch=area!=null?await area.site.area(area.route,requested):await site.browse(page:requested);
      }
      if (epoch!=token || !mounted || language!=_currentLanguage) return;
      if (account!=widget.s.catalog.profileRevision?.call(source)) {
        throw const Failure(Problem.cancelled,'账号已更改，请刷新列表');
      }
      final revisions=append?_pageRevisions:ListingPageState();
      final positions=<RoomId,int>{if (append) for (final item in rooms.indexed) item.$2.id:item.$1};
      final fresh=<Room>[],updates=<int,Room>{};
      final withinPage=<RoomId>{},withdrawn=<RoomId>{};
      for (final item in batch) {
        if (item.id.source!=site.id || !withinPage.add(item.id)) continue;
        final entry=area!=null && area.site.id==item.id.source && item.areaId.isEmpty
            ?item.inArea(area.route,area.title):item;
        final position=positions[entry.id];
        if (site is ListingRevisions) {
          final update=revisions.accept(site,position==null?null:rooms[position],entry);
          if (update==null) {
            if (position!=null) withdrawn.add(entry.id);
          } else if (position==null) {
            fresh.add(update);
          } else if (!identical(update,rooms[position])) {
            updates[position]=update;
          }
          continue;
        }
        if (position==null) {
          fresh.add(entry);
          continue;
        }
        // Ranking feeds can repeat a presenter on the next page. Keep the
        // first position and accept updates only for the identical show.
        final previous=rooms[position];
        if (entry.userId.isNotEmpty && entry.userId==previous.userId &&
            entry.liveOccurrence.isNotEmpty && entry.liveOccurrence==previous.liveOccurrence) {
          updates[position]=entry;
        }
      }
      if (append && (fresh.isNotEmpty || updates.isNotEmpty || withdrawn.isNotEmpty)) {
        final order=RoomOrdering.read(widget.s.library);
        if (order.order(_scope)!=RoomOrder.legacy) {
          _previous=_results(order).map((entry)=>entry.id).toList(growable:false);
        }
      }
      setState(() {
        if (!append) _clearFeed();
        _account=account;
        _reader=read;
        _pageRevisions=revisions;
        _retryAppend=false;
        for (final update in updates.entries) { rooms[update.key]=update.value; }
        if (withdrawn.isNotEmpty) rooms.removeWhere((room)=>withdrawn.contains(room.id));
        rooms.addAll(fresh);
        page = requested;
        more=continuation??fresh.isNotEmpty;
        _pageWithoutCards=more && fresh.isEmpty;
      });
    } catch (e) {
      if (mounted && epoch == token)
        setState(() {
          if (account!=widget.s.catalog.profileRevision?.call(source)) _clearFeed();
          _retryAppend=append && page>0;
          needsAccount=e is Failure && e.kind==Problem.login && widget.s.accountSites.containsKey(source);
          error = e is Failure ? e.description : e is FormatException ?
              '平台返回的目录格式已变化，请稍后刷新' : '暂时无法读取直播列表，请检查网络';
          // Suppress automatic pagination during an error. Keep the last
          // committed continuation available across tab or source changes.
          if (page==0) more=false;
        });
    } finally {
      if (mounted && epoch == token) {
        setState(() => busy=false);
        _checkLanguage();
        if (_pendingPlaylist) {
          _pendingPlaylist=false;
          _reloadStations();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = _scope;
    final category=widget.area!=null;
    final note=_directoryExplanation(context,source,category:category);
    final explanation=_directoryExplanation(context,source,category:category,full:true);
    final prefs = RoomOrdering.read(widget.s.library);
    _lastOrder=prefs.order(scope);
    final needle = _filter.trim().toLowerCase();
    final shown = _results(prefs);
    final canSearch=rooms.isEmpty && !busy && !more && error==null &&
        widget.s.catalog.all.any((site)=>site.id==source && site.capabilities.contains(Capability.search));
    final directoryError=source=='tiktok' && rooms.isEmpty && !busy && error!=null;
    final marked=rooms.where((r)=>r.listingNotice!=null).length;
    final hidden=_includeMarked ? 0 : marked;
    Future<void> organize() async {
      final changed=await _organize(context,widget.s,rooms:List.of(shown));
      if (mounted && changed) setState(_reorder);
    }
    final actions=Row(mainAxisSize:MainAxisSize.min,children:[
              if (source == 'iptv')
                IconButton(
                  tooltip:'管理频道',icon:const Icon(Icons.playlist_add),
                  onPressed:() async {
                    await widget.s.manageTv(context);
                    if (mounted && source=='iptv') {
                      if (_playlistUpdates==null) {await load();} else {_reloadStations();}
                    }
                  },
                ),
              IconButton(tooltip:'刷新', icon:const Icon(AstraIcons.refresh),onPressed:busy ? null : () => load()),
            ]);
    final content = Column(
      children: [
        if (widget.area == null)
          AstraHomeHeader(child:widget.channelHeader?.call(actions)??_SiteStrip(
            _availableSites(_SiteOrder(widget.s)), source, switchSource,
            tv:widget.s.televisionLayout,after:actions,
          )),
        _mobileNotice(widget.s.library),
        if (source == 'iptv' && widget.s.guide.playlists.length > 1)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final e in widget.s.guide.playlists.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 4,
                    ),
                    child: ChoiceChip(
                      label: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          e.value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      selected:e.key==widget.s.guide.popularKey,
                      onSelected: (_) {
                        if (widget.s.guide.popularKey==e.key) return;
                        widget.s.guide.selectPopular(e.key);
                        if (_playlistUpdates==null) unawaited(load());
                      },
                    ),
                  ),
              ],
            ),
          ),
        if (error!=null && needsAccount)
          Flexible(flex:rooms.isEmpty?3:1,child:SingleChildScrollView(child:_accountPrompt()))
        else if (error != null && !directoryError)
          ListTile(
            title: AstraText(error!),
            trailing: TextButton(
              onPressed: busy ? null : () => load(append:_retryAppend,retry:true),
              child: const AstraText('重试'),
            ),
          ),
        if (busy && rooms.isNotEmpty)
          const LinearProgressIndicator(minHeight:2),
        if (_pageWithoutCards && rooms.isNotEmpty && more && !busy && error==null)
          const Padding(padding:EdgeInsets.symmetric(horizontal:12,vertical:4),
              child:AstraText('本页没有新匹配项，可继续加载')),
        if (rooms.isNotEmpty)
          Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:LayoutBuilder(
            builder:(ctx,bounds)=>Row(children:[
            Expanded(child:Align(alignment:AlignmentDirectional.centerStart,
              child:TextButton(
                style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:3)),
                onPressed:()=>_roomBreakdown(context,widget.s,scope=='category'?'分区统计':'热门统计',shown,
                    all:needle.isEmpty?null:rooms.where((r)=>_includeMarked || r.listingNotice==null),
                    page:_statsPage.current(shown),unit:source=='iptv'?'个':'间',
                    hint:[?explanation,'只统计本次已加载且可见的内容。'].join('\n\n')),
                child:Row(mainAxisSize:MainAxisSize.min,children:[
                  const Icon(Icons.bar_chart_rounded,size:18),const SizedBox(width:4),
                  Flexible(child:Column(mainAxisSize:MainAxisSize.min,
                      crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(needle.isNotEmpty?'匹配 '+shown.length.toString()+' / '+(rooms.length-hidden).toString():
                        '已加载 '+shown.length.toString()+(source=='iptv'?' 个频道':' 个直播间'),
                      maxLines:1,overflow:TextOverflow.ellipsis),
                    if (note!=null && MediaQuery.sizeOf(ctx).height>=420 &&
                        MediaQuery.textScalerOf(ctx).scale(14)<=20 && bounds.maxWidth>=330)
                      Text(note,key:ValueKey('directory-coverage-'+source),maxLines:1,
                        overflow:TextOverflow.ellipsis,semanticsLabel:explanation,
                        style:Theme.of(ctx).textTheme.bodySmall?.copyWith(
                            color:Theme.of(ctx).colorScheme.onSurfaceVariant)),
                  ])),
                ])))),
            if (hidden>0 || _temporary) IconButton(
                tooltip:_temporary?'重新隐藏受限房间':'本次显示 '+hidden.toString()+' 个受限房间',
                onPressed:_toggleMarked,icon:Icon(_temporary?Icons.visibility:Icons.visibility_off_outlined)),
            if (needle.isNotEmpty) IconButton(tooltip:'清除筛选 · '+_filter,
              onPressed:()=>setState((){_filter='';_reorder();}),icon:const Icon(Icons.filter_alt_off_outlined)),
            if(source!='iptv' && shown.length>1)
              _pagePlayback(context,widget.s,widget.open,()=>_statsPage.current(shown)??shown),
            IconButton(tooltip:'排序与标签 · '+prefs.order(scope).title,icon:const Icon(Icons.sort),
              onPressed:() async {
                if (await _roomOrder(context,widget.s,scope,shown.map((r)=>r.id.key).toSet(),snapshot:shown,
                    filter:_filter,setFilter:(v,field){_filter=v;_field=field;}) && mounted) {
                  setState(_reorder);
                }
              }),
            if (bounds.maxWidth < 398 || MediaQuery.textScalerOf(ctx).scale(14)>20)
              IconButton(tooltip:'批量关注',icon:const Icon(Icons.playlist_add),
                onPressed:shown.isEmpty?null:organize)
            else
              TextButton.icon(icon:const Icon(Icons.playlist_add,size:18),label:const AstraText('批量关注'),
                onPressed:shown.isEmpty?null:organize),
          ]))),
        Expanded(
          child: rooms.isNotEmpty && shown.isEmpty ?
              Center(child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
                Text(hidden==rooms.length?'已隐藏 '+hidden.toString()+' 个受限房间':'已加载的结果中没有匹配项'),
                Wrap(children:[
                  if (hidden>0) TextButton(onPressed:_toggleMarked,child:const Text('本次显示')),
                  if (needle.isNotEmpty) TextButton(onPressed:()=>setState((){_filter='';_reorder();}),child:const AstraText('清除筛选')),
                  if (more && error==null) FilledButton.tonal(onPressed:busy?null:()=>load(append:true),
                    child:Text(busy?'加载中':'继续加载')),
                ]),
              ])))
              : rooms.isNotEmpty
              ? PageStorage(bucket:_statsPage.bucket,child:_DirectoryPages(
                  shown,
                  (room,{origin}) async {
                    await widget.open(room,origin:origin??shown);
                    if (mounted) setState(() {});
                  },
                  key:ValueKey((source,widget.area?.key,prefs.order(scope),_filter,_field,_revision)),
                  order:prefs.order(scope),area:scope,statsPage:_statsPage,
                  services: widget.s,
                  busy:busy,retryAppend:_retryAppend,
                  next:more && error==null ? () => load(append:true) : null,
                  refresh:load,
                ))
              : directoryError
              ? _TikDirectoryRecovery(widget.s,error!,()=>load(retry:true),category:widget.area?.route??'')
              : busy && source=='tiktok'
              ? _TikDirectoryPending(widget.s,widget.s.televisionLayout
                  ?_DirectorySkeleton(widget.s):const Center(child:AstraActivity()),category:widget.area?.route??'')
              : busy && widget.s.televisionLayout
              ? _DirectorySkeleton(widget.s)
              : Center(
                  child: busy
                      ? const AstraActivity()
                      : more && error==null
                      ? SingleChildScrollView(padding:const EdgeInsets.all(12),child:Column(
                          mainAxisSize:MainAxisSize.min,children:[
                            const AstraText('本页没有新匹配项，可继续加载',textAlign:TextAlign.center),
                            const SizedBox(height:8),
                            FilledButton(autofocus:widget.s.televisionLayout,
                                onPressed:()=>load(append:true),child:const AstraText('继续加载')),
                          ]))
                      : source!='iptv' && error==null
                      ? SingleChildScrollView(padding:const EdgeInsets.all(18),
                          child:Column(mainAxisSize:MainAxisSize.min,children:[
                            AstraText(source=='looklive'
                                ?'未取得直播列表，请尝试通过直播间链接进入'
                                :'没有符合条件的直播间',textAlign:TextAlign.center),
                            if (explanation!=null) ...[
                              const SizedBox(height:8),
                              Text(explanation,textAlign:TextAlign.center,
                                  style:Theme.of(context).textTheme.bodySmall),
                            ],
                            const SizedBox(height:8),
                            Wrap(alignment:WrapAlignment.center,spacing:8,runSpacing:4,children:[
                              TextButton.icon(autofocus:widget.s.televisionLayout,
                                  onPressed:()=>load(),icon:const Icon(AstraIcons.refresh),
                                  label:const AstraText('刷新')),
                              if (canSearch) FilledButton.tonalIcon(
                                key:ValueKey('directory-search-'+source),
                                onPressed:()=>Navigator.of(context).pushNamed<void>('/search',
                                    arguments:_DirectorySearch(source)),
                                icon:const Icon(AstraIcons.search),
                                label:AstraText(source=='looklive'?'房间号或直播间链接':'搜索',
                                    maxLines:2,overflow:TextOverflow.ellipsis)),
                            ]),
                          ]))
                      : Text(
                          error != null
                              ? ''
                              : source == 'iptv'
                              ? '暂无频道，请先添加播放列表'
                              : '没有符合条件的直播间',
                        ),
                ),
        ),
      ],
    );
    return content;
  }
}

class _RoomFocus extends StatelessWidget {
  const _RoomFocus({required this.child,required this.tv,required this.first,this.details,super.key});
  final VoidCallback? details;
  final bool tv,first;
  final Widget child;
  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent:(_,event){
      if (tv && details!=null && (event.logicalKey==LogicalKeyboardKey.contextMenu ||
          event.logicalKey==LogicalKeyboardKey.keyM)) {
        if (event is KeyDownEvent && !event.synthesized && ModalRoute.isCurrentOf(context)==true) details!();
        return KeyEventResult.handled;
      }
      if (!tv || !first || event is KeyUpEvent || event.logicalKey!=LogicalKeyboardKey.arrowLeft ||
          Navigator.canPop(context)) return KeyEventResult.ignored;
      final shell=context.findAncestorStateOfType<_ClientState>();
      if (shell==null) return KeyEventResult.ignored;
      if (event is KeyDownEvent) shell._toMenu();
      return KeyEventResult.handled;
    },
    child: Builder(
      builder: (ctx) {
        final focused = Focus.of(ctx).hasFocus;
        final color = Theme.of(context).brightness == Brightness.dark
            ? Colors.white
            : const Color(0xff1853b8);
        return AstraFocusScale(focused,child:DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: focused ? color : Colors.transparent,
              width: 3,
            ),
          ),
          child:tv?AstraRoomFocus(focused,child:child):child,
        ));
      },
    ),
  );
}

class _VisibleCover extends StatefulWidget {
  const _VisibleCover(this.pool,this.address,this.pixels,{this.fallback,this.fit=BoxFit.cover,
      this.alignment=Alignment.center,this.refreshable=false,this.allowRetry=false});
  final Alignment alignment;
  final bool refreshable,allowRetry;
  final Widget? fallback;
  final BoxFit fit;
  final Covers pool;
  final Uri? address;
  final int pixels;
  @override
  State<_VisibleCover> createState() => _VisibleCoverState();
}

class _VisibleCoverState extends State<_VisibleCover> {
  CoverRequest? _request;
  StreamSubscription<void>? _updates;
  int _coverRevision=-1;
  bool failed=false,requesting=false;
  Uint8List? _bytes;
  void _subscribe() {
    unawaited(_updates?.cancel());
    _updates=null;
    final pool=widget.pool;
    if (_enabled!=true || widget.address==null || pool is! RefreshableCovers) return;
    _updates=pool.refreshes.listen((_){
      if (!mounted || _enabled!=true || ModalRoute.isCurrentOf(context)==false) return;
      if (_coverRevision==pool.refreshRevision && (!widget.refreshable || requesting)) return;
      final view=context.findRenderObject();
      if (view is! RenderBox || !view.attached || !view.hasSize || view.size.isEmpty) return;
      final bounds=view.localToGlobal(Offset.zero)&view.size;
      if (!bounds.isFinite || !bounds.overlaps(Offset.zero&MediaQuery.sizeOf(context))) return;
      _load(renew:true);
    });
  }
  bool? _enabled;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled=TickerMode.valuesOf(context).enabled && ModalRoute.isCurrentOf(context)!=false;
    if(_enabled==enabled) return;
    _enabled=enabled;
    _subscribe();
    if(!enabled) {
      _request?.release();
      _request=null;
      requesting=false;
    } else {
      final pool=widget.pool;
      final stale=pool is RefreshableCovers && _coverRevision>=0 && _coverRevision!=pool.refreshRevision;
      if(_bytes==null || stale) _load(renew:stale);
    }
  }

  void _load({bool renew=false}) {
    _request?.release();
    _request = null;
    if (!renew) _bytes = null;
    failed=false;requesting=false;
    final uri = widget.address;
    if (uri == null || _enabled!=true) return;
    final source=widget.pool;
    if (source is RefreshableCovers) _coverRevision=source.refreshRevision;
    final job=renew && source is ManagedCovers ? source.renew(uri) : source.watch(uri);
    _request=job;
    requesting=true;
    void complete(Uint8List? data) {
      if (!mounted || !identical(_request?.image,job.image)) return;
      _request=null;
      job.release();
      if (source is RefreshableCovers && source.refreshRevision!=_coverRevision) {
        requesting=false;
        if(_enabled==true && ModalRoute.isCurrentOf(context)!=false) _load(renew:true);
        return;
      }
      setState(() {
        requesting=false;
        failed=data==null || data.isEmpty;
        if (data!=null && data.isNotEmpty) _bytes=data;
      });
    }
    unawaited(job.image.then<void>(complete,onError:(Object _,StackTrace __)=>complete(null)));
  }

  void _retryCover() {
    if (_enabled!=true || requesting || widget.address==null) return;
    setState(() { _bytes=null;_load(renew:true); });
  }

  @override
  void didUpdateWidget(_VisibleCover old) {
    super.didUpdateWidget(old);
    final change=old.address!=widget.address || old.pool!=widget.pool;
    if (change || old.refreshable!=widget.refreshable) _subscribe();
    if (change) {
      _coverRevision=-1;
      _load();
    }
  }

  @override
  void dispose() {
    unawaited(_updates?.cancel());
    _request?.release();
    _request = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget empty({bool decoding=false}) => widget.fallback??ColoredBox(
      color:Theme.of(context).colorScheme.surfaceContainerHighest,
      child:Center(child:widget.allowRetry && (failed || decoding) && !requesting?
        IconButton(tooltip:'重新加载封面',onPressed:_retryCover,icon:const Icon(AstraIcons.refresh,size:23)):
        const Icon(Icons.live_tv,size:30)),
    );
    final bytes = _bytes;
    if (bytes == null) return empty();
    return Image.memory(bytes,cacheWidth:widget.pixels,fit:widget.fit,alignment:widget.alignment,
        excludeFromSemantics:true,filterQuality:FilterQuality.low,
        errorBuilder:(_,_,_) => empty(decoding:true));
  }
}

Widget _portraitImage(Covers pool,Uri? image,double size)=>ClipOval(
  child:SizedBox.square(
    dimension:size,
    child:_VisibleCover(pool,image,96,
      fallback:const Center(child:Icon(Icons.person_outline,size:16))),
  ),
);

/// Paging locally and fetching another provider batch are different actions.
/// The provider cursor is advanced by _BrowserState only. A window resize
/// never resets the selected source, the current search or its cursor.
// A page can change without rebuilding the toolbar. Consult the same
// division used for the grid, and only for the current data snapshot.
class _DirectoryPageRange {
  final bucket=PageStorageBucket();
  int anchor=0;
  List<Room>? rooms;
  RoomDivision? division;
  int index=0;
  List<Room>? current(List<Room> snapshot) {
    final active=division;
    return active!=null && identical(snapshot,rooms) && active.pages(snapshot.length)>1?
        active.slice(snapshot,index):null;
  }
}

class _DirectoryPages extends StatefulWidget {
  const _DirectoryPages(this.rooms,this.open,{super.key,required this.services,
      required this.busy,this.next,this.refresh,this.order,this.area,this.statsPage,
      this.searchResults=false,this.retryAppend=false});
  final Future<void> Function()? refresh;
  final bool retryAppend;
  final bool searchResults;
  final _DirectoryPageRange? statsPage;
  final String? area;
  final List<Room> rooms;
  final RoomOrder? order;
  final _RoomOpen open;
  final Services services;
  final bool busy;
  final VoidCallback? next;
  @override
  State<_DirectoryPages> createState()=>_DirectoryPagesState();
}

class _DirectoryPagesState extends State<_DirectoryPages> {
  int _localAnchor=0;
  int _searchSize=0;
  int get _anchor=>widget.statsPage?.anchor??_localAnchor;
  set _anchor(int value) {
    _localAnchor=value;
    widget.statsPage?.anchor=value;
  }
  int? _requested;
  int? _fillTarget;
  bool _foreground=false;
  Library get store=>widget.services.library;


  void _fill(int end) {
    final count=widget.rooms.length;
    _fillTarget=end;
    if(!_foreground || end<=count || widget.busy || widget.next==null || _requested==count) return;
    _requested=count;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _requested!=count) return;
      if (!_foreground || ModalRoute.isCurrentOf(context)==false || !TickerMode.valuesOf(context).enabled ||
          widget.busy || widget.next==null || widget.rooms.length!=count || (_fillTarget??0)<=count) {
        _requested=null;
        return;
      }
      widget.next?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final desktop = widget.services.desktop != null && !widget.services.televisionLayout;
    _foreground=TickerMode.valuesOf(context).enabled && ModalRoute.isCurrentOf(context)!=false;
    _fillTarget=null;
    final byDefault=_desktopPages(context,widget.services);
    final area = widget.area;
    final policy = area == null ? _PagePolicy('auto',0,_searchSize) : _PagePolicy.read(store,area);
    if (store.preference('roomPagingEnabled')==false || !policy.enabled(byDefault)) {
      widget.statsPage?.rooms=null;
      final grid=_RoomList(widget.rooms,widget.open,order:widget.order,searchResults:widget.searchResults,
          scrollKey:widget.statsPage==null?null:const PageStorageKey('directory-grid'),
          services:widget.services,busy:widget.busy,next:widget.next);
      final refresh=widget.refresh;
      if (refresh==null || desktop || widget.services.televisionLayout) return grid;
      return RefreshIndicator(onRefresh:refresh,child:grid);
    }
    return LayoutBuilder(builder:(ctx,c) {
      _fillTarget=null;
      final spec = _directoryGrid(ctx,widget.services,c.maxWidth);
      final division = policy.division(store,defaultOn:byDefault,
          automatic:spec.capacity(c.maxHeight-48));
      final loaded = widget.rooms.length;
      final pages = division.pages(loaded);
      final page = division.pageOf(loaded,_anchor);
      widget.statsPage?..rooms=widget.rooms..index=page..division=division;
      final balanced = division.count > 0;
      final waiting = _anchor >= loaded && widget.next != null;
      if (widget.next==null && !widget.retryAppend && _anchor>=loaded) {
        _anchor=division.start(loaded,page);
      }
      if (!balanced) {
        _fill((page+1)*division.size+(waiting?1:0));
      } else if (waiting) {
        // Fixed page count reflects the current snapshot only. Fetch a
        // further platform page exclusively after the user advances.
        _fill(loaded+1);
      }
      final preferred = policy.size > 0 ? policy.size :
          preferenceRules['page_default_size']!.normalize(store.preference('page_default_size')) as int;
      return Column(children:[
        RoomPager(page:page,pages:pages,more:widget.next!=null,busy:widget.busy,
          pickPage:_remotePage(widget.services),
          label: balanced ? '已加载 $loaded' : '',
          size:preferred,choices:_pageOptions(store,ctx),jump:store.preference('page_show_goto_button')!=false,
          onMove:(n) {
            if(n<0 || n>pages || n==pages && widget.next==null) return;
            setState((){
              if (n==pages) _requested=null;
              // A partial last page may grow on the next provider read.
              // Preserve the requested boundary until there is a card there
              // or the provider confirms the end. Balanced pages grow by count.
              _anchor=!balanced && n==pages?n*division.size:division.start(loaded,n);
            });
          },
          onSize:balanced || store.preference('page_show_size_selector')==false?null:(n) {
            if (!mounted || ModalRoute.isCurrentOf(context)!=true) return;
            // The selector belongs to this list. Only the settings screen
            // may change the inherited default for unrelated directories.
            if (area==null) {
              _searchSize=n;
            } else {
              store.setPreference(area+'PageSize',n);
            }
            setState((){
              _requested=null;
              _anchor=division.start(loaded,page);
            });
          }),
        Expanded(child:_RoomList(division.slice(widget.rooms,page),
          widget.open,key:ValueKey((page,division.size,division.count)),
          scrollKey:widget.statsPage==null?null:PageStorageKey((page,division.size,division.count)),
          services:widget.services,order:widget.order,searchResults:widget.searchResults)),
      ]);
    });
  }
}

/// No placeholder participates in focus traversal or accepts a press.
class _DirectorySkeleton extends StatelessWidget {
  const _DirectorySkeleton(this.s);
  final Services s;
  @override Widget build(BuildContext context)=>Semantics(label:ClientWords.of(context,'正在加载直播间'),liveRegion:true,
    child:ExcludeFocus(child:IgnorePointer(child:ExcludeSemantics(child:LayoutBuilder(
      builder:(ctx,box){
        final spec=_directoryGrid(ctx,s,box.maxWidth);
        final c=Theme.of(ctx).colorScheme;
        return GridView.builder(padding:spec.padding,primary:false,physics:const NeverScrollableScrollPhysics(),
          gridDelegate:spec.layout,itemCount:spec.capacity(box.maxHeight),itemBuilder:(_,i)=>DecoratedBox(
            decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),color:c.surfaceContainerHighest)));
      })))));
}
