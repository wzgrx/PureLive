import 'package:flutter/gestures.dart' show DragStartBehavior;

import 'package:material_ui/material_ui.dart';

/// An opt-in horizontal edge gesture over the picture only. It has no tap or
/// vertical recognizer, leaving controls, brightness and volume ownership alone.
class RoomSwitchEdgeGesture extends StatefulWidget {
  /// Keeps the child mounted while the preference or lock state changes.
  const new({required this.enabled, required this.onOpen, required this.child, super.key});

  /// False for locked, replay and floating playback.
  final bool enabled;

  /// Opens the existing room selection panel once, after a deliberate release.
  final VoidCallback onOpen;

  /// Existing video and chat layers, without another player.
  final Widget child;
  @override
  State<RoomSwitchEdgeGesture> createState() => _RoomSwitchEdgeGestureState();
}

class _RoomSwitchEdgeGestureState extends State<RoomSwitchEdgeGesture> {
  Offset? _origin;
  Offset _delta = Offset.zero;
  void _cancel() {
    _origin = null;
    _delta = Offset.zero;
  }

  @override
  void didUpdateWidget(RoomSwitchEdgeGesture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _cancel();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context);
      final inset = media.systemGestureInsets.right > media.padding.right
          ? media.systemGestureInsets.right
          : media.padding.right;
      final edge = constraints.maxWidth - inset;
      return Listener(
        onPointerCancel: (_) => _cancel(),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragDown: widget.enabled
              ? (details) {
                  _cancel();
                  if (details.localPosition.dx >= edge - 56 && details.localPosition.dx <= edge) {
                    _origin = details.globalPosition;
                  }
                }
              : null,
          onHorizontalDragUpdate: widget.enabled
              ? (details) {
                  if (_origin case final origin?) _delta = details.globalPosition - origin;
                }
              : null,
          onHorizontalDragEnd: widget.enabled
              ? (_) {
                  final open = _origin != null && _delta.dx <= -56 && _delta.dy.abs() <= -_delta.dx * 0.65;
                  _cancel();
                  if (open && widget.enabled) widget.onOpen();
                }
              : null,
          onHorizontalDragCancel: widget.enabled ? _cancel : null,
          child: widget.child,
        ),
      );
    },
  );
}
