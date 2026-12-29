import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'interaction_64.dart';
import 'motion_64.dart';
import 'tokens_64.dart';

enum FeedbackTone64 { info, success, warning, error }

@immutable
class FeedbackMessage64 {
  const FeedbackMessage64({
    required this.text,
    this.tone = FeedbackTone64.info,
    this.actionLabel,
    this.onAction,
    this.duration = const Duration(seconds: 4),
    this.topClearanceOverride,
  });

  final String text;
  final FeedbackTone64 tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;
  final double? topClearanceOverride;
}

/// Top cloud feedback island (NF-Feedback + NF-ViewportSafe).
/// Clears `padding.top + 58dp` so top bars, back buttons, and inputs are never occluded.
class FeedbackIslandHost64 extends StatefulWidget {
  const FeedbackIslandHost64({
    super.key,
    required this.child,
    this.topClearance = 58.0,
  });

  final Widget child;
  final double topClearance;

  static FeedbackIslandHost64State? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<FeedbackIslandHost64State>();

  static bool show(
    BuildContext context,
    String text, {
    FeedbackTone64 tone = FeedbackTone64.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 4),
    double? topClearanceOverride,
  }) {
    final host = maybeOf(context);
    if (host == null) return false;
    host.showMessage(
      FeedbackMessage64(
        text: text,
        tone: tone,
        actionLabel: actionLabel,
        onAction: onAction,
        duration: duration,
        topClearanceOverride: topClearanceOverride,
      ),
    );
    return true;
  }

  @override
  State<FeedbackIslandHost64> createState() => FeedbackIslandHost64State();
}

class FeedbackIslandHost64State extends State<FeedbackIslandHost64> {
  FeedbackMessage64? _current;
  Timer? _timer;
  bool _hovering = false;

  void showMessage(FeedbackMessage64 message) {
    _timer?.cancel();
    setState(() => _current = message);
    _scheduleHide(message.duration);
  }

  void dismiss() {
    _timer?.cancel();
    if (_current != null) setState(() => _current = null);
  }

  void _scheduleHide(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, () {
      if (!mounted) return;
      if (_hovering) {
        _scheduleHide(const Duration(seconds: 2));
        return;
      }
      setState(() => _current = null);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final cfg = InteractionConfig64.of(context);
    final topInset = MediaQuery.paddingOf(context).top;
    final msg = _current;

    Color accentFor(FeedbackTone64 tone) => switch (tone) {
      FeedbackTone64.info => tokens.accent,
      FeedbackTone64.success => tokens.success,
      FeedbackTone64.warning => tokens.warning,
      FeedbackTone64.error => tokens.danger,
    };

    IconData iconFor(FeedbackTone64 tone) => switch (tone) {
      FeedbackTone64.info => Icons.info_outline_rounded,
      FeedbackTone64.success => Icons.check_circle_outline_rounded,
      FeedbackTone64.warning => Icons.warning_amber_rounded,
      FeedbackTone64.error => Icons.error_outline_rounded,
    };

    final animDuration =
        MotionTokens64.menuDuration(cfg.motionProfile, cfg.reducedMotion);

    return Stack(
      children: [
        widget.child,
        Positioned(
          top: topInset + (msg?.topClearanceOverride ?? widget.topClearance),
          left: 16,
          right: 16,
          child: IgnorePointer(
            ignoring: msg == null || msg.onAction == null,
            child: AnimatedOpacity(
              opacity: msg == null ? 0 : 1,
              duration: animDuration,
              child: msg == null
                  ? const SizedBox.shrink()
                  : Center(
                      child: MouseRegion(
                        onEnter: (_) => _hovering = true,
                        onExit: (_) => _hovering = false,
                        child: Semantics(
                          liveRegion: true,
                          label: msg.text,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 460),
                            child: Material(
                              key: const ValueKey('feedback-island-64'),
                              color: tokens.glassFill,
                              elevation: tokens.materiality ==
                                      MaterialityTier64.solidContrast
                                  ? 0
                                  : 6,
                              shadowColor: const Color(0x33091224),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(24),
                                side: BorderSide(
                                  color: tokens.glassBorder,
                                  width: tokens.borderWidth,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 9,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      iconFor(msg.tone),
                                      size: 18,
                                      color: accentFor(msg.tone),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: Text(
                                        msg.text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall
                                            ?.copyWith(
                                              color: tokens.ink,
                                              fontWeight: FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                    if (msg.actionLabel != null &&
                                        msg.onAction != null) ...[
                                      const SizedBox(width: 10),
                                      TactilePressable64(
                                        key: const ValueKey(
                                            'feedback-island-action'),
                                        onTap: () {
                                          final cb = msg.onAction;
                                          dismiss();
                                          cb?.call();
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: tokens.accentSoft,
                                            borderRadius:
                                                BorderRadius.circular(14),
                                          ),
                                          child: Text(
                                            msg.actionLabel!,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w700,
                                              color: tokens.accent,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Isomorphic low-noise skeleton placeholder (NF-Feedback).
class InkSkeleton64 extends StatelessWidget {
  const InkSkeleton64({
    super.key,
    required this.width,
    required this.height,
    this.radius = 8,
  });

  final double width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: tokens.surfaceSecondary,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
