import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/surface_scale.dart';
import 'motion_64.dart';
import 'tokens_64.dart';

/// Root interaction configuration shared by all PureLive 6.4 surfaces.
@immutable
class InteractionConfigData64 {
  const InteractionConfigData64({
    this.leftHandArc = false,
    this.densityMode = DensityMode64.balanced,
    this.motionProfile = MotionProfile64.spring,
    this.materiality = MaterialityTier64.liquidGlass,
    this.reducedMotion = false,
    this.hapticsEnabled = true,
    this.television = false,
  });

  final bool leftHandArc;
  final DensityMode64 densityMode;
  final MotionProfile64 motionProfile;
  final MaterialityTier64 materiality;
  final bool reducedMotion;
  final bool hapticsEnabled;
  final bool television;

  InteractionConfigData64 copyWith({
    bool? leftHandArc,
    DensityMode64? densityMode,
    MotionProfile64? motionProfile,
    MaterialityTier64? materiality,
    bool? reducedMotion,
    bool? hapticsEnabled,
    bool? television,
  }) => InteractionConfigData64(
    leftHandArc: leftHandArc ?? this.leftHandArc,
    densityMode: densityMode ?? this.densityMode,
    motionProfile: motionProfile ?? this.motionProfile,
    materiality: materiality ?? this.materiality,
    reducedMotion: reducedMotion ?? this.reducedMotion,
    hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    television: television ?? this.television,
  );

  @override
  bool operator ==(Object other) =>
      other is InteractionConfigData64 &&
      leftHandArc == other.leftHandArc &&
      densityMode == other.densityMode &&
      motionProfile == other.motionProfile &&
      materiality == other.materiality &&
      reducedMotion == other.reducedMotion &&
      hapticsEnabled == other.hapticsEnabled &&
      television == other.television;

  @override
  int get hashCode => Object.hash(
    leftHandArc,
    densityMode,
    motionProfile,
    materiality,
    reducedMotion,
    hapticsEnabled,
    television,
  );
}

class InteractionConfig64 extends InheritedWidget {
  const InteractionConfig64({
    super.key,
    required this.data,
    required super.child,
  });

  final InteractionConfigData64 data;

  static InteractionConfigData64 of(BuildContext context) {
    final inherited =
        context.dependOnInheritedWidgetOfExactType<InteractionConfig64>();
    final mediaReduced =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final base = inherited?.data ?? const InteractionConfigData64();
    if (mediaReduced && !base.reducedMotion) {
      return base.copyWith(reducedMotion: true);
    }
    return base;
  }

  @override
  bool updateShouldNotify(InteractionConfig64 oldWidget) =>
      data != oldWidget.data;
}

/// Four-tier semantic micro-haptics respecting InteractionConfig64.
abstract final class Haptics64 {
  static void tick(BuildContext context) {
    if (!InteractionConfig64.of(context).hapticsEnabled) return;
    HapticFeedback.selectionClick();
  }

  static void confirm(BuildContext context) {
    if (!InteractionConfig64.of(context).hapticsEnabled) return;
    HapticFeedback.lightImpact();
  }

  static void settle(BuildContext context) {
    if (!InteractionConfig64.of(context).hapticsEnabled) return;
    HapticFeedback.mediumImpact();
  }

  static void warn(BuildContext context) {
    if (!InteractionConfig64.of(context).hapticsEnabled) return;
    HapticFeedback.heavyImpact();
  }
}

/// Zero-ripple tactile press wrapper (NF-Motion rule 3).
/// Scales only the visual layer (0.95) while preserving exact logical hit-box.
class TactilePressable64 extends StatefulWidget {
  const TactilePressable64({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.tooltip,
    this.enabled = true,
    this.pressScale = 0.95,
    this.borderRadius,
    this.focusNode,
    this.onFocusChange,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final String? tooltip;
  final bool enabled;
  final double pressScale;
  final BorderRadius? borderRadius;
  final FocusNode? focusNode;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<TactilePressable64> createState() => _TactilePressable64State();
}

class _TactilePressable64State extends State<TactilePressable64> {
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (!widget.enabled) return;
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final cfg = InteractionConfig64.of(context);
    final tokens = PureLiveTokens64.of(context);
    final animate =
        !cfg.reducedMotion && cfg.motionProfile != MotionProfile64.ink;
    final scale = (_pressed && widget.enabled) ? widget.pressScale : 1.0;

    Widget content = AnimatedScale(
      scale: scale,
      duration: animate ? const Duration(milliseconds: 95) : Duration.zero,
      curve: Curves.easeOutCubic,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: widget.borderRadius ??
              BorderRadius.circular(SurfaceScale64.control),
          border: _focused
              ? Border.all(
                  color: tokens.television ? Colors.white : tokens.accent,
                  width: tokens.television ? 2.2 : 1.8,
                )
              : null,
        ),
        child: widget.child,
      ),
    );

    content = FocusableActionDetector(
      focusNode: widget.focusNode,
      enabled:
          widget.enabled && (widget.onTap != null || widget.onLongPress != null),
      onFocusChange: widget.onFocusChange,
      onShowFocusHighlight: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            if (widget.enabled) widget.onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        onTap: widget.enabled ? widget.onTap : null,
        onLongPress: widget.enabled ? widget.onLongPress : null,
        child: content,
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      content = Tooltip(message: widget.tooltip!, child: content);
    }
    if (widget.semanticLabel != null) {
      content = Semantics(
        button: widget.onTap != null,
        enabled: widget.enabled,
        label: widget.semanticLabel,
        child: content,
      );
    }
    return content;
  }
}
