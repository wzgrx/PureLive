import 'package:flutter/services.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/rooms/archive/archive_time.dart';
import 'package:pure_live/tv/room/tv_archive_coordinator.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_focusable.dart';

Widget _track(BuildContext context, Duration position, Duration duration, {bool focused = false}) {
  final palette = TvTheme.of(context);
  final scale = TvScale.of(context);
  return LinearProgressIndicator(
    value: duration > Duration.zero ? (position.inMicroseconds / duration.inMicroseconds).clamp(0.0, 1.0) : 0.0,
    color: focused ? palette.focusRing : palette.accent,
    backgroundColor: OnVideoColors.scrimMid,
    minHeight: scale.px(focused ? 8 : 5),
    borderRadius: BorderRadius.circular(scale.px(4)),
  );
}

/// Translucent floating seek preview shown while holding `←/→` in TV archive mode.
///
/// The panel leaves the Android SurfaceView underlay visible.
class TvArchiveSeekOverlay extends StatelessWidget {
  /// Creates the floating seek preview for [coordinator].
  const new({required this.coordinator, super.key});

  /// Active archive coordinator owning the scrub preview state.
  final TvArchiveCoordinator coordinator;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: coordinator,
    builder: (context, _) {
      final preview = coordinator.preview;
      if (preview == null) return const SizedBox.shrink();
      final scale = TvScale.of(context);
      final delta = preview.target - preview.origin;
      final deltaLabel = delta == Duration.zero ? '' : '${delta.isNegative ? '−' : '+'}${vodTime(delta.abs())}';
      final clockStyle = scale.font(TvTextSize.small, color: OnVideoColors.foreground).tabular;
      return IgnorePointer(
        key: const ValueKey('room-replay-seek-preview'),
        child: Center(
          child: Container(
            key: const ValueKey('tv-replay-seek-overlay'),
            constraints: BoxConstraints(maxWidth: scale.px(560)),
            margin: EdgeInsets.symmetric(
              horizontal: scale.px(TvOverscan.horizontal),
              vertical: scale.px(TvOverscan.vertical),
            ),
            padding: EdgeInsets.symmetric(horizontal: scale.px(16), vertical: scale.px(10)),
            decoration: BoxDecoration(
              color: OnVideoColors.panel,
              borderRadius: BorderRadius.circular(scale.px(TvRadius.card)),
            ),
            child: Row(
              children: [
                Text(vodTime(preview.target), key: const ValueKey('archive-preview-clock'), style: clockStyle),
                if (deltaLabel.isNotEmpty) ...[SizedBox(width: scale.px(8)), Text(deltaLabel, style: clockStyle)],
                SizedBox(width: scale.px(12)),
                Expanded(child: _track(context, preview.target, preview.duration)),
                SizedBox(width: scale.px(12)),
                Text(vodTime(preview.duration), style: clockStyle),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// Focusable 10-foot archive progress bar supporting hold-to-scrub and confirm keys.
class TvArchiveProgressBar extends StatelessWidget {
  /// Creates the focusable archive timeline bar.
  const new({
    required this.focusNode,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeekStep,
    required this.onSeekCommit,
    required this.onConfirm,
    required this.onDown,
    super.key,
  });

  /// Focus node owned by the enclosing archive controls.
  final FocusNode focusNode;

  /// Current protected timeline position (or active scrub preview target).
  final Duration position;

  /// Active recording duration.
  final Duration duration;

  /// Whether scrubbing is permitted.
  final bool enabled;

  /// Steps the scrub preview in the given direction (`-1` or `1`).
  final void Function(int direction, {required bool repeat}) onSeekStep;

  /// Commits the pending scrub target on horizontal key release.
  final VoidCallback onSeekCommit;

  /// Toggles playback on confirm key press.
  final VoidCallback onConfirm;

  /// Moves focus down into the transport button row.
  final VoidCallback onDown;

  @override
  Widget build(BuildContext context) {
    final scale = TvScale.of(context);
    final time = scale.font(TvTextSize.small, color: OnVideoColors.foreground).tabular;
    return TvFocusable(
      key: const ValueKey('tv-replay-progress-bar'),
      focusNode: focusNode,
      enabled: enabled,
      ring: false,
      zoom: false,
      onKey: (_, event) {
        final key = event.logicalKey;
        final horizontal = key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight;
        if (horizontal && event is KeyUpEvent) {
          onSeekCommit();
          return KeyEventResult.handled;
        }
        if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
        if (horizontal) {
          onSeekStep(key == LogicalKeyboardKey.arrowRight ? 1 : -1, repeat: event is KeyRepeatEvent);
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowDown) {
          onDown();
          return KeyEventResult.handled;
        }
        if (event is KeyDownEvent && isTvConfirmKey(key)) {
          onConfirm();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      builder: (context, focused) => Row(
        children: [
          Text(vodTime(position), key: const ValueKey('tv-replay-clock'), style: time),
          SizedBox(width: scale.px(14)),
          Expanded(child: _track(context, position, duration, focused: focused)),
          SizedBox(width: scale.px(14)),
          Text(vodTime(duration), key: const ValueKey('tv-replay-duration'), style: time),
        ],
      ),
    );
  }
}
