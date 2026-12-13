part of '../astra_presentation.dart';

Future<bool> _organize(BuildContext context,Services s,{List<Room>? rooms,bool remove=false,
    Set<String>? selected}) async {
  return await Navigator.push<bool>(context,MaterialPageRoute<bool>(builder:(_)=>
      _BatchPage(s,rooms,remove,selected)))==true;
}

class _BatchPage extends StatefulWidget {
  const _BatchPage(this.s,this.rooms,this.remove,this.selected);
  final Services s;
  final List<Room>? rooms;
  final bool remove;
  final Set<String>? selected;
  @override
  State<_BatchPage> createState()=>_BatchPageState();
}

class _BatchPageState extends State<_BatchPage> {
  Services get s=>widget.s;
  bool get tv=>s.televisionLayout;
  late final importer=FollowImport(s.catalog,s.library,s.extractLinks);
  late final sites={for (final source in s.catalog.all)
    if(source is StatusSource && !const ['direct','replay','iptv'].contains(source.id))
      source.id:source.title};
  final raw=TextEditingController();
  final filter=TextEditingController();
  final picks=<RoomId>{};
  late final labels=s.library is FollowNotes ?
      (s.library as FollowNotes).loadFollowNotes().labels:const <String,List<String>>{};
  List<Room>? rooms;
  String? source;
  ImportProgress? progress;
  bool busy=false,writing=false;
  int revision=0;
  String? warning;
  int present=0;

  @override
  void initState(){
    super.initState();
    if (widget.rooms!=null) _set(widget.rooms!);
  }
  void _set(List<Room> items) {
    final unique=<RoomId,Room>{};
    present=0;
    for(final item in items) {
      if (unique.containsKey(item.id)) continue;
      if (s.library.follows(item.id)!=widget.remove) {present++;continue;}
      unique[item.id]=item;
    }
    rooms=unique.values.toList();
    filter.clear();
    picks.clear();
    if (widget.selected!=null) {
      picks.addAll(unique.keys.where((id)=>widget.selected!.contains(id.key)));
    } else if(widget.rooms==null && !widget.remove) {
      picks.addAll(unique.keys);
    }
  }

  @override
  void dispose() {
    revision++;
    importer.cancel();
    filter.dispose();
    raw.dispose();
    super.dispose();
  }
  Future<void> _load() async {
    if (busy) return;
    setState((){busy=true;warning=null;});
    try {
      final input=await s.readFollowFile();
      if (input!=null && mounted) raw.text=input;
    } catch (_) {
      if (mounted) setState(()=>warning='请选择 4 MiB 以内的 UTF-8 文本或 JSON 文件');
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }
  Future<void> _preview() async {
    if (busy || raw.text.trim().isEmpty) return;
    final stamp=++revision;
    setState((){busy=true;warning=null;progress=null;});
    try {
      final list=await importer.preview(raw.text,site:source,update:(value){
        if (mounted && stamp==revision) setState(()=>progress=value);
      });
      if (!mounted || stamp!=revision) return;
      if (list.isEmpty) {
        warning='没有可新增的房间。请检查平台、房号和链接，或稍后重试。';
      } else {
        _set(list);
      }
    } catch (e) {
      if (mounted && stamp==revision) warning=e is Failure?e.description:
          '内容格式有误，或超过 5,000 条记录。请检查文本或拆分文件。';
    } finally {
      if (mounted && stamp==revision) setState(()=>busy=false);
    }
  }
  void _cancel(){
    revision++;
    importer.cancel();
    setState((){busy=false;warning='已取消，关注列表保持原样';});
  }

  Future<void> _commit() async {
    if (picks.isEmpty || rooms==null || writing) return;
    final snapshot=rooms!.where((r)=>picks.contains(r.id)).toList();
    final verb=widget.remove?'取消关注':'关注';
    final answer=await _systemChoice(context,tv,'$verb '+snapshot.length.toString()+' 个房间？',
      ['返回检查','确定$verb',if(!widget.remove && s.library is TagLibrary) '关注并设置标签'],info:widget.remove?'按已勾选的房间移除，保留观看历史、标签和备注。':
        '只写入勾选的房间，保留已有关注和排序。');
    if(!mounted || answer==null || answer==0) return;
    if(answer==2) {
      final applied=await _assignTags(context,s,{for(final room in snapshot) room.id.key},
          remove:false,follow:snapshot);
      if(mounted && applied) {
        notice(context,'已保存所选关注和标签');
        Navigator.pop(context,true);
      }
      return;
    }
    setState(()=>writing=true);
    try {
      final changed=(s.library as FollowWriter).writeFollowing(snapshot,remove:widget.remove);
      if (!mounted) return;
      notice(context,'已$verb $changed 个房间');
      Navigator.pop(context,true);
    } catch (_) {
      if (mounted) setState((){writing=false;warning='保存失败，已回滚这次操作';});
    }
  }

  void _toggle(RoomId id) {
    setState((){
      if(!picks.add(id)) picks.remove(id);
    });
  }
  Widget _note(String text)=>Padding(padding:const EdgeInsets.symmetric(vertical:8),
    child:Semantics(liveRegion:true,child:Text(text)));
  @override
  Widget build(BuildContext context) {
    final value=progress;
    final title=widget.remove?'批量取消关注':'批量关注';
    final term=filter.text.trim().toLowerCase();
    final matches=rooms?.where((r)=>term.isEmpty ||
      [r.name,r.title,r.id.value,sites[r.id.source]??r.id.source,...?labels[r.id.key]]
          .any((v)=>v.toLowerCase().contains(term))).toList()??const <Room>[];
    final banner=[
      if (value!=null) _note('已处理 '+value.seen.toString()+' / '+value.total.toString()+
          '  ·  已关注 '+value.existing.toString()+'  ·  重复 '+value.duplicate.toString()+
          '  ·  未识别或失败 '+value.failed.toString()),
      if (warning!=null) _note(warning!),
    ];
    return Scaffold(appBar:AppBar(title:Text(title),actions:[
      if(rooms!=null && widget.rooms==null)
        TextButton(onPressed:()=>setState((){rooms=null;progress=null;picks.clear();}),
          child:const Text('编辑来源')),
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:860),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:
        rooms==null?ListView(children:[
          const Text('逐行粘贴直播间链接、PureLive 分享码，或使用“平台:房号”。仅有房号时请先选平台。预览会向对应平台核对状态，不会打开播放器。'),
          ListTile(autofocus:tv,contentPadding:EdgeInsets.zero,
            title:const Text('裸房号所属平台'),subtitle:Text(sites[source]??'未指定'),
            trailing:const Icon(Icons.expand_more),onTap:busy?null:() async {
              final selected=await _systemChoice(context,tv,'选择平台',['未指定',...sites.values]);
              if (selected!=null && mounted) setState(()=>source=selected==0?null:sites.keys.elementAt(selected-1));
            }),
          TextField(controller:raw,enabled:!busy,minLines:4,maxLines:9,autocorrect:false,enableSuggestions:false,
            decoration:const InputDecoration(hintText:'粘贴链接、房号或 JSON',border:OutlineInputBorder())),
          const SizedBox(height:14),
          Wrap(spacing:12,runSpacing:8,children:[
            OutlinedButton.icon(onPressed:busy?null:_load,icon:const Icon(Icons.file_open),label:const AstraText('选择文件')),
            if (busy && progress!=null)
              FilledButton(onPressed:_cancel,child:const Text('取消解析'))
            else FilledButton(onPressed:busy?null:_preview,child:const Text('解析并预览')),
          ]),
          if (busy) Padding(padding:const EdgeInsets.only(top:12),
            child:LinearProgressIndicator(value:value==null || value.total==0?null:value.seen/value.total)),
          ...banner,
        ]):Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          TextField(controller:filter,onChanged:(_)=>setState((){}),
            decoration:const InputDecoration(prefixIcon:Icon(Icons.search),hintText:'主播、标题、房号、平台或标签')),
          Expanded(child:ListView.builder(itemCount:matches.length+1,itemBuilder:(ctx,i) {
            if(i==0) return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              ...banner,
              if (present>0 && !widget.remove) _note('已排除 $present 个已关注房间'),
              if (matches.isEmpty) _note('没有可选择的房间'),
              Wrap(spacing:8,children:[
                TextButton(autofocus:tv,onPressed:()=>setState(()=>picks.addAll(matches.map((r)=>r.id))),
                  child:Text('全选当前 '+matches.length.toString()+' 项')),
                TextButton(onPressed:()=>setState(()=>picks.removeAll(matches.map((r)=>r.id))),child:const Text('取消当前选择')),
                TextButton(onPressed:()=>setState((){
                  for (final room in matches) {if (!picks.add(room.id)) picks.remove(room.id);}
                }),child:const Text('反选当前')),
                TextButton(onPressed:()=>setState(picks.clear),child:const Text('全部清除')),
              ])]);
            final room=matches[i-1];
            return CheckboxListTile(value:picks.contains(room.id),
              secondary:_portraitImage(s.covers,room.avatar,40),
              title:Text(room.name.isEmpty?room.title:room.name,maxLines:1,overflow:TextOverflow.ellipsis),
              subtitle:Text((sites[room.id.source]??room.id.source)+' · '+room.id.value+
                (room.title.isNotEmpty?'  '+room.title:''),maxLines:2,overflow:TextOverflow.ellipsis),
              onChanged:writing?null:(_)=>_toggle(room.id));
          })),
          Padding(padding:const EdgeInsets.symmetric(vertical:10),child:FilledButton(
            onPressed:writing || picks.isEmpty?null:_commit,
            child:Text('$title  ·  共选中 '+picks.length.toString()+' 项'))),
        ]))))));
  }
}
