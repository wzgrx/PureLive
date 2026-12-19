import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart' show BuildContext, Offset, View;

/// Compare movement from pointer down, never from just the latest frame.
enum VideoSwipeAxis {
  pending, horizontal, vertical, ignore;

  static VideoSwipeAxis decide(Offset shift) {
    if (shift.distanceSquared < 36) return pending;
    final x = shift.dx.abs(), y = shift.dy.abs();
    if (x > y * 1.35) return horizontal;
    if (y > x * 1.35) return vertical;
    return shift.distanceSquared >= 900 ? ignore : pending;
  }
}

/// Check the Flutter view, not the video bounds. A player may be letterboxed
/// inside a SafeArea or occupy a single cell in the multiview grid.
enum VideoSystemEdge {
  none, top, bottom;

  static VideoSystemEdge at(BuildContext context, double globalY, ui.PointerDeviceKind? kind) {
    if (kind != ui.PointerDeviceKind.touch) return none;
    final platform = defaultTargetPlatform;
    if (platform != TargetPlatform.android && platform != TargetPlatform.iOS) return none;
    final view = View.of(context);
    final ratio = view.devicePixelRatio;
    if (ratio <= 0 || !globalY.isFinite || view.physicalSize.isEmpty) return none;
    final insets = view.systemGestureInsets;
    final topInset = insets.top > 0 ? insets.top : view.viewPadding.top;
    if (topInset > 0 && globalY * ratio < topInset) return top;
    // Some Android phones return zero even when a bottom swipe goes home.
    final bottomInset = insets.bottom > 0 ? insets.bottom :
        platform == TargetPlatform.android ? 32.0 * ratio : view.viewPadding.bottom;
    return bottomInset > 0 && globalY * ratio >= view.physicalSize.height - bottomInset
        ? bottom : none;
  }
}
