import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';

/// An ephemeral transform of one room's video plane, never its controls/chat.
final class VideoZoomController extends ChangeNotifier {
  double _scale = 1;
  Offset _offset = Offset.zero;
  double _startScale = 1;
  Offset _startOffset = Offset.zero;
  Offset _anchor = Offset.zero;
  bool _gesturing = false;
  bool _closed = false;
  Object? _viewportOwner;
  RenderBox? Function()? _readBox;

  /// The current magnification; a new owner always starts at 1x.
  double get scale => _scale;

  /// Whether two accepted touch pointers currently own the transform.
  bool get gesturing => _gesturing;

  /// Binds the actual video box, including balanced portrait layouts.
  void attach(Object owner, RenderBox? Function() readBox) {
    if (_closed) return;
    _viewportOwner = owner;
    _readBox = readBox;
  }

  /// An older presentation cannot detach a newly mounted video box.
  void detach(Object owner) {
    if (!identical(owner, _viewportOwner)) return;
    _viewportOwner = null;
    _readBox = null;
  }

  Offset _bounded(Offset value, Size size, double scale) {
    final x = math.max(0, size.width * (scale - 1) / 2).toDouble();
    final y = math.max(0, size.height * (scale - 1) / 2).toDouble();
    return Offset(value.dx.clamp(-x, x), value.dy.clamp(-y, y));
  }

  /// Starts from the already visible transform, preserving the focal pixel.
  bool begin(Offset globalFocalPoint) {
    if (_closed) return false;
    final box = _readBox?.call();
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty) return false;
    final point = box.globalToLocal(globalFocalPoint);
    if (!(Offset.zero & box.size).contains(point)) return false;
    _startScale = _scale;
    _startOffset = _bounded(_offset, box.size, _scale);
    _anchor = (point - box.size.center(Offset.zero) - _startOffset) / _scale;
    _gesturing = true;
    return true;
  }

  /// Applies only finite two-pointer scale/pan updates, bounded to 1–4x.
  void update(Offset globalFocalPoint, double relativeScale) {
    if (_closed || !_gesturing || !relativeScale.isFinite || relativeScale <= 0) return;
    final box = _readBox?.call();
    if (box == null || !box.attached || !box.hasSize || box.size.isEmpty) return;
    final scale = (_startScale * relativeScale).clamp(1.0, 4.0);
    final point = box.globalToLocal(globalFocalPoint);
    final offset = _bounded(point - box.size.center(Offset.zero) - _anchor * scale, box.size, scale);
    if (scale == _scale && offset == _offset) return;
    _scale = scale;
    _offset = offset;
    notifyListeners();
  }

  /// A canceled gesture restores its initial transform rather than committing it.
  void end({bool cancelled = false}) {
    if (_closed || !_gesturing) return;
    _gesturing = false;
    if (cancelled) {
      _scale = _startScale;
      _offset = _startOffset;
      notifyListeners();
    }
  }

  /// The visible reset action and every room/mini-player owner transition.
  void reset() {
    if (_closed) return;
    _gesturing = false;
    if (_scale == 1 && _offset == Offset.zero) return;
    _scale = 1;
    _offset = Offset.zero;
    notifyListeners();
  }

  /// Layout changes clamp panning without rebuilding/reopening the native view.
  Matrix4 matrix(Size size) {
    final offset = _bounded(_offset, size, _scale);
    return Matrix4.diagonal3Values(_scale, _scale, 1)
      ..setEntry(0, 3, offset.dx)
      ..setEntry(1, 3, offset.dy);
  }

  @override
  void dispose() {
    _closed = true;
    _gesturing = false;
    _readBox = null;
    _viewportOwner = null;
    super.dispose();
  }
}

/// A stable clipping/transform wrapper around only the native video widget.
class VideoZoomView extends StatefulWidget {
  /// Keeps [child] mounted while the transform changes.
  /// Keeps one existing native video element under a stable transform.
  const new({required this.controller, required this.child, super.key});

  /// Ephemeral transform owned by the current room.
  final VideoZoomController controller;

  /// The native video subtree, excluding the ambient background and overlays.
  final Widget child;
  @override
  State<VideoZoomView> createState() => _VideoZoomViewState();
}

class _VideoZoomViewState extends State<VideoZoomView> {
  RenderBox? _box() => switch (context.findRenderObject()) {
    final RenderBox box => box,
    _ => null,
  };
  @override
  void initState() {
    super.initState();
    widget.controller.attach(this, _box);
  }

  @override
  void didUpdateWidget(VideoZoomView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) oldWidget.controller.detach(this);
    widget.controller.attach(this, _box);
  }

  @override
  void dispose() {
    widget.controller.detach(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: LayoutBuilder(
      builder: (context, box) => ListenableBuilder(
        listenable: widget.controller,
        child: widget.child,
        builder: (context, child) => Transform(
          key: const ValueKey('video-zoom-transform'),
          alignment: Alignment.center,
          transform: widget.controller.matrix(box.biggest),
          child: child,
        ),
      ),
    ),
  );
}

/// Joins the arena only as a two-touch gesture. A one-finger winner stays owner.
class TwoFingerVideoRecognizer extends OneSequenceGestureRecognizer {
  /// Participates only for touch input; one-finger arena winners remain owners.
  new() : super(supportedDevices: {PointerDeviceKind.touch});

  /// Excludes system/back edges and visible controls before tracking a pointer.
  bool Function(Offset point)? positionAllowed;

  /// Checks the current playback owner when a second touch joins.
  bool Function()? mayStart;

  /// Called once after both touch arenas are accepted.
  VoidCallback? onStart;

  /// Global focal point and scale relative to this accepted two-touch start.
  void Function(Offset focalPoint, double scale)? onUpdate;

  /// Ends once; true restores the initial transform after cancellation.
  ValueChanged<bool>? onEnd;
  final Map<int, Offset> _points = {};
  final Set<int> _accepted = {};
  bool _candidate = false;
  bool _active = false;
  bool _blocked = false;
  double _span = 1;
  Offset get _focal => _points.values.fold(Offset.zero, (a, b) => a + b) / _points.length.toDouble();

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      super.isPointerAllowed(event) && (positionAllowed?.call(event.position) ?? true);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    _points[event.pointer] = event.position;
    if (_blocked || _points.length > 2) {
      _finish(cancelled: true);
      _blocked = true;
      resolve(GestureDisposition.rejected);
    } else if (_points.length == 2) {
      if (!(mayStart?.call() ?? true)) {
        _blocked = true;
        resolve(GestureDisposition.rejected);
        return;
      }
      _span = (_points.values.first - _points.values.last).distance;
      if (_span < 1) {
        _blocked = true;
        resolve(GestureDisposition.rejected);
        return;
      }
      _candidate = true;
      resolve(GestureDisposition.accepted);
    }
  }

  @override
  void acceptGesture(int pointer) {
    _accepted.add(pointer);
    if (!_candidate || _blocked || _active || _points.length != 2 || !_points.keys.every(_accepted.contains)) return;
    _active = true;
    onStart?.call();
    onUpdate?.call(_focal, 1);
  }

  @override
  void rejectGesture(int pointer) {
    _blocked = true;
    _finish(cancelled: true);
  }

  void _finish({required bool cancelled}) {
    _candidate = false;
    _accepted.clear();
    if (!_active) return;
    _active = false;
    onEnd?.call(cancelled);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_points.containsKey(event.pointer)) return;
    if (event is PointerMoveEvent) {
      _points[event.pointer] = event.position;
      if (_active && _points.length == 2) {
        onUpdate?.call(_focal, (_points.values.first - _points.values.last).distance / _span);
      }
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _finish(cancelled: event is PointerCancelEvent);
      _blocked = true;
      _points.remove(event.pointer);
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    resolve(GestureDisposition.rejected);
    _finish(cancelled: true);
    _points.clear();
    _blocked = false;
  }

  @override
  String get debugDescription => 'two-finger video zoom';
  @override
  void dispose() {
    _finish(cancelled: true);
    _points.clear();
    super.dispose();
  }
}

/// Picture-only arena participation, leaving buttons and system/back edges alone.
class VideoZoomGestureLayer extends StatefulWidget {
  /// Registers only two-touch picture gestures where existing controls permit.
  const new({
    required this.controller,
    required this.enabled,
    required this.canStart,
    required this.child,
    this.onHolding,
    this.protectedInsets = EdgeInsets.zero,
    super.key,
  });

  /// The current native video plane transform.
  final VideoZoomController controller;

  /// False in mini players, remote navigation, locked controls or open panels.
  final bool enabled;

  /// Reads current playback eligibility at the second pointer, without polling.
  final bool Function() canStart;

  /// Balances the existing controls hold for the accepted gesture.
  final ValueChanged<bool>? onHolding;

  /// Visible bars/transport keep their own input even between their buttons.
  final EdgeInsets protectedInsets;

  /// Existing picture gestures, overlays and native video.
  final Widget child;
  @override
  State<VideoZoomGestureLayer> createState() => _VideoZoomGestureLayerState();
}

class _VideoZoomGestureLayerState extends State<VideoZoomGestureLayer> {
  bool _holding = false;
  bool _closed = false;
  bool _begun = false;
  void _end(bool cancelled) {
    if (_closed) return;
    widget.controller.end(cancelled: cancelled);
    _begun = false;
    if (_holding) widget.onHolding?.call(false);
    _holding = false;
  }

  @override
  void didUpdateWidget(VideoZoomGestureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.end(cancelled: true);
      if (_holding) oldWidget.onHolding?.call(false);
      _holding = false;
      _begun = false;
    } else if (!widget.enabled) {
      _end(true);
    }
  }

  @override
  void dispose() {
    _end(true);
    _closed = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final insets = MediaQuery.systemGestureInsetsOf(context);
    final padding = MediaQuery.paddingOf(context);
    return RawGestureDetector(
      behavior: HitTestBehavior.translucent,
      gestures: {
        TwoFingerVideoRecognizer: GestureRecognizerFactoryWithHandlers<TwoFingerVideoRecognizer>(
          TwoFingerVideoRecognizer.new,
          (recognizer) => recognizer
            ..mayStart = widget.canStart
            ..positionAllowed = (point) {
              final box = context.findRenderObject();
              if (box is! RenderBox || !box.hasSize) return false;
              final local = box.globalToLocal(point);
              return local.dx >= math.max(24, insets.left) &&
                  local.dx < box.size.width - math.max(24, insets.right) &&
                  local.dy >= math.max(widget.protectedInsets.top, math.max(insets.top, padding.top)) &&
                  local.dy <
                      box.size.height -
                          math.max(widget.protectedInsets.bottom, math.max(insets.bottom, padding.bottom));
            }
            ..onStart = () {
              _begun = false;
            }
            ..onUpdate = (point, scale) {
              if (_closed) return;
              if (!_begun) {
                _begun = widget.controller.begin(point);
                if (!_begun) return;
                _holding = true;
                widget.onHolding?.call(true);
              }
              widget.controller.update(point, scale);
            }
            ..onEnd = _end,
        ),
      },
      child: widget.child,
    );
  }
}

/// The compact on-video multiplier/reset; shown with the existing controls only.
class VideoZoomResetButton extends StatelessWidget {
  /// A compact multiplier and reset action, without a separate dialog.
  const new({required this.controller, super.key});

  /// The original room-owned transform to restore to one-to-one scale.
  final VideoZoomController controller;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (controller.scale <= 1.001) return const SizedBox.shrink();
      final value = i18n('video_zoom_value', args: {'percent': '${(controller.scale * 100).round()}'});
      final reset = i18n('video_zoom_reset');
      return MergeSemantics(
        child: Semantics(
          button: true,
          label: value,
          onTapHint: reset,
          child: Tooltip(
            message: '$value · $reset',
            excludeFromSemantics: true,
            child: TextButton.icon(
              key: const ValueKey('video-zoom-reset'),
              onPressed: controller.reset,
              icon: const Icon(AppIcons.restoreDefault, size: 18),
              label: ExcludeSemantics(child: Text('${controller.scale.toStringAsFixed(1)}× · $reset')),
              style: TextButton.styleFrom(
                backgroundColor: OnVideoColors.scrim,
                foregroundColor: OnVideoColors.foreground,
                side: const BorderSide(color: OnVideoColors.borderSubtle),
                shape: const StadiumBorder(),
                minimumSize: const Size(40, 40),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
            ),
          ),
        ),
      );
    },
  );
}
