part of '../astra_presentation.dart';

/// A short-lived view of the existing, filtered playback feed. A transcript
/// refresh, a late history fetch or an audience update must not revive a row.
class _PortraitFlights extends StatefulWidget {
  const _PortraitFlights({
    super.key,
    required this.input,
    required this.running,
    required this.limit,
    required this.textOnly,
    required this.clearance,
    required this.spacing,
    required this.label,
    this.sheetOpen = false,
    this.areaLimit = 1,
  });
  final Stream<_ChatPaint> input;
  final bool running, textOnly, sheetOpen;
  final int limit;
  final EdgeInsets clearance;
  final double spacing, areaLimit;
  final Widget Function(BuildContext, ChatEvent, Color?) label;

  @override
  State<_PortraitFlights> createState() => _PortraitFlightsState();
}

class _PortraitEntry {
  _PortraitEntry(this.event, this.tint, this.until);
  final ChatEvent event;
  final Color? tint;
  final Duration until;
  late final key = GlobalKey();
  bool get local => event.kind == ChatKind.local;
}

class _PortraitFlightsState extends State<_PortraitFlights>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _lifetime = Duration(seconds: 8);
  final _rows = <_PortraitEntry>[];
  // A burst may arrive between the last painted frame and a stall. Do not
  // evict visible rows until that frame can actually be presented.
  final _pending = PortraitFlightBatch<_ChatPaint>();
  final _live = Stopwatch();
  final _local = Stopwatch();
  late final _rise = AnimationController(
    vsync: this, duration: const Duration(milliseconds: 180), value: 1,
  );
  late StreamSubscription<_ChatPaint> _events;
  Timer? _expiry;
  _PortraitEntry? _held;
  bool _sheet = false, _front = true, _ticking = true, _reduce = false;
  bool _hasSpace = true;
  int? _frame;
  int _rising = 0;
  int get _limit => widget.areaLimit > 0 ? widget.limit.clamp(0, PortraitFlightBatch.maxRows).toInt() : 0;
  bool get _visible => _front && _ticking && _hasSpace;
  bool get _frozen => _held != null || _sheet;
  Duration _now(bool local) => (local ? _local : _live).elapsed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _front = _canDisplay(WidgetsBinding.instance.lifecycleState);
    _sheet = widget.sheetOpen;
    _events = widget.input.listen(_receive);
  }

  bool _canDisplay(AppLifecycleState? state) => state == null ||
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ticking = TickerMode.valuesOf(context).enabled;
    _reduce = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front = _canDisplay(state);
    _sync();
  }

  @override
  void didUpdateWidget(_PortraitFlights old) {
    super.didUpdateWidget(old);
    if (widget.sheetOpen != old.sheetOpen || widget.input != old.input) {
      _sheet = widget.sheetOpen;
    }
    if (widget.input != old.input) {
      unawaited(_events.cancel());
      _discardPending();
      _rows.clear();
      _held = null;
      _settle();
      _events = widget.input.listen(_receive);
    }
    if (widget.textOnly != old.textOnly) {
      _pending.removeWhere((row) => !_readable(row.event));
      _rows.removeWhere((row) => !_readable(row.event));
      _settle();
    }
    _trim();
    _sync();
  }

  bool _readable(ChatEvent event) =>
      (widget.textOnly ? event.withoutPictures : event.text).trim().isNotEmpty;

  void _trim() {
    if (_rows.length > _limit) _rows.removeRange(0, _rows.length - _limit);
    if (_held != null && !_rows.contains(_held)) _held = null;
  }

  void _cancelFrame() {
    if (_frame case final id?) WidgetsBinding.instance.cancelFrameCallbackWithId(id);
    _frame = null;
  }

  void _discardPending() {
    _cancelFrame();
    _pending.clear();
  }

  void _settle() {
    _rising = 0;
    if (_rise.value != 1 || _rise.isAnimating) _rise.value = 1;
  }

  void _receive(_ChatPaint data) {
    if (!mounted) return;
    final event=data.event;
    if (event.kind == ChatKind.deletion) {
      removeWhere(event.withdraws);
      return;
    }
    final local = event.kind == ChatKind.local;
    if (!_visible || _frozen || _limit == 0 || (!local && !widget.running) || !_readable(event)) return;
    final deadline = data.arrival + data.lifetime;
    if (_ChatPaint.clock.elapsed > deadline) return;
    _pending.add(data, deadline: deadline, priority: data.priority);
    if (local) {
      _cancelFrame();
      _flush();
    } else {
      _frame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
        _frame = null;
        if (mounted) _flush();
      });
    }
  }

  void _flush() {
    // Admission includes upstream queuing AND the wait for a display frame.
    // A row already on screen keeps its own pause-aware eight-second clock.
    final now = _ChatPaint.clock.elapsed;
    final frame = _pending.takeFrame(now, _limit);
    if (frame.isEmpty || !_visible || _frozen) return;
    final added = frame.length;
    final local = frame.last.event.kind == ChatKind.local;
    // Under load a frame can run before the previous expiry timer.
    _rows.removeWhere(_expired);
    for (final data in frame) {
      final event = data.event;
      final isLocal = event.kind == ChatKind.local;
      if (isLocal && event.id.isNotEmpty) {
        _rows.removeWhere((row) => row.local && row.event.id == event.id);
      }
      final age = now - data.arrival;
      _rows.add(_PortraitEntry(event, data.tint, _now(isLocal) + _lifetime - age));
    }
    _trim();
    // An empty stack has nothing to move. A second burst during a rise
    // must not keep restarting the motion and hiding the newest line.
    if (!local && added < _rows.length && widget.running && !_reduce && !_rise.isAnimating) {
      _rising = added;
      _rise.forward(from: 0);
    } else {
      _settle();
    }
    _sync();
    setState(() {});
  }

  void removeWhere(bool Function(ChatEvent) remove) {
    _pending.removeWhere((row) => remove(row.event));
    final before = _rows.length;
    _rows.removeWhere((row) => remove(row.event));
    if (_rows.length == before) return;
    _trim();
    _settle();
    _sync();
    setState(() {});
  }

  void clear() {
    _held = null;
    _discardPending();
    _settle();
    _rows.clear();
    _sync();
    if (mounted) setState(() {});
  }

  // The two stopwatches exclude hidden time and time spent inspecting a
  // message. A local post can still appear and expire while video is paused.
  void _sync() {
    _expiry?.cancel();
    _expiry = null;
    if (!_visible) _held = null;
    final active = _visible && !_frozen;
    if (active) {
      _local.start();
    } else {
      _local.stop();
    }
    if (active && widget.running) {
      _live.start();
    } else {
      _live.stop();
      _discardPending();
    }
    if (_reduce || _rows.isEmpty) {
      _settle();
    } else if (!active || !widget.running) {
      if (_rise.isAnimating) _rise.stop();
    } else if (!_rise.isAnimating && _rise.value != 1) {
      _rise.forward();
    }
    if (!active) return;
    Duration? nearest;
    for (final row in _rows) {
      if (!row.local && !widget.running) continue;
      final remaining = row.until - _now(row.local);
      if (nearest == null || remaining < nearest) nearest = remaining;
    }
    if (nearest != null) _expiry = Timer(nearest, _expire);
  }

  bool _expired(_PortraitEntry row) =>
      (row.local || widget.running) && row.until <= _now(row.local);

  void _expire() {
    if (!mounted || !_visible || _frozen) return;
    final before = _rows.length;
    _rows.removeWhere(_expired);
    if (before != _rows.length) _settle();
    _sync();
    if (before != _rows.length) setState(() {});
  }

  ChatEvent? touch(Offset point, bool hold) {
    final root = context.findRenderObject();
    if (!_visible || _sheet || root is! RenderBox || !root.attached || !root.hasSize) return null;
    final viewport = widget.clearance.deflateRect(Offset.zero & root.size);
    if (!viewport.contains(point)) return null;
    for (final row in _rows.reversed) {
      final box = row.key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) continue;
      final rect = (box.localToGlobal(Offset.zero, ancestor: root) & box.size).intersect(viewport);
      if (rect.isEmpty || !rect.inflate(2).contains(point)) continue;
      if (hold) {
        _held = row;
        _sync();
      }
      return row.event;
    }
    return null;
  }

  void release() {
    if (_held == null) return;
    _held = null;
    _sync();
  }

  void sheet(bool value) {
    if (!mounted || _sheet == value) return;
    _sheet = value;
    _sync();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(child: RepaintBoundary(
    child: Padding(padding: widget.clearance, child: ClipRect(
      child: LayoutBuilder(builder: (ctx, bounds) {
        // Rotation can report a temporary zero-sized viewport while the
        // app stays resumed. Preserve displayed rows and their remaining time.
        final hasSpace = bounds.maxWidth > 0 && bounds.maxHeight > 0;
        if (_hasSpace != hasSpace) {
          _hasSpace = hasSpace;
          _sync();
        }
        if (!hasSpace || _limit == 0) return const SizedBox.shrink();
        final width = math.min(360.0, bounds.maxWidth * .83);
        final height = bounds.maxHeight + widget.clearance.vertical;
        final area = math.min(320.0, height * math.min(.36, widget.areaLimit));
        return CustomMultiChildLayout(
          delegate: _PortraitPlacement(_rows.length, widget.spacing, _rise, _rising, area),
          children: [
            for (final (i, row) in _rows.indexed)
              LayoutId(key: ObjectKey(row), id: i, child: FittedBox(
                // Wrap the real two-line label first. Scale only if even
                // the newest line cannot fit between the player controls.
                key: row.key, fit: BoxFit.scaleDown, alignment: Alignment.bottomLeft,
                child: ConstrainedBox(constraints: BoxConstraints(maxWidth: width),
                  child: widget.label(ctx, row.event, row.tint)),
              )),
          ],
        );
      }),
    )),
  ));

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _discardPending();
    _expiry?.cancel();
    unawaited(_events.cancel());
    _rise.dispose();
    super.dispose();
  }
}

/// Lay out the real labels (including inline pictures and scaled text) once.
/// Keep only whole rows. Do not estimate height from a representative glyph.
class _PortraitPlacement extends MultiChildLayoutDelegate {
  _PortraitPlacement(this.count, this.spacing, this.rise, this.rising, this.area) : super(relayout: rise);
  final int count, rising;
  final double spacing, area;
  final Animation<double> rise;

  @override
  void performLayout(Size size) {
    final constraint = BoxConstraints.loose(size);
    final heights = List<double>.filled(count, 0);
    final budget = math.min(area, size.height);
    double used = 0, incoming = 0;
    int first = count;
    for (var i = count - 1; i >= 0; i--) {
      final h = heights[i] = layoutChild(i, constraint).height;
      // A positive but very small area still admits the newest complete
      // label. Older lines need to fit in full, including their gaps.
      if (i != count - 1 && (first != i + 1 || used + h > budget)) continue;
      first = i;
      used += h + spacing;
      if (i >= count - rising) incoming = used;
    }
    // Use the total height of this frame's arrivals. If they replace the
    // previous stack entirely, show them immediately without a blank frame.
    final shift = first < count - rising
        ? incoming * (1 - Curves.easeOutCubic.transform(rise.value)) : 0.0;
    double y = size.height + shift;
    for (var i = count - 1; i >= 0; i--) {
      y -= heights[i];
      positionChild(i, Offset(0, i < first ? -heights[i] - 4 : y));
      y -= spacing;
    }
  }

  @override
  bool shouldRelayout(_PortraitPlacement old) =>
      count != old.count || spacing != old.spacing || rise != old.rise ||
      rising != old.rising || area != old.area;
}
