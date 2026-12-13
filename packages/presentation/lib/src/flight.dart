part of '../astra_presentation.dart';

typedef _ChatPaint = (ChatEvent,Color?);
typedef _PaintedMessage = ({_FlightText painter,ChatEvent event});

/// Incoming packets, video playback and screen refresh run on separate clocks.
/// Only a delivered presentation tick changes the layout clock.
final class _FlightCanvas extends StatefulWidget {
  const _FlightCanvas({
    super.key, required this.input, required this.covers, required this.size, required this.speed,
    required this.running, required this.preferences, required this.floating,
  });
  final Stream<_ChatPaint> input;
  final double size,speed;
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
  int _budget = 0;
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

  void _configure() {
    Object option(String name) => preferenceRules[name]!.normalize(widget.preferences.preference(name));
    _fps = option('danmakuAutoFps') == true ? 60 : option('danmakuFps') as int;
    _weight = FontWeight.values[((option('danmakuFontWeight') as int) ~/ 100 - 1).clamp(0,8)];
    _opacity = (option('danmakuOpacity') as num).toDouble();
    _plain = option(widget.floating ? 'pipDanmaNoEmojiMode' : 'noEmojiMode') == true;
    _outline = option('enableDanmakuStroke') == true;
    _scroll = option('danmakuScrollEnabled') == true;
    _top = option('danmakuTopEnabled') == true;
    _bottom = option('danmakuBottomEnabled') == true;
    _fixedSeconds = option('danmakuFixedSeconds') as int;
    _model
      ..portion = (option('danmakuArea') as num).toDouble()
      ..maximum = option('danmakuMaxVisibleCount') as int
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
    if (old.floating != widget.floating) _configure();
    if (old.size != widget.size || old.floating != widget.floating) _model.clear();
    if (old.running != widget.running || old.floating != widget.floating) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    final motion = !MediaQuery.disableAnimationsOf(context);
    if (motion != _motion) _model.clear();
    _motion = motion;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    _previous = null;
    _budget = 0;
    if (!_running || !_model.busy) {
      if (ticker.isActive) ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  void _receive(_ChatPaint data) {
    if (!_running || _model.portion <= 0 || _opacity == 0) return;
    final (event,mark) = data;
    final message = _plain ? event.withoutPictures.trim() : event.text;
    if (message.isEmpty) return;
    final tone = mark == null ? Color(0xff000000 | (event.color & 0xffffff))
        : Color.lerp(mark,Colors.white,.35)!;
    final custom = event.kind == ChatKind.local && event.localStyle.isNotEmpty
        ? <String,Object?>{..._preset('clean'),...event.localStyle} : null;
    final placement = custom?['danmakuPlacement'] ?? 'scroll';
    final pin = custom == null && (_top || _bottom);
    if (!_scroll && placement == 'scroll' && !pin) return;
    _FlightText makePainter() => _FlightText(mark == null ? '' : '★ ',message,
        custom != null ? _localText(custom,opacity:_opacity) : TextStyle(
          color:tone.withValues(alpha:_opacity),
          backgroundColor:mark == null ? null : Colors.black.withValues(alpha:_opacity*.55),
          fontWeight:_weight,fontSize:widget.size,
          shadows:_outline ? [
            Shadow(blurRadius:2,color:Colors.black.withValues(alpha:_opacity)),
            Shadow(offset:const Offset(1,1),color:Colors.black.withValues(alpha:_opacity*.85)),
          ] : null,
        ),event,_poolFor(widget.covers),_plain,_opacity,_motion);
    if (custom != null && placement != 'scroll') {
      _model.pin((painter:makePainter(),event:event),placement == 'bottom',
          Duration(milliseconds:custom['danmakuFixedDurationMs'] as int));
    } else {
      if (pin) {
        final side = _model.availableSide(_top,_bottom);
        if (side != null) _model.pin((painter:makePainter(),event:event),side,Duration(seconds:_fixedSeconds));
      }
      if (_scroll) {
        _model.enqueue((painter:makePainter(),event:event),
          (custom?['danmakuSpeed'] as num?)?.toDouble() ?? widget.speed,widget.size);
      }
    }
    if (!ticker.isActive) _sync();
  }

  void _tick(Duration elapsed) {
    if (!_running) { _sync(); return; }
    final last = _previous;
    _previous = elapsed;
    final delta = last == null ? 0 : (elapsed - last).inMicroseconds.clamp(0,50000);
    _budget += delta;
    if (last != null && _budget + 250 < 1000000 ~/ _fps) return;
    final advance = Duration(microseconds:_budget);
    _budget = 0;
    _model.step(advance);
    if (!_model.busy) _sync();
  }

  ChatEvent? messageAt(Offset point) => _model.hit(point);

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
      final scale = math.min(1.0,width / math.max(1.0,p.width));
      final y = pair.key ? size.height - (size.height < 160 ? 12 : 56) - p.height*scale : top;
      canvas.save();
      canvas.translate((size.width - p.width*scale) / 2,math.max(0.0,y));
      canvas.scale(scale);
      p.paint(canvas,Offset.zero,lanes.now);
      canvas.restore();
    }
  }
  double height = 0, portion = 1;
  int maximum = 48;
  bool reverse = false;
  Size size = Size.zero;
  double get top => size.height < 160 ? 8 : 32;
  double get margin => size.height < 160 ? 16 : 84;

  void enqueue(_PaintedMessage entry,double speed,double font) {
    final requiredHeight = math.max(font * 1.45,entry.painter.height + 6);
    height = lanes.busy ? math.max(height,requiredHeight) : requiredHeight;
    lanes.add(entry,entry.painter.width.ceilToDouble() + 6,speed,
        priority:entry.event.kind == ChatKind.local || entry.event.kind == ChatKind.highlight);
  }

  void step(Duration delta) {
    final rows = height > 0 ? ((size.height - margin) * portion / height).floor().clamp(0,28) : 0;
    lanes.advance(lanes.now + delta,size.width,rows,maximum:maximum);
    _fixed.removeWhere((_,entry) {
      if (entry.$2 > lanes.now) return false;
      entry.$1.painter.dispose();
      return true;
    });
    if (rows == 0 && size != Size.zero && lanes.busy) {
      lanes.clear();
      height = 0;
    }
    notifyListeners();
  }

  Offset origin(Flight<_PaintedMessage> item) {
    final x = item.x(size.width,lanes.now);
    return Offset(reverse ? size.width - x - item.width : x,top + item.lane * height);
  }

  ChatEvent? hit(Offset point) {
    for (final message in lanes.visible) {
      final rect = origin(message) & message.value.painter.size;
      if (rect.inflate(2).contains(point)) return message.value.event;
    }
    return null;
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
    for (final item in model.lanes.visible) {
      item.value.painter.paint(canvas,model.origin(item),model.lanes.now);
    }
    model.paintPinned(canvas);
    canvas.restore();
  }
  @override
  bool shouldRepaint(_PaintFlights old) => old.model != model;
}
