part of '../astra_presentation.dart';

const _modes={'System':'跟随系统','Dark':'深色','Light':'浅色'};
String _themeChoice(Library store) {
  final key=store.preference('themeMode');
  if (key is String && _modes.containsKey(key)) return key;
  return switch (store.preference('useDark')) {
    true=>'Dark',false=>'Light',_=>'System'
  };
}

double _metric(Library store,String key) =>
    (preferenceRules[key]!.normalize(store.preference(key)) as num).toDouble();

Color _tint(Object? stored,Color fallback) {
  if (stored is! String) return fallback;
  final hex=stored.trim().replaceFirst('#','');
  if (!RegExp(r'^(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(hex)) return fallback;
  return Color(0xff000000|int.parse(hex,radix:16));
}

/// Preserve the platform's non-linear accessibility scaling.
class _ReadingScale extends TextScaler {
  const _ReadingScale(this.system,this.factor);
  final TextScaler system;
  final double factor;
  @override
  double scale(double fontSize)=>system.scale(fontSize*factor);
  @override
  double get textScaleFactor=>scale(14)/14;
  @override
  bool operator ==(Object other)=>other is _ReadingScale && other.system==system && other.factor==factor;
  @override
  int get hashCode=>Object.hash(system,factor);
}

extension _Appearance on _ClientState {
  Future<void> _refreshAccent() async {
    if (_readingAccent || store.preference('enableDynamicTheme')!=true) return;
    _readingAccent=true;
    try {
      final result=await s.accent();
      if (mounted && result!=_accent) setState(()=>_accent=result);
    } finally {
      _readingAccent=false;
    }
  }
  ThemeData _clientTheme(BuildContext context) {
    final dark=switch (_themeChoice(store)) {
      'Dark'=>true,'Light'=>false,
      _=>MediaQuery.platformBrightnessOf(context)==Brightness.dark,
    };
    final seed=store.preference('enableDynamicTheme')==true && _accent!=null ? Color(_accent!) :
        _tint(store.preference('themeColorSwitch'),const Color(0xff2e6fe0));
    var colors=ColorScheme.fromSeed(seedColor:seed,brightness:dark?Brightness.dark:Brightness.light,
        contrastLevel:MediaQuery.highContrastOf(context) ? .6 : 0);
    if (dark && store.preference('pureBlackTheme')==true) {
      colors=colors.copyWith(surface:Colors.black,surfaceContainerLowest:Colors.black,
          surfaceContainerLow:const Color(0xff0b0c0e),surfaceContainer:const Color(0xff121316));
    }
    final base=ThemeData(useMaterial3:true,colorScheme:colors,fontFamily:s.activeFont(false));
    final text=base.textTheme;
    double sz(String part)=>_metric(store,'fontSize'+part);
    final menuSize=tv?math.max(19.0,sz('TitleMedium')):sz('TitleMedium');
    final scale=text.copyWith(
      bodySmall:text.bodySmall?.copyWith(fontSize:sz('BodySmall')),
      bodyMedium:text.bodyMedium?.copyWith(fontSize:sz('BodyMedium')),
      bodyLarge:text.bodyLarge?.copyWith(fontSize:sz('BodyLarge')),
      titleMedium:text.titleMedium?.copyWith(fontSize:menuSize),
      titleLarge:text.titleLarge?.copyWith(fontSize:sz('TitleLarge')));
    return base.copyWith(textTheme:scale,scaffoldBackgroundColor:colors.surface,
      progressIndicatorTheme:ProgressIndicatorThemeData(
        color:_tint(store.preference('loadingStyleColorSwitch'),colors.primary)),
      listTileTheme:ListTileThemeData(
        titleTextStyle:scale.titleMedium?.copyWith(color:colors.onSurface,
          fontSize:menuSize,fontWeight:tv?FontWeight.w600:FontWeight.w500),
        subtitleTextStyle:scale.bodyMedium?.copyWith(color:colors.onSurfaceVariant)));
  }

  Widget _fontButton(BuildContext ctx,bool overlay) {
    final caption=overlay?'弹幕字体':'应用字体';
    return ListTile(leading:const Icon(Icons.font_download_outlined),title:Text(caption),
      subtitle:Text(s.fonts.choices[s.fonts.selected(overlay)]??'系统默认'),
      trailing:const Icon(Icons.chevron_right),
      onTap:()=>Navigator.push(ctx,MaterialPageRoute<void>(builder:(_)=>_FontManager(
        s.fonts,overlay,(){if (mounted) setState((){});}))));
  }
  Future<void> _pickTheme(BuildContext ctx,{bool loading=false}) async {
    const list=[0xff2e6fe0,0xff7456d1,0xff9a3b9c,0xffbc4352,0xffb85d24,0xff007b68,0xff456c35,0xff456582];
    final chosen=tv && !loading
        ?await _tvThemePalette(ctx,_tint(store.preference('themeColorSwitch'),const Color(0xff2e6fe0)).toARGB32())
        :await showDialog<int>(context:ctx,builder:(dialog)=>AlertDialog(
      scrollable:true,title:Text(loading?'加载颜色':'主题色'),content:Wrap(spacing:10,runSpacing:10,children:[
        for(final n in list) IconButton(
          tooltip:'#'+n.toRadixString(16).substring(2).toUpperCase(),
          onPressed:()=>Navigator.pop(dialog,n),
          icon:Icon(Icons.circle,color:Color(n),size:36)),
      ]),actions:[
        TextButton(onPressed:()=>Navigator.pop(dialog),child:const AstraText('取消')),
        if (loading) TextButton(onPressed:()=>Navigator.pop(dialog,-1),child:const AstraText('跟随主题')),
        TextButton(onPressed:()=>Navigator.pop(dialog,0),child:const Text('自定义色值')),
      ]));
    if (chosen==null || !ctx.mounted || !mounted) return;
    int value=chosen;
    if (value==0) {
      final raw=await ask(ctx,loading?'自定义加载颜色':'自定义主题色','例如 #2E6FE0');
      if (raw==null || !mounted || !ctx.mounted) return;
      if (!RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(raw)) {
        notice(ctx,'请输入六位十六进制色值');
        return;
      }
      value=0xff000000|int.parse(raw.replaceFirst('#',''),radix:16);
    }
    setState((){
      if (loading) {
        store.setPreference('loadingStyleColorSwitch',value<0?'':value.toRadixString(16).toUpperCase());
        return;
      }
      store.setPreference('themeColorMigration',1);
      store.setPreference('enableDynamicTheme',false);
      store.setPreference('themeColorSwitch',value.toRadixString(16).toUpperCase());
    });
  }

  Widget _switch(String key,String label,IconData icon,{bool initial=false})=>SwitchListTile(
    secondary:Icon(icon),title:Text(label),value:store.preference(key) as bool? ?? initial,
    onChanged:(v) {
      setState(()=>store.setPreference(key,v));
      if (key=='enableDynamicTheme' && v) unawaited(_refreshAccent());
    });
  Widget _range(String key,String title,{double step=1,bool percent=false}) =>
      _SettingRange(key:ValueKey(key),title:title,step:step,percent:percent,rule:preferenceRules[key]!,
        current:_metric(store,key),save:(v)=>setState(()=>store.setPreference(key,v)));

  List<Widget> _appearanceControls(BuildContext ctx)=>[
    _switch('showSplashPage','显示启动画面',Icons.waving_hand_outlined,initial:true),
    ListTile(leading:const AstraActivity(size:22),title:const Text('加载样式'),
      subtitle:Text(AstraActivityStyle.labels[AstraActivityStyle.resolve(store.preference('loadingStyle'))]!),
      onTap:() async { if (await _activityPicker(ctx,s) && mounted) setState((){}); }),
    ListTile(leading:Icon(Icons.palette_outlined,color:Theme.of(ctx).progressIndicatorTheme.color),
      title:const Text('加载颜色'),
      subtitle:Text((store.preference('loadingStyleColorSwitch')??'')==''?'跟随主题':'自定义颜色'),
      onTap:()=>_pickTheme(ctx,loading:true)),
    ListTile(leading:const Icon(Icons.brightness_medium_outlined),title:const AstraText('主题模式'),
      subtitle:Text(_modes[_themeChoice(store)]!),trailing:const Icon(Icons.chevron_right),
      onTap:() async {
        final selected=await _systemChoice(ctx,false,'主题模式',_modes.values.toList());
        if (selected==null || !mounted) return;
        setState(()=>store.setPreference('themeMode',_modes.keys.elementAt(selected)));
      }),
    _switch('pureBlackTheme','深色模式使用纯黑背景',Icons.contrast),
    ListTile(leading:Icon(Icons.circle,color:Theme.of(ctx).colorScheme.primary),title:const AstraText('主题色'),
      subtitle:Text(store.preference('enableDynamicTheme')==true && _accent!=null?'系统强调色':'选择颜色或输入色值'),
      onTap:()=>_pickTheme(ctx)),
    if (Theme.of(ctx).platform!=TargetPlatform.iOS)
      _switch('enableDynamicTheme','使用系统强调色',Icons.palette_outlined),
    _fontButton(ctx,false),
    _range('textScaleFactor','文字缩放',step:.05,percent:true),
    for(final entry in const {
        'TitleLarge':'大标题字号','TitleMedium':'标题字号','BodyLarge':'大正文字号',
        'BodyMedium':'正文字号','BodySmall':'辅助文字字号'}.entries)
      _range('fontSize'+entry.key,entry.value),
    ListTile(leading:const Icon(Icons.restart_alt),title:const Text('恢复默认字号和缩放'),
      onTap:()=>setState((){
        for(final name in ['textScaleFactor','fontSizeBodySmall','fontSizeBodyMedium',
            'fontSizeBodyLarge','fontSizeTitleMedium','fontSizeTitleLarge']) {
          store.setPreference(name,null);
        }
      })),
  ];

  List<Widget> _layoutControls(BuildContext ctx)=>[
    _switch('desktopNavigationLabels','显示侧栏文字',Icons.view_sidebar_outlined,initial:true),
    _switch('mobileNavigationLabels','显示底栏文字',Icons.space_bar,initial:true),
    _switch('homeBottomBarOnWide','宽屏使用底部导航',Icons.tablet_outlined),
    _switch('page_show_scroll_top','显示回到顶部按钮',Icons.vertical_align_top,initial:true),
    _switch('homeBottomBarCompact','紧凑底栏',Icons.compress),
    _switch('homeNavigationAutoHide','滚动时收起导航栏和手机页头',Icons.swipe_vertical_outlined),
    _switch('liquidGlass','底栏磨砂效果',Icons.blur_on,initial:true),
    if (store.preference('liquidGlass')!=false)
      _range('liquidGlassFrost','磨砂强度',step:.05,percent:true),
    _range('crossAxisSpacing','卡片横向间距'),
    _range('mainAxisSpacing','卡片纵向间距'),
  ];
}

class _SettingRange extends StatefulWidget {
  const _SettingRange({super.key,required this.title,required this.rule,required this.current,
    required this.save,required this.step,required this.percent});
  final String title;
  final double current,step;
  final bool percent;
  final PreferenceRule rule;
  final ValueChanged<double> save;
  @override
  State<_SettingRange> createState()=>_SettingRangeState();
}
class _SettingRangeState extends State<_SettingRange> {
  double? pending;
  @override
  Widget build(BuildContext context) {
    final min=widget.rule.low!.toDouble(),max=widget.rule.high!.toDouble();
    final value=(pending??widget.current).clamp(min,max).toDouble();
    final label=widget.percent?(value*100).round().toString()+'%':value.round().toString();
    return Padding(padding:const EdgeInsets.fromLTRB(18,10,18,0),child:Column(children:[
      Row(children:[Expanded(child:Text(widget.title)),Text(label)]),
      Slider(value:value,divisions:((max-min)/widget.step).round(),label:label,min:min,max:max,
        onChanged:(v)=>setState(()=>pending=v),
        onChangeEnd:(v){setState(()=>pending=null);widget.save(v);}),
    ]));
  }
}

class _FontManager extends StatefulWidget {
  const _FontManager(this.fonts,this.overlay,this.changed);
  final LocalFonts fonts;
  final bool overlay;
  final VoidCallback changed;
  @override
  State<_FontManager> createState()=>_FontManagerState();
}

class _FontManagerState extends State<_FontManager> {
  bool processing=false;
  String? latest;
  Future<void> _perform(Future<void> Function() run) async {
    if (processing) return;
    setState(()=>processing=true);
    try {
      await run();
      widget.changed();
    } catch (e) {
      if (mounted) notice(context,e is Failure?e.description:'请检查字体格式、文件大小和本地空间');
    } finally {
      if (mounted) setState(()=>processing=false);
    }
  }
  Future<void> _add()=>_perform(() async {
    final result=await widget.fonts.importFile();
    if (result==null || !mounted) return;
    latest=result.key;
    notice(context,result.existing?'该字体已存在，可以直接应用':'导入成功，点击应用后生效');
  });

  @override
  Widget build(BuildContext context) {
    final all=widget.fonts.choices;
    final keys=all.keys.toList();
    if (latest!=null && keys.remove(latest)) keys.insert(0,latest!);
    final current=widget.fonts.selected(widget.overlay);
    return PopScope(canPop:!processing,child:Scaffold(
      appBar:AppBar(title:Text(widget.overlay?'弹幕字体':'应用字体')),
      body:SafeArea(child:ListView(padding:const EdgeInsets.symmetric(vertical:12,horizontal:8),children:[
        ListTile(leading:const Icon(Icons.file_open_outlined),title:Text('导入字体  ·  '+all.length.toString()+' / 64'),
          subtitle:const Text('TTF 或 OTF，每份最多 64 MiB。应用和弹幕共用字体库，分别选择。'),
          onTap:processing?null:_add),
        if(processing) const LinearProgressIndicator(),
        ListTile(title:const AstraText('系统默认'),selected:current==null,
          trailing:current==null?const Icon(Icons.check):null,
          onTap:processing?null:()=>_perform(()=>widget.fonts.apply(null,widget.overlay))),
        for(final key in keys) ListTile(
          selected:key==current,title:Text(all[key]!,maxLines:2,overflow:TextOverflow.ellipsis),
          subtitle:Text(key==current?'使用中':widget.fonts.selected(!widget.overlay)==key?
              (widget.overlay?'应用正在使用':'弹幕正在使用'):'已导入'),
          trailing:Row(mainAxisSize:MainAxisSize.min,children:[
            if (key!=current) TextButton(onPressed:processing?null:
              ()=>_perform(()=>widget.fonts.apply(key,widget.overlay)),child:const AstraText('应用')),
            IconButton(tooltip:'移除本机副本',icon:const Icon(Icons.delete_outline),
              onPressed:processing?null:() async {
                final answer=await _systemChoice(context,false,'移除字体？',['取消','移除'],
                  info:'只删除应用内的副本。当前使用此字体的界面和弹幕将恢复系统默认。');
                if (answer==1 && mounted) await _perform(()=>widget.fonts.remove(key));
              }),
          ])),
      ]))));
  }
}

Future<bool> _activityPicker(BuildContext context,Services s) async {
  final current=AstraActivityStyle.resolve(s.library.preference('loadingStyle'));
  final value=await showDialog<String>(context:context,builder:(ctx)=>Dialog(
    backgroundColor:s.televisionLayout?_tvPanel:null,
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:420,maxHeight:532),
      child:SingleChildScrollView(padding:const EdgeInsets.all(8),child:Column(mainAxisSize:MainAxisSize.min,children:[
        for(final pair in AstraActivityStyle.labels.entries)
          if (s.televisionLayout)
            _TvRow(pair.value,()=>Navigator.pop(ctx,pair.key),
              leading:AstraActivity(style:pair.key,size:24,color:_tvInk),
              selected:pair.key==current,autofocus:pair.key==current)
          else
            ListTile(leading:AstraActivity(style:pair.key,size:24),
              title:Text(pair.value),selected:pair.key==current,
              trailing:pair.key==current?const Icon(Icons.check):null,
              onTap:()=>Navigator.pop(ctx,pair.key)),
      ])))));
  if (value==null || value==current || !context.mounted) return false;
  s.library.setPreference('loadingStyle',value);
  return true;
}
