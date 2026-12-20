part of '../astra_presentation.dart';

String _filmCommentTime(DateTime? time) {
  if (time==null) return '';
  final local=time.toLocal();
  String pair(int v)=>v.toString().padLeft(2,'0');
  return [local.year.toString(),pair(local.month),pair(local.day)].join('-')+
      ' '+pair(local.hour)+':'+pair(local.minute);
}

class _FilmDiscussion extends StatefulWidget {
  const _FilmDiscussion(this.api,this.viewer,this.aid,this.title,{this.root,this.panel=false});
  final FilmLibrary api;
  final int viewer;
  final String aid,title;
  final FilmComment? root;
  final bool panel;
  @override
  State<_FilmDiscussion> createState()=>_FilmDiscussionState();
}

class _FilmDiscussionState extends State<_FilmDiscussion> {
  final rows=<String,FilmComment>{};
  final scroll=ScrollController();
  final more=FocusNode(debugLabel:'加载评论');
  final first=FocusNode(debugLabel:'当前评论排序');
  bool hot=true,loading=false,writing=false;
  int request=0;
  int? page=1;
  String? error;
  bool get current=>mounted && widget.api.generation==widget.viewer;
  bool get thread=>widget.root!=null;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }
  @override
  void dispose() {
    request++;
    scroll.dispose();
    first.dispose();
    more.dispose();
    super.dispose();
  }
  void _order(bool popular) {
    if ((popular==hot && error==null) || writing || !current) return;
    hot=popular;
    page=1;
    rows.clear();
    if (scroll.hasClients) scroll.jumpTo(0);
    unawaited(_read());
  }
  Future<void> _read() async {
    final next=page;
    if (!current || next==null) return;
    final ticket=++request;
    final follow=more.hasFocus && next>1;
    setState(() { loading=true;error=null; });
    try {
      final part=await widget.api.discussion(widget.aid,hot:hot,page:next,root:widget.root?.id);
      if (!current || request!=ticket) return;
      final start=rows.length;
      for (final row in part.rows) { rows.putIfAbsent(row.id,()=>row); }
      page=rows.length==start?null:part.next;
      if (follow && more.hasFocus && start<rows.length) {
        _jump=start;
      }
    } catch (e) {
      if (current && request==ticket) error=_filmFailure(e);
    } finally {
      if (mounted && request==ticket) setState(()=>loading=false);
    }
  }

  int? _jump;
  Future<void> _item(FilmComment row) async {
    if (!current || writing) return;
    final canOpen=!thread && row.replies>0;
    final action=row.liked?FilmAction.withdraw:FilmAction.applaud;
    final choice=await _systemChoice(context,true,row.author,[
      '返回',if (canOpen) '查看回复（'+row.replies.toString()+'）',action.title,
    ],info:row.content);
    if (!current || choice==null || choice==0) return;
    if (canOpen && choice==1) {
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>_FilmDiscussion(
        widget.api,widget.viewer,widget.aid,widget.title,root:row)));
      return;
    }
    setState(()=>writing=true);
    try {
      final yes=await _confirmFilm(context,widget.api,widget.viewer,action,
        widget.aid,row.author,target:row.id,detail:row.content);
      if (!current || !yes || rows[row.id]!=row) return;
      rows[row.id]=(id:row.id,author:row.author,content:row.content,time:row.time,
        likes:row.liked?math.max(0,row.likes-1):row.likes+1,replies:row.replies,
        pinned:row.pinned,liked:!row.liked);
    } finally {
      if (mounted) setState(()=>writing=false);
    }
  }

  Widget _row(FilmComment row,int index) {
    final details=[
      if (row.pinned) '置顶',_filmCommentTime(row.time),
      (row.liked?'已赞 ':'赞 ')+row.likes.toString(),
      if (!thread && row.replies>0) row.replies.toString()+' 条回复',
    ].where((s)=>s.isNotEmpty).join('   ·   ');
    final jump=_jump==index && more.hasFocus;
    if (jump) _jump=null;
    return Padding(key:ValueKey(row.id),padding:const EdgeInsets.only(bottom:10),
      child:Material(color:_tvPanel,borderRadius:BorderRadius.circular(12),
        child:InkWell(autofocus:jump,borderRadius:BorderRadius.circular(12),focusColor:_tvActiveColor(context),
        onTap:()=>_item(row),child:Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(row.author,maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(fontWeight:FontWeight.w600,color:_tvInk,fontSize:18)),
            const SizedBox(height:6),
            Text(row.content,maxLines:4,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:_tvInk,fontSize:18,height:1.4)),
            const SizedBox(height:6),
            Text(details,style:const TextStyle(color:_tvSoft,fontSize:15)),
          ])))));
  }

  @override
  Widget build(BuildContext context) {
    final parent=widget.root,items=rows.values.toList(growable:false);
    if (!current) return _TvLayout('评论',_TvRow('账号已切换 · 返回',()=>Navigator.pop(context),autofocus:true,translate:true),translate:true);
    final body=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          if (!thread) ...[
            Expanded(child:_TvRow('热门',()=>_order(true),translate:true,autofocus:true,focus:first,selected:hot)),
            Expanded(child:_TvRow('最新',()=>_order(false),translate:true,selected:!hot)),
          ],
          Expanded(child:_TvRow('返回',()=>Navigator.pop(context),translate:true,autofocus:thread)),
        ]),
        if (loading || writing) const LinearProgressIndicator(minHeight:2),
        Expanded(child:ListView.builder(controller:scroll,padding:const EdgeInsets.symmetric(vertical:10),
          itemCount:items.length+(parent==null?0:1)+1,itemBuilder:(_,i) {
            if (parent!=null && i==0) return _TvRow(parent.author+' · '+parent.content,()=>
              _systemChoice(context,true,parent.author,['返回回复'],info:parent.content));
            final index=i-(parent==null?0:1);
            if (index<items.length) return _row(items[index],index);
            if (error!=null || page!=null) return _TvRow(
              loading?'正在读取…':error==null?'加载更多':'重新读取',()=>unawaited(_read()),
              value:error,enabled:!loading && !writing,focus:more);
            return _TvRow(items.isEmpty?'暂无可见评论':'已显示全部 · 返回顶部',() {
              scroll.jumpTo(0);
              if (!thread) first.requestFocus();
            });
          })),
      ]);
    if (widget.panel) return ColoredBox(color:_tvPanel,child:Padding(padding:const EdgeInsets.all(12),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Padding(padding:EdgeInsets.all(12),child:AstraText('视频评论',
          style:TextStyle(color:_tvInk,fontSize:20,fontWeight:FontWeight.w600))),
        Expanded(child:body),
      ])));
    return _TvLayout((thread?'评论回复':'视频评论')+' · '+widget.title,body);
  }
}

extension _PlayerDiscussion on _Playing {
  Future<void> _filmComments() async {
    final key=TrackId.parse(room);
    final media=session.info;
    final track=media?.annotations;
    final article=track?.discussionId??'';
    if (!mounted || _choosing || leaving || locked || floating ||
        (key==null && article.isEmpty) || track?.current==false) return;
    final source=widget.s.catalog.lookup('replay',Capability.replay) as OnDemandSource;
    final api=source.films,viewer=api.generation,id=room.id;
    final toolbar=timeline.currentState;
    _choosing=true;
    _hide?.cancel();
    try {
      final data=article.isEmpty?await api.film(key!.$1):null;
      if (!mounted || leaving || room.id!=id || viewer!=api.generation ||
          !identical(media,session.info) || track?.current==false ||
          ModalRoute.of(context)?.isCurrent!=true) return;
      await _roomSheet<void>(context,_FilmDiscussion(api,viewer,data?.aid??article,data?.clip.title??room.title,panel:true),
        width:500,label:'关闭视频评论');
    } catch (e) {
      if (mounted && !leaving && room.id==id) notice(context,_filmFailure(e));
    } finally {
      _choosing=false;
      if (mounted && !leaving && room.id==id) {
        if (widget.s.televisionLayout && !locked && !floating && ModalRoute.of(context)?.isCurrent==true) {
          _reveal();
          this._returnToVideoButton(toolbar,toolbar?._commentButton);
        }
        _armHide();
      }
    }
  }
}
