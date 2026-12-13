part of '../astra_presentation.dart';

typedef _ChatPaint = (ChatEvent,Color?);
typedef _PaintedMessage = ({_FlightText painter,ChatEvent event});

/// Incoming packets, video playback and screen refresh run on separate clocks.
/// Only a delivered presentation tick changes the layout clock.
final class _FlightCanvas extends StatefulWidget {
  const _FlightCanvas({
    super.key, this.family, this.opacityOverride, required this.input, required this.covers, required this.size, required this.speed,
    required this.running, required this.areaLimit, required this.preferences, required this.floating,
  });
  final String? family;
  final Stream<_ChatPaint> input;
  final double size,speed,areaLimit;
  final double? opacityOverride;
  final bool running,floating;
  final Library preferences;
  final Covers covers;
  @override
  State<_FlightCanvas> createState() => _FlightCanvasState();
}

class _FlightCanvasState extends State<_FlightCanvas>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _model = _FlightModel();
  late final ticker = createTicker(_tick);
  late StreamSubscription<_ChatPaint> _sub;
  Duration? _previous;
  bool _foreground = true, _visible = true;
  bool get _running => widget.running && (_foreground || widget.floating) && _visible;
  int _fps = 60;
  double _displayRate = 60;
  double _pipFont = 12, _pipSpeed = 90, _strokeWidth = 1.5;
  bool _scalePip = true;
  int? _tint;
  Duration _spacing = Duration.zero;
  final _emitClock = Stopwatch()..start();
  Duration _nextMessage = Duration.zero;
  int _paintAge=0,_phase=0;
  int _rateFrames=0;
  double _opacity = 1;
  FontWeight _weight = FontWeight.w500;
  bool _outline = true, _plain = false, _motion = true;
  bool _scroll = true,_top = false,_bottom = false;
  int _fixedSeconds = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _configure();
    _sub = widget.input.listen(_receive);
  }

  void configure() {
    _configure();
    _model.clear();
    _sync();
  }

  int? _manualRate;
  void _applyCadence() {
    _fps=math.min(_manualRate??240,_displayRate.round().clamp(15,240).toInt());
    _phase=0;
  }

  void _configure() {
    Object option(String name) => preferenceRules[name]!.normalize(widget.preferences.preference(name));
    Object visual(String name) => option((widget.floating ? 'pipDanmaku' : 'danmaku') + name);
    _manualRate=visual('AutoFps')==true?null:visual('Fps') as int;
    _applyCadence();
    _weight = FontWeight.values[((visual('FontWeight') as int) ~/ 100 - 1).clamp(0,8)];
    _opacity = widget.opacityOverride??(visual('Opacity') as num).toDouble();
    _strokeWidth = (option('danmakuFontBorder') as num).toDouble();
    _nextMessage = Duration.zero;
    _tint = null;
    if (widget.floating) {
      _spacing = Duration(milliseconds:((visual('EmitInterval') as num)*1000).round());
      _pipFont = (visual('FontSize') as num).toDouble();
      _pipSpeed = (visual('Speed') as num).toDouble();
      _scalePip = visual('AutoScale') == true;
      if (visual('UseOriginalColor') == false) _tint = visual('Color') as int;
    }
    _plain = option(widget.floating ? 'pipDanmaNoEmojiMode' : 'noEmojiMode') == true;
    _outline = option('enableDanmakuStroke') == true;
    _scroll = option('danmakuScrollEnabled') == true;
    _top = option('danmakuTopEnabled') == true;
    _bottom = option('danmakuBottomEnabled') == true;
    _fixedSeconds = option('danmakuFixedSeconds') as int;
    _model
      ..portion = math.min(widget.areaLimit,(visual('Area') as num).toDouble())
      ..maximum = visual('MaxVisibleCount') as int
      ..compact = widget.floating
      ..reserveTop = widget.floating ? 0 : (option('danmakuTopArea') as num).toDouble()
      ..reserveBottom = widget.floating ? 0 : (option('danmakuBottomArea') as num).toDouble()
      ..reverse = option('danmakuReverse') == true;
  }

  @override
  void didUpdateWidget(_FlightCanvas old) {
    super.didUpdateWidget(old);
    if (old.input != widget.input) {
      unawaited(_sub.cancel());
      _model.clear();
      _sub = widget.input.listen(_receive);
    }
    if(old.opacityOverride!=widget.opacityOverride) _model.clear();
    if(old.floating!=widget.floating || old.areaLimit!=widget.areaLimit ||
        old.opacityOverride!=widget.opacityOverride) _configure();
    if (old.size != widget.size || old.floating != widget.floating || old.areaLimit != widget.areaLimit) _model.clear();
    if (old.running != widget.running || old.floating != widget.floating) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    final hz = View.of(context).display.refreshRate;
    if (hz.isFinite && hz > 0 && hz != _displayRate) {
      _displayRate = hz;
      _applyCadence();
    }
    final motion = !MediaQuery.disableAnimationsOf(context);
    if (motion != _motion) _model.clear();
    _motion = motion;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // On desktop an unfocused window may still be fully visible.
    final visible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (_foreground == visible) return;
    _foreground = visible;
    _sync();
  }

  void _sync() {
    if (_running && _model.busy && ticker.isActive) return;
    _previous=null;
    _paintAge=0;
    _phase=0;
    if (!_running || !_model.busy) {
      if (ticker.isActive) ticker.stop();
    } else {
      ticker.start();
    }
  }

  void _receive(_ChatPaint data) {
    if (data.$1.kind == ChatKind.deletion) {
      _model.retract(data.$1);
      if (!_model.busy) _sync();
      return;
    }
    if (!_running || _model.portion <= 0 || _opacity == 0) return;
    final (event,mark) = data;
    final gift=event.kind==ChatKind.gift?event.gift:null;
    final raw = _plain ? event.withoutPictures.trim() : event.text;
    final message=gift==null || raw.isEmpty || gift.count<=1 || raw.contains('×') ||
        raw.contains('x'+gift.count.toString()) ? raw : raw+' ×'+gift.count.toString();
    if (message.isEmpty) return;
    if (widget.floating && event.kind != ChatKind.local && event.kind != ChatKind.highlight) {
      final now = _emitClock.elapsed;
      if (now < _nextMessage) return;
      _nextMessage = now + _spacing;
    }
    final scale = _scalePip && _model.size.width > 0 ? (_model.size.width/350).clamp(.65,2.0) : 1.0;
    final font = widget.floating ? math.max(math.min(10.0,_pipFont),_pipFont*scale) : widget.size;
    final speed = widget.floating ? _pipSpeed*scale : widget.speed;
    final tone = mark == null ? Color(_tint ?? (0xff000000 | (event.color & 0xffffff)))
        : Color.lerp(mark,Colors.white,.35)!;
    final custom = event.kind == ChatKind.local && event.localStyle.isNotEmpty
        ? <String,Object?>{..._preset('clean'),...event.localStyle} : null;
    final placement = custom?['danmakuPlacement'] ?? 'scroll';
    final featured=gift?.tier==GiftTier.premium && !widget.floating;
    final pin = custom == null && (_top || _bottom || featured);
    if (!_scroll && placement == 'scroll' && !pin) return;
    _FlightText makePainter() => _FlightText(gift!=null?'◆ ':mark==null?'':'★ ',message,
        custom != null ? _localText(custom,opacity:_opacity) : TextStyle(
          color:tone.withValues(alpha:_opacity),
          backgroundColor:mark == null ? null : Colors.black.withValues(alpha:_opacity*.55),
          fontFamily:widget.family,fontWeight:_weight,fontSize:font,
          shadows:_outline && _strokeWidth > 0 ? [
            for (final dir in const [Offset(-1,0),Offset(1,0),Offset(0,-1),Offset(0,1)])
              Shadow(offset:dir*_strokeWidth,blurRadius:.6,color:Colors.black.withValues(alpha:_opacity*.85)),
          ] : null,
        ),event,_poolFor(widget.covers),_plain,_opacity,_motion);
    if (featured && _model.availableSide(true,false)!=null) {
      _model.pin((painter:makePainter(),event:event),false,const Duration(seconds:4));
    } else if (custom != null && placement != 'scroll') {
      _model.pin((painter:makePainter(),event:event),placement == 'bottom',
          Duration(milliseconds:custom['danmakuFixedDurationMs'] as int));
    } else {
      if (pin) {
        final side = _model.availableSide(_top,_bottom);
        if (side != null) _model.pin((painter:makePainter(),event:event),side,Duration(seconds:_fixedSeconds));
      }
      if (_scroll) {
        _model.enqueue((painter:makePainter(),event:event),
          (custom?['danmakuSpeed'] as num?)?.toDouble() ?? speed,font);
      }
    }
    if (!ticker.isActive) _sync();
  }

  void _tick(Duration elapsed) {
    if (!_running) { _sync(); return; }
    final last = _previous;
    _previous = elapsed;
    // Refresh rate can change without a resize. Re-read it occasionally,
    // not on each vsync, and leave the active lanes intact.
    if (++_rateFrames>=30) {
      _rateFrames=0;
      final rate=View.of(context).display.refreshRate;
      if (rate.isFinite && rate>0 && (rate-_displayRate).abs()>.1) {
        _displayRate=rate;
        _applyCadence();
      }
    }
    final delta=last==null?0:(elapsed-last).inMicroseconds.clamp(0,50000).toInt();
    _paintAge+=delta;
    // The residual determines WHEN to paint. Only wall time since the last
    // paint determines HOW FAR to move. Reapplying a residual causes drift.
    if (last!=null) {
      _phase+=delta*_fps;
      if (_phase+_fps*250<1000000) return;
      _phase=_phase<1000000?0:_phase%1000000;
    }
    final advance=Duration(microseconds:math.min(_paintAge,math.max(50000,1000000~/_fps)));
    _paintAge=0;
    _model.step(advance);
    if (!_model.busy) _sync();
  }

  ChatEvent? touch(Offset point,bool hold,bool controls) {
    if (!_running || controls && (point.dy < 52 || point.dy > _model.size.height - 62)) return null;
    return _model.hit(point,hold);
  }
  void release() => _model.lanes.release();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child:RepaintBoundary(child:CustomPaint(painter:_PaintFlights(_model),willChange:true)),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_sub.cancel());
    ticker.dispose();
    _model.dispose();
    super.dispose();
  }
}

class _FlightModel extends ChangeNotifier {
  final lanes = Lanes<_PaintedMessage>(limit:64,onRetired:(entry) => entry.painter.dispose());
  final _fixed = <bool,(_PaintedMessage,Duration)>{};
  bool get busy => lanes.busy || _fixed.isNotEmpty;
  bool? availableSide(bool upper,bool lower) {
    if (upper && !_fixed.containsKey(false)) return false;
    if (lower && !_fixed.containsKey(true)) return true;
    return null;
  }

  void pin(_PaintedMessage entry,bool bottom,Duration duration) {
    _fixed.remove(bottom)?.$1.painter.dispose();
    _fixed[bottom] = (entry,lanes.now + duration);
  }

  void paintPinned(Canvas canvas) {
    for (final pair in _fixed.entries) {
      final p = pair.value.$1.painter;
      final width = math.max(1.0,size.width - 20);
      final band = math.max(0.0,size.height-top-bottom) / _fixed.length;
      final scale = math.min(1.0,math.min(width / math.max(1.0,p.width),band / math.max(1.0,p.height)));
      final y = pair.key ? size.height - bottom - p.height*scale : top;
      canvas.save();
      canvas.translate((size.width - p.width*scale) / 2,math.max(0.0,y));
      canvas.scale(scale);
      p.paint(canvas,Offset.zero,lanes.now);
      canvas.restore();
    }
  }
  double height = 0, portion = 1;
  int maximum = 48;
  bool reverse = false,compact = false;
  double reserveTop = 0, reserveBottom = 0;
  Size size = Size.zero;
  double get top => compact ? 5.0 : math.min(size.height*.45,reserveTop + (size.height < 160 ? 4 : 8));
  double get bottom => compact ? 5.0 : math.min(size.height*.45,reserveBottom + (size.height < 160 ? 4 : 8));
  double inset(bool lower) => (_fixed[lower]?.$1.painter.height ?? -4.0) + 4;
  double get margin => top + bottom + inset(false) + inset(true);
  int get capacity {
    final free=size.height-margin;
    if (height<=0 || free<height || portion<=0) return 0;
    return (free*portion/height).floor().clamp(1,28).toInt();
  }

  void enqueue(_PaintedMessage entry,double speed,double font) {
    final requiredHeight = math.max(font * (compact ? 1.8 : 1.45),entry.painter.height + 6);
    height = lanes.busy ? math.max(height,requiredHeight) : requiredHeight;
    lanes.add(entry,entry.painter.width.ceilToDouble() + 6,speed,
        priority:entry.event.kind == ChatKind.local || entry.event.kind == ChatKind.highlight);
  }

  void step(Duration delta) {
    final next=lanes.now+delta;
    _fixed.removeWhere((_,entry) {
      if (entry.$2 > next) return false;
      entry.$1.painter.dispose();
      return true;
    });
    final rows=capacity;
    lanes.advance(next,size.width,rows,maximum:maximum);
    if (rows == 0 && size != Size.zero && lanes.busy) {
      lanes.removeWhere((_) => true);
      height = 0;
    }
    notifyListeners();
  }

  Offset origin(Flight<_PaintedMessage> item) {
    final x = item.x(size.width,lanes.clockOf(item));
    return Offset(reverse ? size.width - x - item.width : x,top + inset(false) + item.lane * height);
  }

  ChatEvent? hit(Offset point,bool hold) {
    final rows=capacity;
    for (final message in lanes.visible) {
      if (message.lane>=rows) continue;
      final rect = origin(message) & message.value.painter.size;
      if (rect.inflate(2).contains(point)) {
        if (hold) lanes.press(message);
        return message.value.event;
      }
    }
    return null;
  }

  void retract(ChatEvent removal) {
    bool withdrawn(_PaintedMessage entry) => removal.withdraws(entry.event);
    lanes.removeWhere(withdrawn);
    _fixed.removeWhere((_,item) {
      if (!withdrawn(item.$1)) return false;
      item.$1.painter.dispose();
      return true;
    });
    notifyListeners();
  }

  void _clearPinned() {
    for (final e in _fixed.values) { e.$1.painter.dispose(); }
    _fixed.clear();
  }

  void clear() {
    _clearPinned();
    lanes.clear();
    height = 0;
    notifyListeners();
  }
  @override
  void dispose() {
    _clearPinned();
    lanes.clear();
    super.dispose();
  }
}

class _PaintFlights extends CustomPainter {
  _PaintFlights(this.model) : super(repaint:model);
  final _FlightModel model;

  @override
  void paint(Canvas canvas,Size size) {
    model.size = size;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // An ancestor can resize or repaint between two animation ticks. Respect
    // the current pinned bands even before the next placement pass.
    final rows=model.capacity;
    for (final item in model.lanes.visible) {
      if (item.lane>=rows) continue;
      item.value.painter.paint(canvas,model.origin(item),model.lanes.clockOf(item));
    }
    model.paintPinned(canvas);
    canvas.restore();
  }
  @override
  bool shouldRepaint(_PaintFlights old) => old.model != model;
}

class _OverlayMetrics extends StatefulWidget {
  const _OverlayMetrics(this.library,this.commit,{super.key});
  final Library library;
  final void Function(String,Object) commit;
  @override
  State<_OverlayMetrics> createState() => _OverlayMetricsState();
}

class _OverlayMetricsState extends State<_OverlayMetrics> {
  final values = <String,Object>{};
  Object read(String name) => values.putIfAbsent(name,() =>
      preferenceRules[name]!.normalize(widget.library.preference(name)));
  void set(String name,Object value) {
    setState(() => values[name] = preferenceRules[name]!.normalize(value));
    widget.commit(name,values[name]!);
  }
  Widget bar(String key,String label,int steps,{String unit = '',bool decimal = false}) {
    final rule = preferenceRules[key]!;
    final value = (read(key) as num).toDouble();
    final title = value.toStringAsFixed(decimal ? 1 : 0) + unit;
    return Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(dense:true,title:Text(label),trailing:Text(title)),
      Slider(min:rule.low!.toDouble(),max:rule.high!.toDouble(),value:value,label:title,
        divisions:steps,onChanged:(v) => setState(() => values[key] = rule.normalize(v)),
        onChangeEnd:(v) => set(key,v)),
    ]);
  }
  @override
  Widget build(BuildContext context) => ExpansionTile(
    title:const Text('间距、字重与性能'),children:[
      bar('danmakuTopArea','顶部留白',600,unit:' px',decimal:true),
      bar('danmakuBottomArea','底部留白',600,unit:' px',decimal:true),
      bar('danmakuFontWeight','文字粗细',8),
      bar('danmakuFontBorder','描边宽度',16,decimal:true,unit:' px'),
      bar('danmakuMaxVisibleCount','同时显示上限',110,unit:' 条'),
      SwitchListTile(title:const Text('跟随屏幕刷新率'),value:read('danmakuAutoFps') == true,
        onChanged:(v) => set('danmakuAutoFps',v)),
      if (read('danmakuAutoFps') == false) bar('danmakuFps','弹幕帧率上限',14,unit:' fps'),
    ]);
}

Future<bool> _chooseLook(BuildContext context,Services s) async {
  final db=s.library,tv=s.televisionLayout;
  final current=DanmakuLook.capture(db,tv:tv);
  final saved=db.preference(DanmakuLook.saved);
  final custom=current.restore(saved);
  final presets=DanmakuLook.presets;
  final labels=[
    for(final entry in presets.entries)
      entry.key+' · '+(entry.value.$1*100).round().toString()+'% 区域 · '+entry.value.$3.toString()+' 号字',
    '保存当前样式为我的模板',
    if (custom!=null) '应用我的模板',
  ];
  final picked=await _systemChoice(context,tv,'弹幕样式模板',labels,
      info:custom==null && saved is String && saved.isNotEmpty ?
        '已保存的模板格式有误，当前样式已保留。可以重新保存。':
        '预设使用自动帧率，保留纯文字选择和手动帧率。我的模板会保存这些选项。');
  if (picked==null || !context.mounted) return false;
  try {
    if (picked==presets.length) {
      if (saved is String && saved.isNotEmpty) {
        final choice=await _systemChoice(context,tv,'覆盖我的模板？',['取消','覆盖']);
        if (!context.mounted || choice!=1) return false;
      }
      current.save(db);
      notice(context,'已保存当前弹幕样式');
      return false;
    }
    final look=picked<presets.length ? current.preset(presets.keys.elementAt(picked)) : custom;
    if (look==null) return false;
    look.apply(db,tv:tv);
    notice(context,'已应用弹幕样式');
    return true;
  } catch (_) {
    if (context.mounted) notice(context,'弹幕样式保存失败');
    return false;
  }
}
