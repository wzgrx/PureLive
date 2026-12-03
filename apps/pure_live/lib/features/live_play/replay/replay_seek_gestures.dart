import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/live_play/replay/replay_scrub.dart';
import 'package:pure_live/i18n/i18n.dart';

/// A picture-only horizontal replay gesture, inside existing taps and controls.
///
/// No recognizer is installed in the system/back edge strips. The underlying
/// vertical volume/brightness recognizer and ordinary picture taps still compete
/// normally; controls drawn over this layer retain their own hit testing.
class ReplaySeekGestureLayer extends StatefulWidget {
  /// Reuses the same preview owner as the replay slider.
  const new({required this.scrub, required this.enabled, required this.child, super.key});

  /// Current room's preview/commit boundary.
  final ReplayScrubController scrub;

  /// False while locked, in a mini player or covered by a panel.
  final bool enabled;

  /// Existing picture and its original tap/long-press handlers.
  final Widget child;

  @override
  State<ReplaySeekGestureLayer> createState() => _ReplaySeekGestureLayerState();
}

class _ReplaySeekGestureLayerState extends State<ReplaySeekGestureLayer> {
  final Set<int> _touches = {};
  bool _multipleTouches = false;
  double _start = 0;
  bool _dragging = false;

  void _cancel() {
    _dragging = false;
    if (widget.scrub.preview?.input == ReplayScrubInput.picture) widget.scrub.cancel();
  }

  @override
  void didUpdateWidget(ReplaySeekGestureLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.scrub, widget.scrub)) {
      _dragging = false;
      if (oldWidget.scrub.preview?.input == ReplayScrubInput.picture) oldWidget.scrub.cancel();
    }
    if (oldWidget.enabled && !widget.enabled) {
      _touches.clear();
      _multipleTouches = false;
      _cancel();
    }
  }

  @override
  void dispose() {
    final scrub = widget.scrub;
    if (_dragging) {
      scheduleMicrotask(() {
        if (scrub.preview?.input == ReplayScrubInput.picture) scrub.cancel();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.scrub,
    child: widget.child,
    builder: (context, child) {
      if (!widget.enabled || !widget.scrub.available) {
        _touches.clear();
        _multipleTouches = false;
        return child!;
      }
      final insets = MediaQuery.systemGestureInsetsOf(context);
      final padding = MediaQuery.paddingOf(context);
      final left = math.max(24, insets.left).toDouble();
      final right = math.max(24, insets.right).toDouble();
      final top = math.max(insets.top, padding.top);
      final bottom = math.max(insets.bottom, padding.bottom);
      return LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth <= left + right || box.maxHeight <= top + bottom) return child!;
          return Semantics(
            hint: i18n('archive_seek_gesture_hint'),
            child: Listener(
              onPointerDown: (event) {
                if (event.kind != PointerDeviceKind.touch) return;
                if (_touches.isEmpty) _multipleTouches = false;
                _touches.add(event.pointer);
                if (_touches.length > 1) {
                  _multipleTouches = true;
                  _cancel();
                }
              },
              onPointerUp: (event) => _touches.remove(event.pointer),
              onPointerCancel: (event) {
                _touches.remove(event.pointer);
                _cancel();
              },
              child: Stack(
                fit: StackFit.expand,
                children: [
                  child!,
                  Positioned(
                    left: left,
                    right: right,
                    top: top,
                    bottom: bottom,
                    child: GestureDetector(
                      key: const ValueKey('room-replay-picture-seek'),
                      behavior: HitTestBehavior.translucent,
                      excludeFromSemantics: true,
                      dragStartBehavior: DragStartBehavior.down,
                      onHorizontalDragStart: (details) {
                        if (_multipleTouches) return;
                        _start = details.globalPosition.dx;
                        _dragging = widget.scrub.begin(input: ReplayScrubInput.picture);
                      },
                      onHorizontalDragUpdate: (details) {
                        if (!_multipleTouches && _dragging) {
                          widget.scrub.updateDelta(details.globalPosition.dx - _start, box.maxWidth);
                        }
                      },
                      onHorizontalDragEnd: (_) {
                        if (_multipleTouches || !_dragging) return;
                        _dragging = false;
                        unawaited(widget.scrub.commit());
                      },
                      onHorizontalDragCancel: _cancel,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
