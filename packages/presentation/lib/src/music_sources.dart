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
  final list=MusicService.values.where((e)=>!e.playlists).toList();
  final index=await _systemChoice(context,true,'查找歌词',[for (final entry in list) entry.label],
      info:'选择服务后，可编辑要查询的曲名和歌手。');
  if (!context.mounted || index==null) return null;
  final source=list[index];
  final endpoint=await _selectProvider(context,player.s.library,source);
  if (!context.mounted || endpoint==null) return null;
  final title=await ask(context,'歌曲名称','输入歌曲名称',initial:item.title);
  if (!context.mounted || title==null || title.isEmpty) return null;
  final artist=await ask(context,'歌手','可留空，确认后向 '+endpoint.host+' 查询',initial:item.name);
  if (!context.mounted || artist==null || player._dead || player.book.current?.id!=item.id) return null;
  try {
    final rows=await player.source.readLyrics(source,endpoint,title,artist);
    if (!context.mounted || player.book.current?.id!=item.id) return null;
    if (rows.isEmpty) {notice(context,'此服务未返回同步歌词');return null;}
    final choice=await _systemChoice(context,true,'选择歌词',[
      for (final entry in rows) entry.title+(entry.artist.isEmpty?'':' · '+entry.artist),
    ],info:'仅用于当前播放，不会修改音源信息。');
    if (!context.mounted || choice==null || player.book.current?.id!=item.id) return null;
    final sheet=LyricSheet.parse(rows[choice].text);
    if (sheet.lines.isNotEmpty) return sheet;
    notice(context,'没有可用的时间轴');
  } catch (_) {
    if (context.mounted) notice(context,'歌词服务暂不可用');
  }
  return null;
}

Future<void> _externalList(BuildContext context,_MusicDeck player,String text) async {
  PlaylistRef? ref=PlaylistRef.parse(text);
  if (ref==null && RegExp(r'^[1-9]\d{0,19}$').hasMatch(text)) {
    final sources=MusicService.values.where((e)=>e.playlists).toList();
    final index=await _systemChoice(context,true,'这份歌单来自哪里？',[for (final item in sources) item.label]);
    if (!context.mounted || index==null) return;
    ref=PlaylistRef.parse(text,fallback:sources[index]);
  }
  if (ref==null) {
    notice(context,'请粘贴网易云、酷狗或 QQ 音乐完整歌单链接或编号');
    return;
  }
  final address=await _selectProvider(context,player.s.library,ref.source);
  if (address==null || !context.mounted || player._dead) return;
  final ok=await _systemChoice(context,true,'导入'+ref.source.label,['读取歌单','取消'],
    info:'将歌单编号发送到 '+address.host+'，最多读取 1000 首。开始匹配后，逐首在哔哩哔哩搜索曲名和歌手。');
  if (ok!=0 || !context.mounted || player._dead) return;
  final playlist=ref;
  final count=await showDialog<int>(context:context,barrierDismissible:false,
      builder:(_)=>_ReviewSongs(player,playlist,address));
  if (count==null || !context.mounted || player._dead) return;
  player.changed();
  notice(context,'已新增 '+count.toString()+' 首，重复或超出容量的曲目已跳过');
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
  });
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
    if (!row.lookedUp) {
      await plan.match(only:row);
      if (plan.message!=null) return;
    }
    while (mounted && plan.valid && !plan.running) {
      final choice=await _systemChoice(context,true,row.label,[
        for(final item in row.options)
          (row.chosen==item?'✓ ':'')+item.title+' · '+item.name+(item.group.isEmpty?'':' · '+item.group),
        '调整关键词重新搜索','跳过',
      ]);
      if (!mounted || choice==null || !plan.valid) return;
      if (choice==row.options.length) {
        final input=await ask(context,'手动匹配','歌曲和歌手',initial:row.song.name+' '+row.song.artist);
        if (input==null || !mounted || input.isEmpty) return;
        await plan.match(only:row,term:input);
        if (plan.message!=null) return;
        continue;
      }
      setState((){
        row.lookedUp=true;
        row.automatic=false;
        row.chosen=choice<row.options.length?row.options[choice]:null;
      });
      return;
    }
  }

  Future<void> _save() async {
    if (plan.running || !plan.valid) return;
    final selected=plan.chosen;
    if (selected.isEmpty) {notice(context,'先选择要加入的曲目');return;}
    final title=await ask(context,'保存 '+selected.length.toString()+' 首到本机','歌单名称，同名歌单会追加',
        initial:widget.ref.source.label+' '+widget.ref.id.characters.take(12).toString());
    if (title==null || !mounted || !plan.valid || widget.player._dead) return;
    final book=widget.player.book;
    if (!book.lists.contains(title) && !book.create(title)) {
      notice(context,'请检查名称与歌单数量');
      return;
    }
    final added=book.add(title,selected);
    Navigator.pop(context,added);
  }

  @override
  Widget build(BuildContext context) {
    final count=plan.rows.length;
    final error=plan.valid?plan.message:'当前账号已更换，请退出后重新导入';
    void primary(){
      if (plan.running) {
        setState(plan.cancel);
      } else if (count==0) {
        setState((){unawaited(plan.load(widget.ref,widget.address));});
      } else if (plan.cursor<count) {
        unawaited(plan.match());
      } else {
        unawaited(_save());
      }
    }
    return Dialog(backgroundColor:const Color(0xff111926),insetPadding:const EdgeInsets.all(16),
      child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:660,maxWidth:780),
        child:Padding(padding:const EdgeInsets.fromLTRB(16,12,16,12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(widget.ref.source.label+' · 已查找 '+plan.cursor.toString()+' / '+count.toString()+
                ' · 已选择 '+plan.chosen.length.toString(),maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:_tvInk,fontSize:18,fontWeight:FontWeight.bold)),
            if (plan.running) LinearProgressIndicator(value:count==0?null:plan.cursor/count),
            if (error!=null) Text(error,maxLines:2,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Color(0xffffbeab))),
            SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
              if (plan.valid) SizedBox(width:174,child:_TvRow(plan.running?'暂停':count==0?'重试':
                plan.cursor==count?'保存选择':plan.cursor>0?'继续匹配':'开始匹配',primary,autofocus:true)),
              if (plan.valid && count>0 && plan.cursor<count && !plan.running)
                SizedBox(width:174,child:_TvRow('保存选择',_save,translate:true)),
              SizedBox(width:130,child:_TvRow('退出',()=>Navigator.pop(context),translate:true)),
            ])),
            Expanded(child:ListView.builder(itemCount:count,itemBuilder:(_,i){
              final row=plan.rows[i];
              final label=row.chosen?.title??(row.lookedUp?'手动选择或跳过':'待匹配');
              return ExcludeFocus(excluding:plan.running,child:_TvRow(row.label,()=>_choose(row),
                icon:row.chosen==null?Icons.music_note_outlined:Icons.check_circle_outline,
                value:label,selected:row.chosen!=null));
            })),
          ]))));
  }
}
