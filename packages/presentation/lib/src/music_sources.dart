part of '../astra_presentation.dart';

Future<Uri?> _selectProvider(BuildContext context,Library store,MusicService service,{bool edit=false}) async {
  final current=service.endpoint(store);
  if (!edit && current!=null) return current;
  final address=await ask(context,service.label+'服务地址','填写可信 HTTPS 地址，留空关闭',initial:current?.toString());
  if (!context.mounted || address==null) return null;
  final uri=MusicService.address(address);
  if (address.isNotEmpty && uri==null) {
    notice(context,'请填写不含账号、查询参数和片段的 HTTPS 服务地址');
    return null;
  }
  service.configure(store,uri);
  return uri;
}

Future<void> _sourceSettings(BuildContext context,Library library) async {
  while(context.mounted) {
    final index=await _systemChoice(context,true,'外部音乐服务',[
      for (final item in MusicService.values) item.label+' · '+(item.endpoint(library)?.host??'未启用'),
    ],info:'填写兼容服务的地址。仅在手动导入歌单或查找歌词时使用。地址只保存在本机。');
    if (!context.mounted || index==null) return;
    await _selectProvider(context,library,MusicService.values[index],edit:true);
  }
}

Future<LyricSheet?> _chooseLyrics(BuildContext context,_MusicDeck player,Room item) async {
  final turn=player._turn,account=player.source.viewerGeneration;
  bool current()=>context.mounted && !player._dead && player._turn==turn &&
      player.source.viewerGeneration==account && player.book.current?.id==item.id;
  final list=MusicService.values.where((e)=>!e.playlists).toList();
  final index=await _systemChoice(context,true,'查找歌词',[for (final entry in list) entry.label],
      info:'选择服务后，可编辑要查询的曲名和歌手。');
  if (!current() || index==null) return null;
  final source=list[index];
  final endpoint=await _selectProvider(context,player.s.library,source);
  if (!current() || endpoint==null) return null;
  bool active()=>current() && source.endpoint(player.s.library)==endpoint;
  final title=await ask(context,'歌曲名称','输入歌曲名称',initial:item.title);
  if (!active() || title==null || title.isEmpty) return null;
  final artist=await ask(context,'歌手','可留空，确认后向 '+endpoint.host+' 查询',initial:item.name);
  if (!active() || artist==null) return null;
  try {
    final rows=await player.source.readLyrics(source,endpoint,title,artist);
    if (!active()) return null;
    if (rows.isEmpty) {notice(context,'此服务未返回同步歌词');return null;}
    final choice=await _systemChoice(context,true,'选择歌词',[
      for (final entry in rows) entry.title+(entry.artist.isEmpty?'':' · '+entry.artist),
    ],info:'仅用于当前播放，不会修改音源信息。');
    if (!active() || choice==null) return null;
    final sheet=LyricSheet.parse(rows[choice].text);
    if (sheet.lines.isNotEmpty) return sheet;
    notice(context,'没有可用的时间轴');
  } catch (_) {
    if (current()) notice(context,'歌词服务暂不可用');
  }
  return null;
}

Future<void> _externalList(BuildContext context,_MusicDeck player,String text) async {
  final account=player.source.viewerGeneration;
  bool current()=>context.mounted && !player._dead && player.source.viewerGeneration==account;
  PlaylistRef? ref=PlaylistRef.parse(text);
  if (ref==null && RegExp(r'^[1-9]\d{0,19}$').hasMatch(text)) {
    final sources=MusicService.values.where((e)=>e.playlists).toList();
    final index=await _systemChoice(context,true,'这份歌单来自哪里？',[for (final item in sources) item.label]);
    if (!current() || index==null) return;
    ref=PlaylistRef.parse(text,fallback:sources[index]);
  }
  if (ref==null) {
    notice(context,'请粘贴网易云、酷狗或 QQ 音乐完整歌单链接或编号');
    return;
  }
  final address=await _selectProvider(context,player.s.library,ref.source);
  if (address==null || !current()) return;
  final ok=await _systemChoice(context,true,'导入'+ref.source.label,[ClientWords.of(context,'读取歌单'),ClientWords.of(context,'取消')],
    info:'将歌单编号发送到 '+address.host+'，最多读取 1000 首。开始匹配后，逐首在哔哩哔哩搜索曲名和歌手。');
  if (ok!=0 || !current()) return;
  if (ref.source.endpoint(player.s.library)!=address) {
    notice(context,'音乐服务已更换，请重新导入');
    return;
  }
  final playlist=ref;
  final count=await showDialog<int>(context:context,barrierDismissible:false,
      builder:(_)=>_ReviewSongs(player,playlist,address));
  if (count==null || !current()) return;
  player.changed();
  notice(context,ClientWords.of(context,count==0?'曲目已在歌单中':'已新增 {count} 首',args:{'count':count}));
}

class _ReviewSongs extends StatefulWidget {
  const _ReviewSongs(this.player,this.ref,this.address);
  final _MusicDeck player;
  final PlaylistRef ref;
  final Uri address;
  @override
  State<_ReviewSongs> createState()=>_ReviewSongsState();
}

class _ReviewSongsState extends State<_ReviewSongs> {
  late final plan=SongImportPlan(widget.player.source,(){
    if (mounted) setState((){});
  },available:()=>mounted && !widget.player._dead &&
      widget.ref.source.endpoint(widget.player.s.library)==widget.address);
  @override
  void initState() {
    super.initState();
    unawaited(plan.load(widget.ref,widget.address));
  }
  @override
  void dispose(){
    plan.cancel();
    super.dispose();
  }

  Future<void> _choose(SongMatch row) async {
    if (plan.running || !plan.valid) return;
    if (!row.lookedUp && !await plan.match(only:row)) return;
    while (mounted && plan.valid && !plan.running) {
      final choice=await _systemChoice(context,true,row.label,[
        for(final item in row.options)
          (row.chosen?.id==item.id?'✓ ':'')+item.title+' · '+item.name+(item.group.isEmpty?'':' · '+item.group),
        ClientWords.of(context,'调整关键词重新搜索'),ClientWords.of(context,'跳过'),
      ],info:plan.message??(row.options.isEmpty?'未找到合适版本，请调整关键词或跳过':null));
      if (!mounted || choice==null || !plan.valid || plan.running) return;
      if (choice==row.options.length) {
        final input=await ask(context,ClientWords.of(context,'手动匹配'),ClientWords.of(context,'歌曲和歌手'),initial:row.lastSearch??row.keyword);
        if (input==null || !mounted || input.trim().isEmpty || !plan.valid) return;
        if (!await plan.match(only:row,term:input)) return;
        continue;
      }
      plan.select(row,choice<row.options.length?row.options[choice]:null);
      return;
    }
  }

  Future<void> _save() async {
    if (plan.running || !plan.valid) return;
    final selected=plan.chosen;
    if (selected.isEmpty) {notice(context,ClientWords.of(context,'先选择要加入的曲目'));return;}
    final title=await ask(context,'保存 '+selected.length.toString()+' 首到本机','歌单名称，同名歌单会追加',
        initial:widget.ref.source.label+' '+widget.ref.id.characters.take(12).toString());
    if (title==null || !mounted || !plan.valid || plan.running || widget.player._dead) return;
    try {
      final added=widget.player.book.importSongs(title,selected);
      Navigator.pop(context,added);
    } catch (error) {
      setState((){plan.message=error is Failure?error.description:'保存失败，已保留当前选择';});
    }
  }

  @override
  Widget build(BuildContext context) {
    final count=plan.rows.length;
    final checked=plan.checked;
    final valid=plan.valid;
    final error=valid?plan.message:'账号或服务已更换，请退出后重新导入';
    void primary(){
      if (plan.running) {
        setState(plan.cancel);
      } else if (count==0) {
        setState((){unawaited(plan.load(widget.ref,widget.address));});
      } else if (plan.cursor<count) {
        unawaited(plan.match().then<void>((_) {}));
      } else {
        unawaited(_save());
      }
    }
    final unit=_tvMenuUnit(context);
    final summary=ClientWords.of(context,'已处理 {done}/{total} · 已选择 {picked}',
        args:{'done':checked,'total':count,'picked':plan.chosen.length});
    final action=plan.running?'暂停':count==0?'重试':
        plan.cursor==count?'保存选择':checked>0?'继续匹配':'开始匹配';
    final controls=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.ref.source.label+' · '+summary,style:_tvMenuHeading(context)),
      if (plan.running) LinearProgressIndicator(value:count==0?null:checked/count),
      if (error!=null) Semantics(liveRegion:true,child:Text(ClientWords.of(context,error),
          style:_tvMenuDetail(context).copyWith(color:const Color(0xffffbeab)))),
      Wrap(spacing:6,runSpacing:4,children:[
        if (valid) SizedBox(width:math.max(174.0,unit*10),child:_TvRow(action,primary,
            autofocus:true,firstInPane:true,translate:true)),
        if (valid && count>0 && plan.cursor<count && !plan.running)
          SizedBox(width:math.max(174.0,unit*10),child:_TvRow('保存选择',_save,translate:true)),
        SizedBox(width:math.max(130.0,unit*7),child:_TvRow('退出',()=>Navigator.pop(context),
            autofocus:!valid,firstInPane:!valid,translate:true)),
      ]),
    ]);
    Widget track(int index) {
      final row=plan.rows[index];
      final label=row.chosen==null
          ?ClientWords.of(context,row.skipped?'已跳过':row.lookedUp?'手动选择或跳过':'待匹配')
          :ClientWords.of(context,row.automatic?'自动':'手选')+' · '+row.chosen!.title;
      return ExcludeFocus(key:ObjectKey(row),excluding:!valid || plan.running,
          child:_TvRow(row.label,()=>_choose(row),enabled:valid && !plan.running,
            icon:row.chosen==null?Icons.music_note_outlined:Icons.check_circle_outline,
            value:label,wrapTitle:true,selected:row.chosen!=null));
    }
    return Dialog(backgroundColor:const Color(0xff111926),insetPadding:const EdgeInsets.all(16),
      child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:660,maxWidth:780),
        child:Padding(padding:const EdgeInsets.fromLTRB(16,12,16,12),
          child:LayoutBuilder(builder:(_,box) {
            // Keep pause and save visible on a TV. On short screens, allow
            // the complete heading and controls to scroll with the queue.
            if (box.maxWidth<math.max(520.0,unit*27+12) || box.maxHeight<unit*16+80 ||
                error!=null || unit>26) {
              return ListView.builder(itemCount:count+1,
                  itemBuilder:(_,i)=>i==0?controls:track(i-1));
            }
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              controls,Expanded(child:ListView.builder(itemCount:count,itemBuilder:(_,i)=>track(i))),
            ]);
          }))));
  }
}
