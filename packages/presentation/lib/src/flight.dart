part of '../astra_presentation.dart';

typedef _ChatPaint = (ChatEvent,Color?);
typedef _PaintedMessage = ({TextPainter painter,ChatEvent event});

/// Incoming packets, video playback and screen refresh run on separate clocks.
/// Only a delivered presentation tick changes the layout clock.
final class _FlightCanvas extends StatefulWidget {
  const _FlightCanvas({
    super.key, required this.input, required this.size, required this.speed,
    required this.running, required this.preferences, required this.floating,
  });
  final Stream<_ChatPaint> input;
  final double size,speed;
  final bool running,floating;
  final Library preferences;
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
  bool _outline = true;
  bool _scroll = true;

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
    _outline = option('enableDanmakuStroke') == true;
    _scroll = option('danmakuScrollEnabled') == true;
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
    if (old.size != widget.size) _model.clear();
    if (old.running != widget.running || old.floating != widget.floating) _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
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
    if (!_running || !_model.lanes.busy) {
      if (ticker.isActive) ticker.stop();
    } else if (!ticker.isActive) {
      ticker.start();
    }
  }

  void _receive(_ChatPaint data) {
    if (!_running || !_scroll || _model.portion <= 0 || _opacity == 0) return;
    final (event,mark) = data;
    final message = event.text.replaceAll(RegExp(r'[\r\n]+'),' ');
    if (message.isEmpty) return;
    final tone = mark == null ? Color(0xff000000 | (event.color & 0xffffff))
        : Color.lerp(mark,Colors.white,.35)!;
    final painter = TextPainter(
      text:TextSpan(
        text:mark == null ? message : '★ ' + message,
        style:TextStyle(
          color:tone.withValues(alpha:_opacity),
          backgroundColor:mark == null ? null : Colors.black.withValues(alpha:_opacity*.55),
          fontWeight:_weight,fontSize:widget.size,
          shadows:_outline ? [
            Shadow(blurRadius:2,color:Colors.black.withValues(alpha:_opacity)),
            Shadow(offset:const Offset(1,1),color:Colors.black.withValues(alpha:_opacity*.85)),
          ] : null,
        ),
      ),textDirection:TextDirection.ltr,maxLines:1,
    )..layout();
    _model.enqueue((painter:painter,event:event),widget.speed,widget.size);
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
    if (!_model.lanes.busy) _sync();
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
  double height = 0, portion = 1;
  int maximum = 48;
  bool reverse = false;
  Size size = Size.zero;
  double get top => size.height < 160 ? 8 : 32;
  double get margin => size.height < 160 ? 16 : 84;

  void enqueue(_PaintedMessage entry,double speed,double font) {
    final requiredHeight = math.max(font * 1.45,entry.painter.height + 6);
    if (lanes.busy && requiredHeight > height) clear();
    if (!lanes.busy) height = requiredHeight;
    lanes.add(entry,entry.painter.width.ceilToDouble() + 6,speed,
        priority:entry.event.kind == ChatKind.local || entry.event.kind == ChatKind.highlight);
  }

  void step(Duration delta) {
    final rows = height > 0 ? ((size.height - margin) * portion / height).floor().clamp(0,28) : 0;
    lanes.advance(lanes.now + delta,size.width,rows,maximum:maximum);
    if (rows == 0 && size != Size.zero) clear();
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

  void clear() {
    lanes.clear();
    height = 0;
    notifyListeners();
  }
  @override
  void dispose() {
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
      item.value.painter.paint(canvas,model.origin(item));
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(_PaintFlights old) => old.model != model;
}
