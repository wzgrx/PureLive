part of '../astra_presentation.dart';

Future<bool> _confirmRemoval(BuildContext context,bool tv,String title,String info,String verb) async {
  if (tv) return await _systemChoice(context,true,title,['取消',verb],info:info,danger:1)==1;
  return await showDialog<bool>(context:context,builder:(ctx){
    final colors=Theme.of(ctx).colorScheme;
    return AlertDialog(scrollable:true,title:Text(title),content:Text(info),actions:[
      TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
      FilledButton(style:FilledButton.styleFrom(backgroundColor:colors.error,
          foregroundColor:colors.onError),onPressed:()=>Navigator.pop(ctx,true),child:Text(verb)),
    ]);
  })==true;
}

String _rgb(int v)=>'#'+(v&0xffffff).toRadixString(16).padLeft(6,'0').toUpperCase();
String _argb(int v)=>v.toRadixString(16).padLeft(8,'0').toUpperCase();

/// Null cancels the draft. -1 explicitly follows the theme. A valid black or
/// transparent color must never be mistaken for one of these actions.
Future<int?> _colorDraft(BuildContext context,int initial,{required String title,
    bool alpha=false,bool inherit=false,bool tv=false,String? activity})=>
  showDialog<int>(context:context,builder:(ctx)=>_ColorDraft(initial,title,
    alpha:alpha,inherit:inherit,tv:tv,activity:activity));

class _ColorDraft extends StatefulWidget {
  const _ColorDraft(this.initial,this.title,{required this.alpha,required this.inherit,
    required this.tv,this.activity});
  final int initial;
  final String title;
  final bool alpha,inherit,tv;
  final String? activity;
  @override State<_ColorDraft> createState()=>_ColorDraftState();
}

class _ColorDraftState extends State<_ColorDraft> {
  static const swatches=<int,String>{
    0xff2e6fe0:'海蓝',0xff14829a:'青空',0xff7456d1:'紫藤',0xff007b68:'薄荷',
    0xffbc4352:'珊瑚',0xffb85d24:'暖橙',0xffb47b15:'琥珀',0xff364e9b:'靛蓝',
    0xff307471:'松石',0xffa34076:'玫红',0xff65738b:'银灰',0xff464865:'暮色',
    0xff456c35:'松叶',0xff9a3b9c:'兰花',0xff456582:'雾蓝',0xff75634a:'浅棕',
  };
  late final code=TextEditingController(text:_rgb(widget.initial));
  late int shade=widget.initial|0xff000000;
  late int base=shade;
  late int opacity=widget.alpha?(widget.initial>>24)&255:255;
  bool valid=true;
  int get current=>(opacity<<24)|(shade&0xffffff);
  @override void dispose(){code.dispose();super.dispose();}

  void _choose(int value,{bool anchor=true}) {
    setState((){shade=value;if (anchor) base=value;valid=true;});
    code.value=TextEditingValue(text:_rgb(shade),selection:const TextSelection.collapsed(offset:7));
  }

  void _read(String input) {
    final raw=input.trim().replaceFirst(RegExp(r'^#'),'');
    setState((){
      valid=RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(raw);
      if (valid) base=shade=0xff000000|int.parse(raw,radix:16);
    });
  }

  Widget _swatch(int value,String label,{bool family=false}) {
    final picked=valid && value==(family?base:shade);
    final colors=Theme.of(context).colorScheme;
    return Semantics(selected:picked,child:IconButton(
      autofocus:widget.tv && family && value==(swatches.containsKey(base)?base:swatches.keys.first),
      tooltip:label+' '+_rgb(value),onPressed:()=>_choose(value,anchor:family),
      style:IconButton.styleFrom(minimumSize:const Size.square(46),padding:const EdgeInsets.all(5)),
      icon:Container(width:34,height:34,decoration:BoxDecoration(color:Color(value),
        borderRadius:BorderRadius.circular(family?18:8),
        border:Border.all(color:picked?colors.onSurface:colors.outlineVariant,width:picked?2:1)),
        child:picked?Icon(Icons.check,size:20,color:Color(value).computeLuminance()>.18?Colors.black:Colors.white):null)));
  }

  Widget _sample(String title,Color bg,Color ink) {
    final raw=Color(current),effective=Color.alphaBlend(raw,bg);
    final lo=math.min(effective.computeLuminance(),bg.computeLuminance());
    final hi=math.max(effective.computeLuminance(),bg.computeLuminance());
    final weak=(hi+.05)/(lo+.05)<3;
    return SizedBox(width:math.min(118.0,math.max(86.0,(MediaQuery.sizeOf(context).width-100)/3)),child:DecoratedBox(decoration:BoxDecoration(
        color:bg,borderRadius:BorderRadius.circular(14),border:Border.all(color:const Color(0x447886a3))),
      child:Padding(padding:const EdgeInsets.all(10),child:Column(mainAxisSize:MainAxisSize.min,children:[
        if (widget.activity!=null) AstraActivity(size:32,color:raw,style:widget.activity)
        else Icon(AstraIcons.heartActive,color:raw,size:32),
        const SizedBox(height:6),
        Text(title,style:TextStyle(color:ink,fontWeight:FontWeight.w600)),
        Text(weak?'对比较低':_rgb(current),style:TextStyle(color:ink,fontSize:12)),
      ]))));
  }

  @override
  Widget build(BuildContext context) {
    final seed=HSLColor.fromColor(Color(base));
    final tones=<int>{
      for (final step in [.16,.28,.40,.52,.64,.76,.88]) seed.withLightness(step).toColor().toARGB32(),
      base,
    }.toList()..sort((a,b)=>Color(a).computeLuminance().compareTo(Color(b).computeLuminance()));
    return Dialog(insetPadding:const EdgeInsets.symmetric(horizontal:16,vertical:24),
      child:ConstrainedBox(constraints:BoxConstraints(maxWidth:widget.tv?740:496),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Flexible(child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(20,20,20,8),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(widget.title,style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:14),
            Wrap(spacing:8,runSpacing:8,children:[
              _sample('浅色',const Color(0xfff7f9fe),const Color(0xff202536)),
              _sample('深色',const Color(0xff1b1e27),Colors.white),
              _sample('纯黑',Colors.black,Colors.white),
            ]),
            const SizedBox(height:18),
            const Text('基础色'),
            Wrap(children:[for (final entry in swatches.entries) _swatch(entry.key,entry.value,family:true)]),
            const SizedBox(height:8),
            const Text('明暗色阶'),
            Wrap(children:[for(final value in tones) _swatch(value,'色阶')]),
            const SizedBox(height:12),
            TextField(controller:code,onChanged:_read,maxLength:7,
              autocorrect:false,enableSuggestions:false,
              decoration:InputDecoration(border:const OutlineInputBorder(),labelText:'十六进制颜色',
                helperText:'例如 #2E6FE0',counterText:'',errorText:valid?null:'请输入六位十六进制颜色')),
            if (widget.alpha) ...[
              const SizedBox(height:14),
              Text('不透明度  '+(opacity*100/255).round().toString()+'%'),
              Slider(value:opacity.toDouble(),min:0,max:255,divisions:255,
                onChanged:(v)=>setState(()=>opacity=v.round())),
            ],
          ]))),
        const Divider(height:1),
        Padding(padding:const EdgeInsets.all(12),child:OverflowBar(spacing:8,children:[
          if (widget.inherit) TextButton(onPressed:()=>Navigator.pop(context,-1),child:const AstraText('跟随主题')),
          TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消')),
          FilledButton(onPressed:!valid?null:()=>Navigator.pop(context,current),child:const AstraText('保存')),
        ])),
      ])));
  }
}
