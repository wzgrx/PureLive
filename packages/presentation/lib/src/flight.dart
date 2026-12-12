part of '../astra_presentation.dart';

/// A single animated layer. Ticks repaint only this boundary, never the video,
/// wallpaper, navigation shell or chat list.
final class _FlightCanvas extends StatefulWidget {
  const _FlightCanvas({
    required this.input,
    required this.size,
    required this.speed,
  });
  final Stream<(ChatEvent,Color?)> input;
  final double size, speed;
  @override
  State<_FlightCanvas> createState() => _FlightCanvasState();
}

class _FlightCanvasState extends State<_FlightCanvas>
    with SingleTickerProviderStateMixin {
  final _model = _FlightModel();
  late final ticker = createTicker(_tick);
  late final StreamSubscription<(ChatEvent,Color?)> _sub;
  Duration _base = Duration.zero;
  @override
  void initState() {
    super.initState();
    _sub = widget.input.listen((value) {
      final (event,mark) = value;
      final prefix = mark == null ? '' : '★ ';
      final text = prefix + event.text.replaceAll(RegExp(r'[\r\n]+'), ' ');
      final metric = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: mark == null ? Color(0xff000000 | (event.color & 0xffffff)) :
                Color.lerp(mark,Colors.white,.35),
            backgroundColor: mark == null ? null : Colors.black54,
            fontWeight: FontWeight.w600,
            fontSize: widget.size,
            shadows: const [
              Shadow(blurRadius: 3, color: Colors.black),
              Shadow(offset: Offset(1, 1), color: Colors.black87),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      _model.enqueue(metric, widget.speed, widget.size);
      if (!ticker.isActive) {
        _base = _model.lanes.now;
        ticker.start();
      }
    });
  }

  void _tick(Duration elapsed) {
    _model.step(_base + elapsed);
    if (!_model.lanes.busy) ticker.stop();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(child: CustomPaint(painter: _PaintFlights(_model))),
  );
  @override
  void dispose() {
    _sub.cancel();
    ticker.dispose();
    _model.dispose();
    super.dispose();
  }
}

class _FlightModel extends ChangeNotifier {
  final lanes = Lanes<TextPainter>(limit: 64);
  final pool = <TextPainter>{};
  double height = 0;
  Size size = Size.zero;
  void enqueue(TextPainter metric, double speed, double font) {
    final needed = math.max(font * 1.45, metric.height + 5);
    if (height < needed && lanes.busy) clear();
    if (!lanes.busy) height = needed;
    pool.add(metric);
    lanes.add(metric, metric.width.ceilToDouble() + 4, speed);
    cleanup();
  }

  void cleanup() {
    final retained = lanes.retained.toSet();
    pool.removeWhere((p) {
      if (retained.contains(p)) return false;
      p.dispose();
      return true;
    });
  }

  void step(Duration now) {
    final count = height > 0
        ? ((size.height - 84) / height).floor().clamp(0, 28)
        : 0;
    lanes.advance(now, size.width, count);
    if (pool.length != lanes.length) cleanup();
    if (count == 0 && size != Size.zero) clear();
    notifyListeners();
  }

  void clear() {
    lanes.clear();
    for (final p in pool) {
      p.dispose();
    }
    pool.clear();
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }
}

class _PaintFlights extends CustomPainter {
  _PaintFlights(this.model) : super(repaint: model);
  final _FlightModel model;
  @override
  void paint(Canvas canvas, Size size) {
    model.size = size;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final p in model.lanes.visible) {
      p.value.paint(
        canvas,
        Offset(p.x(size.width, model.lanes.now), 32 + p.lane * model.height),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PaintFlights old) => old.model != model;
}
