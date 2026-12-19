part of '../astra_presentation.dart';

Future<void> _musicSettings(BuildContext context,_MusicDeck player) async {
  final store=player.s.library;
  final flags=<String,(String,bool)>{
    'musicAudioOnly':('仅播放音频',true),
    'musicLossless':('有无损音轨时优先播放',false),
    'musicProgressLine':('迷你播放器显示进度',true),
    'musicResumeOnOpen':('进入音乐模式时继续上次播放',false),
  };
  while (context.mounted && !player._dead) {
    bool active(String key)=>store.preference(key)==true ||
        (flags[key]!.$2 && store.preference(key)!=false);
    final choice=await _systemChoice(context,true,'音乐设置',[
      for(final entry in flags.entries) entry.value.$1+' · '+(active(entry.key)?'开':'关'),
      '播放顺序 · '+player.book.mode.title,
      '外部歌单和歌词服务',
      if (player.cache!=null) '音频缓存 · '+_cacheSize(store),
    ]);
    if (choice==null || !context.mounted || player._dead) return;
    if (choice==flags.length) {
      await _musicOrder(context,player);
      continue;
    }
    if (choice==flags.length+1) {
      await _sourceSettings(context,store);
      continue;
    }
    if (choice>flags.length) {
      await _cacheSettings(context,player);
      continue;
    }
    final key=flags.keys.elementAt(choice);
    store.setPreference(key,!active(key));
    if (key=='musicResumeOnOpen') {
      player._savedSecond=-1;
      if (active(key)) {
        player._saveTime();
      } else {
        store.setPreference(_MusicDeck._last,null);
      }
    }
    if (key=='musicAudioOnly' || key=='musicLossless' && player.audio) {
      await player.changeOutput();
    } else {
      player.changed();
    }
  }
}

String _cacheSize(Library store) {
  final mb=preferenceRules['musicCacheLimitMb']!.normalize(store.preference('musicCacheLimitMb')) as int;
  return mb==0?'关闭':mb.toString()+' MB';
}

Future<void> _cacheSettings(BuildContext context,_MusicDeck player) async {
  final cache=player.cache;
  if (cache==null) return;
  const limits=[0,256,512,1024,2048,4096,8192,20480];
  final pick=await _systemChoice(context,true,'音频缓存',[
    for(final n in limits) n==0?'关闭并清空缓存':n.toString()+' MB',
    '仅清空缓存',
  ],info:'仅缓存允许下载的公开音轨。超出上限时优先清理最久未使用的文件。');
  if (!context.mounted || player._dead || pick==null) return;
  if (pick==0 || pick==limits.length) {
    final ok=await _systemChoice(context,true,'清空本机音频缓存？',['取消','清空']);
    if (ok!=1 || !context.mounted || player._dead) return;
  }
  try {
    if (pick<limits.length) player.s.library.setPreference('musicCacheLimitMb',limits[pick]);
    final left=await cache.trim(clear:pick==limits.length || pick==0);
    if (context.mounted) notice(context,'当前缓存 '+(left/1048576).toStringAsFixed(1)+' MB');
  } catch (_) {
    if (context.mounted) notice(context,'缓存目录暂不可用');
  }
}

Future<void> _musicOrder(BuildContext context,_MusicDeck player) async {
  final pick=await _systemChoice(context,true,'播放顺序',[
    for(final value in MusicOrder.values) value.title+(player.book.mode==value?' · 当前':''),
  ]);
  if (pick==null || !context.mounted || player._dead) return;
  player.book.modeTo(MusicOrder.values[pick]);
  player.changed();
}

String _songTime(Duration value) {
  String pad(int part)=>part.toString().padLeft(2,'0');
  return [if (value.inHours>0) value.inHours.toString(),
    pad(value.inMinutes%60),pad(value.inSeconds%60)].join(':');
}

Widget _album(_MusicDeck player,Room item,{bool small=false}) => ClipRRect(
  borderRadius:BorderRadius.circular(small?6:14),
  child:ColoredBox(color:_tvPanel,child:_VisibleCover(player.s.covers,item.cover,small?128:768,
    fallback:Center(child:Icon(Icons.music_note_rounded,color:_tvSoft,size:small?25:70)))));

class _MusicStrip extends StatelessWidget {
  const _MusicStrip(this.player,this.open);
  final _MusicDeck player;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final track=player.book.current;
    if (track==null) return const SizedBox.shrink();
    final title=track.name.isEmpty?track.title:track.title+' · '+track.name;
    return Material(color:const Color(0xff131c2a),borderRadius:BorderRadius.circular(12),
      clipBehavior:Clip.antiAlias,child:Column(mainAxisSize:MainAxisSize.min,children:[
        LayoutBuilder(builder:(_,box)=>Row(children:[
          Expanded(child:InkWell(onTap:open,child:Padding(padding:const EdgeInsets.all(8),
            child:Row(children:[
              if (box.maxWidth>310) ...[SizedBox.square(dimension:42,child:_album(player,track,small:true)),
                const SizedBox(width:12)],
              Expanded(child:Text(player.error??title,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:_tvInk,fontSize:16,fontWeight:FontWeight.w600))),
            ])))),
          if (box.maxWidth>510) TextButton(onPressed:open,child:const AstraText('打开播放器')),
          if (box.maxWidth>365) IconButton(tooltip:'上一首',onPressed:()=>player.step(previous:true),
            icon:const Icon(AstraIcons.previous,color:_tvInk)),
          IconButton(tooltip:player.playing?'暂停':'播放',onPressed:player.toggle,
            icon:Icon(player.playing?AstraIcons.playActive:AstraIcons.play,color:_tvInk)),
          if (box.maxWidth>208) IconButton(tooltip:'下一首',onPressed:()=>player.step(),
            icon:const Icon(AstraIcons.next,color:_tvInk)),
        ])),
        if (player.showProgress) ValueListenableBuilder(valueListenable:player.clock,
          builder:(_,stamp,_)=>LinearProgressIndicator(minHeight:3,
            value:stamp.length.inMilliseconds>0?
              (stamp.position.inMilliseconds/stamp.length.inMilliseconds).clamp(0,1).toDouble():0)),
      ]));
  }
}

class _MusicScreen extends StatefulWidget {
  const _MusicScreen(this.player,{super.key});
  final _MusicDeck player;
  @override
  State<_MusicScreen> createState()=>_MusicScreenState();
}

class _MusicScreenState extends State<_MusicScreen> {
  _MusicDeck get player=>widget.player;
  PlaylistBook get book=>player.book;
  final timeline=FocusNode(debugLabel:'播放进度');
  final queue=FocusNode(debugLabel:'播放队列');
  bool _showText=true,_loading=false;
  LyricSheet _sheet=LyricSheet.empty;
  StreamInfo? _source;
  ReplayProgress? _timelineOwner;
  int _request=0;
  double? _drag;

  @override
  void initState(){
    super.initState();
    player.addListener(_refresh);
    _loadLyrics();
  }
  @override
  void dispose(){
    player.removeListener(_refresh);
    _request++;
    timeline.dispose();
    queue.dispose();
    super.dispose();
  }
  void _refresh() {
    if (!mounted) return;
    if (book.current==null) {
      if (ModalRoute.of(context)?.isCurrent==true) Navigator.maybePop(context);
      return;
    }
    setState(_loadLyrics);
  }
  void _loadLyrics() {
    final info=player.session.info;
    if (!identical(_timelineOwner,player.session.replay)) {
      _timelineOwner=player.session.replay;
      _drag=null;
    }
    if (identical(info,_source)) return;
    _source=info;
    _sheet=LyricSheet.empty;
    _drag=null;
    final tick=++_request;
    final fetch=info?.lyrics;
    _loading=fetch!=null && _showText;
    if (fetch==null || !_showText) return;
    unawaited(Future<String?>.sync(fetch).timeout(const Duration(seconds:12))
        .catchError((Object _)=>null).then((text){
      if (!mounted || tick!=_request) return;
      setState((){
        _loading=false;
        if (text!=null) _sheet=LyricSheet.parse(text);
      });
    }));
  }

  bool remote(String key) {
    if (ModalRoute.of(context)?.isCurrent!=true) return false;
    switch(key) {
      case 'back': unawaited(Navigator.maybePop(context));
      case 'next' || 'previous': player.step(previous:key=='previous');
      case 'pause' || 'play':
        if (player.playing!=(key=='play')) player.toggle();
      case 'left' || 'right':
        if (!timeline.hasFocus) return false;
        player.nudge(key=='left'?-1:1);
      case 'menu': unawaited(_openQueue());
      default: return false;
    }
    return true;
  }

  Future<void> _externalLyrics() async {
    final item=book.current;
    if (item==null) return;
    final revision=player._turn;
    final sheet=await _chooseLyrics(context,player,item);
    if (!mounted || sheet==null || player._turn!=revision || player._dead) return;
    setState((){
      _request++;
      _showText=true;
      _loading=false;
      _sheet=sheet;
    });
  }

  Future<void> _quality() async {
    final store=player.s.library;
    final prefer=store.preference('musicLossless')==true;
    final choice=await _systemChoice(context,true,'音乐音质',[
      '标准'+(prefer?'':'  ✓'),'无损'+(prefer?'  ✓':''),
    ],info:'无损仅在音源提供相应音轨时可用。');
    if (!mounted || choice==null || player._dead || prefer==(choice==1)) return;
    store.setPreference('musicLossless',choice==1);
    if (player.audio) await player.changeOutput();
  }

  Future<void> _openQueue() async {
    final rows=book.queue;
    if (rows.isEmpty) return;
    final index=math.max(0,rows.indexWhere((e)=>e.id==book.current?.id));
    final chosen=await showDialog<Room>(context:context,useSafeArea:true,builder:(ctx){
      return Align(alignment:Alignment.centerRight,child:Material(color:const Color(0xff111926),
        child:SizedBox(width:math.min(460.0,MediaQuery.sizeOf(ctx).width*.9),
          child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
            Row(children:[
              Expanded(child:Text('播放队列 · '+rows.length.toString(),maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:_tvInk,fontWeight:FontWeight.bold,fontSize:20))),
              IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close,color:_tvSoft)),
            ]),
            Expanded(child:_SongQueue(rows,index)),
          ])))));
    });
    if (!mounted || player._dead) return;
    queue.requestFocus();
    if (chosen==null || book.queue.every((e)=>e.id!=chosen.id)) return;
    try {
      if (!book.jump(chosen)) { notice(context,'音乐资料已更新，请重新选择');return; }
    } catch (_) {
      notice(context,'保存播放队列失败');
      return;
    }
    unawaited(player.play());
  }

  Widget _lyricPanel(bool compact) {
    if (!_showText) return const SizedBox.shrink();
    if (_sheet.lines.isEmpty) {
      return Text(_loading?'正在读取歌词…':'暂无歌词',style:const TextStyle(color:_tvSoft));
    }
    return ValueListenableBuilder(valueListenable:player.clock,builder:(_,stamp,_) {
      final at=_sheet.at(stamp.position);
      return LayoutBuilder(builder:(_,box) {
        final center=math.max(_sheet.anchor(stamp.position),0);
        final bilingual=_sheet.lines[center].$2.contains('\n');
        final scale=MediaQuery.textScalerOf(context).scale(18)/18;
        final available=box.maxHeight/math.max(1.0,scale)-(bilingual?33:0);
        final radius=available>=202?2:available>=120?1:0;
        return Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
          for(var n=center-radius;n<=center+radius;n++)
            Flexible(flex:n==at && bilingual?2:1,child:Padding(padding:const EdgeInsets.symmetric(vertical:4),child:Text(
              n<0 || n>=_sheet.lines.length?' ':_sheet.lines[n].$2,
              maxLines:n==at?2:1,overflow:TextOverflow.ellipsis,style:TextStyle(
                color:n==at?const Color(0xffbed8ff):_tvSoft.withValues(alpha:.72),
                fontWeight:n==at?FontWeight.bold:FontWeight.normal,
                fontSize:n==at?(compact?19:24):(compact?15:18))))),
        ]);
      });
    });
  }

  Widget _seekBar() => ValueListenableBuilder(valueListenable:player.clock,builder:(_,stamp,_) {
    final owner=player.session.replay;
    final length=stamp.length.inMilliseconds;
    final max=math.max(1,length).toDouble();
    final enabled=length>0 && owner!=null && !owner.closed && player.started;
    final current=(_drag??stamp.position.inMilliseconds.toDouble()).clamp(0.0,max).toDouble();
    const font=TextStyle(fontSize:14,color:_tvSoft,fontFeatures:[ui.FontFeature.tabularFigures()]);
    Widget time(Duration value)=>Flexible(flex:2,child:FittedBox(fit:BoxFit.scaleDown,
        child:Text(_songTime(value),style:font)));
    return Focus(focusNode:timeline,canRequestFocus:enabled,
      onFocusChange:(_){if(mounted)setState((){});},
      onKeyEvent:(_,e) {
        if (!enabled || !identical(player.session.replay,owner) || e is KeyUpEvent) {
          return KeyEventResult.ignored;
        }
        final key=e.logicalKey;
        if (key==LogicalKeyboardKey.arrowLeft || key==LogicalKeyboardKey.arrowRight) {
          player.nudge(key==LogicalKeyboardKey.arrowLeft?-1:1);
          return KeyEventResult.handled;
        }
        if (key==LogicalKeyboardKey.enter || key==LogicalKeyboardKey.select || key==LogicalKeyboardKey.space) {
          if (e is KeyDownEvent) player.toggle();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child:DecoratedBox(decoration:BoxDecoration(
        color:timeline.hasFocus?const Color(0x24387ec9):Colors.transparent,
        borderRadius:BorderRadius.circular(12),
        border:Border.all(color:timeline.hasFocus?const Color(0xff95c6ff):Colors.transparent,width:2)),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:10),child:Row(children:[
          time(Duration(milliseconds:current.round())),
          Expanded(flex:9,child:ExcludeFocus(child:Slider(
            key:ObjectKey(owner),min:0,max:max,value:current,
            semanticFormatterCallback:(n)=>_songTime(Duration(milliseconds:n.round())),
            onChanged:enabled?(v){
              if (identical(player.session.replay,owner)) setState(()=>_drag=v);
            }:null,
            onChangeEnd:(v){
              if (!mounted || !identical(player.session.replay,owner)) return;
              setState(()=>_drag=null);
              unawaited(player.seek(Duration(milliseconds:v.round())));
            }))),
          time(stamp.length),
        ]))));
  });

  Widget _buttons(bool tiny) {
    final liked=book.current!=null && book.likes(book.current!);
    Widget button(String label,IconData icon,VoidCallback tap,{bool selected=false,bool auto=false,FocusNode? node}) =>
        SizedBox(width:tiny?60:label.length*20.0+84,child:_TvRow(label,tap,icon:icon,focus:node,
          compact:tiny,selected:selected,autofocus:auto));
    return SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
      button('上一首',AstraIcons.previous,()=>player.step(previous:true)),
      button(player.playing?'暂停':player.error==null?'播放':'重试',
        player.playing?AstraIcons.playActive:AstraIcons.play,player.toggle,auto:true),
      button('下一首',AstraIcons.next,()=>player.step()),
      button(book.mode.title,switch (book.mode) {
        MusicOrder.shuffle=>Icons.shuffle,MusicOrder.repeatOne=>Icons.repeat_one,_=>Icons.repeat,
      },()=>_musicOrder(context,player)),
      if (player.audio) button('音质',Icons.equalizer,_quality),
      button('歌词',Icons.lyrics_outlined,(){
        setState((){
          _showText=!_showText;
          if (_showText && !_loading && _sheet.lines.isEmpty) {
            _source=null;
            _loadLyrics();
          }
        });
      },selected:_showText),
      button(liked?'已喜欢':'喜欢',liked?AstraIcons.heartActive:AstraIcons.heart,(){
        if (book.current!=null && !book.like(book.current!)) notice(context,'喜欢列表或音乐资料库已满');
        player.changed();
      },selected:liked),
      button('播放队列',AstraIcons.episodes,_openQueue,node:queue),
      button('查找歌词',Icons.manage_search,_externalLyrics),
      button('播放设置',AstraIcons.adjust,()=>_musicSettings(context,player)),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final item=book.current;
    if (item==null) return const SizedBox.shrink();
    final decoder=player.session.active;
    final video=!player.audio && decoder!=null;
    final lines=player.session.info?.lines;
    final index=player.session.selected;
    final quality=lines!=null && index>=0 && index<lines.length
        ? lines[index].quality+(lines[index].uri.scheme=='file'?' · 本机缓存':''):'';
    final status=player.error??(player.busy?'正在准备播放…':quality);
    return Scaffold(backgroundColor:const Color(0xff0b1019),body:SafeArea(
      child:Focus(skipTraversal:true,canRequestFocus:false,onKeyEvent:(_,event){
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        switch(event.logicalKey) {
          case LogicalKeyboardKey.contextMenu: unawaited(_openQueue());
          default: return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },child:LayoutBuilder(builder:(_,box){
        final compact=box.maxWidth<840 || box.maxHeight<460;
        final tiny=box.maxWidth<680 || box.maxHeight<355;
        final inset=tiny?10.0:compact?22.0:38.0;
        final portrait=box.maxWidth<520 && box.maxHeight>=490;
        final picture=AspectRatio(aspectRatio:video?16/9:1,child:
          !player.audio && decoder!=null?player.s.display(decoder,BoxFit.contain):_album(player,item));
        final details=Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.center,
          children:[
            Flexible(flex:2,child:Text(item.title,maxLines:tiny?1:2,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:_tvInk,fontWeight:FontWeight.w700,fontSize:tiny?19:compact?24:32))),
            if (item.name.isNotEmpty && box.maxHeight>275)
              Flexible(child:Text(item.name,maxLines:1,overflow:TextOverflow.ellipsis,
                style:TextStyle(color:_tvSoft,fontSize:compact?15:19))),
            if (box.maxHeight>310 && _showText)
              Flexible(flex:5,child:Padding(padding:EdgeInsets.only(top:tiny?4:14),child:_lyricPanel(compact))),
          ]);
        return Padding(padding:EdgeInsets.symmetric(horizontal:inset,vertical:tiny?0:12),child:Column(children:[
          Row(children:[
            IconButton(tooltip:'返回音乐列表',onPressed:()=>Navigator.maybePop(context),
              icon:const Icon(Icons.keyboard_arrow_down_rounded,color:_tvInk)),
            Expanded(child:Text(status,maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:player.error!=null?const Color(0xffffbdab):_tvSoft))),
            if (box.maxWidth>350) const AstraText('正在播放',style:TextStyle(color:_tvSoft)),
          ]),
          Expanded(child:portrait?
            Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Expanded(flex:5,child:Center(child:picture)),const SizedBox(height:12),Expanded(flex:4,child:details),
            ]):Row(children:[
              if (box.maxWidth>340) ...[Expanded(flex:video?6:4,child:Center(child:picture)),SizedBox(width:inset)],
              Expanded(flex:5,child:details),
            ])),
          if (box.maxHeight>195) _seekBar(),
          _buttons(tiny),
        ]));
      }))));
  }
}

class _SongQueue extends StatefulWidget {
  const _SongQueue(this.tracks,this.start);
  final List<Room> tracks;
  final int start;
  @override
  State<_SongQueue> createState()=>_SongQueueState();
}

class _SongQueueState extends State<_SongQueue> {
  static const height=70.0;
  late int index=widget.start;
  late final scroll=ScrollController(initialScrollOffset:index*height,keepScrollOffset:false);
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }
  void _choose(int i)=>Navigator.of(context).pop(widget.tracks[i]);
  @override
  Widget build(BuildContext context) => Focus(autofocus:true,onKeyEvent:(_,event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key=event.logicalKey;
    if (key==LogicalKeyboardKey.select || key==LogicalKeyboardKey.enter || key==LogicalKeyboardKey.space) {
      if (event is KeyDownEvent) _choose(index);
      return KeyEventResult.handled;
    }
    if (key==LogicalKeyboardKey.arrowLeft) {
      if (event is KeyDownEvent) Navigator.pop(context);
      return KeyEventResult.handled;
    }
    if (key!=LogicalKeyboardKey.arrowUp && key!=LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    final next=index+(key==LogicalKeyboardKey.arrowUp?-1:1);
    if (next<0) return KeyEventResult.ignored;
    if (next<widget.tracks.length) {
      setState(()=>index=next);
      if (scroll.hasClients) {
        final top=index*height;
        final low=top+height-scroll.position.viewportDimension;
        final target=scroll.offset>top?top:math.max(scroll.offset,low);
        scroll.jumpTo(target.clamp(0.0,scroll.position.maxScrollExtent).toDouble());
      }
    }
    return KeyEventResult.handled;
  },child:ListView.builder(controller:scroll,itemExtent:height,itemCount:widget.tracks.length,
    itemBuilder:(_,i)=>ExcludeFocus(child:_TvRow(widget.tracks[i].title,()=>_choose(i),
      selected:i==index,icon:i==widget.start?Icons.graphic_eq:Icons.music_note_outlined))));
}
