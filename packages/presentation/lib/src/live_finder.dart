part of '../astra_presentation.dart';

class _LiveFinder extends StatefulWidget {
  const _LiveFinder(this.s,this.open,{super.key});
  final Services s;
  final _RoomOpen open;
  @override
  State<_LiveFinder> createState()=>_LiveFinderState();
}

class _LiveFinderState extends State<_LiveFinder> {
  final query=TextEditingController();
  final remoteInput=FocusNode(debugLabel:'搜索直播');
  Services get s=>widget.s;
  Library get store=>s.library;
  bool get tv=>s.televisionLayout;
  late final SearchMemory memory=SearchMemory(store);
  late final LiveLookup run=LiveLookup(_changed,ensureChannels:s.guide.ensureChannels);
  late List<String> history=memory.history;
  late Set<String> excluded=memory.excluded;
  late final List<Source> sites=_sites();
  String source='',draft='',filter='';
  KeywordScope field=KeywordScope.all;
  LookupOrder order=LookupOrder.smart;
  bool hosts=false,offline=true,restricted=false,locating=false,cellular=false;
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
    final subset=candidates.where((site)=>!excluded.contains(site.id)).toList();
    return subset.isEmpty?candidates:subset;
  }

  @override
  void initState() { super.initState(); query.addListener(_editing); }

  @override
  void dispose() {
    version++;
    run.reset();
    query.removeListener(_editing);
    query.dispose();
    remoteInput.dispose();
    super.dispose();
  }

  void _changed() { if(mounted) setState((){}); }

  void _editing() {
    final value=query.text.trim();
    if(value==draft || !mounted) return;
    draft=value;
    version++;
    run.reset();
    locating=false;
    pinned=const [];
    warning=null;
    cellular=false;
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
      final options=_roomInputs(s,raw);
      if(options.isEmpty) { notice(context,'没有识别出直播间或分享码');return; }
      final value=options.length>1?await _selectInput(context,s,options):options.single;
      if(value==null || !current || ticket!=version) return;
      if(RoomShare.decode(value)==null) {
        final room=s.catalog.identify(value);
        final name=room!=null?_profileLabel(s,room):'直播短链接';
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

  Future<void> submit() async {
    final input=query.text.trim();
    if(input.isEmpty) return;
    if(input.length>16384) { notice(context,'输入内容太长，请只粘贴直播链接');return; }
    final ticket=++version;
    run.reset();
    remoteInput.unfocus();
    setState(() { locating=true; warning=null; pinned=const []; restricted=false; });
    try {
      final choices=_roomInputs(s,input);
      final value=choices.length>1?await _selectInput(context,s,choices):choices.firstOrNull??input;
      if(!current || ticket!=version || value==null) return;
      if(choices.isNotEmpty || link!=null || value.contains('://') || s.extractLinks(input).isNotEmpty) {
        final room=await s.catalog.locate(value).timeout(const Duration(seconds:12));
        if(!current || ticket!=version) return;
        if(room==null || room.link?.scheme=='file') {
          setState(()=>warning='未识别直播间链接，请检查原始地址或分享内容');
          return;
        }
        setState(()=>link=room);
        if(RoomShare.decode(value)!=null && !await _confirmCode(context,s,room)) return;
        if(!current || ticket!=version) return;
        await _open(room);
        return;
      }
      if(RoomShare.parse(input).isNotEmpty) {
        setState(()=>warning='当前客户端未启用该分享码对应的平台');
        return;
      }
      if(input.length>200) { setState(()=>warning='关键词最多 200 字'); return; }
      if(chosen.isEmpty) { setState(()=>warning='当前范围没有可搜索的平台');return; }
      final path=await s.catalog.network().timeout(const Duration(seconds:3),onTimeout:()=>DataPath.other);
      if(!current || ticket!=version) return;
      cellular=path==DataPath.mobile && store.preference('showCellularWarning')!=false;
      if(path==DataPath.offline && !chosen.any((site)=>site.id=='iptv')) {
        setState(()=>warning='当前离线，请恢复连接后重试');
        return;
      }
      try { memory.remember(input); history=memory.history; }
      catch (_) { notice(context,'未保存本次搜索记录'); }
      setState(()=>locating=false);
      await run.start(input,chosen,streamers:hosts,localOnly:path==DataPath.offline);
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
      cellular=false;
      if(site!=null) source=site;
      if(!eligible.any((item)=>item.id==source)) source='';
      pinned=const [];
      warning=null;
      locating=false;
    });
    if(repeat && link==null && draft.isNotEmpty) unawaited(submit());
  }

  void _forget([String? text]) {
    try {
      memory.forget(text);
      setState(()=>history=memory.history);
    } catch (_) { notice(context,'清理搜索历史失败'); }
  }

  List<Room> _visible() {
    final sorted=run.sorted(order,offline:offline);
    final prefs=RoomOrdering.read(store);
    final standard=prefs.order('search');
    final visible=restricted || store.preference('showUnplayableInDiscover')==true;
    final extra=filter.isNotEmpty && field==KeywordScope.all;
    final tags=extra?RoomOrdering.labels(store):const <String,List<String>>{};
    final result=sorted.where((room)=>(visible || room.listingNotice==null) &&
        (filter.isEmpty || field.text(room,extra:[names[room.id.source]??'',...?tags[room.id.key]])
            .contains(filter.toLowerCase()))).toList();
    final rows=order==LookupOrder.smart && standard!=RoomOrder.legacy?
        prefs.sorted(store,'search',result):result;
    if(pinned.isEmpty) return rows;
    final remaining={for(final room in rows)room.id:room};
    return [for(final id in pinned) if(remaining.remove(id) case final room?) room,...remaining.values];
  }

  Future<void> _next({bool retry=false,String? only}) async {
    if(run.busy || !mounted) return;
    pinned=_visible().map((room)=>room.id).toList(growable:false);
    await run.next(retry:retry,only:only);
  }

  Future<void> _options() async {
    var include=offline,ranking=order;
    var text=filter;
    var scope=field;
    final ok=await _roomSheet<bool>(context,StatefulBuilder(builder:(ctx,draw) {
      final color=tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      return ColoredBox(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:SingleChildScrollView(padding:const EdgeInsets.all(14),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text('搜索选项',style:TextStyle(color:color,fontSize:20,fontWeight:FontWeight.bold)),
            _systemLine(tv,'结果排序',() async {
              final n=await _systemChoice(ctx,tv,'结果排序',[
                for(final option in LookupOrder.values) option.label,
              ],selected:ranking.index);
              if(ctx.mounted && n!=null) draw(()=>ranking=LookupOrder.values[n]);
            },value:ranking.label,first:true),
            _systemLine(tv,'包含未开播',()=>draw(()=>include=!include),toggle:include),
            _systemLine(tv,'筛选已加载结果',() async {
              final pick=await _systemChoice(ctx,tv,'匹配范围',[
                for(final choice in KeywordScope.values) choice.label,
              ],selected:scope.index);
              if(!ctx.mounted || pick==null) return;
              final value=await _TvEditor.of(s).askFor(ctx,s,'筛选已加载结果','输入文字，留空取消筛选',initial:text);
              if(ctx.mounted && value!=null) draw(() { text=value; scope=KeywordScope.values[pick]; });
            },value:text.isEmpty?'未筛选':scope.label+' · '+text),
            OverflowBar(spacing:8,children:[
              TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('取消',style:TextStyle(color:color))),
              FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('应用')),
            ]),
          ])));
    }),label:'关闭搜索选项');
    if(mounted && ok==true) setState(() {
      offline=include; order=ranking; field=scope; filter=text.trim(); pinned=const [];
    });
  }

  Future<void> _scope() async {
    final active=eligible;
    final enabled=active.map((site)=>site.id).toSet().difference(excluded);
    if(enabled.isEmpty) enabled.addAll(active.map((site)=>site.id));
    final choice=await _roomSheet<String>(context,StatefulBuilder(builder:(ctx,draw) {
      final color=tv?_tvInk:Theme.of(ctx).colorScheme.onSurface;
      final header=<Widget>[
        Text('搜索范围',style:TextStyle(color:color,fontWeight:FontWeight.bold,fontSize:21)),
        _systemLine(tv,'全部平台',()=>Navigator.pop(ctx,'*'),
            first:true,value:'在下方勾选的平台中搜索'),
        Text('点击名称只搜该站，勾选框决定全部平台的范围。',style:TextStyle(color:color)),
        Wrap(spacing:6,children:[
          TextButton(onPressed:()=>draw(()=>enabled.addAll(active.map((site)=>site.id))),
            child:Text('全选',style:TextStyle(color:color))),
          TextButton(onPressed:()=>draw(() {
            for(final site in active) { if(!enabled.add(site.id)) enabled.remove(site.id); }
          }),child:Text('反选',style:TextStyle(color:color))),
        ]),
      ];
      return ColoredBox(color:tv?_tvPanel:Theme.of(ctx).colorScheme.surface,
        child:Column(children:[
          Expanded(child:ListView.builder(padding:const EdgeInsets.fromLTRB(14,14,14,4),
            itemCount:header.length+active.length,itemBuilder:(ctx,i) {
              if(i<header.length) return header[i];
              final site=active[i-header.length];
              void toggle()=>draw(() { if(!enabled.add(site.id)) enabled.remove(site.id); });
              if(tv) return Row(children:[
                Expanded(child:_TvRow(site.title,()=>Navigator.pop(ctx,site.id),selected:source==site.id)),
                IconButton(tooltip:'切换是否包含'+site.title,color:color,
                  onPressed:toggle,icon:Icon(enabled.contains(site.id)?Icons.check_box:Icons.check_box_outline_blank)),
              ]);
              return ListTile(leading:_SiteBadge(site),title:Text(site.title),selected:source==site.id,
                onTap:()=>Navigator.pop(ctx,site.id),trailing:Checkbox(value:enabled.contains(site.id),
                  onChanged:(_)=>toggle()));
            })),
          Padding(padding:const EdgeInsets.all(10),child:OverflowBar(spacing:6,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:Text('取消',style:TextStyle(color:color))),
            FilledButton(onPressed:enabled.isEmpty?null:()=>Navigator.pop(ctx,'save'),
                child:Text('应用范围 · '+enabled.length.toString()+' 站')),
          ])),
        ]));
    }),width:460,label:'取消搜索范围');
    if(!mounted || choice==null) return;
    if(choice=='save') {
      final next={...excluded};
      for(final site in active) {
        if(enabled.contains(site.id)) { next.remove(site.id); } else { next.add(site.id); }
      }
      try { memory.omit(next); excluded=next; }
      catch (_) { notice(context,'搜索范围未能保存'); return; }
    }
    _choose(site:choice=='save' || choice=='*'?'':choice);
  }

  Future<void> _problems() async {
    final errors=run.failures;
    final list=errors.keys.toList();
    final n=await _systemChoice(context,tv,'未完成的平台',[
      for(final id in list) (names[id]??id)+' · '+errors[id]!.description,
      '重试全部失败平台',
    ],info:'选择一项单独重试。需要登录时，请在账号设置中完成登录。');
    if(mounted && n!=null) await _next(retry:true,only:n==list.length?null:list[n]);
  }

  Future<void> _historyClear() async {
    final ok=await _systemChoice(context,tv,'清空 '+history.length.toString()+' 条最近搜索？',
        ['取消','清空'],info:'不影响观看历史、关注列表或视频和音乐搜索。');
    if(mounted && ok==1) _forget();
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
        const Text('最近搜索',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
        _tvStrip([
          for(final word in history)
            _tvAction(word,()=>_reuse(word),held:()=>_forget(word)),
          _tvAction('清空历史',_historyClear),
        ]),
        const SizedBox(height:14),
      ],
      const Text('搜索范围',style:TextStyle(fontSize:18,fontWeight:FontWeight.bold)),
      _tvStrip([
        _tvAction('全部平台',()=>_choose(site:''),active:source.isEmpty),
        for(final site in eligible) _tvAction(site.title,()=>_choose(site:site.id),active:source==site.id),
        _tvAction('选择多站',_scope),
      ]),
      const SizedBox(height:12),
      Text(history.isEmpty?'按确认键输入，也可以使用手机输入关键词。':'按确认键重新搜索，长按最近搜索项可移除。'),
    ]);
  }

  Widget _recent() {
    if(tv) return _tvHistory();
    if(history.isEmpty) return const Center(child:Text('输入关键词、房间号或粘贴直播间链接',
        textAlign:TextAlign.center));
    return ListView(padding:const EdgeInsets.symmetric(horizontal:14),children:[
      Row(children:[
        const Expanded(child:Text('最近搜索',style:TextStyle(fontWeight:FontWeight.w600))),
        TextButton(onPressed:_historyClear,child:const Text('清空')),
      ]),
      for(final item in history) Row(children:[
        Expanded(child:ListTile(leading:const Icon(Icons.history),title:Text(item,maxLines:2,overflow:TextOverflow.ellipsis),
            onTap:()=>_reuse(item))),
        IconButton(tooltip:'移除此条记录',onPressed:()=>_forget(item),icon:const Icon(Icons.close)),
      ]),
    ]);
  }

  void _reuse(String text) {
    _fill(text);
    unawaited(submit());
  }

  Widget _anchorList(List<Room> matches) {
    return ListView.builder(key:ValueKey((run.word,source,order,filter)),itemCount:matches.length+(run.hasMore?1:0),
      itemBuilder:(ctx,index) {
        if(index==matches.length) return Center(child:run.busy?const AstraActivity():
            TextButton(onPressed:_next,child:const Text('加载更多主播')));
        final room=matches[index];
        final fans=run.followers(room.id);
        final detail=[
          names[room.id.source]??room.id.source,
          if(room.status==Broadcast.live) '直播中' else if(room.status==Broadcast.offline) '未开播',
          if(fans!=null) fans.toString()+' 粉丝',
        ].join(' · ');
        final followed=store.follows(room.id);
        Future<void> follow() async {
          await _setFollowing(context,s,room,!followed);
          _changed();
        }
        return Row(key:ValueKey(room.id),children:[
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
              OutlinedButton(onPressed:follow,child:const Text('已关注')):
              FilledButton(onPressed:follow,child:const Text('关注'))),
        ]);
      });
  }

  String get _coverage {
    if(source.isEmpty) return '搜索 '+chosen.length.toString()+' 个平台'+
        (hosts?' · 仅支持主播检索的平台':' · 各平台可搜索范围不同');
    if(hosts) return '主播搜索 · '+(names[source]??source);
    return switch(source) {
      'acfun'=>'按 AcFun 用户名搜索，结果可能包含未开播的用户',
      'douyin'=>'抖音访客搜索可能不完整，也可以粘贴直播间链接',
      'xiaohongshu'=>'搜索主播及公开直播广场，支持粘贴直播链接',
      'tiktok'=>'请输入频道账号或链接',
      'weibo' || 'baidulive'=>'请输入准确房间号或直播间链接',
      'iptv'=>'仅搜索本机已导入的频道',
      'bigo' || 'inke' || 'looklive'=>'按房间号或当前推荐列表匹配',
      'huya' || 'soop' || 'yy' || 'twitcasting' || 'youtube' || '17live'=>'关键词优先返回当前在播的房间',
      _=>'搜索范围 · '+(names[source]??source),
    };
  }

  Widget _notice(String text,{String? action,VoidCallback? onTap}) {
    final palette=Theme.of(context).colorScheme;
    return Material(borderRadius:BorderRadius.circular(12),color:palette.secondaryContainer,
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:3),child:Row(children:[
          Expanded(child:Text(text,maxLines:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:palette.onSecondaryContainer))),
          if(action!=null) TextButton(onPressed:onTap,child:Text(action)),
        ])));
  }

  Widget _results(List<Room> matches) {
    if(warning!=null) return Center(child:SingleChildScrollView(child:_notice(warning!,
        action:'重试',onTap:submit)));
    if(locating || run.busy && matches.isEmpty) return const Center(child:AstraActivity());
    if(link case final room?) {
      final label=names[room.id.source]??room.id.source;
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(12),child:_notice(
        room.id.source=='direct'?'识别到媒体直链':label+' · '+room.name,
        action:'打开',onTap:submit)));
    }
    if(run.word.isEmpty) return _recent();
    if(matches.isEmpty) {
      final failed=run.failures.length;
      final hidden=run.size>0;
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(16),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.search_off_outlined,size:44),
          const SizedBox(height:12),
          Text(hidden?'当前筛选条件下没有结果':
            failed==run.sources?'这次搜索未能完成':failed>0?'已返回的平台没有匹配项':
            hosts?'没有找到匹配的主播':'没有找到匹配的直播间',textAlign:TextAlign.center),
          const SizedBox(height:8),
          Text(_coverage,textAlign:TextAlign.center),
          Wrap(alignment:WrapAlignment.center,spacing:6,children:[
            if(run.addresses.isNotEmpty) FilledButton.tonal(onPressed:_addresses,child:const Text('尝试按编号打开')),
            if(hidden) TextButton(onPressed:()=>setState(() {
              restricted=true; offline=true; filter=''; pinned=const [];
            }),child:const Text('显示全部已加载结果')),
            if(failed>0) FilledButton(onPressed:()=>_next(retry:true),child:const Text('重试失败平台')),
            if(failed>0) TextButton(onPressed:_problems,child:Text('查看失败平台 · '+failed.toString())),
            if(tv) TextButton(onPressed:_tvType,child:const Text('修改关键词')),
            if(run.hasMore) TextButton(onPressed:_next,child:const Text('继续加载')),
            if(source.isNotEmpty) TextButton(onPressed:()=>_choose(site:''),child:const Text('搜索全部平台')),
            if(source=='iptv') TextButton(onPressed:() async {
              await s.manageTv(context);
              if(current) await submit();
            },child:const Text('管理频道')),
            if(source=='douyin' && s.accountSites.containsKey(source))
              TextButton(onPressed:()=>s.manageSite(context,source),child:const Text('账号设置')),
            if(_webAvailable) TextButton(onPressed:_web,child:const Text('在平台网页搜索')),
            TextButton(onPressed:_scope,child:const Text('调整搜索范围')),
          ]),
        ])));
    }
    if(hosts) return _anchorList(matches);
    return _DirectoryPages(matches,_open,services:s,busy:run.busy,
        key:ValueKey((source,run.word,order,filter,field,offline,restricted)),
        order:order==LookupOrder.smart?RoomOrdering.read(store).order('search'):null,
        next:run.hasMore?_next:null);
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
    final value=await _TvEditor.of(s).askFor(context,s,hosts?'搜索主播':'搜索直播间',
      '输入关键词、房间号或直播链接',initial:query.text,limit:16384,share:true);
    if(!current || ticket!=version) return;
    remoteInput.requestFocus();
    if(value==null) return;
    _fill(value);
    if(value.trim().isNotEmpty) await submit();
  }

  Widget _input() {
    if(tv) return Row(children:[
      Expanded(child:_TvRow(draft.isEmpty?(hosts?'搜索主播':'关键词、房间号或直播链接'):draft,
        _tvType,focus:remoteInput,autofocus:true,icon:Icons.keyboard)),
      IconButton(tooltip:'粘贴',onPressed:()=>_paste(),icon:const Icon(Icons.content_paste)),
      if(draft.isNotEmpty) IconButton(tooltip:'清空',onPressed:() {
        query.clear();
        remoteInput.requestFocus();
      },icon:const Icon(Icons.close)),
      if(MediaQuery.sizeOf(context).width>=750) ...[
        _tvAction('手机输入',()=>_paste(phone:true)),
        const SizedBox(width:8),
        _tvAction('搜索',draft.isEmpty?_tvType:submit),
      ] else ...[
        IconButton(tooltip:'搜索',onPressed:draft.isEmpty?_tvType:submit,icon:const Icon(Icons.search)),
        IconButton(tooltip:'手机输入',onPressed:()=>_paste(phone:true),icon:const Icon(Icons.qr_code)),
      ],
    ]);
    final palette=Theme.of(context).colorScheme;
    return Row(children:[
      const BackButton(),
      Expanded(child:TextField(controller:query,focusNode:remoteInput,autofocus:!tv,
        autocorrect:false,textInputAction:TextInputAction.search,onSubmitted:(_)=>submit(),
        decoration:InputDecoration(hintText:hosts?'搜索主播':'搜索或粘贴链接',
            hintMaxLines:1,isDense:true,filled:true,fillColor:palette.surfaceContainerHighest,
            border:OutlineInputBorder(borderRadius:BorderRadius.circular(24),borderSide:BorderSide.none),
            contentPadding:const EdgeInsets.symmetric(horizontal:15,vertical:12),
            suffixIcon:draft.isEmpty?IconButton(tooltip:'粘贴并打开或搜索',
                onPressed:()=>_paste(),icon:const Icon(Icons.content_paste_outlined)):
                IconButton(tooltip:'清空输入',onPressed:() {
                  query.clear();
                  remoteInput.requestFocus();
                },icon:const Icon(Icons.close))))),
      IconButton(tooltip:'搜索',onPressed:draft.isEmpty?null:submit,icon:const Icon(Icons.search)),
    ]);
  }

  Future<void> _addresses() async {
    final list=run.addresses;
    final ticket=version;
    final selected=await _systemChoice(context,tv,'按编号打开',[
      for(final room in list) (names[room.id.source]??room.id.source)+' · '+room.id.value,
    ],info:'这些平台接受该编号格式，打开时再确认直播间是否存在。');
    if(current && selected!=null && ticket==version) await _open(list[selected]);
  }

  Widget _controls(List<Room> matches) {
    final failed=run.failures.length;
    final compact=MediaQuery.sizeOf(context).width<410;
    final scopeName=names[source]??'全部平台';
    final palette=Theme.of(context).colorScheme;
    Widget tab(String label,bool anchors) {
      final selected=anchors==hosts;
      return Semantics(selected:selected,child:TextButton(
        style:TextButton.styleFrom(minimumSize:const Size(44,44),
          padding:const EdgeInsets.symmetric(horizontal:10),
          backgroundColor:selected?palette.secondaryContainer:null,
          foregroundColor:selected?palette.onSecondaryContainer:palette.onSurfaceVariant),
        onPressed:()=>_choose(anchors:anchors),child:Text(label)));
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
        child:Row(children:[
          Flexible(child:SingleChildScrollView(scrollDirection:Axis.horizontal,
            child:Row(children:[tab('直播间',false),tab('主播',true)]))),
          const SizedBox(width:6),
          Flexible(child:Align(alignment:Alignment.centerRight,
              child:TextButton.icon(onPressed:_scope,icon:const Icon(Icons.tune,size:18),
                label:Text(scopeName,maxLines:1,overflow:TextOverflow.ellipsis),
                style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:7))))),
          IconButton(tooltip:'搜索选项 · '+order.label,onPressed:_options,
              icon:Icon(filter.isNotEmpty || !offline || order!=LookupOrder.smart?
                  Icons.filter_alt:Icons.more_horiz)),
          if(!tv && !compact) IconButton(tooltip:'手机输入',onPressed:()=>_paste(phone:true),
            icon:const Icon(Icons.qr_code)),
        ])),
      if(cellular) _notice('正在使用移动数据',action:'知道了',onTap:()=>setState(()=>cellular=false)),
      if(source=='iptv' && s.guide.playlists.length>1)
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final e in s.guide.playlists.entries)
            ChoiceChip(label:Text(e.value,maxLines:1,overflow:TextOverflow.ellipsis),
              selected:e.key==s.guide.popularKey,onSelected:(_) {
                s.guide.selectPopular(e.key);
                if(run.word.isNotEmpty) { unawaited(submit()); } else { _changed(); }
              }),
        ])),
      if(run.word.isEmpty && link==null && !locating)
        Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Row(children:[
          Expanded(child:Text(_coverage,maxLines:2,overflow:TextOverflow.ellipsis,
            style:TextStyle(fontSize:13,color:palette.onSurfaceVariant))),
          if(!tv && s.scanRoom!=null) IconButton(tooltip:'扫描直播间二维码',onPressed:_scan,
              icon:const Icon(Icons.qr_code_scanner)),
          if(!tv && compact) IconButton(tooltip:'手机输入',onPressed:()=>_paste(phone:true),
              icon:const Icon(Icons.qr_code)),
        ])),
      if(run.word.isNotEmpty) Padding(padding:const EdgeInsets.symmetric(horizontal:8),
        child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          Text(matches.length.toString()+(hosts?' 位主播':' 个直播间')),
          if(run.busy) Text(' · 剩余 '+run.pending.toString()+' 站'),
          if(failed>0) TextButton(onPressed:run.busy?null:_problems,child:Text(failed.toString()+' 站失败')),
          if(tv && history.isNotEmpty) TextButton(onPressed:() async {
            final items=List.of(history);
            final n=await _systemChoice(context,true,'最近搜索',[...items,'清空历史']);
            if(n==null || !current) return;
            if(n==items.length) { await _historyClear(); } else { _reuse(items[n]); }
          },child:const Text('最近搜索')),
          if(matches.isNotEmpty && run.addresses.isNotEmpty) TextButton(onPressed:_addresses,child:const Text('按编号打开')),
          if(_webAvailable) TextButton(onPressed:_web,child:const Text('网页搜索')),
          if(filter.isNotEmpty) InputChip(label:Text(filter),onDeleted:()=>setState(() {
            filter=''; pinned=const [];
          })),
          if(!hosts) IconButton(tooltip:'排序与标签',icon:const Icon(Icons.sort),onPressed:() async {
            final ids=matches.map((room)=>room.id.key).toSet();
            if(await _roomOrder(context,s,'search',ids,filter:filter,
                setFilter:(v,scope) { filter=v; field=scope; }) && mounted) {
              setState(() { pinned=const []; order=LookupOrder.smart; });
            }
          }),
          if(matches.isNotEmpty) IconButton(tooltip:'批量关注',icon:const Icon(Icons.playlist_add),
            onPressed:() async {
              await _organize(context,s,rooms:List.of(matches));
              _changed();
            }),
          if(!tv && s.scanRoom!=null) IconButton(tooltip:'扫描直播间二维码',onPressed:_scan,
              icon:const Icon(Icons.qr_code_scanner)),
          if(!tv && compact) IconButton(tooltip:'手机输入',onPressed:()=>_paste(phone:true),
              icon:const Icon(Icons.qr_code)),
        ]))),
      if(run.busy) const LinearProgressIndicator(minHeight:2),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final matches=_visible();
    final body=LayoutBuilder(builder:(ctx,bounds) {
      final height=bounds.maxHeight;
      return Column(children:[
        ConstrainedBox(constraints:BoxConstraints(maxHeight:height<180?height:height*.55),
          child:SingleChildScrollView(child:Column(children:[_input(),_controls(matches)]))),
        Expanded(child:_results(matches)),
      ]);
    });
    return tv?_TvLayout('搜索直播',body):Scaffold(body:SafeArea(child:body));
  }
}

/// Only normalized supported targets enter the picker. Ignore tracking links
/// beside a shared room and never expose signed playback URLs in the labels.
List<String> _roomInputs(Services s,String text) {
  final found=<Object,String>{};
  for(final pair in RoomShare.parse(text)) {
    if(s.catalog.all.any((site)=>site.id==pair.$2.id.source && site.capabilities.contains(Capability.playback))) {
      found[pair.$2.id]=pair.$1;
    }
  }
  for(final uri in s.extractLinks(text)) {
    if(found.length>=64) break;
    final value=uri.toString();
    final room=s.catalog.identify(value);
    if(room!=null && room.link?.scheme!='file') {
      found.putIfAbsent(room.id,()=>value);
    } else if(isShortRoomLink(uri)) {
      found.putIfAbsent(value,()=>value);
    }
  }
  if(found.isEmpty) {
    final room=s.catalog.identify(text);
    if(room!=null && room.link?.scheme!='file') return [text];
  }
  return found.values.toList(growable:false);
}

Future<String?> _selectInput(BuildContext context,Services s,List<String> choices) async {
  final names={for(final site in s.catalog.all) site.id:site.title};
  String title(String value) {
    final room=s.catalog.identify(value);
    final host=Uri.tryParse(value)?.host??'';
    if(room==null) return '直播短链接 · '+host;
    if(room.id.source=='direct') return '媒体直链 · '+host;
    return (names[room.id.source]??room.id.source)+' · '+room.name;
  }
  final n=await _systemChoice(context,s.televisionLayout,'选择要打开的直播间',[
    for(int i=0;i<choices.length;i++) (i+1).toString()+'  '+title(choices[i]),
  ]);
  return n==null?null:choices[n];
}
