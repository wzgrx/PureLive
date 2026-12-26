import 'dart:async';

import 'package:flutter/services.dart';
import 'package:live_ui/src/pillars/live_spring_physics.dart';
import 'package:live_ui/src/theme/live_colors.dart';
import 'package:material_ui/material_ui.dart';

/// Four-tier semantic haptic grammar synchronized with PureLive UI keyframes.
abstract final class LiveHaptics {
  static bool _enabled(BuildContext context) => LivePillarConfig.hapticsOf(context);

  /// Lightest tick when crossing a sheet detent or sliding segment boundary.
  static void tick(BuildContext context) {
    if (_enabled(context)) unawaited(HapticFeedback.selectionClick());
  }

  /// Crisp confirm snap when toggling a setting, dropping a slot, or confirming.
  static void snap(BuildContext context) {
    if (_enabled(context)) unawaited(HapticFeedback.lightImpact());
  }

  /// Distinct unlock pulse for long-press quick-slot reorder activation.
  static void unlock(BuildContext context) {
    if (_enabled(context)) unawaited(HapticFeedback.mediumImpact());
  }

  /// Distinct boundary warning pulse for guarded or destructive actions.
  static void boundary(BuildContext context) {
    if (_enabled(context)) unawaited(HapticFeedback.heavyImpact());
  }
}

/// Visual tone for a dynamic notification capsule.
enum LiveIslandTone {
  /// Default brand-accent neutral capsule.
  neutral,

  /// Positive confirmation capsule.
  success,

  /// Advisory warning capsule.
  warning,

  /// Error or destructive-action capsule.
  danger,
}

/// Floating pill surface rendered by `LiveIslandHost` and standalone overlays.
class LiveIslandCapsuleCard extends StatelessWidget {
  /// Creates a pill capsule displaying [message] and optional [actionLabel].
  const new({
    required this.message,
    required this.tone,
    required this.icon,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  /// Primary capsule copy.
  final String message;

  /// Semantic accent tone.
  final LiveIslandTone tone;

  /// Leading status icon.
  final IconData icon;

  /// Optional inline action button label (e.g. `撤销`).
  final String? actionLabel;

  /// Callback executed when [actionLabel] is tapped.
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = switch (tone) {
      LiveIslandTone.success => tokens.success,
      LiveIslandTone.warning => tokens.warning,
      LiveIslandTone.danger => tokens.error,
      LiveIslandTone.neutral => tokens.brand,
    };
    return Material(
      color: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.elevated,
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: accent.withValues(alpha: isDark ? 0.55 : 0.42)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.46 : 0.14),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12, 7.5, actionLabel != null ? 8 : 14, 7.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 13.5, color: accent),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: tokens.ink, height: 1.3),
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    key: const ValueKey('live_island_undo_action'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onAction,
                    child: Container(
                      key: const ValueKey('app-toast-action'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                      decoration: BoxDecoration(color: tokens.brand, borderRadius: BorderRadius.circular(99)),
                      child: Text(
                        actionLabel!,
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
