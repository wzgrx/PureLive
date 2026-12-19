part of '../astra_presentation.dart';

const _hudModes={'off':'关闭','fullscreen':'横屏全屏常驻','controls':'跟随控制栏','always':'始终显示'};
const _hudCorners={'topLeft':'左上','topRight':'右上','bottomLeft':'左下','bottomRight':'右下'};
const _hudFonts={'app':'应用字体','system':'系统字体','mono':'等宽数字'};
const _hudColors={0xffffffff:'白色',0xffe2edff:'浅蓝',0xff90ffe2:'薄荷',0xffffdf88:'淡金',0xffffb7cd:'粉色'};

Json _hudConfig(Library store) {
  final input=store.preference('playbackHud');
  final data=input is Json?input:const <String,Object?>{};
  Json style(Json item) {
    final size=item['size'],tone=item['color'];
    return {
      'size':size is num && size.isFinite?size.clamp(11,48).toDouble():11.0,
      'color':tone is int && tone>=0 && tone<=0xffffffff?tone:0xffffffff,
      'font':_hudFonts.containsKey(item['font'])?item['font']:'app',
      'corner':_hudCorners.containsKey(item['corner'])?item['corner']:'topLeft',
    };
  }
  return {
    'mode':_hudModes.containsKey(data['mode'])?data['mode']:'fullscreen',
    'clock':data['clock']!=false,'speed':data['speed']==true,
    'separate':data['separate']==true,...style(data),
    for(final name in ['clockStyle','speedStyle'])
      if (data[name] case final Json child) name:style({...data,...child}),
  };
}

Future<void> _hudOptions(BuildContext context,Services s) async {
  await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_HudEditor(s)));
}

class _HudEditor extends StatefulWidget {
  const _HudEditor(this.s);
  final Services s;
  @override
  State<_HudEditor> createState()=>_HudEditorState();
}
class _HudEditorState extends State<_HudEditor> {
  late Json data=_hudConfig(widget.s.library);
  bool get tv=>widget.s.televisionLayout;
  void save(Json next) {
    widget.s.library.setPreference('playbackHud',next);
    setState(()=>data=_hudConfig(widget.s.library));
  }
  Widget _toggle(String name,String key) =>_systemLine(tv,name,
      ()=>save({...data,key:data[key]!=true}),toggle:data[key]==true);

  List<Widget> _style(String label,String? identifier) {
    final style=identifier==null ? data:(data[identifier] as Json? ?? data);
    void change(String key,Object v) {
      if (identifier==null) {
        save({...data,key:v});
      } else {
        save({...data,identifier:{for(final k in ['size','font','color','corner']) k:style[k],key:v}});
      }
    }
    Widget option<T>(String name,String key,Map<T,String> choices) =>_systemLine(tv,label+name,() async {
      final which=await _systemChoice(context,tv,label+name,choices.values.toList());
      if (which!=null && mounted) change(key,choices.keys.elementAt(which) as Object);
    },value:choices[style[key]]??'自定义');
    return [
      option('位置','corner',_hudCorners),option('字体','font',_hudFonts),
      _systemLine(tv,label+'字号',() async {
        final text=await ask(context,'显示字号','11 至 48',initial:(style['size'] as num).round().toString());
        if (!mounted || text==null) return;
        final value=int.tryParse(text);
        if (value==null || value<11 || value>48) {notice(context,'字号范围是 11 至 48');return;}
        change('size',value);
      },value:(style['size'] as num).round().toString()),
      option('颜色','color',_hudColors),
    ];
  }
  @override
  Widget build(BuildContext context)=>_systemPanel(context,tv,ClientWords.of(context,'播放信息显示'),[
    _systemLine(tv,'显示条件',() async {
      final which=await _systemChoice(context,tv,'显示条件',_hudModes.values.toList());
      if (which!=null && mounted) save({...data,'mode':_hudModes.keys.elementAt(which)});
    },value:_hudModes[data['mode']],first:true),
    _toggle('时间和设备电量','clock'),
    _toggle('当前媒体输入速率','speed'),
    const Padding(padding:EdgeInsets.symmetric(vertical:14,horizontal:12),
      child:Text('仅统计播放器读取当前媒体的数据量，随缓冲情况变化。无数据时显示“—”。')),
    _toggle('分别调整时间和速率','separate'),
    if (data['separate']==true) ...[
      ..._style('时间','clockStyle'),const Divider(),..._style('速率','speedStyle'),
    ] else ..._style('',null),
    _systemLine(tv,'恢复默认显示',() async {
      if (await _systemChoice(context,tv,'恢复左上角时间和电量？',['取消','恢复默认'])==1 && mounted) save({});
    }),
  ]);
}

class _Hud extends StatefulWidget {
  const _Hud({required this.s,required this.source,required this.full,required this.controls,required this.seekable});
  final Services s;
  final Decoder source;
  final bool full,controls,seekable;
  @override
  State<_Hud> createState()=>_HudState();
}

class _HudState extends State<_Hud> with WidgetsBindingObserver {
  Timer? _timer;
  bool _front=true,_reading=false;
  int _revision=0;
  DateTime _now=DateTime.now();
  DateTime? _batteryAt;
  int? _battery;
  double? _rate;
  late Json data=_hudConfig(widget.s.library);
  bool landscape=false;
  bool get visible=>_front && (data['clock']==true || data['speed']==true) && (switch(data['mode']) {
    'always'=>true,'controls'=>widget.controls,'fullscreen'=>widget.full && landscape,_=>false,
  });

  @override
  void initState(){
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _front=WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    landscape=MediaQuery.orientationOf(context)==Orientation.landscape;
    _arrange();
  }
  @override
  void didUpdateWidget(_Hud old) {
    super.didUpdateWidget(old);
    final prior=data;
    data=_hudConfig(widget.s.library);
    if (old.source!=widget.source || prior['speed']!=data['speed']) {
      _revision++;
      _rate=null;
      _timer?.cancel();
      _timer=null;
    }
    _arrange();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(()=>_front=state==AppLifecycleState.resumed);
    _arrange();
  }
  void _arrange() {
    if (!visible) {
      _timer?.cancel();
      _timer=null;
      _revision++;
    } else if (_timer==null) {
      _now=DateTime.now();
      _timer=Timer(Duration.zero,_sample);
    }
  }
  Future<void> _sample() async {
    if (!mounted || !visible) return;
    if (_reading) {
      _timer=Timer(const Duration(seconds:1),_sample);
      return;
    }
    _reading=true;
    final version=_revision;
    final now=DateTime.now();
    final active=widget.source;
    double? speed;
    int? power=_battery;
    try {
      if (data['clock']==true && widget.s.screen!=null &&
          (_batteryAt==null || now.difference(_batteryAt!).inSeconds.abs()>=30)) {
        power=await widget.s.screen!.battery().timeout(const Duration(seconds:2));
        _batteryAt=now;
      }
      if (mounted && version==_revision && data['speed']==true && active is InputMeter) {
        speed=await active.inputRate().timeout(const Duration(seconds:2));
      }
    } catch (_) {
      speed=null;
    } finally {
      _reading=false;
    }
    if (!mounted || version!=_revision || !visible) return;
    setState((){_battery=power;_rate=speed;_now=now;});
    _timer=Timer(Duration(seconds:data['speed']==true?1:math.min(30,60-now.second)),_sample);
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  String rate(double? v) {
    if (v==null || !v.isFinite || v<0) return '—';
    if (v>=1048576) return (v/1048576).toStringAsFixed(1)+' MiB/s';
    if (v>=1024) return (v/1024).toStringAsFixed(0)+' KiB/s';
    return v.round().toString()+' B/s';
  }
  @override
  Widget build(BuildContext context) {
    if (!visible) return const SizedBox.shrink();
    const positions={'topLeft':Alignment.topLeft,'topRight':Alignment.topRight,
      'bottomLeft':Alignment.bottomLeft,'bottomRight':Alignment.bottomRight};
    final groups=<String,List<Widget>>{};
    void item(String field,String label) {
      if (data[field]!=true) return;
      final style=data['separate']==true?(data[field+'Style'] as Json? ?? data):data;
      final corner=style['corner'] as String;
      final font=style['font'];
      final size=style['size'] as double;
      final color=Color(style['color'] as int);
      final group=groups.putIfAbsent(corner,()=>[]);
      if(group.isNotEmpty) group.add(const SizedBox(width:8));
      if(field=='clock' && _battery!=null) {
        group.add(Icon(_battery!<20?Icons.battery_alert_outlined:Icons.battery_full,
            color:color,size:size+3));
        group.add(const SizedBox(width:2));
        label=_battery.toString()+'%  '+label;
      }
      group.add(Text(label,maxLines:1,style:TextStyle(inherit:false,fontSize:size,fontWeight:FontWeight.w600,
          fontFamily:font=='app'?widget.s.activeFont(false):font=='mono'?'monospace':null,
          color:color,fontFeatures:const [FontFeature.tabularFigures()],
          shadows:const [Shadow(blurRadius:3,color:Colors.black)])));
    }
    item('clock',_now.hour.toString().padLeft(2,'0')+':'+_now.minute.toString().padLeft(2,'0'));
    item('speed',rate(_rate));
    return IgnorePointer(child:SafeArea(child:LayoutBuilder(builder:(context,c){
      final top=widget.controls?52.0:8.0;
      final bottom=widget.controls?(widget.seekable?112.0:64.0):8.0;
      final available=c.maxHeight-top-bottom;
      if(available<24 || c.maxWidth<54) return const SizedBox.shrink();
      return Padding(padding:EdgeInsets.fromLTRB(12,top,12,bottom),child:Stack(children:[
        for (final pair in groups.entries)
          Align(alignment:positions[pair.key]!,child:ConstrainedBox(
            constraints:BoxConstraints(maxWidth:(c.maxWidth-24)*(groups.length==1?1:.48),maxHeight:available*.48),
            child:FittedBox(fit:BoxFit.scaleDown,
              child:DecoratedBox(decoration:BoxDecoration(
                color:MediaQuery.highContrastOf(context)?Colors.black87:Colors.black45,
                borderRadius:BorderRadius.circular(7)),
                child:Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
                  child:Row(mainAxisSize:MainAxisSize.min,children:pair.value)))))),
      ]));
    })));
  }
}
