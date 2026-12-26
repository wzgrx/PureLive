part of '../astra_presentation.dart';

// Only a platform identifier is carried from an empty directory. Opening
// the page neither reads the clipboard nor starts a search.
final class _DirectorySearch {
  const _DirectorySearch(this.site);
  final String site;
}

class _LiveFinder extends StatefulWidget {
  const _LiveFinder(this.s,this.open,{super.key,this.initialKeyword='',this.initialSite=''});
  final String initialKeyword,initialSite;
  final Services s;
  final _RoomOpen open;
  @override
  State<_LiveFinder> createState()=>_LiveFinderState();
}

class _LiveFinderState extends State<_LiveFinder> with _MobilePath<_LiveFinder> {
  final query=TextEditingController();
  final remoteInput=FocusNode(debugLabel:'搜索直播');
  Object? _pageScope;
  var _pageRange=_DirectoryPageRange();
  Services get s=>widget.s;
  Library get store=>s.library;
  bool get tv=>s.televisionLayout;
  late final SearchMemory memory=SearchMemory(store);
  late final LiveLookup run=LiveLookup(_changed,ensureChannels:s.guide.ensureChannels,
      profileRevision:s.catalog.profileRevision);
  late List<String> history=memory.history;
  late Set<String> excluded=memory.excluded;
  late final List<Source> sites=_sites();
  String source='',draft='',filter='';
  KeywordScope field=KeywordScope.all;
  LookupOrder order=LookupOrder.smart;
  bool hosts=false,offline=true,restricted=false,locating=false;
  int version=0;
  String? warning;
  Room? link;
  List<RoomId> pinned=const [];
  bool get current=>mounted && ModalRoute.of(context)?.isCurrent==true;
  List<Source> _sites() {
    final order=_SiteOrder(s);
    return [
      for(final entry in [...order.visible,...s.catalog.all.where((site)=>!order.sites.containsKey(site.id))])
        if(entry.capabilities.contains(Capability.search)) entry,
    ];
  }

  late final names={for(final site in s.catalog.all) site.id:site.title};
  List<Source> get eligible=>[for(final site in sites) if(!hosts || site is HostSearch) site];
  List<Source> get chosen {
    final candidates=eligible;
    if(source.isNotEmpty) return candidates.where((site)=>site.id==source).toList();
    return _savedPlatforms(candidates);
  }

  List<Source> _savedPlatforms(List<Source> candidates) =>
      candidates.where((site)=>!excluded.contains(site.id)).toList();

  // A scope can be empty after switching to host search or importing
  // settings from a device that supports a different set of sources.
  bool _sameScope(Set<String> a,Set<String> b) =>
      a.length==b.length && a.containsAll(b);

  void _refreshMemory() {
    if (!mounted) return;
    if (run.word.isNotEmpty && !run.checkScope()) return;
    try {
      final recent=memory.history,scope=memory.excluded;
      if (listEquals(history,recent) && _sameScope(scope,excluded)) return;
      setState(() {
        history=recent;
        excluded=scope;
      });
    } catch (_) {
      // Submission always reads the scope again before any network work.
    }
  }

  String get _savedScopeLabel {
    final candidates=eligible;
    final count=_savedPlatforms(candidates).length;
    return count==candidates.length?ClientWords.of(context,'全部平台'):
        ClientWords.of(context,'共 {count} 个平台',args:{'count':count});
  }

  @override
  void initState() {
    super.initState();
    _observeAccounts(s.catalog,(site) {
      if (!run.invalidateSite(site)) return;
      setState(() => _forgetResults({site}));
    },onResume:_refreshMemory);
    query.addListener(_editing);
    if (widget.initialSite.isNotEmpty && sites.any((site)=>site.id==widget.initialSite)) {
      source=widget.initialSite;
    }
    final initial=widget.initialKeyword.trim();
    if (initial.isEmpty) return;
    _fill(initial);
    final ticket=version;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!current || version!=ticket || draft!=initial || _searching) return;
      // An initial keyword behaves like a normal search. Leave links,
      // shared codes and media in the field for explicit confirmation.
      if (initial.length>200 || link!=null || SharedText.explicit(initial) ||
          _roomInputs(s,initial,resources:true).isNotEmpty ||
          s.extractLinks(initial).isNotEmpty || RoomShare.parse(initial).isNotEmpty) return;
      unawaited(submit());
    });
  }

  void _forgetResults(Set<String> removed) {
    version++;
    pinned=pinned.where((id)=>!removed.contains(id.source)).toList(growable:false);
    if (removed.contains(_expandedHost?.source)) _expandedHost=null;
  }

  @override
  void didChangeDependencies() {
    final returning=!_visibleRoute;
    super.didChangeDependencies();
    if (returning && _visibleRoute) _refreshMemory();
    Localizations.maybeLocaleOf(context);
    final removed=run.invalidateLanguages();
    if (removed.isNotEmpty) _forgetResults(removed);
  }

  @override
  void dispose() {
    version++;
    run.reset();
    query.removeListener(_editing);
    query.dispose();
    remoteInput.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (!run.scopeExpired) return;
      version++;
      pinned=const [];
      _expandedHost=null;
      warning=ClientWords.of(context,'搜索范围已变化，请重新搜索。');
      try {
        excluded=memory.excluded;
        history=memory.history;
      } catch (_) { /* Retry reads the scope again. */ }
    });
  }

  void _editing() {
    final value=query.text.trim();
    if(value==draft || !mounted) return;
    draft=value;
    version++;
    run.reset();
    locating=false;
    pinned=const [];
    warning=null;
    _clearPath();
    restricted=false;
    filter='';
    link=null;
    if(value.isNotEmpty && value.length<=16384) {
      try { link=s.catalog.identify(value); } on FormatException { /* Wait for submission. */ }
    }
    _changed();
  }

  void _fill(String value) {
    query.value=TextEditingValue(text:value,selection:TextSelection.collapsed(offset:value.length));
  }

  Future<void> _scan() async {
    final scan=s.scanRoom;
    if(scan==null) return;
    final ticket=version;
    remoteInput.unfocus();
    try {
      final raw=await scan(context);
      if(!current || version!=ticket || raw==null) return;
      final options=_roomInputs(s,raw,resources:true);
      if(options.isEmpty) { notice(context,'没有识别出直播间或分享码');return; }
      final value=options.length>1?await _selectInput(context,s,options):options.single;
      if(value==null || !current || ticket!=version) return;
      if(RoomShare.decode(value)==null) {
        final room=s.catalog.identify(value);
        final resource=_resourceKind(value,room);
      final name=resource!=null?_resourceTitle(context,resource):
          room!=null?_profileLabel(s,room):ClientWords.of(context,'直播短链接');
        final n=await _systemChoice(context,tv,'打开扫码结果？',['取消','打开'],info:name);
        if(n!=1 || !current || ticket!=version) return;
      }
      _fill(value);
      await submit();
    } catch (_) {
      if(current) notice(context,'扫码未完成，请尝试粘贴链接或分享码');
    }
  }

  Future<void> _paste({bool phone=false}) async {
    final before=version;
    try {
      final text=phone?await s.receiveText(context):(await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if(!current || before!=version || text==null || text.trim().isEmpty) return;
      _fill(text);
      if(phone) { remoteInput.requestFocus(); } else { await submit(); }
    } catch (_) {
      if(current) notice(context,'读取失败，请在输入框中粘贴');
    }
  }

  Future<void> _open(Room room,{Iterable<Room>? origin}) async {
    if(!current) return;
    remoteInput.unfocus();
    await widget.open(room,origin:origin);
    _changed();
  }

  bool get _searching=>locating || run.busy;

  // Discard the current reader, including its private paging cursors.
  // Any response that was already in flight belongs to the old revision.
  void _cancelSearch() {
    if (!_searching) return;
    version++;
    run.reset();
    setState(() {
      locating=false;
      warning=null;
      pinned=const [];
      _clearPath();
      _expandedHost=null;
    });
    remoteInput.requestFocus();
  }

  Future<void> submit() async {
    if (locating) return;
    final submitted=query.text.trim();
    var input=submitted;
    if(input.isEmpty) return;
    if(input.length>16384) { notice(context,'输入内容太长，请只粘贴直播链接');return; }
    final ticket=++version;
    run.reset();
    // TV uses a focusable action, not a text editor. Leave its traversal
    // position intact so cancelling a link picker can return to it.
    if (!tv) remoteInput.unfocus();
    setState(() { locating=true; warning=null; pinned=const []; restricted=false; });
    try {
      final choices=_roomInputs(s,input,resources:true);
      String? keyword;
      if(choices.isNotEmpty || link!=null || SharedText.searchAddress(input) || s.extractLinks(input).isNotEmpty) {
        bool active()=>current && ticket==version && query.text.trim()==submitted;
        final room=await _resolveRoomInput(context,s,choices,active,resources:true,
            search:(selected)=>keyword=selected);
        if (!active()) return;
        if (room!=null) {
          setState(()=>link=room);
          await _open(room);
          return;
        }
        if (keyword==null) return;
        input=keyword!;
      }
      if(RoomShare.parse(input).isNotEmpty) {
        setState(()=>warning='当前客户端未启用该分享码对应的平台');
        return;
      }
      if(input.length>200) { setState(()=>warning='关键词最多 200 字'); return; }
      final path=await _checkPath(s.catalog);
      if(!current || ticket!=version) return;
      // Use one snapshot for the network check, visible scope and dispatch.
      // Explicit single-site searches are independent of multi-site settings.
      final scope=source.isEmpty?memory.excluded:null;
      if (scope!=null) excluded=scope;
      final targets=chosen;
      if(targets.isEmpty) {
        setState(()=>warning=ClientWords.of(context,'当前范围没有可搜索的平台'));
        return;
      }
      if(path==DataPath.offline && !targets.any((site)=>site.id=='iptv')) {
        setState(()=>warning='当前离线，请恢复连接后重试');
        return;
      }
      if (keyword==null) {
        try { memory.remember(input); history=memory.history; }
        catch (_) { notice(context,'未保存本次搜索记录'); }
      }
      setState(()=>locating=false);
      _expandedHost=null;
      await run.start(input,targets,streamers:hosts,localOnly:path==DataPath.offline,
          scopeCurrent:scope==null?null:()=>_sameScope(scope,memory.excluded));
    } on Failure catch (failure) {
      if(current && ticket==version) setState(()=>warning=ClientWords.of(context,failure.description));
    } catch (_) {
      if(current && ticket==version) setState(()=>warning='搜索或链接解析失败，请稍后重试');
    } finally {
      if(mounted && ticket==version && locating) setState(()=>locating=false);
    }
  }

  void _choose({String? site,bool? anchors}) {
    final repeat=run.word.isNotEmpty || locating;
    version++;
    run.reset();
    setState(() {
      if(anchors!=null) hosts=anchors;
      _clearPath();
      if(site!=null) source=site;
      if(!eligible.any((item)=>item.id==source)) source='';
      pinned=const [];
      warning=null;
      locating=false;
    });
    if(repeat && link==null && draft.isNotEmpty) unawaited(submit());
  }

  void _forget([String? text,List<String>? shown]) {
    try {
      final saved=memory.forget(text,shown);
      setState(()=>history=memory.history);
      if(!saved) notice(context,ClientWords.of(context,'记录已变化，请重新确认'));
    } catch (_) { notice(context,'清理搜索历史失败'); }
  }

  List<Room> _visible() {
    final sorted=run.sorted(order,offline:offline);
    final prefs=RoomOrdering.read(store);
    final standard=prefs.order('search');
    final visible=restricted || store.preference('showUnplayableInDiscover')==true;
    final needle=filter.toLowerCase();
    final extra=needle.isNotEmpty && field==KeywordScope.all;
    final tags=extra?RoomOrdering.labels(store):const <String,List<String>>{};
    final result=sorted.where((room)=>(visible || room.listingNotice==null) &&
        (needle.isEmpty || field.text(room,extra:[names[room.id.source]??'',...?tags[room.id.key]])
            .contains(needle))).toList();
    final rows=order==LookupOrder.smart && standard!=RoomOrder.legacy?
        prefs.sorted(store,'search',result):result;
    if(pinned.isEmpty) return rows;
    final remaining={for(final room in rows)room.id:room};
    return [for(final id in pinned) if(remaining.remove(id) case final room?) room,...remaining.values];
  }

  Future<void> _next({bool retry=false,String? only}) async {
    if(run.busy || !current) return;
    final ticket=version;
    final before=_visible().map((room)=>room.id).toList(growable:false);
    pinned=before;
    await run.next(retry:retry,only:only);
    if (!mounted || ticket!=version || retry || !current || before.isEmpty || !run.hasMore) return;
    final previous=before.toSet();
    if (!_visible().any((room)=>!previous.contains(room.id))) {
      notice(context,ClientWords.of(context,'本页没有新匹配项，可继续加载'));
    }
  }

  String _rankLabel(BuildContext context,LookupOrder option)=>ClientWords.of(context,switch(option) {
    LookupOrder.name=>'主播名升序',
    LookupOrder.reverseName=>'主播名降序',
    _=>option.label,
  });

  Future<void> _options() async {
    var include=offline,ranking=order;
    var text=filter;
    var scope=field;
    final ok=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
      final color=tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      return Material(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:SingleChildScrollView(padding:const EdgeInsets.all(14),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            AstraText('筛选与排序',style:TextStyle(color:color,fontSize:20,fontWeight:FontWeight.bold)),
            _systemLine(tv,'结果排序',() async {
              final n=await _systemChoice(ctx,tv,ClientWords.of(ctx,'结果排序'),[
                for(final option in LookupOrder.values) _rankLabel(ctx,option),
              ],selected:ranking.index);
              if(ctx.mounted && n!=null) draw(()=>ranking=LookupOrder.values[n]);
            },value:_rankLabel(ctx,ranking),first:true),
            _systemLine(tv,'包含未开播',()=>draw(()=>include=!include),toggle:include),
            _systemLine(tv,'筛选已加载结果',() async {
              final pick=await _systemChoice(ctx,tv,ClientWords.of(ctx,'匹配范围'),[
                for(final choice in KeywordScope.values) ClientWords.of(ctx,choice.label),
              ],selected:scope.index);
              if(!ctx.mounted || pick==null) return;
              final value=await _TvEditor.of(s).askFor(ctx,s,ClientWords.of(ctx,'筛选已加载结果'),
                  ClientWords.of(ctx,'输入文字，留空取消筛选'),initial:text);
              if(ctx.mounted && value!=null) draw(() { text=value; scope=KeywordScope.values[pick]; });
            },value:text.isEmpty?ClientWords.of(ctx,'未筛选'):ClientWords.of(ctx,scope.label)+' · '+text),
            OverflowBar(spacing:8,children:[
              TextButton(onPressed:()=>Navigator.pop(ctx),child:AstraText('取消',style:TextStyle(color:color))),
              FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('应用')),
            ]),
          ])));
    }),label:'关闭搜索选项');
    if(mounted && ok==true) setState(() {
      offline=include; order=ranking; field=scope; filter=text.trim(); pinned=const [];
    });
  }

  Future<void> _scope() async {
    _refreshMemory();
    final before=excluded;
    final active=eligible;
    final enabled=_savedPlatforms(active).map((site)=>site.id).toSet();
    final savedCount=enabled.length;
    final choice=await _roomSheet<String>(context,StatefulBuilder(builder:(ctx,draw) {
      final color=tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      final header=<Widget>[
        AstraText('搜索范围',style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:21)),
        _systemLine(tv,savedCount==active.length?ClientWords.of(ctx,'全部平台'):
            ClientWords.of(ctx,'共 {count} 个平台',args:{'count':savedCount}),()=>Navigator.pop(ctx,'*'),
            first:true,value:ClientWords.of(ctx,'使用已保存的多站范围')),
        Text(ClientWords.of(ctx,'点击名称只搜该站，勾选多个平台后应用范围。'),style:TextStyle(color:color)),
        Wrap(spacing:6,children:[
          TextButton(onPressed:()=>draw(()=>enabled.addAll(active.map((site)=>site.id))),
            child:AstraText('全选',style:TextStyle(color:color))),
          TextButton(onPressed:()=>draw(() {
            for(final site in active) { if(!enabled.add(site.id)) enabled.remove(site.id); }
          }),child:AstraText('反选',style:TextStyle(color:color))),
        ]),
      ];
      return Material(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:Column(children:[
          Expanded(child:ListView.builder(padding:const EdgeInsets.fromLTRB(14,14,14,4),
            itemCount:header.length+active.length,itemBuilder:(ctx,i) {
              if(i<header.length) return header[i];
              final site=active[i-header.length];
              void toggle()=>draw(() { if(!enabled.add(site.id)) enabled.remove(site.id); });
              if(tv) return Row(children:[
                Expanded(child:_TvRow(site.title,()=>Navigator.pop(ctx,site.id),selected:source==site.id)),
                IconButton(tooltip:site.title,color:color,isSelected:enabled.contains(site.id),
                  onPressed:toggle,icon:Icon(enabled.contains(site.id)?Icons.check_box:Icons.check_box_outline_blank)),
              ]);
              return ListTile(leading:_SiteBadge(site),title:Text(site.title),selected:source==site.id,
                onTap:()=>Navigator.pop(ctx,site.id),trailing:Checkbox(semanticLabel:site.title,value:enabled.contains(site.id),
                  onChanged:(_)=>toggle()));
            })),
          Padding(padding:const EdgeInsets.all(10),child:OverflowBar(spacing:6,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:AstraText('取消',style:TextStyle(color:color))),
            FilledButton(onPressed:enabled.isEmpty?null:()=>Navigator.pop(ctx,'save'),
                child:Text(ClientWords.of(ctx,'应用范围 · {count} 站',args:{'count':enabled.length}))),
          ])),
        ]));
    }),width:460,label:ClientWords.of(context,'取消')+' · '+ClientWords.of(context,'搜索范围'));
    if(!mounted || choice==null) return;
    if(choice=='save') {
      final next={...before};
      for(final site in active) {
        if(enabled.contains(site.id)) { next.remove(site.id); } else { next.add(site.id); }
      }
      try {
        if(!memory.omit(next,expected:before)) {
          _refreshMemory();
          notice(context,ClientWords.of(context,'搜索范围已变化，请重新搜索。'));
          return;
        }
        excluded=next;
      } catch (_) { notice(context,'搜索范围未能保存'); return; }
    } else if(choice=='*') {
      excluded=memory.excluded;
    }
    _choose(site:choice=='save' || choice=='*'?'':choice);
  }

  Future<void> _problems() async {
    final ticket=version;
    final errors=run.failures;
    final list=errors.keys.toList();
    final n=await _systemChoice(context,tv,'未完成的平台',[
      for(final id in list) (names[id]??id)+' · '+ClientWords.of(context,errors[id]!.description),
      '重试全部失败平台',
    ],info:'选择一项单独重试。需要登录时，请在账号设置中完成登录。');
    if(current && version==ticket && n!=null) await _next(retry:true,only:n==list.length?null:list[n]);
  }

  Future<void> _historyClear() async {
    final shown=List.of(history);
    final ok=await _systemChoice(context,tv,ClientWords.of(context,'清空最近搜索？'),
        [ClientWords.of(context,'取消'),ClientWords.of(context,'清空')],
        info:ClientWords.of(context,'不影响观看历史、关注列表或视频和音乐搜索。'));
    if(mounted && ok==1) _forget(null,shown);
  }

  Widget _tvStrip(Iterable<Widget> children) => SingleChildScrollView(
    scrollDirection:Axis.horizontal,padding:const EdgeInsets.symmetric(vertical:6),
    child:Row(children:[
      for(final item in children) Padding(padding:const EdgeInsets.only(right:8),child:item),
    ]));

  Widget _tvAction(String text,VoidCallback action,{bool active=false,VoidCallback? held}) {
    final background=active?const Color(0xff314e7d):_tvPanel;
    return Semantics(selected:active,child:TextButton(
      style:TextButton.styleFrom(foregroundColor:_tvInk,backgroundColor:background,
          minimumSize:const Size(86,54),shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10)))
        .copyWith(side:WidgetStateProperty.resolveWith((states)=>states.contains(WidgetState.focused)?
            const BorderSide(color:_tvInk,width:2.5):BorderSide.none)),
      onPressed:action,onLongPress:held,
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:280),
          child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis))));
  }

  Widget _tvHistory() {
    return ListView(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),children:[
      if(history.isNotEmpty) ...[
        const AstraText('最近搜索',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        _tvStrip([
          for(final word in history)
            _tvAction(word,()=>_reuse(word),held:()=>_forget(word)),
          _tvAction(ClientWords.of(context,'清空历史'),_historyClear),
        ]),
        const SizedBox(height:14),
      ],
      const AstraText('搜索范围',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      _tvStrip([
        _tvAction(_savedScopeLabel,()=>_choose(site:''),active:source.isEmpty),
        for(final site in eligible) _tvAction(site.title,()=>_choose(site:site.id),active:source==site.id),
        _tvAction(ClientWords.of(context,'搜索范围'),_scope),
      ]),
      const SizedBox(height:12),
      AstraText(history.isEmpty?'按确认键输入，也可以使用手机输入关键词。':'按确认键重新搜索，长按最近搜索项可移除。'),
    ]);
  }

  Widget _recent() {
    if(tv) return _tvHistory();
    if(history.isEmpty) return const Center(child:AstraText('输入关键词、房间号或直播链接',
        textAlign:TextAlign.center));
    return ListView(padding:const EdgeInsets.symmetric(horizontal:14),children:[
      Row(children:[
        const Expanded(child:AstraText('最近搜索',style:TextStyle(fontWeight:FontWeight.w600))),
        TextButton(onPressed:_historyClear,child:const AstraText('清空')),
      ]),
      for(final item in history) Row(children:[
        Expanded(child:ListTile(leading:const Icon(AstraIcons.recent),title:Text(item,maxLines:2,overflow:TextOverflow.ellipsis),
            onTap:()=>_reuse(item))),
        IconButton(tooltip:ClientWords.of(context,'删除这条记录'),onPressed:()=>_forget(item),icon:const Icon(Icons.close)),
      ]),
    ]);
  }

  void _reuse(String text) {
    _fill(text);
    unawaited(submit());
  }

  RoomId? _expandedHost;
  Widget _anchorList(List<Room> matches) {
    return ListView.builder(key:ValueKey((run.word,source,order,filter)),itemCount:matches.length+(run.hasMore?1:0),
      itemBuilder:(ctx,index) {
        if(index==matches.length) return Center(child:run.busy?const AstraActivity():
            TextButton(onPressed:_next,child:const Text('加载更多主播')));
        final room=matches[index];
        final fans=run.followers(room.id);
        final detail=[
          names[room.id.source]??room.id.source,
          ClientWords.of(ctx,_roomStatusLabel(room)??switch(room.status) {
            Broadcast.live=>'直播中',Broadcast.replay=>room.channelRerun?'重播':'回放',
            Broadcast.offline=>'未开播',Broadcast.unknown=>'状态未知',
          }),
          if(fans!=null) ClientWords.of(ctx,'粉丝 {count}',args:{'count':fans}),
        ].join(' · ');
        final followed=FollowIdentity.followed(store,room);
        Future<void> follow() async {
          await _setFollowing(context,s,room,!followed);
          _changed();
        }
        final expanded=_expandedHost==room.id;
        final introduction=run.description(room.id);
        final profile=room.id.source=='picarto' || introduction.isNotEmpty;
        final activeTitle=room.title.isEmpty || room.title==room.name || room.title=='Picarto'
            ?'':'直播标题 · '+room.title;
        return Column(key:ValueKey(room.id),crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
          Expanded(child:tv?_TvRow(room.name,()=>_open(room,origin:matches),
              value:detail,leading:_portraitImage(s.covers,room.avatar,38)):
            ListTile(leading:_portraitImage(s.covers,room.avatar,42),
              title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
              subtitle:Text(detail,maxLines:2,overflow:TextOverflow.ellipsis),
              onTap:()=>_open(room,origin:matches),
              onLongPress:() async {
                _RelatedOrigin? group;
                final selected=await _details(ctx,s,room,onGroup:(v)=>group=v);
                if(mounted && selected!=null) await _open(selected,origin:group);
                _changed();
              })),
          Padding(padding:const EdgeInsets.only(right:10),child:followed?
              OutlinedButton(onPressed:follow,child:const AstraText('已关注')):
              FilledButton(onPressed:follow,child:const AstraText('关注'))),
          ]),
          if (profile) Padding(padding:const EdgeInsets.fromLTRB(18,0,14,8),child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              TextButton.icon(icon:Icon(expanded?Icons.expand_less:Icons.expand_more),
                label:Text(expanded?'收起简介':'展开简介'),
                onPressed:()=>setState(()=>_expandedHost=expanded?null:room.id)),
              if (expanded) ...[
                if(activeTitle.isNotEmpty) Text(activeTitle,style:Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height:4),
                Text(introduction.isEmpty?'平台未返回主播简介':introduction),
              ],
            ])),
        ]);
      });
  }

  String get _coverage {
    if(source.isEmpty) return ClientWords.of(context,'共 {count} 个平台',args:{'count':chosen.length})+
        ' · '+ClientWords.of(context,hosts?'仅支持主播检索的平台':'各平台可搜索范围不同');
    if (hosts && source=='xiaohongshu') return ClientWords.of(context,'小红书主播搜索仅显示可确认的在播场次');
    if(hosts) return ClientWords.of(context,'搜索主播')+' · '+(names[source]??source);
    return switch(source) {
      'acfun'=>'按 AcFun 用户名搜索，结果可能包含未开播的用户',
      'douyin'=>ClientWords.of(context,'抖音访客搜索可能只返回相关分区的直播'),
      'xiaohongshu'=>'搜索主播及公开直播广场，支持粘贴直播链接',
      'tiktok'=>'请输入频道账号或链接',
      'liveme' || 'chzzk' || 'fc2live' || 'niconico' || 'showroom'=>
          _directoryExplanation(context,source,category:true)!,
      'baidulive'=>ClientWords.of(context,s.catalog.all.any((site)=>
          site.id==source && site.capabilities.contains(Capability.directory))
          ?'按房间号或当前推荐列表匹配':'请粘贴百度直播链接或输入房间号'),
      'weibo'=>ClientWords.of(context,'按场次编号、直播链接、短链或推荐主播昵称搜索'),
      'steambroadcast'=>ClientWords.of(context,'按 Steam 编号、个人主页或热门直播搜索'),
      'jdlive'=>ClientWords.of(context,'按编号或当前目录搜索，可继续加载下一页'),
      'kilakila'=>ClientWords.of(context,'按主播名称搜索，开播状态以房间为准'),
      'pandalive' || 'kugoulive' || 'sixroom'=>ClientWords.of(context,'搜索直播间和主播，结果可能包含未开播的主播'),
      'iptv'=>'仅搜索本机已导入的频道',
      'bigo' || 'inke' || 'looklive'=>ClientWords.of(context,'按房间号或当前推荐列表匹配'),
      'huya' || 'soop' || 'yy' || 'twitcasting' || 'youtube' || '17live'=>ClientWords.of(context,'关键词优先返回当前在播的房间'),
      _=>ClientWords.of(context,'搜索范围')+' · '+(names[source]??source),
    };
  }

  Widget _notice(String text,{String? action,VoidCallback? onTap}) {
    final palette=Theme.of(context).colorScheme;
    return Material(borderRadius:BorderRadius.circular(12),color:palette.secondaryContainer,
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:3),child:Row(children:[
          Expanded(child:Text(text,maxLines:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:palette.onSecondaryContainer))),
          if(action!=null) TextButton(onPressed:onTap,child:AstraText(action)),
        ])));
  }

  Widget _results(List<Room> matches) {
    if(warning!=null) {
      final emptyScope=source.isEmpty && chosen.isEmpty;
      return Center(child:SingleChildScrollView(child:_notice(warning!,
          action:emptyScope?'搜索范围':'重试',onTap:emptyScope?_scope:submit)));
    }
    if(locating || run.busy && matches.isEmpty) return const Center(child:AstraActivity());
    if(link case final room?) {
      final label=names[room.id.source]??room.id.source;
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(12),child:_notice(
        room.id.source=='direct'
            ?(room.link?.path.toLowerCase().endsWith('.m3u8')==true?ClientWords.of(context,'播放列表'):ClientWords.of(context,'识别到媒体直链'))
            :label+' · '+room.name,
        action:'打开',onTap:submit)));
    }
    if(run.word.isEmpty) return _recent();
    if(matches.isEmpty) {
      final failures=run.failures;
      final failed=failures.length;
      final hidden=run.size>0;
      final problem=source.isEmpty?null:failures[source];
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          AstraStateMark(!hidden && failed > 0 && failed == run.sources
              ? AstraIcons.loadError : AstraIcons.emptySearch, size: 44),
          const SizedBox(height:12),
          Text(hidden?'当前筛选条件下没有结果':
            run.hasMore?ClientWords.of(context,'本页没有新匹配项，可继续加载'):
            failed==run.sources?'这次搜索未能完成':failed>0?'已返回的平台没有匹配项':
            hosts?'没有找到匹配的主播':'没有找到匹配的直播间',textAlign:TextAlign.center),
          const SizedBox(height:8),
          Text(!hidden && problem!=null?ClientWords.of(context,problem.description):_coverage,
              textAlign:TextAlign.center),
          Wrap(alignment:WrapAlignment.center,spacing:6,children:[
            if(run.hasAddresses) FilledButton.tonal(onPressed:_addresses,child:const AstraText('按编号打开')),
            if(hidden) TextButton(onPressed:()=>setState(() {
              restricted=true; offline=true; filter=''; pinned=const [];
            }),child:const Text('显示全部已加载结果')),
            if(failed>0) FilledButton(onPressed:()=>_next(retry:true),child:const Text('重试失败平台')),
            if(failed>0) TextButton(onPressed:_problems,child:Text('查看失败平台 · '+failed.toString())),
            if(tv) TextButton(onPressed:_tvType,child:const Text('修改关键词')),
            if(run.hasMore) FilledButton(autofocus:tv && !hidden,onPressed:_next,
                child:const AstraText('继续加载')),
            if(source.isNotEmpty) TextButton(onPressed:()=>_choose(site:''),child:Text(_savedScopeLabel)),
            if(source=='iptv') TextButton(onPressed:() async {
              await s.manageTv(context);
              if(current) await submit();
            },child:const AstraText('管理频道')),
            if((source=='douyin' || problem?.kind==Problem.login) && s.accountSites.containsKey(source))
              TextButton(onPressed:_searchAccount,child:const AstraText('账号设置')),
            if(_webAvailable) TextButton(onPressed:_web,child:const Text('在平台网页搜索')),
            TextButton(onPressed:_scope,child:const AstraText('搜索范围')),
          ]),
        ])));
    }
    if(hosts) return _anchorList(matches);
    return PageStorage(bucket:_pageRange.bucket,child:_DirectoryPages(matches,_open,
        services:s,busy:run.busy,searchResults:true,statsPage:_pageRange,key:ValueKey(_pageScope),
        order:order==LookupOrder.smart?RoomOrdering.read(store).order('search'):null,
        next:run.hasMore?_next:null));
  }

  Uri? get _webPage=>searchPage(source,run.word);
  bool get _webAvailable=>_webPage!=null && s.webSearch!=null;
  Future<void> _web() async {
    final uri=_webPage, handler=s.webSearch;
    if(uri==null || handler==null) return;
    final ticket=version;
    try {
      final result=await handler(context,source,uri);
      if(current && ticket==version && result!=null && result.id.source==source) {
        await _open(result);
      }
    } catch (_) {
      if(current) notice(context,'网页搜索暂时不可用，请粘贴直播间地址');
    }
  }

  Future<void> _tvType() async {
    final ticket=version;
    final value=await _TvEditor.of(s).askFor(context,s,
      ClientWords.of(context,hosts?'搜索主播':'搜索直播间'),
      ClientWords.of(context,'输入关键词、房间号或直播链接'),initial:query.text,limit:16384,share:true);
    if(!current || ticket!=version) return;
    remoteInput.requestFocus();
    if(value==null) return;
    _fill(value);
    if(value.trim().isNotEmpty) await submit();
  }

  Widget _input(double width) {
    final label=ClientWords.of(context,_searching?'取消搜索':'搜索');
    final icon=_searching?Icons.stop_circle_outlined:AstraIcons.search;
    final VoidCallback action=_searching?_cancelSearch:tv && draft.isEmpty?_tvType:submit;
    if(tv) return Row(children:[
      Expanded(flex:2,child:_TvRow(draft.isEmpty?ClientWords.of(context,hosts?'搜索主播':'关键词、房间号或直播链接'):draft,
        _tvType,focus:remoteInput,autofocus:true,icon:Icons.keyboard)),
      IconButton(tooltip:ClientWords.of(context,'粘贴'),onPressed:()=>_paste(),icon:const Icon(Icons.content_paste)),
      if(draft.isNotEmpty) IconButton(tooltip:ClientWords.of(context,'清空'),onPressed:() {
        query.clear();
        remoteInput.requestFocus();
      },icon:const Icon(Icons.close)),
      if(width>=750) ...[
        Flexible(child:_tvAction(ClientWords.of(context,'手机输入'),()=>_paste(phone:true))),
        const SizedBox(width:8),
        Flexible(child:_tvAction(label,action)),
      ] else ...[
        IconButton(tooltip:label,onPressed:action,icon:Icon(icon)),
        IconButton(tooltip:ClientWords.of(context,'手机输入'),onPressed:()=>_paste(phone:true),icon:const Icon(Icons.qr_code)),
      ],
    ]);
    final palette=Theme.of(context).colorScheme;
    return Row(children:[
      const BackButton(),
      Expanded(child:TextField(controller:query,focusNode:remoteInput,autofocus:!tv && widget.initialKeyword.isEmpty,
        autocorrect:false,textInputAction:TextInputAction.search,onSubmitted:(_){if (!_searching) unawaited(submit());},
        decoration:InputDecoration(hintText:hosts?ClientWords.of(context,'搜索主播'):ClientWords.of(context,'搜索或粘贴链接',role:'nav'),
            hintMaxLines:1,isDense:true,filled:true,fillColor:palette.surfaceContainerHighest,
            border:OutlineInputBorder(borderRadius:BorderRadius.circular(24),borderSide:BorderSide.none),
            contentPadding:const EdgeInsets.symmetric(horizontal:15,vertical:12),
            suffixIcon:draft.isEmpty?IconButton(tooltip:ClientWords.of(context,'粘贴并打开或搜索'),
                onPressed:()=>_paste(),icon:const Icon(Icons.content_paste_outlined)):
                IconButton(tooltip:ClientWords.of(context,'清空'),onPressed:() {
                  query.clear();
                  remoteInput.requestFocus();
                },icon:const Icon(Icons.close))))),
      IconButton(tooltip:label,onPressed:draft.isEmpty?null:action,icon:Icon(icon)),
    ]);
  }

  Future<void> _searchAccount() async {
    final site=source,word=run.word,mode=hosts;
    if (!current || run.busy || site.isEmpty || word.isEmpty) return;
    final profile=s.catalog.profileRevision?.call(site);
    await s.manageSite(context,site);
    if (!current || source!=site || word!=run.word || mode!=hosts ||
        profile==s.catalog.profileRevision?.call(site)) return;
    if (run.failures.containsKey(site)) await _next(retry:true,only:site);
  }

  Future<void> _addresses() async {
    final list=run.addresses;
    final ticket=version;
    final selected=await _systemChoice(context,tv,ClientWords.of(context,'按编号打开'),[
      for(final room in list) (names[room.id.source]??room.id.source)+' · '+room.id.value,
    ],info:ClientWords.of(context,'这些平台接受该编号格式，打开时再确认直播间是否存在。'));
    if(current && selected!=null && ticket==version) await _open(list[selected]);
  }

  Widget _controls(List<Room> matches,double width) {
    final failed=run.failures.length;
    // The split pane can be much narrower than the window.
    final large=MediaQuery.textScalerOf(context).scale(14)>18;
    final compact=width<410 || (large && width<540);
    final showHint=run.word.isEmpty && link==null && !locating;
    final phoneInBar=!tv && (!compact || (!showHint && run.word.isEmpty));
    final tabWidth=(width-18)*(compact?5/11:0.4)/2;
    final tabStyle=Theme.of(context).textTheme.labelLarge;
    bool clipsTab(String key) {
      final painter=TextPainter(text:TextSpan(text:ClientWords.of(context,key),style:tabStyle),
          textDirection:Directionality.of(context),textScaler:MediaQuery.textScalerOf(context),
          maxLines:1)..layout();
      final clips=painter.width+(compact?10:20)>tabWidth;
      painter.dispose();
      return clips;
    }
    final stacked=width<300 || (large && width<420) || (compact && phoneInBar) ||
        (width<700 || large) && (clipsTab('直播间') || clipsTab('主播'));
    final scopeName=names[source]??_savedScopeLabel;
    final palette=Theme.of(context).colorScheme;
    Widget tab(String label,bool anchors) {
      final selected=anchors==hosts;
      final text=ClientWords.of(context,label);
      return Flexible(child:Semantics(selected:selected,child:Tooltip(message:text,
        excludeFromSemantics:true,child:TextButton(
        style:TextButton.styleFrom(minimumSize:const Size(44,44),
          padding:EdgeInsets.symmetric(horizontal:compact?5:10),
          backgroundColor:selected?palette.secondaryContainer:null,
          foregroundColor:selected?palette.onSecondaryContainer:palette.onSurfaceVariant),
        onPressed:()=>_choose(anchors:anchors),
        child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis)))));
    }
    final tabs=Row(mainAxisSize:MainAxisSize.min,children:[tab('直播间',false),tab('主播',true)]);
    final actions=Row(children:[
          Expanded(child:Align(alignment:Alignment.centerRight,
            child:Tooltip(message:scopeName,excludeFromSemantics:true,
              child:TextButton.icon(onPressed:_scope,icon:const Icon(AstraIcons.adjust,size:18),
                label:Text(scopeName,maxLines:1,overflow:TextOverflow.ellipsis),
                style:TextButton.styleFrom(padding:EdgeInsets.symmetric(horizontal:compact?4:7)))))),
          IconButton(tooltip:ClientWords.of(context,'筛选与排序')+' · '+_rankLabel(context,order),onPressed:_options,
              icon:Icon(filter.isNotEmpty || !offline || order!=LookupOrder.smart?
                  Icons.filter_alt:Icons.more_horiz)),
          if(phoneInBar) IconButton(tooltip:ClientWords.of(context,'手机输入'),onPressed:()=>_paste(phone:true),
            icon:const Icon(Icons.qr_code)),
    ]);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
        child:stacked?Column(crossAxisAlignment:CrossAxisAlignment.start,children:[tabs,actions]):
            Row(children:[Flexible(flex:compact?5:4,child:tabs),const SizedBox(width:6),
              Expanded(flex:6,child:actions)])),
      _mobileNotice(store),
      if(source=='iptv' && s.guide.playlists.length>1)
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final e in s.guide.playlists.entries)
            ChoiceChip(label:Text(e.value,maxLines:1,overflow:TextOverflow.ellipsis),
              selected:e.key==s.guide.popularKey,onSelected:(_) {
                s.guide.selectPopular(e.key);
                if(run.word.isNotEmpty) { unawaited(submit()); } else { _changed(); }
              }),
        ])),
      if(showHint)
        Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
          Expanded(child:Text(_coverage,maxLines:2,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontSize:13,color:palette.onSurfaceVariant))),
          if(!tv && s.scanRoom!=null) IconButton(tooltip:ClientWords.of(context,'扫描直播间二维码'),onPressed:_scan,
              icon:const Icon(Icons.qr_code_scanner)),
          if(!tv && compact) IconButton(tooltip:ClientWords.of(context,'手机输入'),onPressed:()=>_paste(phone:true),
              icon:const Icon(Icons.qr_code)),
        ])),
      if(run.word.isNotEmpty) Padding(padding:const EdgeInsets.symmetric(horizontal:8),
        child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          TextButton.icon(onPressed:()=>_roomBreakdown(context,s,'搜索结果统计',matches,page:_pageRange.current(matches),
              label:'当前结果',unit:hosts?'位':'间',hint:'只统计当前搜索已返回的结果。'),
            icon:const Icon(Icons.bar_chart_rounded,size:18),
            label:AstraText(hosts?'主播 · {count}':'直播间 · {count}',args:{'count':matches.length})),
          if(run.busy) AstraText('待响应平台 · {count}',args:{'count':run.pending}),
          if(failed>0) TextButton(onPressed:run.busy?null:_problems,child:AstraText('失败平台 · {count}',args:{'count':failed})),
          if(tv && history.isNotEmpty) TextButton(onPressed:() async {
            final items=List.of(history);
            final n=await _systemChoice(context,true,ClientWords.of(context,'最近搜索'),[...items,ClientWords.of(context,'清空历史')]);
            if(n==null || !current) return;
            if(n==items.length) { await _historyClear(); } else { _reuse(items[n]); }
          },child:const AstraText('最近搜索')),
          if(matches.isNotEmpty && run.hasAddresses) TextButton(onPressed:_addresses,child:const AstraText('按编号打开')),
          if(_webAvailable) TextButton(onPressed:_web,child:const AstraText('网页搜索')),
          if(filter.isNotEmpty) InputChip(label:Text(filter),onDeleted:()=>setState(() {
            filter=''; pinned=const [];
          })),
          if(!hosts && matches.length>1) _pagePlayback(context,s,_open,()=>_pageRange.current(matches)??matches),
          if(!hosts) IconButton(tooltip:ClientWords.of(context,'排序与标签'),icon:const Icon(Icons.sort),onPressed:() async {
            final ids=matches.map((room)=>room.id.key).toSet();
            if(await _roomOrder(context,s,'search',ids,snapshot:matches,filter:filter,
                setFilter:(v,scope) { filter=v; field=scope; }) && mounted) {
              setState(() { pinned=const []; order=LookupOrder.smart; });
            }
          }),
          if(matches.isNotEmpty) IconButton(tooltip:ClientWords.of(context,'批量关注'),icon:const Icon(Icons.playlist_add),
            onPressed:() async {
              await _organize(context,s,rooms:List.of(matches));
              _changed();
            }),
          if(!tv && s.scanRoom!=null) IconButton(tooltip:ClientWords.of(context,'扫描直播间二维码'),onPressed:_scan,
              icon:const Icon(Icons.qr_code_scanner)),
          if(!tv && compact) IconButton(tooltip:ClientWords.of(context,'手机输入'),onPressed:()=>_paste(phone:true),
              icon:const Icon(Icons.qr_code)),
        ]))),
      if(run.busy) const LinearProgressIndicator(minHeight:2),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final matches=_visible();
    final scope=(source,run.word,order,filter,field,offline,restricted,hosts);
    if(_pageScope!=scope || matches.isEmpty && _pageRange.rooms!=null) {
      _pageScope=scope;
      _pageRange=_DirectoryPageRange();
    }
    final body=LayoutBuilder(builder:(ctx,bounds) {
      final height=bounds.maxHeight;
      return Column(children:[
        ConstrainedBox(constraints:BoxConstraints(maxHeight:height<180?height:height*.55),
          child:SingleChildScrollView(child:Column(children:[_input(bounds.maxWidth),_controls(matches,bounds.maxWidth)]))),
        Expanded(child:_results(matches)),
      ]);
    });
    return tv?_TvLayout('搜索直播',body,translate:true):Scaffold(body:SafeArea(child:body));
  }
}

/// Only normalized supported targets enter the picker. Ignore tracking links
/// beside a shared room and never expose signed playback URLs in the labels.
List<String> _roomInputs(Services s,String raw,{bool resources=false}) {
  final text=SharedText.unwrap(raw);
  if (text==null || text.isEmpty) return const [];
  final found=<Object,String>{};
  final generic=<String>{};
  for(final pair in RoomShare.parse(text)) {
    if(s.catalog.all.any((site)=>site.id==pair.$2.id.source && site.capabilities.contains(Capability.playback))) {
      found[pair.$2.id]=pair.$1;
    }
  }
  for(final uri in s.extractLinks(text).take(64)) {
    if(found.length>=64) break;
    final value=uri.toString();
    final room=s.catalog.identify(value);
    if(room!=null && room.link?.scheme!='file') {
      found.putIfAbsent(room.id,()=>value);
    } else if(isShortRoomLink(uri)) {
      found.putIfAbsent(value,()=>value);
    } else if (resources) {
      final type=SharedText.resource(uri);
      if (type==LinkResource.schedule || type==LinkResource.playlist) {
        found.putIfAbsent(value,()=>value);
      } else if (type!=null) {
        generic.add(value);
      }
    }
  }
  if(found.isEmpty) {
    final room=s.catalog.identify(text);
    if(room!=null && room.link?.scheme!='file') return [text];
    // A tracking address next to a room must not become an extra result.
    if (resources && RoomShare.parse(text).isEmpty) return generic.toList(growable:false);
  }
  return found.values.toList(growable:false);
}

// Search fields double as local filters. A plain keyword must leave the
// list alone. A malformed link, in contrast, needs an actionable result.
List<String>? _switchTargets(Services s,String raw) {
  final text=raw.trim();
  if (text.isEmpty) return null;
  if (text.length>16384) return const [];
  final options=_roomInputs(s,text);
  if (options.isNotEmpty || text.contains('://') || s.extractLinks(text).isNotEmpty ||
      RoomShare.parse(text).isNotEmpty) return options;
  return null;
}

// Only manual selection or a confirmed incoming share can reach this
// branch. Background imports and a clipboard scan never open a browser.
// Distinguish cancelling a recognized share from an unknown input.
Future<({Room? room,bool offered})> _locateChosenShare(BuildContext context,Services s,
    String selected,bool Function() current) async {
  final page=PublicSharePage.from(Uri.tryParse(selected));
  bool active()=>context.mounted && current();
  final deadline=RequestDeadline(const Duration(seconds:12));
  try {
    final room=await s.catalog.locate(selected,current:()=>active() && !deadline.expired)
        .timeout(deadline.remaining);
    if (room!=null || page?.site!='kilakila') return (room:room,offered:false);
  } on TimeoutException {
    // The public site may only finish a share in its own browser. Never
    // reopen an expired search or redirect a plain keyword after a timeout.
    if (!active()) return (room:null,offered:true);
    if (page==null) rethrow;
  } on Failure catch (error) {
    if (error.kind==Problem.cancelled && !active()) return (room:null,offered:true);
    final timedOut=error.kind==Problem.cancelled && deadline.expired && page!=null;
    if (!timedOut && (!error.unresolvedShare || page?.site!='liveme')) rethrow;
  }
  if (!active()) return (room:null,offered:true);
  if (page==null) return (room:null,offered:false);
  final site=s.catalog.all.where((v)=>v.id==page.site && v.capabilities.contains(Capability.playback) &&
      v.capabilities.contains(Capability.search)).firstOrNull;
  if (site==null) return (room:null,offered:false);
  final tv=s.televisionLayout;
  final visit=s.webSearch;
  final pair=tv && s.qr!=null && page.uri.toString().length<=1024;
  final chosen=await _systemChoice(context,tv,site.title,[
    ClientWords.of(context,'取消'),
    ClientWords.of(context,pair?'在手机上查看网页':'在网页打开'),
  ],info:ClientWords.of(context,'已识别分享链接，尚未确认主播。可打开原网页继续。'));
  if (!active() || chosen!=1) return (room:null,offered:true);
  if (pair || visit==null) {
    await _publicAddressFallback(context,s,page.uri,qr:pair);
    return (room:null,offered:true);
  }
  final result=await visit(context,page.site,page.uri);
  if (!active() || result==null) return (room:null,offered:true);
  if (result.id.source!=page.site || result.id.publicPage==null ||
      result.id.source=='kilakila' && result.id.value.startsWith('show-') ||
      result.id.source=='liveme' && !LiveMeLink.shortId.hasMatch(result.id.value)) {
    throw const Failure(Problem.malformed,'分享链接与主播平台不符');
  }
  return (room:result,offered:true);
}

/// Resolve only the item explicitly chosen by the viewer. Each caller owns
/// its field revision, route and target slot. A dismissed picker or edited
/// field must never submit the previous value, even if it becomes valid again.
Future<Room?> _resolveRoomInput(BuildContext context,Services s,List<String> choices,
    bool Function() current,{bool confirmCode=true,bool resources=false,ValueChanged<String>? search}) async {
  if (!context.mounted || !current()) return null;
  if (choices.isEmpty) throw const Failure(Problem.malformed,'未识别直播间链接，请检查原始地址或分享内容');
  final selected=choices.length==1?choices.single:await _selectInput(context,s,choices);
  if (!context.mounted || !current() || selected==null) return null;
  if (resources) {
    final resource=_resourceKind(selected,s.catalog.identify(selected));
    if (resource!=null) return _openResource(context,s,selected,resource,current,search:search);
  }
  final shared=confirmCode?RoomShare.decode(selected):null;
  if (shared!=null) {
    if (!await _confirmCode(context,s,shared)) return null;
    if (!context.mounted || !current()) return null;
  }
  final lookup=await _locateChosenShare(context,s,selected,current);
  if (!context.mounted || !current() || lookup.offered && lookup.room==null) return null;
  final room=lookup.room;
  if (room==null || room.id.source=='file' || room.link?.scheme=='file') {
    throw const Failure(Problem.malformed,'未识别直播间链接，请检查原始地址或分享内容');
  }
  return room;
}

// Distinguish two works from the same site without echoing a shared URL
// or the query parameters in its title. Only show a parsed catalogue key.
String _sharedVideoLabel(BuildContext context,Room room) {
  final parts=room.id.value.split(':');
  if (parts.length==2 && RegExp(r'^[a-zA-Z0-9_~.-]{1,96}$').hasMatch(parts[1])) {
    final site=parts[0]=='episode'?'bilibili':parts[0];
    final title=videoSites[site]??switch(site) {
      'chzzk'=>'CHZZK','soop'=>'SOOP','jdlive'=>'京东直播',_=>ClientWords.of(context,'视频'),
    };
    final track=TrackId.parseId(room.id);
    if (track!=null) return title+' · '+track.$1+(track.$2==1?'':' · P'+track.$2.toString());
    if (parts[0]=='episode') return title+' · ep'+parts[1].split('~s').first;
    if (parts[0]=='soop') return title+' · '+parts[1].split('~f').first;
    return title+' · '+parts[1];
  }
  return ClientWords.of(context,'视频');
}

Future<String?> _selectInput(BuildContext context,Services s,List<String> choices) async {
  final names={for(final site in s.catalog.all) site.id:site.title};
  String title(String value) {
    final room=s.catalog.identify(value);
    final host=Uri.tryParse(value)?.host??'';
    final resource=_resourceKind(value,room);
    if (resource!=null) return _resourceTitle(context,resource)+' · '+host;
    if(room==null) {
      final shared=PublicSharePage.from(Uri.tryParse(value));
      return (names[shared?.site]??ClientWords.of(context,'直播短链接'))+' · '+host;
    }
    if(room.id.source=='direct') return ClientWords.of(context,'媒体直链')+' · '+host;
    if (room.id.source=='replay') return _sharedVideoLabel(context,room);
    return (names[room.id.source]??room.id.source)+' · '+room.name;
  }
  final n=await _systemChoice(context,s.televisionLayout,ClientWords.of(context,'选择要打开的链接'),[
    for(int i=0;i<choices.length;i++) (i+1).toString()+'  '+title(choices[i]),
  ]);
  return n==null?null:choices[n];
}
