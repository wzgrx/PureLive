part of '../astra_presentation.dart';

Future<void> _openPipAppearance(BuildContext context,Library storage) => showModalBottomSheet<void>(
    context:context,useSafeArea:true,isScrollControlled:true,showDragHandle:true,
    constraints:const BoxConstraints(maxWidth:620),
    builder:(_) => FractionallySizedBox(heightFactor:.84,child:_PipAppearance(storage)));

class _PipAppearance extends StatefulWidget {
  const _PipAppearance(this.storage);
  final Library storage;
  @override
  State<_PipAppearance> createState() => _PipAppearanceState();
}

class _PipAppearanceState extends State<_PipAppearance> {
  static const keys = [
    'enablePipDanmaku','pipDanmakuFontSize','pipDanmakuFontWeight','pipDanmakuSpeed',
    'pipDanmakuAutoScale','pipDanmakuArea','pipDanmakuOpacity','pipDanmakuColor',
    'pipDanmakuUseOriginalColor','pipDanmakuEmitInterval','pipDanmakuMaxVisibleCount',
    'pipDanmakuAutoFps','pipDanmakuFps','pipDanmaNoEmojiMode',
  ];
  late final values = <String,Object>{
    for (final k in keys) k:preferenceRules[k]!.normalize(
        widget.storage.preference(preferenceRules[k]!.client ?? k)),
  };
  void change(String k,Object value) {
    final rule = preferenceRules[k]!;
    final next = rule.normalize(value);
    setState(() => values[k] = next);
    widget.storage.setPreference(rule.client ?? k,next);
  }
  Widget toggle(String k,String title) => SwitchListTile(
    title:Text(title),value:values[k] == true,onChanged:(v) => change(k,v));
  Widget slider(String k,String label,int divisions,{String unit = '',bool percent = false}) {
    final rule = preferenceRules[k]!;
    final value = (values[k] as num).toDouble();
    final display = percent ? (value*100).round().toString() + '%' :
        value.toStringAsFixed(k == 'pipDanmakuEmitInterval' ? 2 : 0) + unit;
    return Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(dense:true,title:Text(label),trailing:Text(display)),
      Slider(min:rule.low!.toDouble(),max:rule.high!.toDouble(),divisions:divisions,value:value,label:display,
        onChanged:(v) => setState(() => values[k] = rule.normalize(v)),
        onChangeEnd:(v) => change(k,v)),
    ]);
  }
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = values['enablePipDanmaku'] == true;
    return ListView(padding:const EdgeInsets.fromLTRB(12,0,12,18),children:[
      ListTile(title:AstraText('小窗弹幕',style:theme.textTheme.titleLarge),trailing:IconButton(
        tooltip:'完成',icon:const Icon(Icons.done),onPressed:() => Navigator.pop(context))),
      DecoratedBox(decoration:BoxDecoration(color:const Color(0xff152438),borderRadius:BorderRadius.circular(14)),
        child:Padding(padding:const EdgeInsets.symmetric(horizontal:16,vertical:24),child:Center(
          child:Text(enabled ? '今晚的直播开始啦' : '小窗弹幕已关闭',
            maxLines:1,overflow:TextOverflow.ellipsis,
            style:TextStyle(
              color:(values['pipDanmakuUseOriginalColor'] == true ? Colors.white : Color(values['pipDanmakuColor'] as int))
                .withValues(alpha:(values['pipDanmakuOpacity'] as num).toDouble()),
              fontSize:(values['pipDanmakuFontSize'] as num).toDouble(),
              fontWeight:FontWeight.values[((values['pipDanmakuFontWeight'] as int)~/100 - 1).clamp(0,8)]))))),
      toggle('enablePipDanmaku','小窗中显示弹幕'),
      if (enabled) ...[
        toggle('pipDanmakuUseOriginalColor','保留平台弹幕颜色'),
        if (values['pipDanmakuUseOriginalColor']==false)
          Wrap(spacing:8,runSpacing:6,alignment:WrapAlignment.center,children:[
            for (final (argb,name) in const [(0xffffffff,'白色'),(0xffffde7e,'浅黄'),(0xff98e5ff,'浅蓝'),
                (0xffbcffcc,'浅绿'),(0xffffb5cf,'粉红'),(0xffcebaff,'淡紫')])
              ChoiceChip(label:Text(name),selected:values['pipDanmakuColor']==argb,
                showCheckmark:false,onSelected:(_)=>change('pipDanmakuColor',argb),
                avatar:DecoratedBox(decoration:BoxDecoration(shape:BoxShape.circle,color:Color(argb),
                  border:Border.all(color:const Color(0x55000000))),
                  child:SizedBox.square(dimension:20,child:values['pipDanmakuColor']==argb?
                    const Icon(Icons.check,size:15,color:Color(0xff152438)):null))),
          ]),
        slider('pipDanmakuOpacity','不透明度',18,percent:true),
        slider('pipDanmakuSpeed','滚动速度',38,unit:' 像素/秒'),
        slider('pipDanmakuFontSize','字号',16,unit:' sp'),
        slider('pipDanmakuFontWeight','字重',8),
        toggle('pipDanmakuAutoScale','随小窗宽度缩放文字和速度'),
        toggle('pipDanmaNoEmojiMode','小窗弹幕纯文字'),
        slider('pipDanmakuArea','弹幕区域',18,percent:true),
        slider('pipDanmakuMaxVisibleCount','同时显示上限',19,unit:' 条'),
        slider('pipDanmakuEmitInterval','发送间隔',39,unit:' 秒'),
        SwitchListTile(title:const AstraText('弹幕帧率跟随界面刷新率'),
          value:values['pipDanmakuAutoFps']==true,
          subtitle:_frameHint(context,widget.storage,compact:true,
            automatic:values['pipDanmakuAutoFps']==true,configured:values['pipDanmakuFps'] as int),
          onChanged:(v)=>change('pipDanmakuAutoFps',v)),
        if (values['pipDanmakuAutoFps'] == false)
          slider('pipDanmakuFps','帧率上限',15,unit:' fps'),
      ],
      TextButton.icon(onPressed:() {
        for (final k in keys) { change(k,preferenceRules[k]!.fallback); }
      },icon:const Icon(Icons.restore),label:const AstraText('恢复小窗弹幕默认值')),
    ]);
  }
}
