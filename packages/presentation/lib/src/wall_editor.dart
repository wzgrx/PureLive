part of '../astra_presentation.dart';

typedef _WallEdit=({WallPlan plan,MatrixLayout layout,int main});

ViewingSelection _arrangeWall(ViewingSelection old,_WallEdit result) {
  final promote=result.main>0 && result.main<old.count &&
      (result.layout==MatrixLayout.overlay || result.layout==MatrixLayout.focus);
  final first=promote?old.copy(active:result.main).swap(0):old;
  return first.changeLayout(result.layout,windows:result.plan.count,railCount:result.plan.railCount);
}

extension _WallLayoutTools on _WallState {
  Future<void> _editPlan({bool overlay=false,bool focus=false}) async {
    if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
    _rotationEpoch++;
    hide?.cancel();
    final before=selection;
    final result=await _roomSheet<_WallEdit>(context,
      _WallEditor(this,before,initial:overlay?MatrixLayout.overlay:
          focus?MatrixLayout.focus:before.layout),width:486,label:'取消布局调整');
    if(!mounted) return;
    if(result!=null) {
      if(!identical(before,selection)) {
        notice(context,ClientWords.of(context,'房间已变动，请重新选择布局'));
      } else {
        final next=_arrangeWall(before,result);
        final previous=_plan;
        try {
          store.setPreference(_planKey,result.plan.encode());
          _plan=result.plan;
          change(next);
        } catch (_) {
          _plan=previous;
          if(mounted) notice(context,'布局保存失败，请检查可用空间');
        }
      }
    }
    if(mounted) {wake();_observe();}
  }
}

class _WallEditor extends StatefulWidget {
  const _WallEditor(this.owner,this.original,{required this.initial});
  final MatrixLayout initial;
  final _WallState owner;
  final ViewingSelection original;
  @override
  State<_WallEditor> createState()=>_WallEditorState();
}

class _WallEditorState extends State<_WallEditor> {
  bool get tv=>widget.owner._tv;
  int get limit=>widget.original.slots.length;
  int get auxLimit=>(limit-1).clamp(1,5);
  // Cap the preview and choices locally. Applying a caption change on a
  // smaller device must not trim the saved layout for larger screens.
  late final plan=WallPlan.read(widget.owner._plan.encode());
  late MatrixLayout layout=widget.initial;
  late bool editingFull=widget.original.full;
  int main=0,window=1;
  bool personal=false;
  static const presets={'rail':'右侧纵排','singleCorner':'单角悬浮','fourCorners':'四角铺开',
      'fivePoints':'四角与中心','custom':'自定义'};
  static const modes={
    MatrixLayout.single:'单画面',MatrixLayout.duo:'左右双画面',MatrixLayout.grid:'四宫格',
    MatrixLayout.overlay:'主辅叠加',MatrixLayout.stacked:'上下双画面',
    MatrixLayout.focus:'主次分栏',MatrixLayout.vertical:'1×4 竖排',
  };
  _WallEdit get result=>(plan:plan,layout:layout,main:main);

  Widget choice(String title,String value,List<String> options,ValueChanged<int> pick,
      {bool first=false,String? hint})=>_systemLine(tv,title,() async {
    final selected=await _systemChoice(context,tv,ClientWords.of(context,title),options,
        selected:options.indexOf(value),info:hint);
    if(mounted && selected!=null) setState(()=>pick(selected));
  },value:value,first:first);
  Widget flag(String title,bool enabled,ValueChanged<bool> apply)=>
      _systemLine(tv,title,()=>setState(()=>apply(!enabled)),toggle:enabled);
  Widget amount(String title,double value,double low,double high,int steps,ValueChanged<double> apply,
      {bool percent=false}) {
    String label(double v)=>percent?(v*100).round().toString()+'%':v.round().toString();
    if(tv) return choice(title,label(value),[for(int i=0;i<=steps;i++)
        label(low+(high-low)*i/steps)],(i)=>apply(low+(high-low)*i/steps));
    return Padding(padding:const EdgeInsets.fromLTRB(16,8,14,0),child:Column(children:[
      Row(children:[Expanded(child:Text(title)),Text(label(value))]),
      Slider(min:low,max:high,divisions:steps,value:value.clamp(low,high).toDouble(),
          semanticFormatterCallback:label,onChanged:(v)=>setState(()=>apply(v))),
    ]));
  }

  String source(int i) {
    final current=widget.owner.rooms[widget.original.slots[i]];
    return '第 '+(i+1).toString()+' 格'+(current==null?' · 空位':' · '+current.name);
  }
  Widget _picture(int index,ViewingSelection preview) {
    final room=widget.owner.rooms[preview.slots[index]];
    final caption=plan.captionFor(editingFull);
    final title=room?.title??'';
    return Stack(fit:StackFit.expand,children:[
      ColoredBox(color:Color.lerp(const Color(0xff1d3455),const Color(0xff5378a3),index/6)!),
      if(room?.cover!=null) _VisibleCover(widget.owner.s.covers,room!.cover,index==0?480:160),
      Center(child:FittedBox(fit:BoxFit.scaleDown,child:ColoredBox(color:Colors.black45,
        child:Padding(padding:const EdgeInsets.all(4),child:Text(index==0?'主画面':index.toString(),
            style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold)))))),
      if (caption.titles && title.isNotEmpty)
        LayoutBuilder(builder:(ctx,box) {
          if (box.maxHeight<36+2*MediaQuery.textScalerOf(ctx).scale(11)) return const SizedBox.shrink();
          return Align(alignment:switch(caption.place) {
            LabelPlace.upperLeft=>Alignment.topLeft,LabelPlace.upperRight=>Alignment.topRight,
            LabelPlace.lowerLeft=>Alignment.bottomLeft,LabelPlace.lowerRight=>Alignment.bottomRight,
          },child:ColoredBox(color:Colors.black54,child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:4,vertical:2),
            child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,
              style:const TextStyle(color:Colors.white,fontSize:11)))));
        }),
    ]);
  }

  Widget overview()=>Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
    child:ClipRRect(borderRadius:BorderRadius.circular(14),child:Align(
      heightFactor:1,child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:184),
        child:AspectRatio(aspectRatio:16/9,child:LayoutBuilder(builder:(ctx,box) {
          final preview=_arrangeWall(widget.original,result);
          final frames=plan.frames(box.biggest,preview,
              vertical:layout==widget.original.layout && widget.owner.vertical);
          Widget picture(int i) {
            if(layout!=MatrixLayout.overlay || i==0) {
              return Padding(padding:const EdgeInsets.all(1),child:_picture(i,preview));
            }
            return Opacity(opacity:plan.look(i).opacity,child:Container(
              clipBehavior:Clip.antiAlias,decoration:BoxDecoration(borderRadius:plan.corners(i)),
              foregroundDecoration:BoxDecoration(borderRadius:plan.corners(i),
                border:Border.all(width:i==window && plan.look(i).border==0?2:plan.look(i).border,
                  color:i==window && plan.look(i).border==0?Colors.white:plan.look(i).outline(context))),
              child:_picture(i,preview)));
          }
          return ColoredBox(color:Colors.black,child:Stack(fit:StackFit.expand,children:[
            for(final frame in frames.entries)
              Positioned.fromRect(key:ValueKey(frame.key),rect:frame.value,child:picture(frame.key)),
          ]));
        }))))));

  Future<void> _borderColor(AuxLook look) async {
    final theme=Theme.of(context).colorScheme.primary.toARGB32();
    final choices=<String,int>{
      '跟随主题':theme,'蓝色':0xff62a7ff,'暖色':0xffe65b38,'冷色':0xff00897b,
      '紫色':0xff8754c9,'白色':0xffffffff,'黑色':0xff000000,
    };
    int? color=look.themeBorder?null:look.ink;
    String? error;
    int revision=0;
    final result=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,draw)=>AlertDialog(scrollable:true,title:const Text('辅助画面边框'),
        content:SizedBox(width:400,child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Container(height:78,alignment:Alignment.center,decoration:BoxDecoration(
              color:const Color(0xff121a28),borderRadius:BorderRadius.circular(14),
              border:Border.all(color:Color(color??theme),width:look.border.clamp(1.0,8.0).toDouble())),
              child:const Text('边框预览',style:TextStyle(color:Colors.white))),
            const SizedBox(height:12),
            Wrap(spacing:8,runSpacing:6,children:[
              for(final entry in choices.entries)
                ChoiceChip(label:Text(entry.key),avatar:CircleAvatar(backgroundColor:Color(entry.value)),
                  selected:entry.key=='跟随主题'?color==null:color==entry.value,
                  autofocus:entry.key=='跟随主题',onSelected:(_)=>draw(() {
                    color=entry.key=='跟随主题'?null:entry.value;
                    revision++;
                    error=null;
                  })),
            ]),
            const SizedBox(height:12),
            TextButton.icon(icon:const Icon(Icons.palette_outlined),label:const Text('打开完整色板'),
              onPressed:() async {
                final value=await _colorDraft(ctx,color??theme,title:'辅助画面边框',inherit:true);
                if (ctx.mounted && value!=null) draw(() {color=value<0?null:value;error=null;revision++;});
              }),
            TextFormField(key:ValueKey(revision),maxLength:6,
              initialValue:((color??theme)&0xffffff).toRadixString(16).padLeft(6,'0').toUpperCase(),decoration:InputDecoration(prefixText:'#',
              labelText:'自定义颜色',errorText:error),onChanged:(raw)=>draw(() {
                final valid=RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(raw);
                error=valid?null:'请输入六位十六进制颜色';
                if(valid) color=0xff000000|int.parse(raw,radix:16);
              })),
          ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
          FilledButton(onPressed:error!=null?null:()=>Navigator.pop(ctx,color??-1),child:const AstraText('应用')),
        ])));
    if(mounted && result!=null) setState(() {
      look.themeBorder=result<0;
      if(result>=0) look.ink=result;
    });
  }

  Future<void> _size(AuxLook look) async {
    int? percent=(look.size*100).round();
    int revision=0;
    final result=await showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,draw)=>AlertDialog(scrollable:true,title:const AstraText('辅助画面大小'),
        content:SizedBox(width:380,child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Wrap(spacing:8,runSpacing:6,children:[
              for(int n=10;n<=45;n+=5)
                ChoiceChip(label:Text('$n%'),selected:percent==n,autofocus:n==10,
                    onSelected:(_)=>draw(() { percent=n; revision++; })),
            ]),
            const SizedBox(height:14),
            TextFormField(key:ValueKey(revision),initialValue:percent?.toString()??'',
              keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
              maxLength:2,decoration:InputDecoration(labelText:'自定义百分比',suffixText:'%',
                helperText:'范围 10% 至 45%',errorText:percent==null?'请输入 10 至 45 的整数':null),
              onChanged:(text)=>draw(() {
                final value=int.tryParse(text);
                percent=value!=null && value>=10 && value<=45?value:null;
              })),
          ])),actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:percent==null?null:()=>Navigator.pop(ctx,percent),child:const AstraText('确认')),
          ])));
    if(mounted && result!=null) setState(()=>look.size=result/100);
  }

  List<Widget> _overlays() {
    final count=plan.count.clamp(1,auxLimit);
    final choices=['singleCorner',if(auxLimit>=2)'rail',if(auxLimit>=4)'fourCorners',
        if(auxLimit>=5)'fivePoints'];
    final look=personal?plan.look(window):plan.common;
    final positions=['右上角','右下角','左上角','左下角','中心'];
    const shapes=['圆角','直角','圆形'];
    return [
      choice('布局方案',presets[plan.preset]!,[for(final key in choices) presets[key]!],(i){
        plan.choose(choices[i],auxLimit);
        window=1;personal=plan.overrides.containsKey(1);
      }),
      if(auxLimit>1)
        choice('辅助画面数量',count.toString(),[for(int i=1;i<=auxLimit;i++) i.toString()],(i){
          plan.count=i+1;
          window=window.clamp(1,plan.count);
          if(plan.preset!='rail') plan.preset='custom';
          personal=false;
        }),
      if(count>1)
        choice('调整小窗','小窗 '+window.toString(),[for(int i=1;i<=count;i++) '小窗 '+i.toString()],
            (i){window=i+1;personal=plan.overrides.containsKey(window);}),
      choice('小窗位置',plan.preset=='rail'?'右侧纵排':positions[plan.anchors[window-1].index],
          positions,(i)=>plan.position(window,AuxAnchor.values[i]),
          hint:'选中已占用的位置会交换两个小窗。'),
      if(count>1)
        _systemLine(tv,'将此小窗置于最上层',()=>setState(()=>plan.raise(window)),
          value:plan.order.where((i)=>i<=count).last==window?'已置顶':null),
      const Divider(),
      flag('仅为此小窗设置外观',plan.overrides.containsKey(window),(on) {
        if(on) { plan.overrides[window]=AuxLook.read(plan.common.encode()); }
        else { plan.overrides.remove(window); }
        personal=on;
      }),
      if(plan.overrides.containsKey(window))
        flag('编辑此小窗的独立外观',personal,(value)=>personal=value),
      choice(personal?'独立形状':'公共形状',shapes[look.shape.index],shapes,(i)=>look.shape=AuxShape.values[i]),
      _systemLine(tv,'辅助画面大小',()=>_size(look),value:(look.size*100).round().toString()+'%'),
      if(!tv) Slider(min:.1,max:.45,divisions:35,value:look.size,
          semanticFormatterCallback:(v)=>(v*100).round().toString()+'%',
          onChanged:(v)=>setState(()=>look.size=v)),
      if(look.shape==AuxShape.rounded)
        amount('圆角',look.radius,0,96,24,(v)=>look.radius=v),
      flag('保留边距',look.inset,(v)=>look.inset=v),
      if(look.inset) amount('边距',look.margin,0,96,24,(v)=>look.margin=v),
      amount('边框宽度',look.border,0,8,8,(v)=>look.border=v),
      if(look.border>0)
        _systemLine(tv,'边框颜色',()=>_borderColor(look),value:look.themeBorder?'跟随主题':
            '#'+(look.ink&0xffffff).toRadixString(16).padLeft(6,'0').toUpperCase()),
      amount('不透明度',look.opacity,.3,1,14,(v)=>look.opacity=v,percent:true),
      flag('显示小窗编号',look.badge,(v)=>look.badge=v),
      flag('小窗使用较小的弹幕字号',look.smallChat,(v)=>look.smallChat=v),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final options=modes.keys.where(widget.original.supports).toList();
    final labels=[for(final label in const ['左上角','右上角','左下角','右下角']) ClientWords.of(context,label)];
    final captionModes=[ClientWords.of(context,'常规模式'),ClientWords.of(context,'全屏模式')];
    final caption=plan.captionFor(editingFull);
    final palette=Theme.of(context).colorScheme;
    final titleColor=tv?_tvInk:palette.onSurface;
    return ColoredBox(color:tv?const Color(0xff121927):palette.surface,
      child:LayoutBuilder(builder:(ctx,box){
        final small=box.maxHeight<310;
        final buttons=OverflowBar(spacing:8,children:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:AstraText('取消',style:TextStyle(color:titleColor))),
          FilledButton(onPressed:()=>Navigator.pop<_WallEdit>(ctx,result),child:const AstraText('应用')),
        ]);
        final scroll=ListView(padding:const EdgeInsets.fromLTRB(12,8,12,16),children:[
          Row(children:[
            Expanded(child:Text('多画面布局',style:Theme.of(ctx).textTheme.titleLarge?.copyWith(color:titleColor))),
            if(!tv) IconButton(tooltip:'取消调整',onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          choice('显示方式',ClientWords.of(context,modes[layout]!),
            [for(final l in options) ClientWords.of(context,modes[l]!)],
            (i)=>layout=options[i],first:true),
          overview(),
          choice('画面框布局',plan.fillAvailable?'铺满可用空间':'保持标准比例',
              ['保持标准比例','铺满可用空间'],(i)=>plan.fillAvailable=i==1,
              hint:'只调整格子大小。每格视频的显示比例可在本格设置里调整。'),
          if(layout==MatrixLayout.overlay || layout==MatrixLayout.focus)
            choice('主画面',source(main),[for(int i=0;i<widget.original.count;i++) source(i)],(i)=>main=i,
              hint:'主画面与所选格子互换，声音仍跟随原房间。'),
          if(layout==MatrixLayout.focus) ...[
            flag('小画面优先流畅',plan.smallCellsLowQuality,(v)=>plan.smallCellsLowQuality=v),
            const Padding(padding:EdgeInsets.symmetric(horizontal:16,vertical:6),
              child:AstraText('仅对分栏小画面生效，手动选择的画质优先。')),
          ],
          if(layout==MatrixLayout.focus && limit>4)
            choice('分栏画面总数',plan.railCount.clamp(4,limit).toString(),[for(int i=4;i<=limit;i++) i.toString()],
              (i)=>plan.railCount=i+4,hint:'超出显示数量的房间会停止播放，保留位置。'),
          if(layout==MatrixLayout.overlay) ..._overlays(),
          const Divider(),
          choice('标题设置',captionModes[editingFull?1:0],captionModes,(i)=>editingFull=i==1),
          flag('显示直播间标题',caption.titles,(v)=>caption.titles=v),
          choice('画面文字位置',labels[caption.place.index],labels,(i)=>caption.place=LabelPlace.values[i]),
          flag('自动收起直播间标题',caption.autoHide,(v)=>caption.autoHide=v),
          flag('收起控件后保留画面文字',caption.keepCaption,(v)=>caption.keepCaption=v),
          if(small) buttons,
        ]);
        return small?scroll:Column(children:[
          Expanded(child:scroll),
          Padding(padding:const EdgeInsets.all(12),child:buttons),
        ]);
      }));
  }
}
