part of '../astra_presentation.dart';

enum _AreaInput {
  manual('手动添加','分区编号','分区号,类型，例如 1010016,1'),
  search('搜索分区','分区名称','搜索平台未列出的分区'),
  link('链接解析','房间号或链接','抖音房间号、直播分享链接或官方分区网址');
  const _AreaInput(this.name,this.field,this.hint);
  final String name,field,hint;
}

/// Preview has no persistence side effects. Any edit, including a local name
/// change, invalidates the outstanding lookup and its confirmation dialog.
class _CustomAreas extends StatefulWidget {
  const _CustomAreas(this.s,this.site);
  final Services s;
  final RoomPartitionSource site;
  @override
  State<_CustomAreas> createState()=>_CustomAreasState();
}

class _CustomAreasState extends State<_CustomAreas> {
  final text=TextEditingController();
  final name=TextEditingController();
  late final shelf=_AreaShelf(widget.s);
  bool get tv=>widget.s.televisionLayout;
  _AreaInput mode=_AreaInput.manual;
  int generation=0;
  bool busy=false;
  String? error;
  List<AreaReference> results=const [];
  late final saved={for(final row in shelf.read()) row.key:row};

  @override
  void dispose() {
    generation++;
    text.dispose();
    name.dispose();
    super.dispose();
  }

  void _invalidate({_AreaInput? next}) {
    generation++;
    setState(() {
      if (next!=null && next!=mode) {
        mode=next;
        text.clear();
        name.clear();
      }
      results=const [];
      error=null;
      busy=false;
    });
  }

  Future<void> _input(TextEditingController field,String title,String hint) async {
    final ticket=generation;
    final result=await _TvEditor.of(widget.s).askFor(context,widget.s,title,hint,
        initial:field.text,limit:field==name?60:4096,share:mode==_AreaInput.link && field==text);
    if (!mounted || result==null || ticket!=generation) return;
    field.text=result;
    _invalidate();
  }

  Future<List<AreaReference>> _lookup(_AreaInput kind,String query,String label) async {
    final site=widget.site;
    if (kind==_AreaInput.search) {
      final response=await site.searchAreas(query);
      final matches=<String,AreaReference>{};
      for (final row in response.entries.take(100)) {
        final value=DouyinPartition.parse(row.key,name:row.value);
        if (value!=null && value.name.length<=120) matches.putIfAbsent(value.code,()=>value);
      }
      return matches.values.toList();
    }
    final code=DouyinPartition.parse(query,name:label);
    if (code!=null) return [code];
    if (kind==_AreaInput.manual) {
      throw const Failure(Problem.malformed,'请填写分区号和类型，例如 1010016,1，类型可以是 0');
    }
    final input=_roomInputs(widget.s,query);
    if (input.length>1) throw const Failure(Problem.malformed,'一次只解析一个链接，请保留要添加的分区或直播间');
    final value=input.firstOrNull??query;
    final area=DouyinPartition.parse(value,name:label);
    if (area!=null) return [area];
    final room=RegExp(r'^[1-9]\d{0,21}$').hasMatch(value)
        ?Room(RoomId(site.id,value),name:value,title:'',lookupHint:true)
        :await widget.s.catalog.locate(value);
    if (room==null || room.id.source!=site.id) {
      throw const Failure(Problem.malformed,'请填写抖音房间号或有效的直播间、分区链接');
    }
    final ref=await site.partitionForRoom(room);
    if (ref==null) throw const Failure(Problem.unavailable,'直播间没有返回所属分区，可搜索名称或手动添加');
    return [(code:ref.code,parent:ref.parent,name:label.isEmpty?ref.name:label)];
  }

  Future<void> _preview() async {
    if (busy) return;
    final input=text.text.trim(),alias=name.text.trim();
    final ticket=++generation;
    FocusScope.of(context).unfocus();
    setState(() {busy=true;results=const [];error=null;});
    try {
      if (input.isEmpty || input.length>4096) throw const Failure(Problem.malformed,'请先填写有效内容');
      if (alias.length>60 || alias.contains('://') || RegExp(r'[\x00-\x1f]').hasMatch(alias)) {
        throw const Failure(Problem.malformed,'请使用 60 字以内的本地名称');
      }
      final values=await _lookup(mode,input,alias).timeout(const Duration(seconds:15));
      if (!mounted || ticket!=generation) return;
      setState(() {
        results=values;
        if (values.isEmpty) error='没有匹配的分区，请更换关键词或使用房间号';
      });
    } catch(e) {
      if (mounted && ticket==generation) setState(()=>error=e is Failure?e.description:'分区解析失败，请稍后重试');
    } finally {
      if (mounted && ticket==generation) setState(()=>busy=false);
    }
  }

  _AreaLink _link(AreaReference area)=>_AreaLink(widget.site,area.code,area.name,areaType:area.parent);

  Future<void> _follow(AreaReference area) async {
    final ticket=generation;
    final link=_link(area);
    final existing=saved[link.key];
    if (existing!=null) {
      Navigator.pop(context,existing);
      return;
    }
    final answer=await _systemChoice(context,tv,'关注「'+link.title+'」分区？',
        ['取消','关注分区'],info:widget.site.title+' · '+area.code+'。只保存分区身份和本地名称。');
    if (!mounted || ticket!=generation || answer!=1) return;
    try {
      shelf.change([link],true);
      if (!mounted) return;
      Navigator.pop(context,link);
    } catch(e) {
      if (mounted) setState(()=>error=e is Failure?e.description:'分区保存失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final hint=mode.hint;
    final action=mode==_AreaInput.search?'搜索分区':'解析预览';
    final fields=<Widget>[
      if(tv) ...[
        _TvRow('添加方式',() async {
          final pick=await _systemChoice(context,true,'添加方式',
              [for (final item in _AreaInput.values) item.name],selected:mode.index);
          if (mounted && pick!=null) _invalidate(next:_AreaInput.values[pick]);
        },value:mode.name,autofocus:true,firstInPane:true,translate:true),
        _TvRow(mode.field,()=>_input(text,mode.field,hint),value:text.text.isEmpty?hint:text.text),
        if (mode!=_AreaInput.search)
          _TvRow('本地名称',()=>_input(name,'本地名称','可留空，关注后也可改名'),value:name.text.isEmpty?'可选':name.text,translate:true),
        _TvRow(action,_preview,icon:AstraIcons.search,enabled:!busy),
      ] else ...[
        Wrap(spacing:8,runSpacing:4,children:[
          for (final item in _AreaInput.values)
            ChoiceChip(label:Text(item.name),selected:item==mode,onSelected:(_)=>_invalidate(next:item)),
        ]),
        const SizedBox(height:14),
        TextField(key:ValueKey(mode),controller:text,autofocus:true,maxLength:4096,
          autocorrect:false,enableSuggestions:false,
          decoration:InputDecoration(labelText:mode.field,hintText:hint,border:const OutlineInputBorder(),counterText:''),
          onChanged:(_)=>_invalidate(),onSubmitted:(_)=>_preview()),
        if (mode!=_AreaInput.search) ...[
          const SizedBox(height:12),
          TextField(controller:name,maxLength:60,decoration:const InputDecoration(
              labelText:'本地名称（可选）',hintText:'关注后也可改名',border:OutlineInputBorder()),
              onChanged:(_)=>_invalidate(),onSubmitted:(_)=>_preview()),
        ],
        const SizedBox(height:10),
        FilledButton.icon(icon:const Icon(AstraIcons.search),onPressed:busy?null:_preview,label:Text(action)),
      ],
      if (busy) const Padding(padding:EdgeInsets.symmetric(vertical:14),child:LinearProgressIndicator()),
      if (error!=null) Padding(padding:const EdgeInsets.symmetric(vertical:14),
          child:Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      if (results.isNotEmpty) const Padding(padding:EdgeInsets.symmetric(vertical:12),
          child:Text('选择分区后再确认，已有关注将保留本地名称。')),
    ];
    final list=ListView.builder(padding:const EdgeInsets.all(16),
        itemCount:fields.length+results.length,itemBuilder:(ctx,index) {
      if (index<fields.length) return fields[index];
      final item=results[index-fields.length],link=_link(item);
      final existing=saved[link.key];
      final title=existing?.title??link.title;
      final action=existing==null?'关注':'查看已关注';
      if (tv) return _TvRow(title,()=>_follow(item),value:item.code+' · '+action,leading:_SiteBadge(widget.site));
      return ListTile(leading:_SiteBadge(widget.site),title:Text(title),subtitle:Text(item.code),
          trailing:Text(action,style:TextStyle(color:Theme.of(ctx).colorScheme.primary)),onTap:()=>_follow(item));
    });
    if (tv) return TelevisionSettings.page('补充抖音分区',list);
    return Scaffold(appBar:AppBar(title:const Text('补充抖音分区')),
        body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),child:list))));
  }
}
