part of '../astra_presentation.dart';

typedef _WallEdit=({WallPlan plan,MatrixLayout layout,int main});

ViewingSelection _arrangeWall(ViewingSelection old,_WallEdit result) {
  final promote=result.main>0 && result.main<old.count &&
      (result.layout==MatrixLayout.overlay || result.layout==MatrixLayout.focus);
  final first=promote?old.copy(active:result.main).swap(0):old;
  return first.changeLayout(result.layout,windows:result.plan.count,railCount:result.plan.railCount);
}

extension _WallLayoutTools on _WallState {
  Future<void> _editPlan({bool overlay=false}) async {
    if(!mounted || ModalRoute.of(context)?.isCurrent!=true) return;
    hide?.cancel();
    final before=selection;
    final result=await _roomSheet<_WallEdit>(context,
      _WallEditor(this,before,overlay:overlay),width:486,label:'取消布局调整');
    if(!mounted) return;
    if(result!=null) {
      if(!identical(before,selection)) {
        notice(context,'房间已变动，请重新选择布局');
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
  const _WallEditor(this.owner,this.original,{this.overlay=false});
  final bool overlay;
  final _WallState owner;
  final ViewingSelection original;
  @override
  State<_WallEditor> createState()=>_WallEditorState();
}

class _WallEditorState extends State<_WallEditor> {
  bool get tv=>widget.owner._tv;
  int get limit=>widget.original.slots.length;
  int get auxLimit=>(limit-1).clamp(1,5);
  late final plan=WallPlan.read(widget.owner._plan.encode())
      ..count=widget.owner._plan.count.clamp(1,auxLimit)
      ..railCount=widget.owner._plan.railCount.clamp(2,limit);
  late MatrixLayout layout=widget.overlay?MatrixLayout.overlay:widget.original.layout;
  int main=0,window=1;
  bool personal=false;
  static const presets={'rail':'右侧纵排','singleCorner':'单角悬浮','fourCorners':'四角铺开',
      'fivePoints':'四角与中心','custom':'自定义'};
  static const modes={
    MatrixLayout.single:'单画面',MatrixLayout.duo:'左右双画面',MatrixLayout.grid:'四宫格',
    MatrixLayout.overlay:'主辅叠加',MatrixLayout.stacked:'上下双画面',
    MatrixLayout.focus:'主次分栏',MatrixLayout.vertical:'纵向四格',
  };
  _WallEdit get result=>(plan:plan,layout:layout,main:main);

  Widget choice(String title,String value,List<String> options,ValueChanged<int> pick,
      {bool first=false,String? hint})=>_systemLine(tv,title,() async {
    final selected=await _systemChoice(context,tv,title,options,info:hint);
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
    return Stack(fit:StackFit.expand,children:[
      ColoredBox(color:Color.lerp(const Color(0xff1d3455),const Color(0xff5378a3),index/6)!),
      if(room?.cover!=null) _VisibleCover(widget.owner.s.covers,room!.cover,index==0?480:160),
      Center(child:FittedBox(fit:BoxFit.scaleDown,child:ColoredBox(color:Colors.black45,
        child:Padding(padding:const EdgeInsets.all(4),child:Text(index==0?'主画面':index.toString(),
            style:const TextStyle(color:Colors.white,fontWeight:FontWeight.bold)))))),
    ]);
  }

  Widget overview()=>Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:10),
    child:ClipRRect(borderRadius:BorderRadius.circular(14),child:Align(
      heightFactor:1,child:ConstrainedBox(constraints:const BoxConstraints(maxHeight:184),
        child:AspectRatio(aspectRatio:16/9,child:LayoutBuilder(builder:(ctx,box) {
          final preview=_arrangeWall(widget.original,result);
          return Stack(fit:StackFit.expand,children:[
            _picture(0,preview),
            for(final i in plan.order.where((i)=>i<preview.count))
              Positioned.fromRect(key:ValueKey(i),rect:plan.rectangle(box.biggest,i,preview.count-1),
                child:Opacity(opacity:plan.look(i).opacity,child:Container(
                  clipBehavior:Clip.antiAlias,
                  decoration:BoxDecoration(borderRadius:plan.corners(i)),
                  foregroundDecoration:BoxDecoration(borderRadius:plan.corners(i),
                    border:Border.all(width:i==window?2:plan.look(i).border,
                        color:i==window?Colors.white:Color(plan.look(i).ink))),
                  child:_picture(i,preview)))),
          ]);
        }))))));

  List<Widget> _overlays() {
    final choices=['singleCorner',if(auxLimit>=2)'rail',if(auxLimit>=4)'fourCorners',
        if(auxLimit>=5)'fivePoints'];
    final look=personal?plan.look(window):plan.common;
    final positions=['右上角','右下角','左上角','左下角','中心'];
    const shapes=['圆角','直角','圆形'];
    const colors={0xffffffff:'白色',0xff62a7ff:'蓝色',0xffffc857:'金色',0xff000000:'黑色'};
    return [
      overview(),
      choice('布局方案',presets[plan.preset]!,[for(final key in choices) presets[key]!],(i){
        plan.choose(choices[i],auxLimit);
        window=1;personal=plan.overrides.containsKey(1);
      }),
      if(auxLimit>1)
        choice('辅助画面数量',plan.count.toString(),[for(int i=1;i<=auxLimit;i++) i.toString()],(i){
          plan.count=i+1;
          window=window.clamp(1,plan.count);
          if(plan.preset!='rail') plan.preset='custom';
          personal=false;
        }),
      if(plan.count>1)
        choice('调整小窗','小窗 '+window.toString(),[for(int i=1;i<=plan.count;i++) '小窗 '+i.toString()],
            (i){window=i+1;personal=plan.overrides.containsKey(window);}),
      choice('小窗位置',plan.preset=='rail'?'右侧纵排':positions[plan.anchors[window-1].index],
          positions,(i)=>plan.position(window,AuxAnchor.values[i]),
          hint:'选中已占用的位置会交换两个小窗。'),
      if(plan.count>1)
        _systemLine(tv,'将此小窗置于最上层',()=>setState(()=>plan.raise(window)),
          value:plan.order.where((i)=>i<=plan.count).last==window?'已置顶':null),
      const Divider(),
      flag('仅为此小窗设置外观',plan.overrides.containsKey(window),(on) {
        if(on) { plan.overrides[window]=AuxLook.read(plan.common.encode()); }
        else { plan.overrides.remove(window); }
        personal=on;
      }),
      if(plan.overrides.containsKey(window))
        flag('编辑此小窗的独立外观',personal,(value)=>personal=value),
      choice(personal?'独立形状':'公共形状',shapes[look.shape.index],shapes,(i)=>look.shape=AuxShape.values[i]),
      amount('小窗大小',look.size,.1,.45,35,(v)=>look.size=v,percent:true),
      if(look.shape==AuxShape.rounded)
        amount('圆角',look.radius,0,96,24,(v)=>look.radius=v),
      flag('保留边距',look.inset,(v)=>look.inset=v),
      if(look.inset) amount('边距',look.margin,0,96,24,(v)=>look.margin=v),
      amount('边框宽度',look.border,0,8,8,(v)=>look.border=v),
      if(look.border>0)
        choice('边框颜色',colors[look.ink]??'自定义',colors.values.toList(),(i)=>look.ink=colors.keys.elementAt(i)),
      amount('不透明度',look.opacity,.3,1,14,(v)=>look.opacity=v,percent:true),
      flag('显示小窗编号',look.badge,(v)=>look.badge=v),
      flag('小窗使用较小的弹幕字号',look.smallChat,(v)=>look.smallChat=v),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final options=modes.keys.where(widget.original.supports).toList();
    const labels=['左上角','右上角','左下角','右下角'];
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
          choice('显示方式',modes[layout]!,[for(final l in options) modes[l]!],
            (i)=>layout=options[i],first:true),
          if(layout==MatrixLayout.overlay || layout==MatrixLayout.focus)
            choice('主画面',source(main),[for(int i=0;i<widget.original.count;i++) source(i)],(i)=>main=i,
              hint:'主画面与所选格子互换，声音仍跟随原房间。'),
          if(layout==MatrixLayout.focus && limit>4)
            choice('分栏画面总数',plan.railCount.toString(),[for(int i=4;i<=limit;i++) i.toString()],
              (i)=>plan.railCount=i+4,hint:'超出显示数量的房间会停止播放，保留位置。'),
          if(layout==MatrixLayout.overlay) ..._overlays(),
          const Divider(),
          flag('显示直播间标题',plan.titles,(v)=>plan.titles=v),
          choice('画面文字位置',labels[plan.place.index],labels,(i)=>plan.place=LabelPlace.values[i]),
          flag('收起控件后保留画面文字',plan.keepCaption,(v)=>plan.keepCaption=v),
          if(small) buttons,
        ]);
        return small?scroll:Column(children:[
          Expanded(child:scroll),
          Padding(padding:const EdgeInsets.all(12),child:buttons),
        ]);
      }));
  }
}
