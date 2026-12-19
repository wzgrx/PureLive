part of '../astra_presentation.dart';

const _templates = {
  'clean':('清爽',0xffffffff,19,130,600,1.5),
  'highlight':('醒目',0xffffe45c,22,145,800,2.0),
  'neon':('霓虹',0xffff69d4,21,120,700,2.5),
  'minimal':('极简',0xff72e6ff,17,105,500,0.0),
  'caption':('字幕',0xffffffff,20,120,700,2.5),
  'cyber':('赛博',0xff58f5ff,20,150,700,1.5),
};

Json _preset(String id) {
  final p = _templates[id]!;
  return {
    for (final entry in preferenceRules.entries)
      if (entry.key.startsWith('localInteraction.danmaku'))
        entry.key.substring('localInteraction.'.length):entry.value.fallback,
    'danmakuPreset':id,'danmakuColor':p.$2,'danmakuFontSize':p.$3.toDouble(),
    'danmakuSpeed':p.$4.toDouble(),'danmakuFontWeight':p.$5,
    'danmakuShowStroke':p.$6 > 0,'danmakuStrokeWidth':p.$6,
    if (id == 'highlight') 'danmakuLetterSpacing':.4,
    if (id == 'neon') ...{
      'danmakuShowShadow':true,'danmakuShadowColor':0xffff2dc6,
      'danmakuShadowOffset':0.0,'danmakuShadowBlur':4.0,
    },
    if (id == 'minimal') 'danmakuOpacity':.86,
    if (id == 'caption') ...{'danmakuPlacement':'bottom','danmakuFixedDurationMs':5200},
    if (id == 'cyber') ...{
      'danmakuFontFamily':'mono','danmakuLetterSpacing':1.1,'danmakuStrokeColor':0xff11243a,
      'danmakuShowShadow':true,'danmakuShadowColor':0xff00c8ff,'danmakuShadowBlur':3.0,
    },
  };
}

TextStyle _localText(Json style,{double opacity = 1}) {
  num n(String key) => style['danmaku' + key] as num;
  final alpha = (opacity * n('Opacity')).clamp(0.0,1.0);
  Color color(String key) => Color(n(key).toInt()).withValues(alpha:alpha);
  final offset = n('ShadowOffset').toDouble();
  final radius = n('StrokeWidth').toDouble();
  final weight = (n('FontWeight') / 100).round().clamp(1,9);
  return TextStyle(
    color:color('Color'),fontSize:n('FontSize').toDouble(),fontWeight:FontWeight.values[weight-1],
    letterSpacing:n('LetterSpacing').toDouble(),
    fontStyle:style['danmakuItalic'] == true ? FontStyle.italic : FontStyle.normal,
    fontFamily:switch (style['danmakuFontFamily']) {
      'mono' => 'monospace','rounded' => 'sans-serif-rounded','serif' => 'serif',_ => null,
    },
    shadows:[
      if (style['danmakuShowShadow'] == true)
        Shadow(offset:Offset(offset,offset),blurRadius:n('ShadowBlur').toDouble(),color:color('ShadowColor')),
      if (style['danmakuShowStroke'] == true && radius > 0)
        for (int i = 0;i < 8;i++)
          Shadow(color:color('StrokeColor'),offset:Offset.fromDirection(math.pi*i/4,radius)),
    ],
  );
}

Future<void> _editStyle(BuildContext context,LocalInteraction local) async {
  final result = await showModalBottomSheet<Json>(
    context:context,useSafeArea:true,isScrollControlled:true,
    constraints:const BoxConstraints(maxWidth:620),
    builder:(_) => FractionallySizedBox(heightFactor:.88,child:_StyleEditor(local.style)));
  if (result != null && context.mounted) {
    try {
      local.configure(result);
    } catch (_) {
      notice(context,'样式保存失败');
    }
  }
}

class _StyleEditor extends StatefulWidget {
  const _StyleEditor(this.input);
  final Json input;
  @override
  State<_StyleEditor> createState() => _StyleEditorState();
}

class _StyleEditorState extends State<_StyleEditor> {
  late Json _current = {..._preset('clean'),...widget.input};
  Object? read(String key) => _current['danmaku' + key];
  void change(String key,Object value) => setState(() {
    _current['danmaku' + key] = value;
    _current['danmakuPreset'] = 'custom';
  });

  Widget pick(String key,Map<String,String> options) => Wrap(spacing:6,children:[
    for (final entry in options.entries)
      ChoiceChip(label:Text(entry.value),selected:read(key) == entry.key,onSelected:(_) => change(key,entry.key)),
  ]);
  Widget range(String key,String label,double min,double max,int steps,{bool integer = false}) {
    final current = (read(key) as num).toDouble().clamp(min,max);
    return Column(children:[
      Row(children:[Expanded(child:Text(label)),Text(current.toStringAsFixed(integer ? 0 : 2))]),
      Slider(value:current,min:min,max:max,divisions:steps,
        semanticFormatterCallback:(v) => label + v.toStringAsFixed(integer ? 0 : 2),
        onChanged:(v) => change(key,integer ? v.round() : v)),
    ]);
  }
  Widget flag(String key,String label) => SwitchListTile(
    contentPadding:EdgeInsets.zero,title:Text(label),value:read(key) == true,onChanged:(v) => change(key,v));

  Widget palette(String key,String title) => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text(title),
    Wrap(children:[
      for (final entry in const {
        0xffffffff:'白',0xff141821:'黑',0xffffd35a:'金',0xfffc615e:'红',0xff9fe596:'绿',
        0xff50d6ff:'蓝',0xffb99cff:'紫',0xffff69d4:'粉',
      }.entries)
        IconButton(tooltip:title + ' · ' + entry.value,onPressed:() => change(key,entry.key),
          isSelected:read(key) == entry.key,icon:Container(width:28,height:28,
            decoration:BoxDecoration(shape:BoxShape.circle,color:Color(entry.key),
              border:Border.all(color:Theme.of(context).colorScheme.outline)),
            child:read(key) == entry.key ? Icon(Icons.check,size:16,
              color:Color(entry.key).computeLuminance() > .45 ? Colors.black : Colors.white) : null)),
      TextButton.icon(icon:const Icon(Icons.colorize_outlined),
        label:Text(_rgb((read(key) as num).toInt())),onPressed:() async {
          final result=await _colorDraft(context,(read(key) as num).toInt(),title:title);
          if (result!=null && mounted) change(key,result);
        }),
    ]),
  ]);

  @override
  Widget build(BuildContext context) => SafeArea(child:Column(children:[
    ListTile(title:const AstraText('本地弹幕样式'),trailing:IconButton(tooltip:'关闭',
      onPressed:() => Navigator.pop(context),icon:const Icon(Icons.close))),
    if (MediaQuery.sizeOf(context).height > 320)
      Container(margin:const EdgeInsets.symmetric(horizontal:16),height:76,alignment:Alignment.center,
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
          gradient:const LinearGradient(colors:[Color(0xff2f4e6f),Color(0xff7689aa),Color(0xff222349)])),
        child:Text('今天的直播真棒！',style:_localText(_current),maxLines:1,overflow:TextOverflow.ellipsis)),
    Expanded(child:ListView(padding:const EdgeInsets.all(16),children:[
      Wrap(spacing:6,children:[for (final entry in _templates.entries)
        ChoiceChip(label:Text(entry.value.$1),selected:entry.key == read('Preset'),
          onSelected:(_) => setState(() => _current = _preset(entry.key)))]),
      const Divider(),
      pick('Placement',const {'scroll':'滚动','top':'固定顶部','bottom':'固定底部'}),
      if (read('Placement') == 'scroll')
        range('Speed','滚动速度',60,260,40)
      else
        range('FixedDurationMs','停留时间（毫秒）',2000,10000,40,integer:true),
      palette('Color','文字颜色'),
      pick('FontFamily',const {'system':'系统','rounded':'圆体','mono':'等宽','serif':'衬线'}),
      range('FontSize','字号',14,32,36),
      range('FontWeight','字重',400,900,5,integer:true),
      range('LetterSpacing','字距',-.5,3,35),
      range('Opacity','不透明度',.35,1,13),
      flag('Italic','斜体'),
      flag('ShowStroke','描边'),
      if (read('ShowStroke') == true) ...[
        palette('StrokeColor','描边颜色'),range('StrokeWidth','描边宽度',0,4,16),
      ],
      flag('ShowShadow','阴影'),
      if (read('ShowShadow') == true) ...[
        palette('ShadowColor','阴影颜色'),range('ShadowBlur','模糊半径',0,6,24),
        range('ShadowOffset','阴影偏移',0,4,16),
      ],
    ])),
    Padding(padding:const EdgeInsets.symmetric(horizontal:18,vertical:8),child:Row(children:[
      TextButton(onPressed:() => setState(() => _current = _preset('clean')),child:const AstraText('恢复默认')),
      const Spacer(),
      FilledButton(onPressed:() => Navigator.pop(context,_current),child:const AstraText('应用')),
    ])),
  ]));
}
