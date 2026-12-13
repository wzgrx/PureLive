part of '../astra_presentation.dart';

extension _LocalRecordNavigation on _Playing {
  String? get _clipId=>room.id.source=='direct' && room.link?.scheme=='file' &&
      room.id.value.startsWith('clip-')?room.id.value.substring(5):null;

  Future<void> _recordNavigation([int step=0]) async {
    final id=_clipId;
    if(id==null || !mounted || leaving || _choosing || locked || floating ||
        ModalRoute.of(context)?.isCurrent!=true) return;
    _choosing=true;
    _hide?.cancel();
    final jobs=widget.s.recorder;
    bool current()=>mounted && !leaving && _clipId==id && ModalRoute.of(context)?.isCurrent==true;
    try {
      var list=jobs.related(id);
      if(list.isEmpty || step==0) {
        await jobs.refresh();
        if(!current()) return;
        list=jobs.related(id);
      }
      final index=list.indexWhere((file)=>file.id==id);
      if(index<0) { notice(context,'当前录制已移动，请重新打开录制中心'); return; }
      final CapturedFile? next;
      if(step!=0) {
        final position=index+step;
        if(position<0 || position>=list.length) {
          notice(context,step<0?'已是第一段录制':'已是最后一段录制');
          return;
        }
        next=list[position];
      } else {
        next=await _roomSheet<CapturedFile>(context,
            _ClipPicker(list,index,widget.s.televisionLayout),width:476,
            videoEnd:_videoBottom(),label:'关闭录制列表');
      }
      if(!current() || next==null || next.id==id) return;
      final latest=jobs.files.where((file)=>file.id==next.id &&
          file.roomKey==next.roomKey && file.size==next.size).firstOrNull;
      if(latest==null) { notice(context,'所选录制已变化，请刷新后重试'); return; }
      await switchTo(jobs.archive.open(latest));
    } on Failure catch(error) {
      if(mounted) notice(context,error.description);
    } catch (_) {
      if(mounted) notice(context,'录制文件暂不可用，请检查保存目录');
    } finally {
      _choosing=false;
      if(mounted && !leaving && ModalRoute.of(context)?.isCurrent==true) {
        _cinemaFocus.requestFocus();
        _reveal();
      }
    }
  }
}

class _ClipPicker extends StatefulWidget {
  const _ClipPicker(this.files,this.index,this.tv);
  final List<CapturedFile> files;
  final int index;
  final bool tv;
  @override State<_ClipPicker> createState()=>_ClipPickerState();
}

class _ClipPickerState extends State<_ClipPicker> {
  late final ScrollController scroll;
  late double extent;
  bool initial=true;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    extent=(widget.tv?76.0:52.0)+MediaQuery.textScalerOf(context).scale(widget.tv?42:30);
    if(initial) {
      scroll=ScrollController(initialScrollOffset:extent*widget.index,keepScrollOffset:false);
      initial=false;
    }
  }
  @override void dispose() { scroll.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final tv=widget.tv;
    final colors=Theme.of(context).colorScheme;
    final ink=tv?_tvInk:colors.onSurface;
    return ColoredBox(color:tv?_tvPanel:colors.surface,child:Column(children:[
      Padding(padding:const EdgeInsets.only(left:16,right:6),child:Row(children:[
        Expanded(child:Text('同一直播间的录制 · '+widget.files.length.toString(),
            style:TextStyle(color:ink,fontSize:18,fontWeight:FontWeight.bold),
            maxLines:1,overflow:TextOverflow.ellipsis)),
        IconButton(tooltip:'关闭',onPressed:()=>Navigator.pop(context),icon:Icon(Icons.close,color:ink)),
      ])),
      Expanded(child:ListView.builder(controller:scroll,itemExtent:extent,
          itemCount:widget.files.length,itemBuilder:(ctx,i) {
        final item=widget.files[i];
        final active=widget.index==i;
        final title=item.created.toLocal().toString().split('.').first;
        final info=item.id.split('.')[1].toUpperCase()+' · '+_bytes(item.size)+
            (item.incomplete?' · 中断原片':'');
        void choose()=>Navigator.pop(ctx,item);
        if(tv) return _TvRow(title,choose,autofocus:active,selected:active,value:info,
            icon:active?Icons.equalizer:Icons.movie_outlined);
        return Center(child:ListTile(selected:active,autofocus:active,onTap:choose,
            selectedTileColor:colors.secondaryContainer,
            leading:Icon(active?Icons.equalizer:Icons.movie_outlined),
            title:Text(title,maxLines:1,overflow:TextOverflow.ellipsis),
            subtitle:Text(info,maxLines:1,overflow:TextOverflow.ellipsis)));
      })),
    ]));
  }
}
