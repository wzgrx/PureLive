import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:media_kit_video/src/video/android_surface_view_overlay.dart';
import 'package:media_kit_video/src/video_controller/platform_video_controller.dart';

/// One Flutter presentation lease over an Android native video underlay.
/// The token prevents an unmounting old slot from hiding a replacement slot.
class AndroidSurfaceViewSlot extends StatefulWidget {
  const AndroidSurfaceViewSlot({
    required this.controller,
    required this.fit,
    required this.alignment,
    required this.aspectRatio,
    required this.videoRect,
    super.key,
  });

  final PlatformVideoController controller;
  final BoxFit fit;
  final Alignment alignment;
  final double? aspectRatio;
  final Rect? videoRect;

  @override
  State<AndroidSurfaceViewSlot> createState() => _AndroidSurfaceViewSlotState();
}

class _AndroidSurfaceViewSlotState extends State<AndroidSurfaceViewSlot> {
  late Object _owner;
  double _dpr = 1.0;
  bool _visible = false;
  bool _overlayAcquired = false;
  bool _syncScheduled = false;
  (int, int, int, int, bool, bool)? _lastViewport;

  @override
  void initState() {
    super.initState();
    _owner = Object();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dpr =
        MediaQuery.maybeDevicePixelRatioOf(context) ??
        View.maybeOf(context)?.devicePixelRatio ??
        1.0;
    final wasVisible = _visible;
    _visible = TickerMode.valuesOf(context).enabled;
    // A hidden keep-alive must not steal an active route's lease; when it
    // returns it must reclaim the controller from its retired replacement.
    if (_visible && !wasVisible) {
      _owner = widget.controller.acquireSurfaceViewport();
      _lastViewport = null;
    }
    _reconcileOverlay();
    if (!_visible) {
      _publish(0, 0, 1, 1, false, false);
      return;
    }
    _scheduleSync();
  }

  void _reconcileOverlay() {
    final acquired = _visible && widget.controller.ownsSurfaceViewport(_owner);
    if (acquired == _overlayAcquired) return;
    _overlayAcquired = acquired;
    acquired
        ? AndroidSurfaceViewOverlay.acquire()
        : AndroidSurfaceViewOverlay.release();
  }

  static Future<void> _hideAndRelease(
    PlatformVideoController controller,
    Object owner,
  ) async {
    try {
      await controller.setSurfaceViewport(
        left: 0,
        top: 0,
        width: 1,
        height: 1,
        visible: false,
        owner: owner,
      );
    } finally {
      controller.releaseSurfaceViewport(owner);
    }
  }

  @override
  void didUpdateWidget(AndroidSurfaceViewSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      unawaited(_hideAndRelease(oldWidget.controller, _owner));
      _owner = _visible ? widget.controller.acquireSurfaceViewport() : Object();
      _lastViewport = null;
      _reconcileOverlay();
    }
    _scheduleSync();
  }

  @override
  void dispose() {
    unawaited(_hideAndRelease(widget.controller, _owner));
    if (_overlayAcquired) AndroidSurfaceViewOverlay.release();
    _overlayAcquired = false;
    super.dispose();
  }

  void _scheduleSync() {
    if (_syncScheduled ||
        !mounted ||
        !_visible ||
        !widget.controller.ownsSurfaceViewport(_owner)) {
      return;
    }
    _syncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncScheduled = false;
      if (!mounted) return;
      if (!_visible) {
        _publish(0, 0, 1, 1, false, false);
        return;
      }
      if (!widget.controller.ownsSurfaceViewport(_owner)) {
        _reconcileOverlay();
        return;
      }
      _syncViewport();
      // Observe transforms on frames Flutter already renders, without forcing
      // a continuous ticker or requesting idle frames just to sample geometry.
      if (_visible && widget.controller.ownsSurfaceViewport(_owner)) {
        _scheduleSync();
      }
    });
  }

  void _publish(
    int left,
    int top,
    int width,
    int height,
    bool visible,
    bool mirrored,
  ) {
    if (!widget.controller.ownsSurfaceViewport(_owner)) {
      _reconcileOverlay();
      return;
    }
    final value = (left, top, width, height, visible, mirrored);
    if (value == _lastViewport) return;
    _lastViewport = value;
    unawaited(
      widget.controller.setSurfaceViewport(
        left: left,
        top: top,
        width: width,
        height: height,
        visible: visible,
        mirrored: mirrored,
        owner: _owner,
      ),
    );
  }

  void _syncViewport() {
    if (!mounted || !_visible) {
      _publish(0, 0, 1, 1, false, false);
      return;
    }
    if (!widget.controller.ownsSurfaceViewport(_owner)) {
      _reconcileOverlay();
      return;
    }
    final render = context.findRenderObject();
    if (render is! RenderBox ||
        !render.attached ||
        !render.hasSize ||
        render.size.isEmpty) {
      _publish(0, 0, 1, 1, false, false);
      return;
    }
    final Rect destination;
    final rect = widget.videoRect;
    if (rect != null && rect.width > 1 && rect.height > 1) {
      final input = Size(
        widget.aspectRatio == null
            ? rect.width
            : rect.height * widget.aspectRatio!,
        rect.height,
      );
      final fitted = applyBoxFit(widget.fit, input, render.size);
      destination = widget.alignment.inscribe(
        fitted.destination,
        Offset.zero & render.size,
      );
    } else {
      destination = Offset.zero & render.size;
    }
    final transform = render.getTransformTo(null);
    final determinant = transform.determinant();
    final bounds = MatrixUtils.transformRect(transform, destination);
    final dpr = _dpr;
    if (!determinant.isFinite ||
        determinant == 0 ||
        !bounds.isFinite ||
        bounds.isEmpty ||
        !dpr.isFinite ||
        dpr <= 0) {
      _publish(0, 0, 1, 1, false, false);
      return;
    }
    final left = (bounds.left * dpr).round();
    final top = (bounds.top * dpr).round();
    final right = (bounds.right * dpr).round();
    final bottom = (bounds.bottom * dpr).round();
    _publish(
      left,
      top,
      (right - left).clamp(1, 16384),
      (bottom - top).clamp(1, 16384),
      true,
      determinant < 0,
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, _) {
      _scheduleSync();
      return const SizedBox.expand();
    },
  );
}
