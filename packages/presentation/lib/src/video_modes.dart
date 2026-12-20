part of '../astra_presentation.dart';

// Preserve the six persisted Neon indices across platforms.
const _fitModes=<BoxFit,String>{
  BoxFit.contain:'完整显示',BoxFit.cover:'居中裁剪',BoxFit.fill:'拉伸铺满',
  BoxFit.fitHeight:'按高度',BoxFit.fitWidth:'按宽度',BoxFit.scaleDown:'仅缩小',
};
BoxFit _savedFit(Library store)=>_fitModes.keys.elementAt(
    preferenceRules['videoFitIndex']!.normalize(store.preference('videoFitIndex')) as int);

Widget _fitControl(BuildContext context,Library store,bool tv,ValueChanged<BoxFit> changed) {
  final fit=_savedFit(store);
  return _systemLine(tv,'画面比例',() async {
    final picked=await _roomSheet<int>(context,_FitPicker(fit,tv),width:370,label:ClientWords.of(context,'关闭画面设置'));
    if(picked==null || !context.mounted) return;
    store.setPreference('videoFitIndex',picked);
    changed(_fitModes.keys.elementAt(picked));
  },value:ClientWords.of(context,_fitModes[fit]!),icon:fit == BoxFit.cover ? AstraIcons.fitActive : AstraIcons.fit);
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
        IconButton(tooltip:ClientWords.of(context,'关闭'),color:tv?_tvInk:null,onPressed:()=>Navigator.pop(context),
            icon:const Icon(Icons.close)),
      ]),
      for(final (i,mode) in _fitModes.entries.indexed)
        if(tv) _TvRow(mode.value,()=>Navigator.pop(context,i),autofocus:mode.key==fit,
          translate:true,selected:mode.key==fit,icon:mode.key==fit?Icons.check:null)
        else ListTile(title:AstraText(mode.value),selected:mode.key==fit,autofocus:mode.key==fit,
          trailing:mode.key==fit?const Icon(Icons.check):null,onTap:()=>Navigator.pop(context,i)),
    ])));
}

extension _DesktopStreamChoice on _Playing {
  bool get _splitPickers=>widget.s.desktop==null || widget.s.televisionLayout ||
      widget.s.library.preference('livePlayDesktopSplitPickers')==true &&
      MediaQuery.sizeOf(context).width>=1000;

  ({String quality,String line,bool ready}) get _streamLabels {
    final data=session.info;
    final i=session.selected;
    if (data==null || i<0 || i>=data.lines.length) {
      return (quality:ClientWords.of(context,'画质'),line:ClientWords.of(context,'线路'),ready:false);
    }
    final number=QualityOrder.lineNumber(data,i);
    final quality=_qualityText(context,QualityOrder.caption(data.lines,i).trim());
    return (quality:quality.isEmpty?ClientWords.of(context,'画质'):quality,
        line:ClientWords.of(context,'线路 {index}',args:{'index':number}),ready:true);
  }

  Widget _mergedStream(String quality,String line,{required bool onVideo}) {
    final ink=onVideo?Colors.white:Theme.of(context).colorScheme.onSurface;
    return PopupMenuButton<RoomAction>(
      tooltip:ClientWords.of(context,'画质与线路')+' · '+quality+' · '+line,enabled:_streamLabels.ready,
      onOpened:()=>_hide?.cancel(),onCanceled:_armHide,onSelected:menu,
      itemBuilder:(_)=>[
        for (final option in [(RoomAction.quality,AstraIcons.quality,ClientWords.of(context,'画质')+' · '+quality),
                              (RoomAction.lines,AstraIcons.line,line)])
          PopupMenuItem(value:option.$1,child:Row(children:[
            Icon(option.$2,size:20),const SizedBox(width:10),
            Flexible(child:Text(option.$3,maxLines:2,overflow:TextOverflow.ellipsis)),
          ])),
      ],
      child:Material(color:onVideo?Colors.black45:Colors.transparent,
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10),
          side:BorderSide(color:onVideo?Colors.white30:Colors.transparent)),
        child:SizedBox(height:44,child:LayoutBuilder(builder:(ctx,box) {
          if(box.maxWidth<78) return Icon(switch(_activeTool) {
            RoomAction.quality=>AstraIcons.qualityActive,
            RoomAction.lines=>AstraIcons.lineActive,
            _=>AstraIcons.quality,
          },size:20,color:ink);
          final compact = box.maxWidth < 154;
          final scale = MediaQuery.textScalerOf(ctx).scale(13) / 13;
          final showLine = box.maxWidth >= 174 * scale.clamp(1, 2);
          final label = box.maxWidth < 120 * scale
              ? quality.replaceFirst(RegExp(r'^原画\s*(?=\d)'), '')
              : quality;
          return Padding(padding:EdgeInsets.symmetric(horizontal:compact ? 5 : 10),child:Row(children:[
            Expanded(child:Text(label+(showLine?' · '+line:''),maxLines:1,
              overflow:TextOverflow.ellipsis,textAlign:TextAlign.center,
              style:TextStyle(color:ink,fontSize:13,fontWeight:FontWeight.w600))),
            Icon(Icons.expand_more,color:ink,size:17),
          ]));
        }))));
  }
}
