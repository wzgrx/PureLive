import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_ui/src/icons/app_icons.dart';
import 'package:live_ui/src/pillars/live_island_capsule.dart';
import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/pillars/live_viewport_safe.dart';
import 'package:material_ui/material_ui.dart';

export 'package:live_ui/src/pillars/live_ink_skeleton.dart';
export 'package:live_ui/src/pillars/live_island_capsule.dart';

final class _LiveIslandEntry {
  new({
    required this.id,
    required this.message,
    required this.tone,
    required this.icon,
    required this.duration,
    this.actionLabel,
    this.onAction,
  });

  final int id;
  final String message;
  final LiveIslandTone tone;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  Timer? timer;
}

/// Inherited lookup scope exposing the nearest root [LiveIslandHostState].
class LiveIslandScope extends InheritedWidget {
  /// Exposes [state] to descendants.
  const new({required this.state, required super.child, super.key});

  /// Backing host state.
  final LiveIslandHostState state;

  /// Returns the nearest [LiveIslandHostState], if mounted.
  static LiveIslandHostState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LiveIslandScope>()?.state ??
      context.findAncestorStateOfType<LiveIslandHostState>();

  @override
  bool updateShouldNotify(LiveIslandScope oldWidget) => oldWidget.state != state;
}

/// Unified root-overlay dynamic island facade mounted above the app `Navigator`
/// and all sheets/drawers, strictly honoring [kLiveTopBarSafeClearance].
abstract final class LiveIsland {
  /// Default duration for 4-second optimistic undo capsules.
  static const Duration undoDuration = Duration(seconds: 4);

  /// Shows a floating capsule above pages and sheets without blocking the top bar.
  static void show(
    BuildContext context,
    String message, {
    LiveIslandTone tone = LiveIslandTone.neutral,
    IconData? icon,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(milliseconds: 2400),
  }) {
    final clean = message.trim();
    if (clean.isEmpty) return;
    final resolvedIcon = icon ?? _defaultIcon(tone);
    final host = LiveIslandScope.maybeOf(context);
    if (host != null && host.mounted) {
      host.enqueue(
        message: clean,
        tone: tone,
        icon: resolvedIcon,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
      );
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    _showStandaloneOverlay(
      overlay: overlay,
      message: clean,
      tone: tone,
      icon: resolvedIcon,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    );
  }

  /// Shows a 4-second optimistic undo capsule (unfollow, remove shield word, etc.).
  static void showUndo(
    BuildContext context, {
    required String message,
    required VoidCallback onUndo,
    String undoLabel = '撤销',
    Duration duration = undoDuration,
  }) {
    final hapticsEnabled = LivePillarConfig.hapticsOf(context);
    LiveHaptics.snap(context);
    show(
      context,
      message,
      icon: AppIcons.watchHistory,
      actionLabel: undoLabel,
      onAction: () {
        if (hapticsEnabled) unawaited(HapticFeedback.selectionClick());
        onUndo();
      },
      duration: duration,
    );
  }

  /// Dismisses all currently queued island capsules in [context].
  static void dismissAll(BuildContext context) => LiveIslandScope.maybeOf(context)?.clearAll();

  static IconData _defaultIcon(LiveIslandTone tone) => switch (tone) {
    LiveIslandTone.success => AppIcons.selected,
    LiveIslandTone.warning => AppIcons.warning,
    LiveIslandTone.danger => AppIcons.downloadFailed,
    LiveIslandTone.neutral => AppIcons.localInteraction,
  };

  static void _showStandaloneOverlay({
    required OverlayState overlay,
    required String message,
    required LiveIslandTone tone,
    required IconData icon,
    required Duration duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    late final OverlayEntry entry;
    Timer? timer;
    void removeSafe() {
      timer?.cancel();
      timer = null;
      if (entry.mounted) entry.remove();
    }

    entry = OverlayEntry(
      builder: (ctx) => Positioned(
        key: const ValueKey('live_island_host'),
        top: LiveViewportSafe.topOverlayOffset(ctx),
        left: 16,
        right: 16,
        child: Center(
          child: LiveIslandCapsuleCard(
            message: message,
            tone: tone,
            icon: icon,
            actionLabel: actionLabel,
            onAction: onAction == null
                ? null
                : () {
                    removeSafe();
                    onAction();
                  },
          ),
        ),
      ),
    );
    overlay.insert(entry);
    timer = Timer(duration, removeSafe);
  }
}

/// Root overlay host wrapping the app navigator so dynamic island capsules float
/// cleanly above sheets/dialogs while obeying [kLiveTopBarSafeClearance].
class LiveIslandHost extends StatefulWidget {
  /// Mounts the dynamic island layer above [child].
  const new({required this.child, super.key});

  /// Navigator or root application tree.
  final Widget child;

  @override
  State<LiveIslandHost> createState() => LiveIslandHostState();
}

/// Public state for [LiveIslandHost] enabling imperative queueing and cleanup.
class LiveIslandHostState extends State<LiveIslandHost> {
  final List<_LiveIslandEntry> _queue = [];
  int _seq = 0;

  /// Number of active capsules currently queued.
  int get activeCount => _queue.length;

  /// Enqueues a dynamic island capsule, deduplicating identical top messages.
  void enqueue({
    required String message,
    required LiveIslandTone tone,
    required IconData icon,
    required Duration duration,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) return;
    if (_queue.isNotEmpty && _queue.first.message == message && _queue.first.actionLabel == actionLabel) {
      // A matching label may be a new action for a different room with the same name.
      _queue.removeAt(0).timer?.cancel();
    }
    final id = ++_seq;
    final entry = _LiveIslandEntry(
      id: id,
      message: message,
      tone: tone,
      icon: icon,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
    )..timer = Timer(duration, () => dismiss(id));
    setState(() {
      _queue.insert(0, entry);
      while (_queue.length > 3) {
        _queue.removeLast().timer?.cancel();
      }
    });
  }

  /// Dismisses the capsule identified by [id].
  void dismiss(int id) {
    if (!mounted) return;
    final idx = _queue.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _queue.removeAt(idx).timer?.cancel();
    setState(() {});
  }

  /// Dismisses every queued capsule and cancels all active timers.
  void clearAll() {
    for (final entry in _queue) {
      entry.timer?.cancel();
    }
    _queue.clear();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final entry in _queue) {
      entry.timer?.cancel();
    }
    _queue.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topOffset = MediaQuery.paddingOf(context).top + kLiveTopBarSafeClearance;
    return LiveIslandScope(
      state: this,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (_queue.isNotEmpty)
            Positioned(
              key: const ValueKey('live_island_host'),
              top: topOffset,
              left: 16,
              right: 16,
              child: SizedBox(
                height: 60 + (_queue.length - 1) * 10,
                child: Stack(
                  alignment: Alignment.topCenter,
                  clipBehavior: Clip.none,
                  children: [
                    for (var depth = _queue.length - 1; depth >= 0; depth--) _buildStackedCapsule(_queue[depth], depth),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStackedCapsule(_LiveIslandEntry item, int depth) {
    final alpha = (1 - depth * 0.24).clamp(0.35, 1.0);
    return LiveSpringValueBuilder(
      key: ValueKey<int>(item.id),
      target: depth.toDouble(),
      kind: LiveSpringKind.snappy,
      builder: (ctx, animDepth, _, child) {
        final scale = (1 - animDepth * 0.048).clamp(0.85, 1.02);
        final dy = math.max<double>(0, animDepth * 9);
        return Positioned(
          top: dy,
          left: 0,
          right: 0,
          child: Opacity(
            opacity: alpha,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topCenter,
              child: Center(child: child),
            ),
          ),
        );
      },
      child: GestureDetector(
        onVerticalDragEnd: (details) {
          if ((details.primaryVelocity ?? 0) < -90) dismiss(item.id);
        },
        child: LiveIslandCapsuleCard(
          key: ValueKey('live_island_capsule_${item.id}'),
          message: item.message,
          tone: item.tone,
          icon: item.icon,
          actionLabel: item.actionLabel,
          focusAction: item.id == _seq && MediaQuery.navigationModeOf(context) == NavigationMode.directional,
          onAction: item.onAction == null
              ? null
              : () {
                  if (!_queue.contains(item)) return;
                  final fn = item.onAction!;
                  dismiss(item.id);
                  fn();
                },
        ),
      ),
    );
  }
}
