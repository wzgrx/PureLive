part of '../astra_presentation.dart';

enum _RoomTool { translation,transcript,highlights,reload,decoder,gain,shot,timer,record,chat,more,chatOptions,
  switchRoom,quality,route,rewind,guide,metrics,mediaLink,publicPage,journal,records,settings }

extension _TelevisionTools on _Playing {
  Future<void> _tvTools({required bool danmaku}) async {
    if (_choosing || leaving || locked || floating || ModalRoute.of(context)?.isCurrent!=true) return;
    final id=room.id,visit=remoteGeneration;
    final s=widget.s;
    final output=session.active;
    final media=session.info;
    bool current()=>mounted && !leaving && !floating && !locked && room.id==id && visit==remoteGeneration;
    _hide?.cancel();
    _choosing=true;
    _RoomTool? selected;
    try {
      selected=await _roomSheet<_RoomTool>(context,Builder(builder:(ctx) {
        String ui(String label)=>ClientWords.of(ctx,label);
        void pick(_RoomTool action) {
          if (ModalRoute.isCurrentOf(ctx)==true) Navigator.pop(ctx,action);
        }
        if (danmaku) return _TelevisionChatControls(this);
        return _tvToolPanel(ctx,ui('播放工具'),[
          if (id.source=='iptv')
            _TvRow('查看节目单',()=>pick(_RoomTool.guide),translate:true,
              icon:Icons.calendar_month,autofocus:true,firstInPane:true)
          else if (!seekable) ...[
            _TvRow('弹幕列表',()=>pick(_RoomTool.transcript),translate:true,icon:AstraIcons.dan,autofocus:true,firstInPane:true),
            _TvRow('实时字幕与翻译',()=>pick(_RoomTool.translation),icon:Icons.subtitles_outlined),
            _TvRow('弹幕设置',()=>pick(_RoomTool.chat),translate:true,icon:AstraIcons.tune),
            _TvRow('醒目留言',()=>pick(_RoomTool.highlights),translate:true),
          ],
          _TvRow('刷新',()=>pick(_RoomTool.reload),translate:true,icon:AstraIcons.refresh,
              autofocus:seekable && id.source!='iptv',firstInPane:seekable && id.source!='iptv'),
          _TvRow('画质',()=>pick(_RoomTool.quality),translate:true,icon:AstraIcons.quality),
          _TvRow('线路',()=>pick(_RoomTool.route),translate:true,icon:AstraIcons.line),
          _TvRow('播放信息',()=>pick(_RoomTool.metrics),translate:true,icon:Icons.analytics_outlined),
          if (!seekable && s.operatingSystem=='android' && session.canChangeLiveDecoder)
            _TvRow(session.softwareForVisit?'恢复默认解码':'本次使用软件解码',()=>pick(_RoomTool.decoder),
                translate:true,icon:Icons.memory,value:ui('仅当前房间')),
          if (_offerRewind)
            _TvRow('直播回退',()=>pick(_RoomTool.rewind),translate:true,icon:_rewindMark),
          if (_linkAvailable) _TvRow('获取播放直链',()=>pick(_RoomTool.mediaLink),translate:true,icon:AstraIcons.line),
          if (!seekable) _TvRow('房间列表',()=>pick(_RoomTool.switchRoom),translate:true,icon:AstraIcons.grid),
          _TvRow('本房间音量增益',()=>pick(_RoomTool.gain),translate:true,value:(muted?ui('静音'):volume.round().toString()+'%')+' · '+_decibels(_trim),
              icon:muted?AstraIcons.sound:AstraIcons.soundActive),
          _TvRow('截取视频帧',()=>pick(_RoomTool.shot),translate:true,icon:AstraIcons.snapshot,enabled:session.active is VideoFrameReader,
              value:session.active is VideoFrameReader?null:ui('当前输出不支持')),
          if (!seekable && s.recorder.owner && room.link?.scheme!='file')
            _TvRow('录制',()=>pick(_RoomTool.record),translate:true,icon:AstraIcons.rec,
              value:ui(_states[s.recorder[id]?.phase]??'尚未开始')),
          _TvRow('定时关闭',()=>pick(_RoomTool.timer),translate:true,value:ui(_deadline==null?'未设置':'已设置')),
          if (s.library is RoomJournal && !const {'direct','file'}.contains(id.source))
            _TvRow('本房间观看日志',()=>pick(_RoomTool.journal),translate:true,icon:AstraIcons.recent),
          if (room.shareId.sharePage!=null && s.qr!=null)
            _TvRow('在手机上查看网页',()=>pick(_RoomTool.publicPage),translate:true,icon:Icons.qr_code),
          _TvRow('更多播放设置',()=>pick(_RoomTool.more),translate:true,icon:AstraIcons.prefs),
        ]);
      }),width:468,label:ClientWords.of(context,danmaku?'关闭弹幕设置':'关闭播放工具'));
    } finally {
      _choosing=false;
      if (current()) _armHide();
    }
    if (!current() || selected==null || ModalRoute.of(context)?.isCurrent!=true) return;
    _hide?.cancel();
    try {
      switch (selected) {
        case _RoomTool.translation: await _openTvTranslate();
        case _RoomTool.transcript:
          await _roomSheet<void>(context,_RoomTranscript(this),width:524,label:ClientWords.of(context,'关闭弹幕列表'));
        case _RoomTool.highlights: await _insights(1,true);
        case _RoomTool.reload: await _retry();
        case _RoomTool.decoder:
          if (session.canChangeLiveDecoder && identical(session.info,media) && identical(session.active,output)) {
            _advance.reset();
            await session.changeLiveDecoder();
          }
        case _RoomTool.quality: await _pickMedia(true);
        case _RoomTool.route: await _pickMedia(false);
        case _RoomTool.rewind: await _openRewind();
        case _RoomTool.guide: await _guideSheet();
        case _RoomTool.metrics: await _showMetrics();
        case _RoomTool.mediaLink: await _playbackLink();
        case _RoomTool.publicPage: await _visitRoom();
        case _RoomTool.switchRoom: await _chooseStation();
        case _RoomTool.gain: await _editTrim();
        case _RoomTool.shot: await _input.frame(authorized:current);
        case _RoomTool.timer: await _setTimer();
        case _RoomTool.record: await _recordPanel();
        case _RoomTool.journal: await _tvRoomJournal(context,s.library,room);
        case _RoomTool.chat: await _tvTools(danmaku:true);
        case _RoomTool.more: menu(RoomAction.more,advanced:true);
        case _RoomTool.chatOptions: menu(RoomAction.chatSettings,advanced:true);
        case _RoomTool.records || _RoomTool.settings: break;
      }
    } finally {
      if (current() && ModalRoute.of(context)?.isCurrent==true) {
        if (_cinemaFocus.canRequestFocus) _cinemaFocus.requestFocus();
        _armHide();
      }
    }
  }

  Future<void> _recordPanel() async {
    final source=room,s=widget.s,jobs=s.recorder;
    final player=session;
    bool current()=>mounted && !leaving && !floating && !locked && jobs.owner &&
        identical(player,session) && player.stage!=Stage.closing &&
        Recorder.matchesPlayerRoom(source,room) && Recorder.matchesPlayerRoom(source,player.room);
    RecordTask? settingsTask;
    final selected=await _roomSheet<_RoomTool>(context,StreamBuilder<void>(
      stream:jobs.changes,builder:(ctx,_) {
        final task=_roomTask(jobs,source);
        final active=task?.cancellable==true;
        final stamp=task?.controlStamp;
        final saving=task?.phase==RecordPhase.stopping;
        final text=task?.queued==true?'取消排队':active && task?.running!=true?'取消重试':
            active?'停止录制':task?.phase==RecordPhase.failed?'重新录制':'开始录制';
        return _tvToolPanel(ctx,ClientWords.of(ctx,'录制')+' · '+source.name,[
          Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:10),
            child:Text(ClientWords.of(ctx,saving?_savingLabel(jobs,task):task?.note??_states[task?.phase]??'尚未开始'),
              style:_tvMenuDetail(ctx))),
          _TvRow(saving?_savingLabel(jobs,task):text,() async {
            if (!current() || !ctx.mounted || ModalRoute.isCurrentOf(ctx)!=true ||
                !identical(_roomTask(jobs,source),task) || task?.controlStamp!=stamp || saving) return;
            try {
              if (active && task!=null) {
                jobs.stop(task);
              } else {
                await _requestRecording(s,source,session);
              }
            } catch (_) {
              if (ctx.mounted) notice(ctx,ClientWords.of(ctx,'录制操作失败，请检查输出位置'));
            }
          },translate:true,icon:active?AstraIcons.recActive:AstraIcons.rec,
              autofocus:!saving,firstInPane:!saving,enabled:!saving),
          _TvRow('本房间录制参数',(){
            if (!current() || !identical(_roomTask(jobs,source),task)) return;
            settingsTask=task;
            Navigator.pop(ctx,_RoomTool.settings);
          },translate:true,
              autofocus:saving,firstInPane:saving),
          _TvRow('录制中心',()=>Navigator.pop(ctx,_RoomTool.records),translate:true,icon:AstraIcons.record),
        ]);
      }),width:456,label:ClientWords.of(context,'关闭录制面板'));
    if (!current() || ModalRoute.isCurrentOf(context)!=true) return;
    if (selected==_RoomTool.settings) {
      bool valid()=>current() && identical(_roomTask(jobs,source),settingsTask);
      if (valid()) await _taskOptions(context,s,settingsTask?.room??source,current:valid);
    }
    if (selected==_RoomTool.records) {
      final next=await _browseRecordings(Navigator.of(context),s);
      if (next!=null && current() && ModalRoute.isCurrentOf(context)==true) await switchTo(next);
    }
  }
}

Widget _tvToolPanel(BuildContext context,String title,List<Widget> children)=>
  ColoredBox(color:_tvPanel,child:SingleChildScrollView(padding:const EdgeInsets.all(14),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Padding(padding:const EdgeInsets.fromLTRB(16,15,16,18),child:Text(title,
          style:_tvMenuHeading(context),maxLines:3,overflow:TextOverflow.ellipsis)),
      ...children,
      _TvRow('关闭',()=>Navigator.pop(context),translate:true),
    ])));

class _TelevisionChatControls extends StatefulWidget {
  const _TelevisionChatControls(this.player);
  final _Playing player;
  @override State<_TelevisionChatControls> createState()=>_TelevisionChatControlsState();
}

class _TelevisionChatControlsState extends State<_TelevisionChatControls> {
  _Playing get player=>widget.player;
  late final room=player.room.id;
  bool get valid=>mounted && player.mounted && !player.leaving && room==player.room.id;
  Library get store=>player.widget.s.library;

  void _refresh() {
    if (!valid) return;
    player._syncChatOptions();
    setState((){});
  }
  void _write(String key,Object value) {
    if (valid) _writeChat(context,store,{key:value},_refresh);
  }

  Widget _measure(String label,String key,double now,int from,int to,int divisions,
      String Function(double) describe) {
    final low=from.toDouble(),high=to.toDouble();
    final title=ClientWords.of(context,label);
    final value=now.clamp(low,high).toDouble();
    // Match the menu's label/value layout even with long translations.
    // The slider remains the single accessible control and owns its value.
    return Padding(padding:const EdgeInsets.fromLTRB(16,10,16,4),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        ExcludeSemantics(child:Wrap(spacing:12,runSpacing:4,
          alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,
          children:[
            Text(title,style:_tvMenuText(context)),
            Text(describe(value),style:_tvMenuDetail(context).copyWith(
                fontFeatures:const [ui.FontFeature.tabularFigures()])),
          ])),
        Semantics(label:title,child:Slider(min:low,max:high,divisions:divisions,value:value,
          activeColor:_tvInk,inactiveColor:const Color(0xff4d5970),
          semanticFormatterCallback:describe,
          onChanged:(v)=>_write(key,v))),
      ]));
  }

  @override
  Widget build(BuildContext context) {
    if (!valid) return _tvToolPanel(context,ClientWords.of(context,'房间已变化'),const []);
    final p=player;
    String percent(double x)=>(x*100).round().toString()+'%';
    return _tvToolPanel(context,ClientWords.of(context,'弹幕设置'),[
      _TvRow('显示弹幕',(){
        if (valid) { p._switchFlights();setState((){}); }
      },translate:true,icon:AstraIcons.dan,toggled:p.chat,autofocus:true,firstInPane:true),
      _TvRow('弹幕连接与重连',() async {
        if(valid)await _connectionPanel(context,store,tv:true,selected:p.conversation);
      },translate:true,icon:Icons.sync),
      _TvRow('弹幕样式模板',() async {
        if (valid && await _chooseLook(context,p.widget.s)) _refresh();
      },translate:true,icon:AstraIcons.tune),
      _measure('显示区域','danmakuArea',p._area,0,1,20,percent),
      _measure('弹幕字号','tvFont',p.font,10,60,50,(v)=>v.round().toString()+' px'),
      _measure('不透明度','danmakuOpacity',p._opacity,0,1,20,percent),
      _measure('弹幕速度','tvSpeed',p.speed,20,400,76,(v)=>v.round().toString()+' px/s'),
      _TvRow('弹幕描边',()=>_write('enableDanmakuStroke',!p._stroke),translate:true,toggled:p._stroke),
      if (p._stroke) _measure('描边宽度','danmakuFontBorder',
        DanmakuLook.readMetric(store,'danmakuFontBorder'),0,4,16,(v)=>v.toStringAsFixed(2)+' px'),
      _TvRow('画面显示弹幕列表',()=>_write('danmakuListEnabled',!p._listChat),translate:true,toggled:p._listChat),
      _TvRow('弹幕屏蔽',() async {
        if (!valid) return;
        await _roomSheet<void>(context,_Shield(p.widget.s,session:p.conversation,onChange:p._refreshMarks),
          width:490,label:ClientWords.of(context,'关闭弹幕屏蔽'));
        _refresh();
      },translate:true),
      _TvRow('更多弹幕选项',()=>Navigator.pop(context,_RoomTool.chatOptions),translate:true),
    ]);
  }
}

/// Reading the transcript never suspends chat reception or flying comments.
/// Freeze row positions, but immediately hide retracted or filtered messages.
class _RoomTranscript extends StatefulWidget {
  const _RoomTranscript(this.player);
  final _Playing player;
  @override State<_RoomTranscript> createState()=>_RoomTranscriptState();
}

class _RoomTranscriptState extends State<_RoomTranscript> {
  _Playing get player=>widget.player;
  late final channel=player.conversation;
  final scroll=ScrollController();
  final latest=FocusNode(debugLabel:'回到最新弹幕');
  ChatScrollback? frozen;
  List<ChatEvent> _visible()=>channel.messages.where(player._visibleMessage).toList().reversed.take(200).toList();

  void _pause() {
    if (mounted && player.mounted && player.conversation==channel && frozen==null) {
      setState(()=>frozen=channel.holdList(_visible()));
    }
  }

  void _resume() {
    if (!mounted) return;
    frozen?.release();
    setState(()=>frozen=null);
    if (scroll.hasClients) scroll.jumpTo(0);
    latest.requestFocus();
  }

  @override
  void dispose() {
    frozen?.release();
    scroll.dispose();
    latest.dispose();
    super.dispose();
  }

  // A gift copy with a fuller caption replaces its immutable event.
  // Keep the original focus and slot without reviving withdrawn rows or
  // comparing provider serials across different programmes.
  Object _slot(ChatEvent event)=>event.gift?.seriesKey??event;

  Widget _controls(BuildContext ctx,bool live) {
    final title=ClientWords.of(ctx,'弹幕列表');
    final caption=live?title:title+' · '+ClientWords.of(ctx,'已暂停滚动');
    return SingleChildScrollView(primary:false,child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Padding(padding:const EdgeInsets.all(12),child:Text(caption,style:_tvMenuHeading(ctx))),
        LayoutBuilder(builder:(ctx,box) {
          final back=_TvRow(_latestLabel(ctx,frozen?.unseen??0),_resume,focus:latest,
              autofocus:true,firstInPane:true);
          final toggle=_TvRow(live?'暂停滚动':'继续滚动',live?_pause:_resume,
              translate:true,selected:!live);
          if (box.maxWidth<_tvMenuUnit(ctx)*13+80) {
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[back,toggle]);
          }
          return Row(children:[Expanded(child:back),Expanded(child:toggle)]);
        }),
      ]));
  }

  @override
  Widget build(BuildContext context)=>ColoredBox(color:_tvPanel,
    child:_ChatSurface(revision:player.revision,builder:(ctx) {
      final held=frozen;
      if (!player.mounted || player.conversation!=channel || held!=null && !held.belongsTo(channel)) {
        return _tvToolPanel(ctx,ClientWords.of(ctx,'房间已变化'),const []);
      }
      final items=held==null?_visible():const <ChatEvent>[];
      final count=held?.length??items.length;
      final live=held==null;
      return Padding(padding:const EdgeInsets.all(12),child:LayoutBuilder(builder:(ctx,box)=>
        Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          ConstrainedBox(constraints:BoxConstraints(maxHeight:box.maxHeight*.50),
              child:_controls(ctx,live)),
          if (count==0) Expanded(child:Center(child:SingleChildScrollView(primary:false,child:Text(
            ClientWords.of(ctx,!player._masterChat?'已关闭弹幕接收':
                channel.state==ChatStatus.unavailable?'弹幕暂不可用':'等待新弹幕'),
            style:_tvMenuDetail(ctx)))))
          else Expanded(child:NotificationListener<ScrollStartNotification>(
            onNotification:(n) {
              if (n.dragDetails!=null && frozen==null) {
                WidgetsBinding.instance.addPostFrameCallback((_)=>_pause());
              }
              return false;
            },
            child:ListView.builder(controller:scroll,reverse:true,itemCount:count,itemBuilder:(_,i) {
              final current=held==null?items[i]:held[i];
              final event=current??const ChatEvent(ChatKind.system,'');
              final visible=current!=null && player._visibleMessage(current);
              final key=current==null?ValueKey((held,i)):ObjectKey(_slot(current));
              final name=visible && player.showNames?event.author:'';
              final giftText=visible?_chatPresentationText(ctx,event,player.room,player.showNames):null;
              final price=visible?event.gift?.displayValue(asYuan:player._gifts.yuan)??'':'';
              final badge=visible && player.showNames && event.badge.isNotEmpty;
              final rank=visible && player.showNames ? event.userLevel??0 : 0;
              final medal=badge && (event.fansLevel??0)>0
                  ? event.badge+' '+event.fansLevel.toString():event.badge;
              return Padding(key:key,padding:const EdgeInsets.symmetric(vertical:3),
                child:Material(color:const Color(0xff242e40),borderRadius:BorderRadius.circular(10),
                child:InkWell(focusColor:_tvActiveColor(ctx),borderRadius:BorderRadius.circular(10),
                  onFocusChange:(on) { if (on && frozen==null) _pause(); },
                  onTap:visible?(){
                    _pause();
                    if (!player._visibleMessage(event) || frozen?.remaining.contains(event)!=true) return;
                    final details=[if (rank>0) 'Lv.'+rank.toString(),if (badge) medal,
                        giftText??event.text,if (price.isNotEmpty) price];
                    _systemChoice(ctx,true,name.isEmpty?ClientWords.of(ctx,'弹幕'):name,
                        [ClientWords.of(ctx,'关闭')],info:details.join(' · '));
                  }:null,
                  child:Padding(padding:const EdgeInsets.symmetric(vertical:13,horizontal:14),
                    child:Text.rich(TextSpan(children:[
                      if (rank>0) TextSpan(text:'Lv.'+rank.toString()+'  ',
                        style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700,color:Color(0xffb8d8ff))),
                      if (badge) WidgetSpan(alignment:ui.PlaceholderAlignment.middle,
                        child:_ChatMedal(player.room.id.source,event)),
                      if (name.isNotEmpty) TextSpan(text:name+'  ',style:const TextStyle(
                        fontWeight:FontWeight.w600,color:Color(0xffa9caff))),
                      if (visible) _chatContent(event,player.widget.s.covers,textOnly:player._plainChat,size:21,giftText:giftText)
                      else TextSpan(text:ClientWords.of(ctx,'消息已移除')),
                      if (price.isNotEmpty) TextSpan(text:'  '+price,style:const TextStyle(
                          fontWeight:FontWeight.w500,color:_tvSoft,fontSize:16)),
                    ]),maxLines:4,overflow:TextOverflow.ellipsis,
                        style:const TextStyle(color:_tvInk,fontSize:18,height:1.4))))));
            }))),
          _TvRow('关闭',()=>Navigator.pop(ctx),translate:true),
        ])));
    }));
}

extension _TvPlaybackBar on _Playing {
  void _focusLiveBar() {
    _reveal();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controls && !locked && !leaving && !seekable &&
          ModalRoute.of(context)?.isCurrent==true && _livePlay.context!=null) {
        _livePlay.requestFocus();
      }
    });
  }

  Widget _televisionBar() {
    final (:quality,:line,:ready)=_streamLabels;
    final saved=FollowIdentity.followed(widget.s.library,room),paused=session.stage==Stage.paused;
    Widget item(String text,IconData glyph,VoidCallback? run,{FocusNode? node,bool selected=false}) {
      return Builder(builder:(ctx)=>Padding(padding:const EdgeInsets.symmetric(horizontal:4),
        child:TextButton.icon(focusNode:node,
          onFocusChange:(value){
            if (!value) return;
            _armHide();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted && ModalRoute.of(ctx)?.isCurrent==true) {
                Scrollable.ensureVisible(ctx,alignment:.5);
              }
            });
          },
          onPressed:run,icon:Icon(glyph,size:22),
          label:ConstrainedBox(constraints:const BoxConstraints(maxWidth:230),child:Text(text,
            style:const TextStyle(fontSize:17,fontWeight:FontWeight.w600),maxLines:1,overflow:TextOverflow.ellipsis)),
          style:TextButton.styleFrom(foregroundColor:_tvInk,disabledForegroundColor:_tvSoft,
            backgroundColor:selected?_tvActiveColor(ctx):const Color(0xbb171d27),
            minimumSize:const Size(64,50),padding:const EdgeInsets.symmetric(horizontal:15),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))).copyWith(
              side:WidgetStateProperty.resolveWith((states)=>BorderSide(
                color:!_tvMenuOpen && states.contains(WidgetState.focused)?Colors.white:Colors.transparent,width:2,
                strokeAlign:BorderSide.strokeAlignInside))))));
    }
    return DecoratedBox(decoration:const BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,
        colors:[Colors.transparent,Color(0xa8000000),Color(0xcc000000)])),
      child:SafeArea(top:false,minimum:const EdgeInsets.fromLTRB(12,12,12,10),
        child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,key) {
          if (key.logicalKey==LogicalKeyboardKey.arrowUp && key is! KeyUpEvent) {
            _cinemaFocus.requestFocus();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },child:LayoutBuilder(builder:(_,box)=>SingleChildScrollView(scrollDirection:Axis.horizontal,
          child:ConstrainedBox(constraints:BoxConstraints(minWidth:box.maxWidth),
            child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
              item(paused?'播放':'暂停',paused?AstraIcons.play:AstraIcons.playActive,
                ()=>menu(RoomAction.playPause),node:_livePlay),
              item(quality,AstraIcons.quality,ready?()=>menu(RoomAction.quality):null),
              item(line,AstraIcons.line,ready?()=>menu(RoomAction.lines):null),
              item('弹幕',chat?AstraIcons.danActive:AstraIcons.dan,()=>menu(RoomAction.toggleChat),selected:chat),
              item('翻译',Icons.subtitles_outlined,()=>menu(RoomAction.translateMenu),
                  node:_liveTranslate,selected:_tr.activeListenable.value),
              item(saved?'已关注':'关注',saved?AstraIcons.heartActive:AstraIcons.heart,follow,selected:saved),
              item('刷新',AstraIcons.refresh,()=>menu(RoomAction.refresh)),
              if (_offerRewind) item(ClientWords.of(context,'直播回退'),_rewindMark,_openRewind,
                  selected:_rewindComments.delayed),
              item('房间列表',AstraIcons.grid,_chooseStation),
              item('更多设置',AstraIcons.prefs,()=>menu(RoomAction.more)),
            ])))))));
  }
}
