part of '../astra_presentation.dart';

/// Shares the room's title slot. A part is more useful than an uploader
/// name on TV. The portrait app bar keeps its existing two text lines.
class _PartHeading extends StatelessWidget {
  const _PartHeading(this.room,this.clock,{this.byline=false,this.tv=false});
  final Room room;
  final VideoTextClock clock;
  final bool byline,tv;

  @override
  Widget build(BuildContext context)=>StreamBuilder<void>(
    stream:clock.changes,
    builder:(ctx,_)=>LayoutBuilder(builder:(ctx,box) {
      final show=room.id.value.startsWith('episode:')?room.name.trim():clock.archiveTitle.trim();
      final part=room.title.trim();
      final title=byline?room.name:part.isNotEmpty?part:show.isNotEmpty?show:room.name;
      final nameStyle=byline?Theme.of(ctx).textTheme.bodySmall:
          TextStyle(color:Colors.white,fontSize:tv?(box.maxWidth>=800?23:19):16,
              fontWeight:tv?FontWeight.w700:FontWeight.w500);
      final metricStyle=byline?Theme.of(ctx).textTheme.bodySmall:
          TextStyle(color:Colors.white70,fontSize:tv?17:13,fontFeatures:const [ui.FontFeature.tabularFigures()]);
      final scaler=MediaQuery.textScalerOf(ctx);
      final count=clock.online;
      final watching=count==null?'':ClientWords.of(ctx,'在线')+' '+count.toString();
      // Reserve space for the whole number or omit it visually. Never
      // truncate a count or shrink the adjacent player buttons.
      var countWidth=0.0;
      if (watching.isNotEmpty) {
        final painter=TextPainter(text:TextSpan(text:watching,
            style:DefaultTextStyle.of(ctx).style.merge(metricStyle)),maxLines:1,
            textScaler:scaler,textDirection:Directionality.of(ctx))..layout();
        countWidth=painter.width.ceilToDouble()+12;
        painter.dispose();
      }
      final showCount=countWidth>0 && countWidth+scaler.scale(byline?54:96)<=box.maxWidth;
      final remaining=box.maxWidth-(showCount?countWidth:0.0);
      final series=!byline && show.isNotEmpty && show!=title && !title.startsWith(show);
      final prefix=series && remaining>=scaler.scale(tv?350:270);
      final spoken=[if (series) show,title,if (watching.isNotEmpty) watching]
          .where((item)=>item.isNotEmpty).join(' · ');
      return Semantics(label:spoken,excludeSemantics:true,child:Row(children:[
        if (prefix) ...[
          ConstrainedBox(constraints:BoxConstraints(maxWidth:remaining*.38),
            child:Text(show,maxLines:1,overflow:TextOverflow.ellipsis,style:nameStyle)),
          Text(' · ',style:nameStyle),
        ],
        Expanded(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,style:nameStyle)),
        if (showCount) Padding(padding:const EdgeInsetsDirectional.only(start:10),
          child:Text(watching,style:metricStyle,maxLines:1,softWrap:false)),
      ]));
    }),
  );
}

extension _VideoTextControls on _Playing {
  // This ephemeral list never enters live statistics, storage or gift queues.
  // When a seek resets it, the independent local history remains intact.
  void _addTranscriptRow(ChatEvent event) {
    if (_videoTranscript.isEmpty) {
      _videoTranscript.addAll(conversation.messages.where((e)=>e.kind==ChatKind.local));
    }
    while (_videoTranscript.length>=conversation.capacity) { _videoTranscript.removeFirst(); }
    _videoTranscript.add(event);
    if (_transcriptQueued) return;
    _transcriptQueued=true;
    scheduleMicrotask(() {
      _transcriptQueued=false;
      if (mounted && !leaving && _videoTranscript.isNotEmpty) revision.value++;
    });
  }

  void _dropVideoText() {
    if (_videoText!=null && mounted && !leaving) {
      _overlayRelay?.clear();
      _flight.currentState?._resetFlights();
      _portraits.currentState?.clear();
    }
    _videoText?.close();
    _videoText=null;
    _videoRows.clear();
    _videoTranscript.clear();
  }

  void _syncVideoText() {
    if (!mounted || leaving) return;
    final source=session.info?.timedText;
    final clock=session.replay;
    if (clock==null || source==null) {
      _dropVideoText();
      return;
    }
    if (!identical(_videoText?.clock,clock) || !identical(_videoText?.source,source)) {
      _dropVideoText();
      _videoText=VideoTextClock(clock,source,widget.s.library,
        language:ui.PlatformDispatcher.instance.locale.toLanguageTag(),
        expire:(now){
          if (!mounted || leaving || _videoRows.isEmpty || !identical(session.replay,clock)) return;
          if (_videoRows.first.$1+7400>now) return;
          while (_videoRows.isNotEmpty && _videoRows.first.$1+7400<=now) { _videoRows.removeFirst(); }
          revision.value++;
        },
        present:(message){
          if (!mounted || leaving || input.isClosed || !identical(session.replay,clock) ||
              !identical(session.info?.timedText,source) || _videoText?.current!=true ||
              !chat || !_masterChat) return;
          final event=ChatEvent(ChatKind.text,message.text,id:'video.'+message.key,color:message.color);
          if (conversation.filter?.accepts(event)==false) return;
          _addTranscriptRow(event);
          input.add(_ChatPaint(event,null));
          if (_listChat) {
            _videoRows.add((message.atMs,event));
            while (_videoRows.length>64) { _videoRows.removeFirst(); }
          }
        },
        resetScreen:(){
          if (!mounted || leaving || !identical(session.replay,clock)) return;
          _dropPress();
          _overlayRelay?.clear();
          _flight.currentState?._resetFlights();
          _portraits.currentState?.clear();
          conversation.filter?.resetDuplicates();
          if (_videoRows.isNotEmpty || _videoTranscript.isNotEmpty) {
            _videoTranscript.clear();
            _videoRows.clear();
            revision.value++;
          }
        },
      );
    }
    _videoText!.configure(
      visible:!_minimized && (!_hidden || floating) && !_onlySound &&
          (session.stage==Stage.playing || session.stage==Stage.paused ||
              session.stage==Stage.buffering),
      playing:session.stage==Stage.playing,buffering:session.stage==Stage.buffering,
      portraitHidden:!floating && _upright && _portraitChat=='hidden',
      globalChat:chat && _masterChat && (!floating || widget.s.library.preference('pipChat')!=false));
  }

  void _setVideoComments(VideoTextClock text,bool enabled) {
    if (!mounted || !identical(_videoText,text) || !text.current) return;
    if (enabled && !text.globalChat) {
      notice(context,ClientWords.of(context,'请先在弹幕设置中开启画面弹幕'));
      return;
    }
    text.enableComments(enabled);
    _reveal();
  }

  void _returnToVideoButton(_TimelineControlsState? controls,FocusNode? trigger) {
    if (!widget.s.televisionLayout) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || leaving || floating || locked || ModalRoute.of(context)?.isCurrent!=true) return;
      if (controls!=null && controls.mounted && identical(controls,timeline.currentState) &&
          trigger!=null && trigger.context!=null && trigger.canRequestFocus) {
        trigger.requestFocus();
      } else {
        _cinemaFocus.requestFocus();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _videoOptions() async {
    final text=_videoText;
    if (text==null || text.closed || locked || floating || leaving || _textPanel) return;
    final toolbar=timeline.currentState;
    final trigger=toolbar?.textTrigger;
    _textPanel=true;
    _episodeIntent++;
    timeline.currentState?.cancel();
    _hide?.cancel();
    try {
      final title=text.hasCaptions?'字幕与视频弹幕':'视频弹幕';
      final sheet=_PlaybackChoices(title,_TextOptions(text,television:widget.s.televisionLayout,
          comments:(enabled)=>_setVideoComments(text,enabled),
          switchGlobal:(){
            if (!mounted || leaving || !identical(text,_videoText)) return;
            if (!chat) _switchFlights();
            if (chat) text.enableComments(true);
          }));
      final size=MediaQuery.sizeOf(context);
      if (widget.s.televisionLayout || size.width>=720 || size.width>size.height) {
        await _roomSheet<void>(context,widget.s.televisionLayout?sheet:
            Padding(padding:const EdgeInsets.only(top:16),child:sheet),
            width:420,label:ClientWords.of(context,'关闭'));
      } else {
        await showModalBottomSheet<void>(context:context,showDragHandle:true,
          isScrollControlled:true,useSafeArea:true,
          constraints:BoxConstraints(maxWidth:570,maxHeight:size.height*.84),
          builder:(_)=>sheet);
      }
    } finally {
      _textPanel=false;
      if (mounted && !leaving && !locked && !floating && ModalRoute.of(context)?.isCurrent==true) {
        _reveal();
        _returnToVideoButton(toolbar,trigger);
      }
    }
  }
}

class _TimedSubtitles extends StatelessWidget {
  const _TimedSubtitles(this.text,{required this.bounds,required this.small,
      this.translation,super.key});
  final VideoTextClock text;
  final TranslationHost? translation;
  final _CaptionBounds bounds;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final host=translation;
    if (small || host==null) return _original();
    return StreamBuilder<void>(stream:host.changes,builder:(context,_) {
      final line=host.activeCaption;
      if (host.preferences.enabled && line!=null && (!line.isFromExistingSubtitle ||
          (!text.nativeSubtitleVisible &&
           host.snapshot.renderOwner==SubtitleRenderOwner.translationOverlay))) {
        return const SizedBox.shrink();
      }
      return _original();
    });
  }

  Widget _original()=>IgnorePointer(child:RepaintBoundary(
    child:StreamBuilder<String>(stream:text.captions,initialData:text.caption,builder:(context,frame){
      final words=frame.data??'';
      if (words.isEmpty || !text.current) return const SizedBox.shrink();
      return LayoutBuilder(builder:(ctx,box) {
        final top=bounds.header==null?0.0:bounds.header!.bottom+8;
        final bottom=math.max(small?5.0:math.max(11.0,box.maxHeight*.048),
            bounds.transport==null?0.0:box.maxHeight-bounds.transport!.top+8);
        final height=box.maxHeight-top-bottom;
        if (height<25 || box.maxWidth<80) return const SizedBox.shrink();
        final font=small?12.0:(box.maxWidth*.027).clamp(14.0,31.0).toDouble();
        final scaled=MediaQuery.textScalerOf(ctx).scale(font);
        final lines=((height-8)/(1.28*scaled)).floor().clamp(1,small?2:3);
        return Padding(padding:EdgeInsets.only(top:top,bottom:bottom),child:Align(
          alignment:Alignment.bottomCenter,
          child:ConstrainedBox(constraints:BoxConstraints(maxWidth:box.maxWidth*.92,maxHeight:height),
            child:DecoratedBox(decoration:BoxDecoration(
              borderRadius:BorderRadius.circular(6),color:const Color(0xba05070b)),
              child:Padding(padding:EdgeInsets.symmetric(horizontal:small?6:11,vertical:small?2:4),
                child:Text(words,maxLines:lines,overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
                  style:TextStyle(color:Colors.white,fontSize:font,height:1.28,fontWeight:FontWeight.w500)))))));
      });
    })));
}

String _videoCommentStatus(VideoTextClock text,{bool inList=false}) {
  if (text.portraitHidden) return '竖屏画面已隐藏弹幕，可在弹幕设置中调整';
  if (!text.globalChat) return '画面弹幕已关闭';
  if (!text.showComments) return '已关闭';
  if (text.waitingForPlayback) return '继续播放后加载弹幕';
  return switch(text.commentState) {
    VideoTextStatus.ready=>inList?'等待新弹幕':'按视频时间显示，沿用弹幕屏蔽规则',
    VideoTextStatus.absent=>'当前时段没有弹幕',
    VideoTextStatus.failed=>text.limited?'平台暂未开放视频弹幕':'当前时段弹幕读取失败',
    _=>'正在读取当前时段…',
  };
}

// While the list is empty a page can fail or finish without publishing any
// chat event. Listen here only, independently of the high-frequency UI clock.
class _ReplayDiscussionHint extends StatelessWidget {
  const _ReplayDiscussionHint(this.text,{required this.local});
  final VideoTextClock text;
  final bool local;

  @override
  Widget build(BuildContext context)=>StreamBuilder<void>(
    stream:text.changes,
    builder:(context,_) {
      if (!text.current) return const SizedBox.shrink();
      if (!text.commentsEnabled && local) return const _DiscussionHint('本地弹幕，仅自己可见');
      return _DiscussionHint(_videoCommentStatus(text,inList:true));
    },
  );
}

class _TextOptions extends StatelessWidget {
  const _TextOptions(this.text,{required this.television,required this.comments,required this.switchGlobal});
  final VideoTextClock text;
  final bool television;
  final ValueChanged<bool> comments;
  final VoidCallback switchGlobal;

  String _captionStatus(BuildContext ctx) {
    if (!text.showCaptions) return ClientWords.of(ctx,'已关闭');
    if (text.subtitleState==VideoTextStatus.ready && text.selected>=0) {
      return text.tracks[text.selected].label;
    }
    return ClientWords.of(ctx,switch(text.subtitleState) {
      VideoTextStatus.absent=>'平台未提供可用字幕',
      VideoTextStatus.failed=>'字幕读取失败，可重试',
      _=>'正在读取字幕…',
    });
  }
  Widget _televisionPanel(BuildContext ctx,{required bool retry}) {
    final primary=text.showCaptions?AstraIcons.captionsActive:AstraIcons.captions;
    final showChat=text.globalChat && !text.portraitHidden;
    final rows=<Widget>[
      Padding(padding:const EdgeInsets.fromLTRB(12,8,12,15),
        child:Text(ClientWords.of(ctx,text.hasCaptions?'字幕与视频弹幕':'视频弹幕'),style:const TextStyle(fontSize:23,color:_tvInk,fontWeight:FontWeight.w600))),
      if (text.hasCaptions) _TvRow(ClientWords.of(ctx,'视频字幕'),()=>text.enableCaptions(!text.showCaptions),autofocus:true,
        firstInPane:true,icon:primary,toggled:text.showCaptions),
      _TvRow(ClientWords.of(ctx,'视频弹幕'),()=>comments(!text.showComments),
        autofocus:!text.hasCaptions && showChat,firstInPane:!text.hasCaptions,
        icon:text.commentsEnabled?AstraIcons.danActive:AstraIcons.dan,
        toggled:text.commentsEnabled,enabled:showChat),
      if (!text.globalChat && !text.portraitHidden) _TvRow(ClientWords.of(ctx,'开启画面弹幕'),switchGlobal,
        autofocus:!text.hasCaptions,firstInPane:!text.hasCaptions),
      Padding(padding:const EdgeInsets.fromLTRB(13,6,13,16),child:Text(ClientWords.of(ctx,_videoCommentStatus(text)),
        style:const TextStyle(color:_tvSoft,fontSize:17,height:1.4))),
      if (text.showCaptions) ...[
        Padding(padding:const EdgeInsets.fromLTRB(13,0,13,8),
          child:Text(ClientWords.of(ctx,'字幕轨')+' · '+_captionStatus(ctx),style:const TextStyle(color:_tvSoft,fontSize:17,height:1.4))),
        for (final (i,track) in text.tracks.indexed)
          _TvRow(_trackTitle(ctx,track),()=>text.choose(i),key:ValueKey(i),selected:i==text.selected,
            value:i==text.selected?ClientWords.of(ctx,'已选择'):null),
      ],
      if (retry) _TvRow(ClientWords.of(ctx,'重试加载'),text.retry,icon:AstraIcons.refresh),
      _TvRow(ClientWords.of(ctx,'返回视频'),()=>Navigator.maybePop(ctx),icon:Icons.arrow_back,
        autofocus:!text.hasCaptions && text.portraitHidden),
    ];
    return ColoredBox(color:const Color(0xff171c27),child:FocusTraversalGroup(
      child:ListView(padding:const EdgeInsets.fromLTRB(16,14,16,24),children:rows)));
  }

  String _trackTitle(BuildContext ctx,CaptionTrack item)=>
      item.label+(item.automatic && !item.label.contains('自动')?' · '+ClientWords.of(ctx,'自动'):'');

  @override
  Widget build(BuildContext context)=>StreamBuilder<void>(stream:text.changes,builder:(ctx,frame){
    final colors=Theme.of(ctx).colorScheme;
    final good=text.current;
    if (!good) return SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.all(18),children:[
      const AstraText('播放内容已变更，请回到视频后重新打开'),
      TextButton(autofocus:true,onPressed:()=>Navigator.maybePop(ctx),child:const AstraText('返回视频')),
    ]));
    final canRetry=text.showCaptions && text.subtitleState==VideoTextStatus.failed ||
        text.commentsEnabled && !text.limited && text.commentState==VideoTextStatus.failed;
    if (television) return _televisionPanel(ctx,retry:canRetry);
    return SafeArea(child:ListView(shrinkWrap:true,padding:const EdgeInsets.fromLTRB(10,0,10,20),children:[
      Padding(padding:const EdgeInsets.symmetric(horizontal:14),child:Row(children:[
        Expanded(child:Text(ClientWords.of(ctx,text.hasCaptions?'字幕与视频弹幕':'视频弹幕'),
            style:Theme.of(ctx).textTheme.titleLarge)),
        IconButton(tooltip:ClientWords.of(ctx,'关闭'),onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
      ])),
      if (text.hasCaptions) SwitchListTile(title:const AstraText('视频字幕'),
        secondary:Icon(text.showCaptions?AstraIcons.captionsActive:AstraIcons.captions),
        subtitle:Text(_captionStatus(ctx)),value:text.showCaptions,onChanged:text.enableCaptions),
      if (text.showCaptions && text.tracks.isNotEmpty)
        Padding(padding:const EdgeInsets.fromLTRB(14,0,14,8),child:Wrap(spacing:8,runSpacing:5,children:[
          for(final (number,item) in text.tracks.indexed)
            ChoiceChip(selected:text.selected==number,
              label:Text(_trackTitle(ctx,item),maxLines:2,
                overflow:TextOverflow.ellipsis),
              onSelected:(_)=>text.choose(number)),
        ])),
      if (text.hasCaptions) const Divider(height:16),
      SwitchListTile(title:const AstraText('视频弹幕'),value:text.commentsEnabled,
        secondary:Icon(text.commentsEnabled?AstraIcons.danActive:AstraIcons.dan),
        subtitle:Text(ClientWords.of(ctx,_videoCommentStatus(text))),onChanged:text.globalChat && !text.portraitHidden?comments:null),
      if (!text.globalChat && !text.portraitHidden)
        Align(alignment:Alignment.centerRight,child:TextButton(onPressed:switchGlobal,
            child:Text(ClientWords.of(ctx,'开启画面弹幕'),style:TextStyle(color:colors.primary)))),
      if (canRetry) Align(alignment:Alignment.centerRight,child:TextButton.icon(
        onPressed:text.retry,icon:const Icon(AstraIcons.refresh),label:const AstraText('重试加载'))),
    ]));
  });
}
