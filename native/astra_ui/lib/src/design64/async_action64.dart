import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/surface_scale.dart';
import 'feedback_island_64.dart';
import 'interaction_64.dart';
import 'motion_64.dart';
import 'motion_policy64.dart';
import 'tokens_64.dart';

/// Lifecycle states for [AsyncActionButton64].
enum AsyncActionState64 { idle, busy, done, error }

/// Re-entrancy guarded async action trigger with centered spring icon morph,
/// 48dp minimum hit target, TV D-pad focusability, and full ink/reducedMotion
/// instant-snap compliance.
class AsyncActionButton64 extends StatefulWidget {
  const AsyncActionButton64({
    super.key,
    required this.icon,
    required this.onAction,
    this.doneIcon = Icons.check_rounded,
    this.errorIcon = Icons.error_outline_rounded,
    this.label,
    this.busyLabel,
    this.doneLabel,
    this.errorLabel,
    this.tooltip,
    this.semanticLabel,
    this.doneFeedback,
    this.errorFeedback,
    this.onStateChanged,
    this.onError,
    this.enabled = true,
    this.iconSize = 20,
    this.color,
    this.doneColor,
    this.errorColor,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
    this.padding,
    this.focusNode,
    this.onFocusChange,
    this.doneResetDuration = const Duration(milliseconds: 1400),
    this.errorResetDuration = const Duration(milliseconds: 1800),
    this.busyIndicatorDelay = Duration.zero,
    this.reboundOnDone = false,
  });

  final IconData icon;
  final IconData doneIcon;
  final IconData errorIcon;

  /// Async callback returning `bool?` or `void`.
  /// Returning `false` or throwing enters [AsyncActionState64.error];
  /// returning `true` or `null`/`void` enters [AsyncActionState64.done].
  final FutureOr<Object?> Function()? onAction;

  final String? label;
  final String? busyLabel;
  final String? doneLabel;
  final String? errorLabel;
  final String? tooltip;
  final String? semanticLabel;
  final String? doneFeedback;
  final String? errorFeedback;
  final ValueChanged<AsyncActionState64>? onStateChanged;
  final void Function(Object error, StackTrace stackTrace)? onError;

  final bool enabled;
  final double iconSize;
  final Color? color;
  final Color? doneColor;
  final Color? errorColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final Duration doneResetDuration;
  final Duration errorResetDuration;
  final Duration busyIndicatorDelay;
  final bool reboundOnDone;

  @override
  State<AsyncActionButton64> createState() => AsyncActionButton64State();
}

class AsyncActionButton64State extends State<AsyncActionButton64>
    with SingleTickerProviderStateMixin {
  AsyncActionState64 _state = AsyncActionState64.idle;
  AsyncActionState64 _previousState = AsyncActionState64.idle;
  bool _inFlight = false;
  bool _showBusyGlyph = false;
  int _epoch = 0;

  Timer? _resetTimer;
  Timer? _busyDelayTimer;
  late final AnimationController _morphCtrl;

  AsyncActionState64 get state => _state;

  @override
  void initState() {
    super.initState();
    _morphCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _epoch++;
    _resetTimer?.cancel();
    _busyDelayTimer?.cancel();
    _morphCtrl.dispose();
    super.dispose();
  }

  MotionPolicy64 _resolvePolicy(BuildContext context) {
    final cfg = InteractionConfig64.of(context);
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final appActive =
        lifecycle == null || lifecycle == AppLifecycleState.resumed;
    return MotionPolicy64(
      profile: cfg.motionProfile,
      reducedMotion: cfg.reducedMotion,
      tickerEnabled: tickerEnabled,
      appActive: appActive,
    );
  }

  bool _canAnimate() => mounted && _resolvePolicy(context).animates;

  void _transitionTo(AsyncActionState64 next, {bool rebound = false}) {
    if (!mounted) return;
    final changed = _state != next;
    _previousState = _state;
    _state = next;

    if (changed) {
      widget.onStateChanged?.call(next);
    }

    final policy = _resolvePolicy(context);
    final spring = policy.resolveSpring(
      spatial: MotionTokens64.morph,
      snappy: MotionTokens64.snappy,
    );

    if (spring == null || !changed) {
      _morphCtrl.stop();
      _morphCtrl.value = 1.0;
      setState(() {});
      return;
    }

    _morphCtrl.stop();
    _morphCtrl.value = 0.0;
    final initialVelocity = rebound ? 3.2 : 0.8;
    _morphCtrl.animateWith(
      SpringSimulation(spring, 0.0, 1.0, initialVelocity),
    );
    setState(() {});
  }

  void _scheduleReset(Duration delay, int epoch) {
    _resetTimer?.cancel();
    if (delay <= Duration.zero) {
      if (mounted && _epoch == epoch) {
        _transitionTo(AsyncActionState64.idle);
      }
      return;
    }
    _resetTimer = Timer(delay, () {
      if (!mounted || _epoch != epoch || _inFlight) return;
      _transitionTo(AsyncActionState64.idle);
    });
  }

  Future<void> trigger() async {
    if (!mounted || !widget.enabled || widget.onAction == null || _inFlight) {
      return;
    }
    _inFlight = true;
    _resetTimer?.cancel();
    _busyDelayTimer?.cancel();
    final runEpoch = ++_epoch;

    Haptics64.tick(context);
    if (widget.busyIndicatorDelay <= Duration.zero) {
      _showBusyGlyph = true;
      _transitionTo(AsyncActionState64.busy);
    } else {
      _showBusyGlyph = false;
      _state = AsyncActionState64.busy;
      widget.onStateChanged?.call(AsyncActionState64.busy);
      setState(() {});
      _busyDelayTimer = Timer(widget.busyIndicatorDelay, () {
        if (!mounted || !_inFlight || _epoch != runEpoch) return;
        _showBusyGlyph = true;
        _transitionTo(AsyncActionState64.busy);
      });
    }

    var succeeded = true;
    Object? caughtError;
    StackTrace? caughtStack;
    try {
      final result = await widget.onAction!();
      if (result is bool && !result) {
        succeeded = false;
      }
    } catch (error, stackTrace) {
      succeeded = false;
      caughtError = error;
      caughtStack = stackTrace;
    } finally {
      _busyDelayTimer?.cancel();
      _inFlight = false;
      _showBusyGlyph = false;
    }

    if (!mounted || _epoch != runEpoch) return;

    if (caughtError != null) {
      widget.onError?.call(caughtError, caughtStack ?? StackTrace.current);
      if (!mounted || _epoch != runEpoch) return;
    }

    if (succeeded) {
      Haptics64.confirm(context);
      _transitionTo(
        AsyncActionState64.done,
        rebound: widget.reboundOnDone,
      );
      final doneMsg = widget.doneFeedback;
      if (doneMsg != null && doneMsg.isNotEmpty) {
        FeedbackIslandHost64.show(
          context,
          doneMsg,
          tone: FeedbackTone64.success,
          duration: const Duration(seconds: 2),
        );
      }
      _scheduleReset(widget.doneResetDuration, runEpoch);
    } else {
      Haptics64.warn(context);
      _transitionTo(AsyncActionState64.error);
      final errMsg = widget.errorFeedback;
      if (errMsg != null && errMsg.isNotEmpty) {
        FeedbackIslandHost64.show(
          context,
          errMsg,
          tone: FeedbackTone64.error,
          duration: const Duration(seconds: 3),
        );
      }
      _scheduleReset(widget.errorResetDuration, runEpoch);
    }
  }

  Widget _buildGlyphFor(
    AsyncActionState64 glyphState,
    PureLiveTokens64 tokens,
    bool animate,
  ) {
    final baseColor = widget.color ?? tokens.ink;
    return switch (glyphState) {
      AsyncActionState64.idle => Icon(
          widget.icon,
          key: const ValueKey('async-action-icon-idle'),
          size: widget.iconSize,
          color: baseColor,
        ),
      AsyncActionState64.busy => _showBusyGlyph
          ? (animate
              ? SizedBox.square(
                  key: const ValueKey('async-action-icon-busy'),
                  dimension: widget.iconSize - 2,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.0,
                    color: widget.color ?? tokens.accent,
                  ),
                )
              : Icon(
                  Icons.hourglass_top_rounded,
                  key: const ValueKey('async-action-icon-busy'),
                  size: widget.iconSize - 1,
                  color: widget.color ?? tokens.accent,
                ))
          : Icon(
              widget.icon,
              key: const ValueKey('async-action-icon-idle'),
              size: widget.iconSize,
              color: baseColor,
            ),
      AsyncActionState64.done => Icon(
          widget.doneIcon,
          key: const ValueKey('async-action-icon-done'),
          size: widget.iconSize,
          color: widget.doneColor ?? tokens.success,
        ),
      AsyncActionState64.error => Icon(
          widget.errorIcon,
          key: const ValueKey('async-action-icon-error'),
          size: widget.iconSize,
          color: widget.errorColor ?? tokens.danger,
        ),
    };
  }

  String? _activeLabel() => switch (_state) {
    AsyncActionState64.idle => widget.label,
    AsyncActionState64.busy => widget.busyLabel ?? widget.label,
    AsyncActionState64.done => widget.doneLabel ?? widget.label,
    AsyncActionState64.error => widget.errorLabel ?? widget.label,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    final animate = _canAnimate();
    final radius = widget.borderRadius ??
        BorderRadius.circular(
          widget.label == null ? 24 : SurfaceScale64.control,
        );
    final glyphBoxSize = widget.iconSize + 4;
    final activeText = _activeLabel();
    final effectiveEnabled =
        widget.enabled && widget.onAction != null && !_inFlight;

    final iconSlot = SizedBox.square(
      dimension: glyphBoxSize,
      child: AnimatedBuilder(
        animation: _morphCtrl,
        builder: (context, _) {
          final rawT = _morphCtrl.value;
          final clampedT = rawT.clamp(0.0, 1.0);
          final incomingOpacity =
              animate ? Curves64.appleStandard.transform(clampedT) : 1.0;
          final outgoingOpacity =
              animate ? Curves64.scrimFade.transform(1.0 - clampedT) : 0.0;
          final incomingScale = animate ? (0.62 + 0.38 * rawT) : 1.0;
          final outgoingScale = animate ? (1.0 - 0.28 * clampedT) : 1.0;
          final showOutgoing =
              animate && _previousState != _state && clampedT < 0.99;

          return Stack(
            alignment: Alignment.center,
            children: [
              if (showOutgoing)
                Opacity(
                  opacity: outgoingOpacity.clamp(0.0, 1.0),
                  child: Transform.scale(
                    scale: outgoingScale,
                    alignment: Alignment.center,
                    child: _buildGlyphFor(_previousState, tokens, animate),
                  ),
                ),
              Opacity(
                opacity: incomingOpacity.clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: incomingScale,
                  alignment: Alignment.center,
                  child: _buildGlyphFor(_state, tokens, animate),
                ),
              ),
            ],
          );
        },
      ),
    );

    final textColor = switch (_state) {
      AsyncActionState64.done => widget.doneColor ?? tokens.success,
      AsyncActionState64.error => widget.errorColor ?? tokens.danger,
      _ => widget.color ?? tokens.ink,
    };

    Widget body = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: widget.backgroundColor ?? Colors.transparent,
          borderRadius: radius,
          border: widget.borderColor != null
              ? Border.all(
                  color: widget.borderColor!,
                  width: tokens.borderWidth,
                )
              : null,
        ),
        child: Padding(
          padding: widget.padding ??
              (activeText == null
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
          child: Center(
            widthFactor: 1.0,
            heightFactor: 1.0,
            child: activeText == null
                ? iconSlot
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      iconSlot,
                      const SizedBox(width: 8),
                      Text(
                        activeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: textColor,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );

    final baseSemantic = widget.semanticLabel ?? activeText ?? widget.tooltip;
    final resolvedSemantic = baseSemantic == null
        ? null
        : switch (_state) {
            AsyncActionState64.busy => '$baseSemantic，处理中',
            AsyncActionState64.done => '$baseSemantic，已完成',
            AsyncActionState64.error => '$baseSemantic，失败',
            AsyncActionState64.idle => baseSemantic,
          };

    return TactilePressable64(
      enabled: effectiveEnabled,
      onTap: trigger,
      tooltip: widget.tooltip,
      semanticLabel: resolvedSemantic,
      borderRadius: radius,
      focusNode: widget.focusNode,
      onFocusChange: widget.onFocusChange,
      child: body,
    );
  }
}

/// One-tap clipboard copy trigger that morphs copy -> checkmark with spring
/// rebound, optionally notifies [FeedbackIslandHost64], and auto-resets cleanly.
class CopyActionButton64 extends StatelessWidget {
  const CopyActionButton64({
    super.key,
    required this.text,
    this.label,
    this.copiedLabel,
    this.tooltip = '复制',
    this.semanticLabel,
    this.feedbackMessage = '已复制',
    this.showFeedback = true,
    this.onCopy,
    this.onCopied,
    this.enabled = true,
    this.icon = Icons.copy_rounded,
    this.doneIcon = Icons.check_rounded,
    this.iconSize = 19,
    this.color,
    this.doneColor,
    this.backgroundColor,
    this.borderColor,
    this.borderRadius,
    this.padding,
    this.focusNode,
    this.onFocusChange,
    this.resetDuration = const Duration(milliseconds: 1400),
  });

  final String text;
  final String? label;
  final String? copiedLabel;
  final String? tooltip;
  final String? semanticLabel;
  final String feedbackMessage;
  final bool showFeedback;
  final Future<void> Function(String text)? onCopy;
  final VoidCallback? onCopied;
  final bool enabled;
  final IconData icon;
  final IconData doneIcon;
  final double iconSize;
  final Color? color;
  final Color? doneColor;
  final Color? backgroundColor;
  final Color? borderColor;
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry? padding;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;
  final Duration resetDuration;

  @override
  Widget build(BuildContext context) {
    return AsyncActionButton64(
      icon: icon,
      doneIcon: doneIcon,
      label: label,
      doneLabel: copiedLabel ?? label,
      tooltip: tooltip,
      semanticLabel: semanticLabel ?? label ?? tooltip,
      doneFeedback: showFeedback ? feedbackMessage : null,
      errorFeedback: showFeedback ? '复制失败' : null,
      enabled: enabled && text.isNotEmpty,
      iconSize: iconSize,
      color: color,
      doneColor: doneColor,
      backgroundColor: backgroundColor,
      borderColor: borderColor,
      borderRadius: borderRadius,
      padding: padding,
      focusNode: focusNode,
      onFocusChange: onFocusChange,
      doneResetDuration: resetDuration,
      busyIndicatorDelay: const Duration(milliseconds: 120),
      reboundOnDone: true,
      onAction: () async {
        if (onCopy != null) {
          await onCopy!(text);
        } else {
          await Clipboard.setData(ClipboardData(text: text));
        }
        onCopied?.call();
        return true;
      },
    );
  }
}
