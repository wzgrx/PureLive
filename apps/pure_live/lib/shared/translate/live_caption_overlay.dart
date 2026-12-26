import 'dart:math' as math;

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Independent live bilingual caption overlay mounted above video and outside
/// any horizontal mirror transform.
///
/// Guarantees:
/// - Default-off returns `SizedBox.shrink()` with zero layout/paint cost.
/// - Non-interactive [IgnorePointer] during normal playback (never steals gestures).
/// - Explicit edit mode (`editing: true`) owns vertical/horizontal drag positioning.
/// - 4-level dynamic [TextScaler] degradation without clipping or fixed 64px cap.
/// - Douyin vertical fullscreen enforces `bottomInset >= max(152, measured + 8)`.
class LiveCaptionOverlay extends StatefulWidget {
  /// Creates a live caption overlay.
  const new({
    required this.enabled,
    required this.geometry,
    required this.appearance,
    this.caption,
    this.isDouyinVertical = false,
    this.isTelevision = false,
    this.controlsVisible = true,
    this.locked = false,
    this.editing = false,
    this.anchor = const Offset(0.5, 1),
    this.onAnchorChanged,
    this.onEditComplete,
    this.onEditCancel,
    this.onOpenTranscript,
    super.key,
  });

  /// Whether translation caption display is enabled.
  final bool enabled;

  /// Measured player-local layout bounds and obstructions.
  final CaptionLayoutGeometry geometry;

  /// Font size, scrim, stroke, and display-mode appearance settings.
  final CaptionAppearanceConfig appearance;

  /// Active utterance model (null when nothing to show).
  final CaptionLineModel? caption;

  /// Whether rendering in Douyin vertical fullscreen (enforces `>= 152px` bottom clearance).
  final bool isDouyinVertical;

  /// Whether rendering on Android TV far-field layout.
  final bool isTelevision;

  /// Whether playback controls are currently visible.
  final bool controlsVisible;

  /// Whether the player screen lock is engaged.
  final bool locked;

  /// Whether caption drag-position edit mode is active.
  final bool editing;

  /// Normalized anchor `(0..1, 0..1)` within the computed safe rect.
  final Offset anchor;

  /// Called when the user commits a dragged anchor position.
  final ValueChanged<Offset>? onAnchorChanged;

  /// Called when the user taps Done in edit mode.
  final VoidCallback? onEditComplete;

  /// Called when the user cancels edit mode.
  final VoidCallback? onEditCancel;

  /// Called when ultra-narrow fallback prompt requests opening the transcript.
  final VoidCallback? onOpenTranscript;

  @override
  State<LiveCaptionOverlay> createState() => _LiveCaptionOverlayState();
}

class _LiveCaptionOverlayState extends State<LiveCaptionOverlay> {
  late Offset _draftAnchor = widget.anchor;

  @override
  void didUpdateWidget(LiveCaptionOverlay old) {
    super.didUpdateWidget(old);
    if ((old.anchor != widget.anchor && !widget.editing) || (old.editing && !widget.editing)) {
      _draftAnchor = widget.anchor;
    }
  }

  double _measureTextHeight(String text, TextStyle style, double maxWidth, int maxLines, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: maxLines,
    );
    try {
      painter.layout(maxWidth: math.max(40, maxWidth));
      return painter.height;
    } finally {
      painter.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();

    final effectiveEditing = widget.editing && !widget.locked;
    final caption = widget.caption;
    if (caption == null && !effectiveEditing) return const SizedBox.shrink();

    final pal = StudioTranslatePalette.of(context, television: widget.isTelevision);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final safeRect = widget.geometry.computeSafeRect(
      isDouyinVertical: widget.isDouyinVertical,
      isTelevision: widget.isTelevision,
      controlsVisible: widget.controlsVisible,
    );
    if (safeRect.isEmpty || safeRect.width < 16 || safeRect.height < 16) {
      return effectiveEditing ? _buildEditExitBar(pal) : const SizedBox.shrink();
    }

    final activeCaption =
        caption ??
        const CaptionLineModel(
          utteranceId: '__edit_preview__',
          phase: CaptionPhase.committed,
          sourceText: '오늘 방송에 와 주셔서 감사합니다!',
          targetText: '感谢大家来看今天的直播！',
        );

    final maxBoxWidth = math.min(safeRect.width, widget.isTelevision ? 920.0 : 680.0);
    final targetSize = widget.isTelevision
        ? math.max<double>(24, widget.appearance.targetFontSize)
        : widget.appearance.targetFontSize;
    final sourceSize = widget.isTelevision
        ? math.max<double>(18, widget.appearance.sourceFontSize)
        : widget.appearance.sourceFontSize;
    final shadows = widget.appearance.strokeEnabled ? CaptionOverlayColors.captionShadows : null;

    final targetStyle = TextStyle(
      fontSize: targetSize,
      height: 1.36,
      fontWeight: activeCaption.phase == CaptionPhase.committed ? FontWeight.w600 : FontWeight.w400,
      color: activeCaption.phase == CaptionPhase.committed ? pal.capTarget : pal.capTarget.withValues(alpha: 0.9),
      shadows: shadows,
    );
    final sourcePromoted = activeCaption.translationFailed && activeCaption.phase == CaptionPhase.committed;
    final sourceStyle = TextStyle(
      fontSize: sourcePromoted ? targetSize : sourceSize,
      height: 1.32,
      fontWeight: sourcePromoted ? FontWeight.w600 : FontWeight.w400,
      color: sourcePromoted
          ? pal.capTarget
          : activeCaption.phase == CaptionPhase.draft
          ? pal.capDraft
          : pal.capSource.withValues(alpha: 0.92),
      shadows: shadows,
    );

    final wantTarget =
        widget.appearance.displayMode != TranslationDisplayMode.sourceOnly && activeCaption.effectiveTarget != null;
    final wantSource =
        (widget.appearance.displayMode != TranslationDisplayMode.targetOnly ||
            sourcePromoted ||
            activeCaption.phase == CaptionPhase.draft) &&
        activeCaption.sourceText.trim().isNotEmpty;
    if (!wantTarget && !wantSource && !effectiveEditing) return const SizedBox.shrink();

    // 4-level vertical space degradation for narrow viewports & large TextScaler.
    var showSource = wantSource;
    final showTarget = wantTarget;
    var compactPadding = false;
    var overflowPrompt = false;
    var targetMaxLines = 2;
    final sourceMaxLines = sourcePromoted ? 2 : 1;
    final availH = safeRect.height;

    double estimate({required bool incT, required bool incS, required bool compact, required int tL, required int sL}) {
      final w = math.max<double>(40, maxBoxWidth - (compact ? 20.0 : 28.0));
      var h = compact ? 8.0 : 12.0;
      if (incT) h += _measureTextHeight(activeCaption.effectiveTarget!, targetStyle, w, tL, scaler);
      if (incS) h += _measureTextHeight(activeCaption.sourceText, sourceStyle, w, sL, scaler);
      if (incT && incS) h += 3.0;
      return h;
    }

    var measuredH = estimate(
      incT: showTarget,
      incS: showSource,
      compact: false,
      tL: targetMaxLines,
      sL: sourceMaxLines,
    );
    if (measuredH > availH && showSource && showTarget) {
      showSource = false;
      measuredH = estimate(incT: showTarget, incS: false, compact: false, tL: targetMaxLines, sL: sourceMaxLines);
    }
    if (measuredH > availH) {
      compactPadding = true;
      measuredH = estimate(incT: showTarget, incS: showSource, compact: true, tL: targetMaxLines, sL: sourceMaxLines);
    }
    if (measuredH > availH && showTarget && targetMaxLines > 1) {
      targetMaxLines = 1;
      measuredH = estimate(incT: showTarget, incS: showSource, compact: true, tL: 1, sL: sourceMaxLines);
    }
    if (measuredH > availH && !effectiveEditing) overflowPrompt = true;

    final scrimBase = widget.isTelevision
        ? (widget.appearance.highContrast ? CaptionOverlayColors.scrimTvHighContrast : CaptionOverlayColors.scrimTv)
        : (pal.isOled ? OnVideoColors.ground : CaptionOverlayColors.scrimBase);
    final scrimColor = widget.isTelevision
        ? scrimBase
        : scrimBase.withValues(alpha: widget.appearance.scrimOpacity.clamp(0.0, 0.96));

    Widget buildSourceText() {
      final text = activeCaption.sourceText;
      final stableLen = activeCaption.stablePrefixLength;
      if (activeCaption.phase == CaptionPhase.stabilized &&
          stableLen != null &&
          stableLen > 0 &&
          stableLen < text.length) {
        return Text.rich(
          TextSpan(
            children: [
              TextSpan(text: text.substring(0, stableLen), style: sourceStyle),
              TextSpan(
                text: text.substring(stableLen),
                style: sourceStyle.copyWith(color: pal.capDraft),
              ),
            ],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
        );
      }
      return Text(
        text,
        maxLines: sourceMaxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: sourceStyle,
      );
    }

    Widget buildTargetText() {
      final text = activeCaption.effectiveTarget!;
      final child = Text(
        text,
        key: ValueKey('${activeCaption.utteranceId}:$text'),
        maxLines: targetMaxLines,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: targetStyle,
      );
      if (disableAnimations || activeCaption.phase != CaptionPhase.stabilized) return child;
      return AnimatedSwitcher(
        key: ValueKey('switcher:${activeCaption.utteranceId}'),
        duration: const Duration(milliseconds: 120),
        child: child,
      );
    }

    final card = Container(
      key: const ValueKey('live-caption-card'),
      constraints: BoxConstraints(maxWidth: maxBoxWidth),
      padding: EdgeInsets.symmetric(horizontal: compactPadding ? 10 : 14, vertical: compactPadding ? 4 : 6),
      decoration: BoxDecoration(
        color: scrimColor,
        borderRadius: BorderRadius.circular(widget.isTelevision ? 12 : 10),
        border: effectiveEditing ? Border.all(color: pal.blue, width: 1.5) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (overflowPrompt)
            GestureDetector(
              onTap: widget.onOpenTranscript,
              child: Text(
                '画面空间不足，点击查看字幕记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: pal.capTarget, fontWeight: FontWeight.w400),
              ),
            )
          else if (widget.appearance.targetFirst) ...[
            if (showTarget) buildTargetText(),
            if (showTarget && showSource) const SizedBox(height: 3),
            if (showSource) buildSourceText(),
          ] else ...[
            if (showSource) buildSourceText(),
            if (showTarget && showSource) const SizedBox(height: 3),
            if (showTarget) buildTargetText(),
          ],
        ],
      ),
    );

    final effAnchor = effectiveEditing ? _draftAnchor : widget.anchor;
    final align = Alignment(effAnchor.dx.clamp(0.0, 1.0) * 2 - 1, effAnchor.dy.clamp(0.0, 1.0) * 2 - 1);

    final positionedBox = AnimatedPositioned(
      duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      left: safeRect.left,
      top: safeRect.top,
      width: safeRect.width,
      height: safeRect.height,
      child: Align(
        alignment: align,
        child: effectiveEditing
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanUpdate: (details) {
                  final nx = safeRect.width <= 1
                      ? _draftAnchor.dx
                      : (_draftAnchor.dx + details.delta.dx / safeRect.width).clamp(0.0, 1.0);
                  final ny = safeRect.height <= 1
                      ? _draftAnchor.dy
                      : (_draftAnchor.dy + details.delta.dy / safeRect.height).clamp(0.0, 1.0);
                  setState(() => _draftAnchor = Offset(nx, ny));
                },
                child: card,
              )
            : card,
      ),
    );

    if (!effectiveEditing) {
      return RepaintBoundary(
        key: const ValueKey('live-caption-overlay'),
        child: ExcludeFocus(
          child: IgnorePointer(
            ignoring: !overflowPrompt,
            child: Stack(fit: StackFit.expand, children: [positionedBox]),
          ),
        ),
      );
    }

    return RepaintBoundary(
      key: const ValueKey('live-caption-overlay-editing'),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              onVerticalDragUpdate: (_) {},
              onHorizontalDragUpdate: (_) {},
              child: const ColoredBox(color: CaptionOverlayColors.editVeil),
            ),
          ),
          positionedBox,
          Positioned(
            top: math.max(8, widget.geometry.systemInsets.top + 8),
            left: 12,
            right: 12,
            child: Center(child: _editToolbar(pal)),
          ),
        ],
      ),
    );
  }

  Widget _buildEditExitBar(StudioTranslatePalette pal) => RepaintBoundary(
    child: Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: CaptionOverlayColors.editVeil),
        Align(
          alignment: Alignment.topCenter,
          child: Padding(padding: const EdgeInsets.all(8), child: _editToolbar(pal)),
        ),
      ],
    ),
  );

  Widget _editToolbar(StudioTranslatePalette pal) => Material(
    color: pal.overlayPill,
    borderRadius: BorderRadius.circular(12),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Wrap(
        spacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            onPressed: () {
              setState(() => _draftAnchor = widget.anchor);
              widget.onEditCancel?.call();
            },
            style: TextButton.styleFrom(foregroundColor: OnVideoColors.foreground),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => setState(() => _draftAnchor = const Offset(0.5, 1)),
            style: TextButton.styleFrom(foregroundColor: OnVideoColors.secondary),
            child: const Text('恢复默认'),
          ),
          FilledButton(
            onPressed: () {
              widget.onAnchorChanged?.call(_draftAnchor);
              widget.onEditComplete?.call();
            },
            style: FilledButton.styleFrom(backgroundColor: pal.blue, foregroundColor: OnVideoColors.foreground),
            child: const Text('完成'),
          ),
        ],
      ),
    ),
  );
}
