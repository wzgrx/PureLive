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

Color _tint(Object? stored,Color fallback,{bool alpha=false}) {
  if (stored is! String) return fallback;
  final hex=stored.trim().replaceFirst('#','');
  if (!RegExp(r'^(?:[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(hex)) return fallback;
  final value=int.parse(hex,radix:16);
  return Color(alpha && hex.length==8?value:0xff000000|value);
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

class _QuietPages extends PageTransitionsBuilder {
  const _QuietPages();
  @override
  Widget buildTransitions<T>(PageRoute<T> route,BuildContext context,Animation<double> animation,
      Animation<double> secondaryAnimation,Widget child) {
    if (Theme.of(context).platform==TargetPlatform.android) {
      return _androidBack(route,context,animation,secondaryAnimation,child);
    }
    if (route.popGestureInProgress) {
      return const PageTransitionsTheme().buildTransitions(route,context,animation,secondaryAnimation,child);
    }
    return child;
  }
}

// Android dispatches gesture start to the observers already mounted. Keep the
// platform detector alive even at rest, with its fallback fades at their final
// values so ordinary navigation never snapshots or fades the video surface.
Widget _androidBack<T>(PageRoute<T> route,BuildContext context,Animation<double> animation,
    Animation<double> secondary,Widget child,{bool slide=false}) {
  final gesture=route.popGestureInProgress;
  return const PredictiveBackPageTransitionsBuilder(allowSnapshotting:false).buildTransitions(
      route,context,gesture?animation:kAlwaysCompleteAnimation,
      gesture?secondary:kAlwaysDismissedAnimation,
      slide && !gesture?_WallpaperPages.slide(context,animation,child):child);
}

/// During an ordinary push the page underneath remains exactly where it
/// was. Neither the wallpaper nor the foreground video belongs in a captured
/// route texture. Interactive system gestures keep their platform transition.
class _WallpaperPages extends PageTransitionsBuilder {
  const _WallpaperPages();
  static final _slide=Tween<Offset>(begin:const Offset(1,0),end:Offset.zero)
      .chain(CurveTween(curve:Curves.easeOutCubic));

  static Widget page<T>(PageRoute<T> route,BuildContext context,Animation<double> animation,
      Animation<double> secondary,Widget child) {
    final surface=ColoredBox(
      color:Theme.of(context).colorScheme.surface.withAlpha(255),
      child:child,
    );
    final quiet=MediaQuery.disableAnimationsOf(context) ||
        Theme.of(context).pageTransitionsTheme.builders[TargetPlatform.android] is _QuietPages;
    return _androidBack(route,context,animation,secondary,surface,slide:!quiet);
  }

  static Widget slide(BuildContext context,Animation<double> animation,Widget surface) {
    return SlideTransition(
      textDirection:Directionality.of(context),
      position:animation.drive(_slide),
      child:RepaintBoundary(child:surface),
    );
  }

  @override
  Widget buildTransitions<T>(PageRoute<T> route,BuildContext context,Animation<double> animation,
      Animation<double> secondaryAnimation,Widget child) {
    if (!route.opaque) {
      return const PageTransitionsTheme().buildTransitions(route,context,animation,secondaryAnimation,child);
    }
    return page(route,context,animation,secondaryAnimation,child);
  }
}

extension _Appearance on _ClientState {
  Future<void> _refreshAccent() async {
    if (_readingAccent || store.preference('enableDynamicTheme')!=true) return;
    _readingAccent=true;
    try {
      final result=await s.accent();
      if (mounted && result!=_accent) _updateView(()=>_accent=result);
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
    final quiet=MediaQuery.disableAnimationsOf(context) || store.preference('reduceMotion')==true;
    final backedPages=s.operatingSystem=='android' && !tv && background!=null;
    final transitions=quiet ? PageTransitionsTheme(builders:{
      for (final platform in TargetPlatform.values) platform:const _QuietPages(),
    }) : backedPages ? PageTransitionsTheme(builders:{
      ...base.pageTransitionsTheme.builders,
      TargetPlatform.android:const _WallpaperPages(),
    }) : base.pageTransitionsTheme;
    return base.copyWith(textTheme:scale,scaffoldBackgroundColor:colors.surface,
      pageTransitionsTheme:transitions,
      progressIndicatorTheme:ProgressIndicatorThemeData(
        color:_tint(store.preference('loadingStyleColorSwitch'),colors.primary,alpha:true)),
      listTileTheme:ListTileThemeData(
        titleTextStyle:scale.titleMedium?.copyWith(color:colors.onSurface,
          fontSize:menuSize,fontWeight:tv?FontWeight.w600:FontWeight.w500),
        subtitleTextStyle:scale.bodyMedium?.copyWith(color:colors.onSurfaceVariant)));
  }

  Widget _fontButton(BuildContext ctx,bool overlay) {
    final caption=overlay?'弹幕字体':'应用字体';
    return ListTile(leading:const Icon(Icons.font_download_outlined),title:AstraText(caption),
      subtitle:Text(s.fonts.choices[s.fonts.selected(overlay)]??ClientWords.of(ctx,'系统默认')),
      trailing:const Icon(Icons.chevron_right),
      onTap:()=>Navigator.push(ctx,MaterialPageRoute<void>(builder:(_)=>_FontManager(
        s,overlay,(){if (mounted) _updateView((){});}))));
  }
  Future<void> _pickTheme(BuildContext ctx,{bool loading=false}) async {
    final seed=_tint(store.preference('themeColorSwitch'),const Color(0xff2e6fe0)).toARGB32();
    final value=loading?await _pickLoaderColor(ctx,s):tv?await _tvThemePalette(ctx,seed):
        await _colorDraft(ctx,seed,title:'主题色');
    if (value==null || !ctx.mounted || !mounted) return;
    try {
      if (loading) {
        store.setPreference('loadingStyleColorSwitch',value<0?'':_argb(value));
      } else {
        savePreferenceGroup(store,{'themeColorMigration':1,'enableDynamicTheme':false,
          'themeColorSwitch':_argb(value)});
      }
      _updateView((){});
    } catch (_) { notice(ctx,ClientWords.of(ctx,'颜色保存失败，已保留原设置')); }
  }

  Future<void> _resetTypography(BuildContext ctx) async {
    final action=await _systemChoice(ctx,tv,ClientWords.of(ctx,'恢复默认字号和缩放？'),
      [ClientWords.of(ctx,'取消'),ClientWords.of(ctx,'恢复默认')],
      info:ClientWords.of(ctx,'只恢复应用文字缩放和五档字号。字体、弹幕、主题与其他显示选项保持原样。'));
    if (action!=1 || !mounted || !ctx.mounted) return;
    try {
      savePreferenceGroup(store,{for(final key in ['textScaleFactor','fontSizeBodySmall',
        'fontSizeBodyMedium','fontSizeBodyLarge','fontSizeTitleMedium','fontSizeTitleLarge']) key:null});
      _updateView((){});
    } catch (_) { notice(ctx,ClientWords.of(ctx,'字号重置失败，请重试')); }
  }

  Widget _switch(String key,String label,IconData icon,{bool initial=false})=>SwitchListTile(
    secondary:Icon(icon),title:AstraText(label),value:store.preference(key) as bool? ?? initial,
    onChanged:(v) {
      _updateView(()=>store.setPreference(key,v));
      if (key=='enableDynamicTheme' && v) unawaited(_refreshAccent());
    });
  Widget _range(String key,String title,{double step=1,bool percent=false}) =>
      _SettingRange(key:ValueKey(key),title:title,step:step,percent:percent,rule:preferenceRules[key]!,
        current:_metric(store,key),save:(v)=>_updateView(()=>store.setPreference(key,v)));

  List<Widget> _appearanceControls(BuildContext ctx)=>[
    _switch('showSplashPage','显示启动画面',Icons.waving_hand_outlined,initial:true),
    ListTile(leading:const AstraActivity(size:22),title:const AstraText('加载样式'),
      subtitle:AstraText(AstraActivityStyle.labels[AstraActivityStyle.resolve(store.preference('loadingStyle'))]!),
      onTap:() async { if (await _activityPicker(ctx,s) && mounted) _updateView((){}); }),
    ListTile(leading:Icon(Icons.palette_outlined,color:Theme.of(ctx).progressIndicatorTheme.color),
      title:const AstraText('加载颜色'),
      subtitle:AstraText((store.preference('loadingStyleColorSwitch')??'')==''?'跟随主题':'自定义颜色'),
      onTap:()=>_pickTheme(ctx,loading:true)),
    ListTile(leading:const Icon(Icons.brightness_medium_outlined),title:const AstraText('主题模式'),
      subtitle:AstraText(_modes[_themeChoice(store)]!),trailing:const Icon(Icons.chevron_right),
      onTap:() async {
        final selected=await _systemChoice(ctx,false,ClientWords.of(ctx,'主题模式'),[for(final value in _modes.values) ClientWords.of(ctx,value)],
             selected:_modes.keys.toList().indexOf(_themeChoice(store)));
        if (selected==null || !mounted) return;
        _updateView(()=>store.setPreference('themeMode',_modes.keys.elementAt(selected)));
      }),
    _switch('pureBlackTheme','深色模式使用纯黑背景',Icons.contrast),
    ListTile(leading:Icon(Icons.circle,color:Theme.of(ctx).colorScheme.primary),title:const AstraText('主题色'),
      subtitle:AstraText(store.preference('enableDynamicTheme')==true && _accent!=null?'系统强调色':'选择颜色或输入色值'),
      onTap:()=>_pickTheme(ctx)),
    if (Theme.of(ctx).platform!=TargetPlatform.iOS)
      _switch('enableDynamicTheme','使用系统强调色',Icons.palette_outlined),
    _fontButton(ctx,false),
    _TypeSample(store),
    _switch('reduceMotion','减少动态效果',Icons.motion_photos_off_outlined),
    _range('textScaleFactor','文字缩放',step:.05,percent:true),
    for(final entry in const {
        'TitleLarge':'大标题字号','TitleMedium':'标题字号','BodyLarge':'大正文字号',
        'BodyMedium':'正文字号','BodySmall':'辅助文字字号'}.entries)
      _range('fontSize'+entry.key,entry.value),
    ListTile(leading:const Icon(Icons.restart_alt),title:const AstraText('恢复默认字号和缩放'),
      onTap:()=>_resetTypography(ctx)),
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
      Row(children:[Expanded(child:AstraText(widget.title)),Text(label)]),
      Slider(value:value,divisions:((max-min)/widget.step).round(),label:label,min:min,max:max,
        onChanged:(v)=>setState(()=>pending=v),
        onChangeEnd:(v){setState(()=>pending=null);widget.save(v);}),
    ]));
  }
}

class _TypeSample extends StatelessWidget {
  const _TypeSample(this.store);
  final Library store;
  @override Widget build(BuildContext context) {
    final scheme=Theme.of(context).colorScheme;
    return Container(margin:const EdgeInsets.symmetric(horizontal:16,vertical:10),
      padding:const EdgeInsets.all(16),decoration:BoxDecoration(color:scheme.surfaceContainer,
        borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          Expanded(child:Text('PureLive',style:Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight:FontWeight.bold,color:scheme.primary),maxLines:1,overflow:TextOverflow.ellipsis)),
          const SizedBox(width:12),
          Flexible(child:Row(mainAxisSize:MainAxisSize.min,children:[
            Icon(Icons.circle,size:14,color:scheme.primary),const SizedBox(width:6),
            Flexible(child:AstraText('主题强调色',style:Theme.of(context).textTheme.bodySmall)),
          ])),
        ]),
        const SizedBox(height:12),
        for(final (name,label) in const [
          ('TitleLarge','今晚的海边慢直播'),('TitleMedium','沿海公路 · 从日落到星空的六小时旅程'),
          ('BodyLarge','海岸观察站 · 正在直播'),('BodyMedium','这是一条弹幕和列表正文示例。'),
          ('BodySmall','19:30  ·  1080P60  ·  12.8 万人观看'),
        ]) Padding(padding:const EdgeInsets.only(bottom:6),child:AstraText(label,
            style:TextStyle(fontSize:_metric(store,'fontSize'+name),height:1.45,
              fontWeight:name.startsWith('Title')?FontWeight.w600:FontWeight.w400,
              color:name=='BodySmall'?scheme.onSurfaceVariant:scheme.onSurface))),
      ]));
  }
}

Future<int?> _pickLoaderColor(BuildContext context,Services s,{String? style}) {
  final color=_tint(s.library.preference('loadingStyleColorSwitch'),Theme.of(context).colorScheme.primary,alpha:true);
  return _colorDraft(context,color.toARGB32(),title:'加载颜色',alpha:true,inherit:true,tv:s.televisionLayout,
    activity:style??AstraActivityStyle.resolve(s.library.preference('loadingStyle')));
}

Future<bool> _activityPicker(BuildContext context,Services s) async {
  final current=AstraActivityStyle.resolve(s.library.preference('loadingStyle'));
  final raw=s.library.preference('loadingStyleColorSwitch');
  final original=raw is String?raw:'';
  var color=original,style=current;
  final saved=await showDialog<bool>(context:context,builder:(route)=>StatefulBuilder(builder:(ctx,redraw) {
    final scheme=Theme.of(ctx).colorScheme;
    final ink=_tint(color,scheme.primary,alpha:true);
    Future<void> palette() async {
      final value=await _colorDraft(ctx,ink.toARGB32(),title:'加载颜色',alpha:true,
        inherit:true,tv:s.televisionLayout,activity:style);
      if (ctx.mounted && value!=null) redraw(()=>color=value<0?'':_argb(value));
    }
    Future<void> reset() async {
      final result=await _systemChoice(ctx,s.televisionLayout,ClientWords.of(ctx,'恢复默认加载样式？'),
        [ClientWords.of(ctx,'取消'),ClientWords.of(ctx,'恢复默认')],
        info:ClientWords.of(ctx,'恢复圆环和跟随主题色。保存后生效，应用的主题色保持不变。'));
      if (ctx.mounted && result==1) redraw(() { style='default';color=''; });
    }
    return AlertDialog(scrollable:true,title:const AstraText('加载样式'),content:SizedBox(width:528,
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        LayoutBuilder(builder:(_,box) {
          final target=MediaQuery.textScalerOf(ctx).scale(16)*6;
          final columns=(box.maxWidth/target).floor().clamp(1,4);
          final width=(box.maxWidth-8*(columns-1))/columns;
          return Wrap(spacing:8,runSpacing:8,children:[
            for(final (key,label) in AstraActivityStyle.labels.entries.map((v)=>(v.key,v.value)))
              SizedBox(width:width,child:Semantics(selected:key==style,child:OutlinedButton(
                autofocus:s.televisionLayout && style==key,
                style:OutlinedButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:4,vertical:12),
                  foregroundColor:scheme.onSurface,
                  backgroundColor:key==style?scheme.secondaryContainer:scheme.surface,
                  side:BorderSide(color:key==style?scheme.primary:scheme.outlineVariant,width:key==style?2:1),
                  shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(14))),
                onPressed:()=>redraw(()=>style=key),child:Column(mainAxisSize:MainAxisSize.min,children:[
                  AstraActivity(size:32,style:key,color:ink),const SizedBox(height:8),
                  Wrap(crossAxisAlignment:WrapCrossAlignment.center,spacing:4,children:[
                    if (key==style) Icon(Icons.check,color:scheme.primary,size:16),
                    AstraText(label,textAlign:TextAlign.center)]),
                ])))),
          ]);
        }),
        const SizedBox(height:12),
        ListTile(contentPadding:EdgeInsets.zero,leading:Icon(Icons.circle,color:ink),title:const AstraText('加载颜色'),
          subtitle:Text(color.isEmpty?ClientWords.of(ctx,'跟随主题'):_rgb(ink.toARGB32())+' · '+(ink.a*100).round().toString()+'%'),
          onTap:palette),
        TextButton.icon(onPressed:reset,icon:const Icon(Icons.restart_alt),label:const AstraText('恢复默认')),
      ])),actions:[
        TextButton(onPressed:()=>Navigator.pop(route,false),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(route,true),child:const AstraText('保存')),
      ]);
  }));
  if (saved!=true || !context.mounted || style==current && color==original) return false;
  try {
    savePreferenceGroup(s.library,{'loadingStyle':style,'loadingStyleColorSwitch':color});
    return true;
  } catch (_) {
    notice(context,ClientWords.of(context,'加载样式保存失败'));
    return false;
  }
}
