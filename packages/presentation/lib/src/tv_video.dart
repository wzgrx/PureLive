part of '../astra_presentation.dart';

enum _FilmDestination { play,parts,related,author,account }
typedef _FilmResult=({_FilmDestination destination,Room clip});

String _filmFailure(Object error)=>error is Failure?error.description:'读取失败，请稍后重试';

/// The target of a write never changes while the confirmation is on screen.
Future<bool> _confirmFilm(BuildContext context,FilmLibrary api,int viewer,FilmAction action,
    String subject,String title,{String target='',String? label,String? detail}) async {
  if (viewer!=api.generation) {
    notice(context,ClientWords.of(context,'账号已切换，请重新打开'));
    return false;
  }
  final verb=ClientWords.of(context,label??action.title);
  final choice=await _systemChoice(context,true,verb+' · '+title,[ClientWords.of(context,'取消'),verb],
    info:detail??switch(action){
      FilmAction.coin=>'将从当前哔哩哔哩账号扣除 1 枚硬币。投币后不可撤回。',
      FilmAction.forget || FilmAction.forgetSeason=>ClientWords.of(context,'仅移除当前账号中这条云历史，保留原视频和本机记录。'),
      FilmAction.removeLater=>'仅从当前账号的稍后再看列表移除，保留原视频。',
      _=>ClientWords.of(context,'此操作会同步到当前哔哩哔哩账号。'),
    });
  if (!context.mounted || choice!=1 || ModalRoute.of(context)?.isCurrent!=true) return false;
  try {
    await api.change(action,subject,viewer,target:target);
    if (context.mounted && viewer==api.generation) notice(context,ClientWords.of(context,'已完成')+' · '+verb);
    return viewer==api.generation;
  } catch (e) {
    if (context.mounted) notice(context,_filmFailure(e));
    return false;
  }
}

class _FilmPage extends StatefulWidget {
  const _FilmPage(this.services,this.api,this.viewer,this.room,{this.progress,
      this.choosePart=false,required this.inLater,required this.onChanged});
  final bool choosePart;
  final ValueChanged<FilmAction> onChanged;
  final Services services;
  final FilmLibrary api;
  final int viewer;
  final Room room;
  final bool inLater;
  final VideoBookmark? progress;
  @override
  State<_FilmPage> createState()=>_FilmPageState();
}

class _FilmPageState extends State<_FilmPage> {
  FilmInfo? info;
  FilmRelation? relation;
  String? problem,accountProblem;
  bool loading=false,busy=false;
  late bool later=widget.inLater;
  FilmLibrary get api=>widget.api;
  String get bv=>TrackId.parse(widget.room)!.$1;
  bool get current=>mounted && widget.viewer==api.generation;
  Room get clip=>info?.clip??widget.room;
  bool get active=>current && !busy && !loading;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!current || loading || busy) return;
    setState(() { loading=true;problem=null; });
    try {
      final value=await api.film(bv);
      if (!current) return;
      setState(()=>info=value);
      await _readAccount();
    } catch (e) {
      if (current) setState(()=>problem=_filmFailure(e));
    } finally {
      if (mounted) setState(()=>loading=false);
    }
  }

  Future<void> _readAccount() async {
    if (!current) return;
    try {
      final state=await api.relation(bv);
      if (current) setState(() { relation=state;accountProblem=null; });
    } catch (e) {
      if (current) setState(() { relation=null;accountProblem=_filmFailure(e); });
    }
  }

  void _leave(_FilmDestination where) {
    if (!busy && current) Navigator.pop<_FilmResult>(context,(destination:where,clip:clip));
  }

  Future<void> _act(FilmAction action) async {
    if (!active || info==null) return;
    setState(()=>busy=true);
    try {
      final ok=await _confirmFilm(context,api,widget.viewer,action,info!.aid,clip.title);
      if (!current) return;
      if (ok) {
        widget.onChanged(action);
        if (action==FilmAction.later) later=true;
        if (action==FilmAction.removeLater) later=false;
      }
      if (action!=FilmAction.later && action!=FilmAction.removeLater) await _readAccount();
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  Future<void> _collect() async {
    if (!active || info==null) return;
    setState(()=>busy=true);
    try {
      final folders=await api.collections(info!.aid);
      if (!current || ModalRoute.of(context)?.isCurrent!=true) return;
      if (folders.isEmpty) {notice(context,'请先在哔哩哔哩创建收藏夹');return;}
      final chosen=await showDialog<FilmCollection>(context:context,builder:(ctx)=>Dialog(
        backgroundColor:_tvPanel,child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:570),
        child:ListView.builder(shrinkWrap:true,itemCount:folders.length+2,itemBuilder:(_,index) {
          if (index==0) return Padding(padding:const EdgeInsets.all(16),
              child:AstraText('选择收藏夹',style:_tvMenuHeading(ctx)));
          if (index>folders.length) return _TvRow('返回',()=>Navigator.pop(ctx),translate:true);
          final item=folders[index-1];
          return _TvRow(item.title,()=>Navigator.pop(ctx,item),autofocus:index==1,
            firstInPane:index==1,wrapTitle:true,selected:item.contains,
            value:ClientWords.of(ctx,item.contains?'已收藏 · 移出':'加入收藏夹'));
        }))));
      if (!current || chosen==null) return;
      final action=chosen.contains?FilmAction.unsave:FilmAction.save;
      final ok=await _confirmFilm(context,api,widget.viewer,action,info!.aid,clip.title,
        target:chosen.id,detail:'仅更改当前账号中的「'+chosen.title+'」，其他收藏夹保持原样。');
      if (!current) return;
      if (ok) widget.onChanged(action);
      await _readAccount();
    } catch (e) {
      if (current) notice(context,_filmFailure(e));
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  void _comments() {
    if (info==null || !current || busy) return;
    Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>
      _FilmDiscussion(api,widget.viewer,info!.aid,clip.title)));
  }

  Widget _overview() {
    final data=info;
    return DecoratedBox(decoration:BoxDecoration(color:_tvPanel,borderRadius:BorderRadius.circular(16)),
      child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
      Center(child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:260),
        child:AspectRatio(aspectRatio:16/9,child:ClipRRect(borderRadius:BorderRadius.circular(14),
          child:_VisibleCover(widget.services.covers,clip.cover,720))))),
      const SizedBox(height:14),
      Text(clip.title,maxLines:3,overflow:TextOverflow.ellipsis,
        style:_tvMenuHeading(context)),
      const SizedBox(height:6),
      Text([clip.name,if (data!=null) data.figures].where((s)=>s.isNotEmpty).join('   ·   '),
        style:_tvMenuDetail(context)),
      if (data!=null && data.summary.isNotEmpty) _TvRow('视频简介',()=>_systemChoice(context,true,clip.title,
        [ClientWords.of(context,'返回')],info:data.summary),value:ClientWords.of(context,'查看全文'),translate:true),
      if (loading || busy) const LinearProgressIndicator(minHeight:2),
      if (problem!=null) _TvRow('重新读取视频',_load,value:problem,enabled:!loading,translate:true),
      if (accountProblem!=null) _TvRow('平台账号',()=>_leave(_FilmDestination.account),translate:true,value:accountProblem,enabled:!busy),
    ])));
  }

  Widget _controls() {
    final state=relation,meta=info;
    final resume=meta==null?widget.progress:meta.reconcile(widget.progress);
    final missing=widget.choosePart || widget.progress!=null && resume==null;
    final start=resume?.resume(widget.room);
    return Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (!missing && resume!=null && resume.resumable) _TvRow('继续播放',(){
        if (!busy && current) Navigator.pop<_FilmResult>(context,
            (destination:_FilmDestination.play,clip:resume.resume(widget.room)));
      },value:(meta?.partIds==null?'':'P'+resume.page.toString()+' · ')+
          _duration(Duration(milliseconds:resume.positionMs)),
          icon:AstraIcons.play,autofocus:true,enabled:!busy,translate:true),
      if (!missing) _TvRow(resume?.resumable==true?'从头播放':'播放',(){
        if (busy || !current) return;
        Navigator.pop<_FilmResult>(context,(destination:_FilmDestination.play,
            clip:start==null?widget.room:start.videoAtStart()));
      },translate:true,icon:AstraIcons.play,autofocus:resume?.resumable!=true,enabled:!busy),
      if (missing || meta!=null && meta.parts>1) _TvRow('选择分集',()=>_leave(_FilmDestination.parts),
          icon:AstraIcons.grid,autofocus:missing,wrapTitle:true,
          value:missing?'上次观看的分集已变化，请重新选择':'共 '+meta!.parts.toString()+' 集',
          enabled:!busy,translate:true),
      if (meta!=null) ...[
        _TvRow('评论',_comments,translate:true,icon:AstraIcons.discussion,enabled:!busy),
        _TvRow(state?.liked==true?'取消点赞':'点赞',
            ()=>_act(state?.liked==true?FilmAction.unlike:FilmAction.like),
            selected:state?.liked==true,enabled:active && state!=null),
        _TvRow('投币',()=>_act(FilmAction.coin),enabled:active && state!=null && state.coins<2,
            value:state==null?null:'已投 '+state.coins.toString()+' 枚',translate:true),
        _TvRow(state?.saved==true?'管理收藏':'收藏',_collect,icon:AstraIcons.heart,
            selected:state?.saved==true,enabled:active),
        _TvRow(later?'移出稍后再看':'稍后再看',()=>_act(later?FilmAction.removeLater:FilmAction.later),
            icon:AstraIcons.recent,enabled:active),
      ],
      if (clip.userId.isNotEmpty) _TvRow('创作者空间',()=>_leave(_FilmDestination.author),
          value:clip.name,enabled:!busy,translate:true),
      _TvRow('相关推荐',()=>_leave(_FilmDestination.related),enabled:!busy,translate:true),
      _TvRow('返回',()=>Navigator.pop(context),translate:true,enabled:!busy),
    ]);
  }

  @override
  Widget build(BuildContext context)=>_TvLayout('视频详情',LayoutBuilder(builder:(_,box) {
    if (!current) return _TvRow('账号已更换 · 返回列表',()=>Navigator.pop(context),autofocus:true,translate:true);
    if (box.maxWidth<680) return SingleChildScrollView(child:Column(children:[
      _overview(),const SizedBox(height:10),_controls()]));
    return Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Expanded(flex:6,child:SingleChildScrollView(primary:false,child:_overview())),
      const SizedBox(width:24),
      Expanded(flex:5,child:SingleChildScrollView(primary:false,child:_controls())),
    ]);
  }),translate:true);
}
