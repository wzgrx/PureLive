part of '../astra_presentation.dart';

typedef _SlotChoice = ({Room? room,bool options});

class _WallChooser extends StatefulWidget {
  const _WallChooser({required this.s,required this.slot,required this.open,
    required this.current,required this.volume,required this.level});
  final Services s;
  final int slot;
  final List<String?> open;
  final Room? current;
  final ValueChanged<double> volume;
  final double level;
  @override
  State<_WallChooser> createState()=>_WallChooserState();
}

class _WallChooserState extends State<_WallChooser> {
  final query=TextEditingController();
  bool get tv=>widget.s.televisionLayout;
  late final follows=widget.s.library.favorites, history=widget.s.library.history;
  late final entries=<String,List<Room>>{
    '关注':follows,'历史记录':history,
    '轮播列表':RoomQueue(widget.s.library).read(),
    '网络电视':widget.s.guide.channels,
  };
  late String category=follows.isEmpty?'历史记录':'关注';
  late double volume=widget.level;
  bool waiting=false;
  String? error;
  int generation=0;

  @override
  void dispose() {
    generation++;
    query.dispose();
    super.dispose();
  }

  Future<void> _group(String next) async {
    final ticket=++generation;
    setState(() { category=next; query.clear(); error=null; waiting=false; });
    if(next!='网络电视' || entries[next]!.isNotEmpty) return;
    setState(()=>waiting=true);
    try {
      await widget.s.guide.ensureChannels();
      if(mounted && generation==ticket) entries[next]=widget.s.guide.channels;
    } catch (_) {
      if(mounted && generation==ticket) error='频道读取失败，选择网络电视重试';
    } finally {
      if(mounted && generation==ticket) setState(()=>waiting=false);
    }
  }

  void _return(Room room) => Navigator.pop<_SlotChoice>(context,(room:room,options:false));

  Future<void> _link() async {
    final result=await _enterLink(context,widget.s,slot:widget.slot);
    if (mounted && result!=null) _return(result);
  }

  Future<void> _submit(String input) async {
    final value=input.trim();
    if(value.isEmpty || waiting || !value.contains('://')) return;
    final ticket=++generation;
    setState(() {waiting=true;error=null;});
    try {
      final result=await widget.s.catalog.locate(value);
      if(!mounted || generation!=ticket || query.text.trim()!=value) return;
      if(result==null) {error='未识别直播间链接';return;}
      _return(result);
    } catch (_) {
      if(mounted && generation==ticket) error='未取得该直播间，请重试';
    } finally {
      if(mounted && generation==ticket)setState(()=>waiting=false);
    }
  }

  Widget _gain() {
    final text=volume.round().toString()+'%';
    return Padding(padding:const EdgeInsets.symmetric(horizontal:12),
      child:Row(children:[
        const Icon(Icons.volume_up_outlined,size:20),
        Expanded(child:Slider(max:100,value:volume,semanticFormatterCallback:(v)=>v.round().toString()+'%',
          onChanged:(v) {setState(()=>volume=v);widget.volume(v);})),
        // Reserve exactly the width of the largest percentage in this font.
        Stack(alignment:Alignment.centerRight,children:[
          const ExcludeSemantics(child:Opacity(opacity:0,child:Text('100%'))),Text(text),
        ]),
      ]));
  }

  Widget _entry(Room room) {
    final slot=widget.open.indexOf(room.id.key);
    final selected=slot==widget.slot;
    if(tv) return _TvRow(room.name,()=>_return(room),
        selected:selected,icon:selected?Icons.check:slot>=0?Icons.center_focus_strong:Icons.add_circle_outline,
        value:(slot<0?'':'画面 '+(slot+1).toString()+' · ')+room.title);
    final cover=room.cover;
    return ListTile(
      key:ValueKey(room.id.key),selected:selected,
      selectedTileColor:Theme.of(context).colorScheme.secondaryContainer,
      leading:cover==null ? const Icon(Icons.live_tv) :
        ClipRRect(borderRadius:BorderRadius.circular(6),child:SizedBox(
          width:58,height:38,child:_VisibleCover(widget.s.covers,cover,148))),
      title:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis),
      subtitle:Text((slot<0?'':'第 '+(slot+1).toString()+' 格 · ')+room.title,
          maxLines:1,overflow:TextOverflow.ellipsis),
      trailing:Icon(selected?Icons.check_circle:slot>=0?Icons.center_focus_strong:Icons.add_circle_outline),
      onTap:()=>_return(room),
    );
  }

  @override
  Widget build(BuildContext context) {
    final search=query.text.trim().toLowerCase();
    final list=entries[category]!.where((room)=>search.isEmpty ||
        [room.name,room.title,room.id.value,room.id.source].any((s)=>s.toLowerCase().contains(search))).toList();
    // The enclosing room sheet already reserves the keyboard insets.
    return Material(color:tv?_tvPanel:Theme.of(context).colorScheme.surface,
      child:LayoutBuilder(builder:(context,box) {
        final short=box.maxHeight<350;
        return Column(children:[
          Offstage(offstage:box.maxHeight<220,child:Row(children:[
            const SizedBox(width:12),
            Expanded(child:Text('第 '+(widget.slot+1).toString()+' 格 · '+(widget.current?.name??'选择直播间'),
              style:Theme.of(context).textTheme.titleMedium?.copyWith(color:tv?_tvInk:null),maxLines:1,overflow:TextOverflow.ellipsis)),
            if(!tv) IconButton(tooltip:'本格设置',icon:const Icon(Icons.tune),
              onPressed:()=>Navigator.pop<_SlotChoice>(context,(room:null,options:true))),
            IconButton(tooltip:'关闭选台',color:tv?_tvInk:null,icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(context)),
          ])),
          if(!tv && widget.current!=null) Offstage(offstage:short,child:_gain()),
          Offstage(offstage:box.maxHeight<195,child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(
            children:[for(final name in entries.keys) Padding(
              padding:const EdgeInsets.symmetric(horizontal:4),
              child:ChoiceChip(label:Text(name),autofocus:tv && category==name,selected:category==name,
                onSelected:(_)=>_group(name))),
            ]))),
          Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),child:TextField(
            controller:query,maxLines:1,style:tv?const TextStyle(color:_tvInk):null,
            textInputAction:TextInputAction.search,
            onSubmitted:_submit,onChanged:(_)=>setState(()=>error=null),
            decoration:InputDecoration(hintText:'主播、标题或直播间链接',isDense:true,
              hintStyle:tv?const TextStyle(color:_tvSoft):null,
              prefixIconColor:tv?_tvSoft:null,suffixIconColor:tv?_tvInk:null,
              prefixIcon:const Icon(Icons.search),
              suffixIcon:search.isEmpty?IconButton(tooltip:'链接与手机输入',onPressed:_link,icon:const Icon(Icons.add_link))
                  :IconButton(tooltip:'清除搜索',onPressed:()=>setState(() { query.clear(); error=null; }),
                      icon:const Icon(Icons.close)),
              border:const OutlineInputBorder()))),
          if(waiting)const LinearProgressIndicator(),
          Expanded(child:error!=null || list.isEmpty ?
              Center(child:Text(error??(waiting?'正在加载':'没有匹配的直播间'),style:TextStyle(color:tv?_tvSoft:null))) :
              ListView.builder(key:ValueKey((category,search)),itemCount:list.length,
                  itemBuilder:(_,i)=>_entry(list[i]))),
        ]);
      }));
  }
}
