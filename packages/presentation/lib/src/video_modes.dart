part of '../astra_presentation.dart';

// Preserve the six persisted Neon indices across platforms.
const _fitModes=<BoxFit,String>{
  BoxFit.contain:'完整显示',BoxFit.cover:'居中裁剪',BoxFit.fill:'拉伸铺满',
  BoxFit.fitHeight:'按高度适配',BoxFit.fitWidth:'按宽度适配',BoxFit.scaleDown:'仅缩小',
};
BoxFit _savedFit(Library store)=>_fitModes.keys.elementAt(
    preferenceRules['videoFitIndex']!.normalize(store.preference('videoFitIndex')) as int);

Widget _fitControl(BuildContext context,Library store,bool tv,ValueChanged<BoxFit> changed) {
  final fit=_savedFit(store);
  return _systemLine(tv,'画面比例',() async {
    final picked=await _roomSheet<int>(context,_FitPicker(fit,tv),width:370,label:'关闭画面比例');
    if(picked==null || !context.mounted) return;
    store.setPreference('videoFitIndex',picked);
    changed(_fitModes.keys.elementAt(picked));
  },value:_fitModes[fit],icon:Icons.aspect_ratio);
}
class _FitPicker extends StatelessWidget {
  const _FitPicker(this.fit,this.tv);
  final BoxFit fit;
  final bool tv;
  @override
  Widget build(BuildContext context)=>ColoredBox(color:tv?_tvPanel:Theme.of(context).colorScheme.surface,
    child:SingleChildScrollView(padding:const EdgeInsets.all(12),child:Column(children:[
      Row(children:[
        Expanded(child:AstraText('画面比例',style:Theme.of(context).textTheme.titleMedium?.copyWith(color:tv?_tvInk:null))),
        IconButton(tooltip:'关闭',color:tv?_tvInk:null,onPressed:()=>Navigator.pop(context),
            icon:const Icon(Icons.close)),
      ]),
      for(final (i,mode) in _fitModes.entries.indexed)
        if(tv) _TvRow(mode.value,()=>Navigator.pop(context,i),autofocus:mode.key==fit,
          selected:mode.key==fit,icon:mode.key==fit?Icons.check:null)
        else ListTile(title:Text(mode.value),selected:mode.key==fit,autofocus:mode.key==fit,
          trailing:mode.key==fit?const Icon(Icons.check):null,onTap:()=>Navigator.pop(context,i)),
    ])));
}

extension _DesktopStreamChoice on _Playing {
  bool get _splitPickers=>widget.s.desktop==null || widget.s.televisionLayout ||
      widget.s.library.preference('livePlayDesktopSplitPickers')==true &&
      MediaQuery.sizeOf(context).width>=1000;

  Widget _mergedStream(String quality,String line,{required bool onVideo}) {
    final ink=onVideo?Colors.white:Theme.of(context).colorScheme.onSurface;
    return PopupMenuButton<RoomAction>(
      tooltip:'画质与线路 · '+quality+' · '+line,enabled:session.info!=null,
      onOpened:()=>_hide?.cancel(),onCanceled:_armHide,onSelected:menu,
      itemBuilder:(_)=>[
        PopupMenuItem(value:RoomAction.quality,child:Text('画质 · '+quality)),
        PopupMenuItem(value:RoomAction.lines,child:Text('线路 · '+line)),
      ],
      child:Material(color:onVideo?Colors.black45:Colors.transparent,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10),
          side:BorderSide(color:onVideo?Colors.white30:Colors.transparent)),
        child:SizedBox(height:44,child:LayoutBuilder(builder:(ctx,box) {
          if(box.maxWidth<78) return Icon(Icons.tune,size:20,color:ink);
          return Padding(padding:const EdgeInsets.symmetric(horizontal:10),child:Row(children:[
            Expanded(child:Text(quality+(box.maxWidth>=174?' · '+line:''),maxLines:1,
              overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
              style:TextStyle(color:ink,fontSize:13,fontWeight:FontWeight.w600))),
            Icon(Icons.expand_more,color:ink,size:17),
          ]));
        }))));
  }
}
