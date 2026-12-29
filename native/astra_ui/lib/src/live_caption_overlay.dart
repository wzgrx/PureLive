import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'tokens/surface_scale.dart';
import 'translation_tokens.dart';
import 'words.dart' show AstraText, ClientWords;

/// Independent live bilingual caption overlay placed above the video layer and
/// outside any horizontal mirror transform.
///
/// Guarantees:
/// - Default-off zero render: returns [SizedBox.shrink] when [enabled] is false.
/// - Normal playback uses [IgnorePointer] so it never steals player gestures.
/// - Explicit edit mode (`editing == true`) exclusively owns drag gestures and
///   shields brightness/volume/seek gestures outside the caption box.
/// - Never hardcodes a 64px height cap; measures and degrades gracefully across
///   `TextScaler` `1.0 / 1.3 / 1.5 / 2.0`.
/// - Enforces Douyin vertical fullscreen `bottomInset >= max(152, measured + 8)`.
class LiveCaptionOverlay extends StatefulWidget {
  const LiveCaptionOverlay({
    super.key,
    required this.enabled,
    required this.geometry,
    required this.appearance,
    this.caption,
    this.isDouyinVertical = false,
    this.isTelevision = false,
    this.controlsVisible = true,
    this.locked = false,
    this.editing = false,
    this.anchor = const Offset(0.5, 1.0),
    this.anchorScope,
    this.fontFamily,
    this.fontFamilyFallback,
    this.onAnchorChanged,
    this.onEditComplete,
    this.onEditCancel,
    this.onEditReset,
    this.onOpenTranscript,
    this.onOccupiedRectChanged,
  });

  final bool enabled;
  final CaptionLayoutGeometry geometry;
  final CaptionAppearanceConfig appearance;
  final CaptionLineModel? caption;
  final bool isDouyinVertical;
  final bool isTelevision;
  final bool controlsVisible;
  final bool locked;
  final bool editing;
  final Offset anchor;
  final Object? anchorScope;
  final String? fontFamily;
  final List<String>? fontFamilyFallback;
  final ValueChanged<Offset>? onAnchorChanged;
  final VoidCallback? onEditComplete;
  final VoidCallback? onEditCancel;
  final VoidCallback? onEditReset;
  final VoidCallback? onOpenTranscript;
  final ValueChanged<Rect?>? onOccupiedRectChanged;

  @override
  State<LiveCaptionOverlay> createState() => _LiveCaptionOverlayState();
}

class _LiveCaptionOverlayState extends State<LiveCaptionOverlay> {
  final GlobalKey _overlayKey = GlobalKey();
  final GlobalKey _cardKey = GlobalKey();
  late Offset _draftAnchor = widget.anchor;
  Rect? _lastReportedRect;
  bool _resetPending = false;
  int _layoutRevision = 0;

  void _restoreDraft() {
    _draftAnchor = widget.anchor;
    _resetPending = false;
  }

  @override
  void didUpdateWidget(LiveCaptionOverlay old) {
    super.didUpdateWidget(old);
    if (old.anchorScope != widget.anchorScope || old.editing != widget.editing ||
        old.locked != widget.locked || !widget.editing) {
      _restoreDraft();
    }
  }

  void _cancelEdit() {
    setState(_restoreDraft);
    widget.onEditCancel?.call();
  }

  void _finishEdit() {
    if (_resetPending && widget.onEditReset != null) {
      widget.onEditReset!();
    } else {
      widget.onAnchorChanged?.call(_draftAnchor);
    }
    widget.onEditComplete?.call();
  }

  final _commitFocus = FocusNode(debugLabel: 'caption-position-done');

  KeyEventResult _positionKey(KeyEvent event, Rect safe) {
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) {
        if (key == LogicalKeyboardKey.escape) {
          _cancelEdit();
        } else {
          _commitFocus.requestFocus();
        }
      }
      return KeyEventResult.handled;
    }
    final step = HardwareKeyboard.instance.isShiftPressed ? 1.0 : 8.0;
    final delta = switch (key) {
      LogicalKeyboardKey.arrowUp => Offset(0, -step),
      LogicalKeyboardKey.arrowDown => Offset(0, step),
      LogicalKeyboardKey.arrowLeft => Offset(-step, 0),
      LogicalKeyboardKey.arrowRight => Offset(step, 0),
      _ => null,
    };
    if (delta == null) return KeyEventResult.ignored;
    if (event is! KeyUpEvent) _moveAnchor(delta, safe);
    return KeyEventResult.handled;
  }

  void _moveAnchor(Offset delta, Rect safe) {
    final card = _cardKey.currentContext?.findRenderObject();
    if (card is! RenderBox || !card.attached || !card.hasSize) return;
    // Align moves through the remaining space, not the whole safe area.
    double move(double value, double delta, double room) => room <= 1
        ? value : (value + delta / room).clamp(0.0, 1.0).toDouble();
    final next = Offset(
      move(_draftAnchor.dx, delta.dx, safe.width - card.size.width),
      move(_draftAnchor.dy, delta.dy, safe.height - card.size.height),
    );
    if (next == _draftAnchor) return;
    setState(() {
      _draftAnchor = next;
      _resetPending = false;
    });
  }

  @override
  void dispose() {
    _commitFocus.dispose();
    if (_lastReportedRect != null) {
      _lastReportedRect = null;
      final cb = widget.onOccupiedRectChanged;
      if (cb != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => cb(null));
      }
    }
    super.dispose();
  }

  void _reportOccupiedRect(Rect? rect) {
    if (_lastReportedRect == rect) return;
    final revision = _layoutRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _layoutRevision) return;
      _lastReportedRect = rect;
      widget.onOccupiedRectChanged?.call(rect);
    });
  }

  /// P1-14: Measure the actual laid-out caption card bounds in overlay-local
  /// coordinates via `_cardKey` rather than estimating from text height.
  void _scheduleMeasureCardRect(Rect fallbackRect) {
    final revision = _layoutRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision != _layoutRevision) return;
      final overlayBox =
          _overlayKey.currentContext?.findRenderObject() as RenderBox?;
      final cardBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
      Rect measured = fallbackRect;
      if (overlayBox != null &&
          cardBox != null &&
          overlayBox.attached &&
          cardBox.attached &&
          cardBox.hasSize) {
        final origin = cardBox.localToGlobal(Offset.zero, ancestor: overlayBox);
        measured = origin & cardBox.size;
      }
      if (_lastReportedRect != measured) {
        _lastReportedRect = measured;
        widget.onOccupiedRectChanged?.call(measured);
      }
    });
  }

  Widget _editTools(StudioTranslatePalette pal, double top, {bool compact = false}) {
    final style = TextButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size(56, 44),
    );
    return Positioned(
      top: top,
      left: 8,
      right: 8,
      child: Center(
        child: Material(
          color: pal.overlayPill,
          shape: SurfaceScale64.squircle(
            14,
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.18),
              width: 0.75,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: _cancelEdit,
                  style: style,
                  child: const AstraText('取消'),
                ),
                if (!compact)
                  TextButton(
                    onPressed: () => setState(() {
                      _draftAnchor = const Offset(0.5, 1.0);
                      _resetPending = true;
                    }),
                    style: style,
                    child: const AstraText('恢复默认'),
                  ),
                FilledButton(
                  focusNode: _commitFocus,
                  onPressed: compact ? widget.onEditComplete : _finishEdit,
                  style: FilledButton.styleFrom(minimumSize: const Size(56, 44)),
                  child: const AstraText('完成'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyEditor(StudioTranslatePalette pal) {
    _reportOccupiedRect(null);
    return RepaintBoundary(
      key: _overlayKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _cancelEdit,
              child: const ColoredBox(color: Color(0x33000000)),
            ),
          ),
          _editTools(pal, 0, compact: true),
        ],
      ),
    );
  }

  double _measureTextHeight(
    String text,
    TextStyle style,
    double maxWidth,
    int maxLines,
    TextScaler scaler,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
      ellipsis: '…',
      maxLines: maxLines,
    );
    try {
      painter.layout(maxWidth: maxWidth);
      return painter.height;
    } finally {
      painter.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    ++_layoutRevision;
    if (!widget.enabled) {
      _reportOccupiedRect(null);
      return const SizedBox.shrink();
    }

    final effectiveEditing = widget.editing && !widget.locked;
    final incoming = widget.caption;
    final caption = widget.isTelevision && incoming?.phase == StudioCaptionPhase.draft
        ? null : incoming;
    if (caption == null && !effectiveEditing) {
      _reportOccupiedRect(null);
      return const SizedBox.shrink();
    }

    final pal = StudioTranslatePalette.of(
      context,
      television: widget.isTelevision,
    );
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    var safeRect = widget.geometry.computeSafeRect(
      isDouyinVertical: widget.isDouyinVertical,
      isTelevision: widget.isTelevision,
      controlsVisible: widget.controlsVisible,
      preferLetterboxBottom: widget.appearance.preferLetterboxBottom,
    );
    final editTop = widget.geometry.systemInsets.top + 8.0;
    if (effectiveEditing) {
      final reserved = editTop + math.max(48.0, scaler.scale(14) * 1.5 + 18.0) + 8;
      safeRect = Rect.fromLTRB(
        safeRect.left, math.max(reserved, safeRect.top),
        safeRect.right, safeRect.bottom,
      );
    }
    if (safeRect.isEmpty || safeRect.width < 48 || safeRect.height < 16) {
      if (effectiveEditing) return _emptyEditor(pal);
      _reportOccupiedRect(null);
      return const SizedBox.shrink();
    }

    final activeCaption =
        (effectiveEditing ? null : caption) ??
        const CaptionLineModel(
          utteranceId: '__edit_preview__',
          phase: StudioCaptionPhase.committed,
          sourceText: '오늘 방송에 와 주셔서 감사합니다!',
          targetText: '感谢大家来看今天的直播！',
        );

    final maxBoxWidth = math.min(
      safeRect.width,
      widget.isTelevision ? 920.0 : 680.0,
    );

    final targetSize = widget.isTelevision
        ? math.max(28.0, widget.appearance.targetFontSize)
        : widget.appearance.targetFontSize;
    final sourceSize = widget.isTelevision
        ? math.max(20.0, widget.appearance.sourceFontSize)
        : widget.appearance.sourceFontSize;

    final shadows = widget.appearance.strokeEnabled
        ? const [
            Shadow(
              color: Color(0xD9000000),
              offset: Offset(0, 1),
              blurRadius: 2,
            ),
            Shadow(
              color: Color(0xA6000000),
              offset: Offset(1, 0),
              blurRadius: 1.5,
            ),
            Shadow(
              color: Color(0xA6000000),
              offset: Offset(-1, 0),
              blurRadius: 1.5,
            ),
          ]
        : null;

    final targetStyle = TextStyle(
      fontFamily: widget.fontFamily,
      fontFamilyFallback: widget.fontFamilyFallback,
      fontSize: targetSize,
      height: 1.36,
      fontWeight: activeCaption.phase == StudioCaptionPhase.committed
          ? FontWeight.w600
          : FontWeight.w500,
      color: activeCaption.phase == StudioCaptionPhase.committed
          ? pal.capTarget
          : pal.capTarget.withValues(alpha: 0.90),
      shadows: shadows,
    );

    final sourcePromoted =
        activeCaption.translationFailed &&
        activeCaption.phase == StudioCaptionPhase.committed;
    final sourceStyle = TextStyle(
      fontFamily: widget.fontFamily,
      fontFamilyFallback: widget.fontFamilyFallback,
      fontSize: sourcePromoted ? targetSize : sourceSize,
      height: 1.32,
      fontWeight: sourcePromoted ? FontWeight.w600
          : widget.isTelevision ? const FontWeight(450) : FontWeight.w400,
      color: sourcePromoted
          ? pal.capTarget
          : activeCaption.phase == StudioCaptionPhase.draft
          ? pal.capDraft
          : widget.isTelevision ? pal.capSource : pal.capSource.withValues(alpha: 0.92),
      shadows: shadows,
    );

    final wantTarget =
        widget.appearance.format != CaptionDisplayFormat.sourceOnly &&
        activeCaption.effectiveTarget != null;
    final wantSource =
        (widget.appearance.format != CaptionDisplayFormat.targetOnly ||
            sourcePromoted ||
            activeCaption.phase == StudioCaptionPhase.draft) &&
        activeCaption.sourceText.trim().isNotEmpty;

    if (!wantTarget && !wantSource && !effectiveEditing) {
      _reportOccupiedRect(null);
      return const SizedBox.shrink();
    }

    // 4-level dynamic vertical space degradation for narrow viewports and large
    // accessibility TextScaler (1.3 / 1.5 / 2.0) — never clips or hardcodes 64px.
    bool showSource = wantSource;
    bool showTarget = wantTarget;
    bool compactPadding = false;
    int targetMaxLines = 2;
    int sourceMaxLines = sourcePromoted ? 2 : 1;

    final availH = safeRect.height;
    double estimate({
      required bool incTarget,
      required bool incSource,
      required bool compact,
      required int tLines,
      required int sLines,
    }) {
      final effectiveWidth =
          maxBoxWidth - (compact ? 20.0 : 28.0) - (effectiveEditing ? 3 : 0);
      double h = (compact ? 8.0 : 12.0) + (effectiveEditing ? 3 : 0);
      if (incTarget) {
        h += _measureTextHeight(
          activeCaption.effectiveTarget!,
          targetStyle,
          effectiveWidth,
          tLines,
          scaler,
        );
      }
      if (incSource) {
        h += _measureTextHeight(
          activeCaption.sourceText,
          sourceStyle,
          effectiveWidth,
          sLines,
          scaler,
        );
      }
      if (incTarget && incSource) h += 3.0;
      return h;
    }

    double measuredH = estimate(
      incTarget: showTarget,
      incSource: showSource,
      compact: compactPadding,
      tLines: targetMaxLines,
      sLines: sourceMaxLines,
    );
    if (measuredH > availH && showSource && showTarget) {
      // Step 1: hide auxiliary source line first.
      showSource = false;
      measuredH = estimate(
        incTarget: showTarget,
        incSource: false,
        compact: false,
        tLines: targetMaxLines,
        sLines: sourceMaxLines,
      );
    }
    if (measuredH > availH) {
      // Step 2: compact padding (4px vertical, 10px horizontal).
      compactPadding = true;
      measuredH = estimate(
        incTarget: showTarget,
        incSource: showSource,
        compact: true,
        tLines: targetMaxLines,
        sLines: sourceMaxLines,
      );
    }
    if (measuredH > availH && showTarget && targetMaxLines > 1) {
      // Step 3: primary language single line.
      targetMaxLines = 1;
      measuredH = estimate(
        incTarget: showTarget,
        incSource: showSource,
        compact: true,
        tLines: 1,
        sLines: sourceMaxLines,
      );
    }
    if (measuredH > availH && showSource && sourceMaxLines > 1) {
      sourceMaxLines = 1;
      measuredH = estimate(
        incTarget: showTarget,
        incSource: showSource,
        compact: true,
        tLines: targetMaxLines,
        sLines: 1,
      );
    }
    if (measuredH > availH && effectiveEditing) return _emptyEditor(pal);
    // A locked player and a passive preview must not advertise a dead
    // action. Fit one line of the current utterance into the remaining band.
    final tight = measuredH > availH;
    final openHistory = tight && !widget.locked ? widget.onOpenTranscript : null;
    if (tight) measuredH = openHistory == null ? availH : math.min(availH, 48.0);

    final scrimBase = widget.isTelevision
        ? (widget.appearance.preset == CaptionPreset.highContrast
              ? const Color(0xE60D1017)
              : const Color(0xCC0D1017))
        : (pal.isOled ? const Color(0xFF000000) : const Color(0xFF080C14));
    final scrimColor = widget.isTelevision
        ? scrimBase
        : scrimBase.withValues(
            alpha: widget.appearance.scrimOpacity.clamp(0.0, 0.96),
          );

    Widget buildSourceText() {
      final text = activeCaption.sourceText;
      final stableLen = activeCaption.stablePrefixLength;
      if (activeCaption.phase == StudioCaptionPhase.stabilized &&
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
      if (disableAnimations || widget.isTelevision ||
          activeCaption.phase != StudioCaptionPhase.stabilized) {
        return child;
      }
      return AnimatedSwitcher(
        key: ValueKey('switcher:${activeCaption.utteranceId}'),
        duration: const Duration(milliseconds: 120),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        child: child,
      );
    }

    final lines = <Widget>[
      if (tight && openHistory == null)
        SizedBox(
          width: maxBoxWidth - 20,
          height: availH - 8,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxBoxWidth - 20),
              child: Text(
                showTarget ? activeCaption.effectiveTarget! : activeCaption.sourceText,
                style: showTarget ? targetStyle : sourceStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ),
          ),
        )
      else if (openHistory != null)
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const StudioTranslateIcon(
              StudioTranslateGlyph.transcriptHistory,
              size: 16,
              active: true,
              onVideo: true,
            ),
            if (maxBoxWidth > 110) ...[
              const SizedBox(width: 6),
              AstraText('字幕记录', style: TextStyle(
                color: pal.capTarget, fontSize: 12, fontWeight: FontWeight.w500,
              )),
            ],
          ]),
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
    ];

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: compactPadding ? 10 : 14,
        vertical: compactPadding ? 4 : 6,
      ),
      child: openHistory != null
          ? lines.single
          : Column(mainAxisSize: MainAxisSize.min, children: lines),
    );
    final cornerRadius = widget.isTelevision ? 14.0 : 11.0;
    final radius = BorderRadius.circular(cornerRadius);
    final card = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: SurfaceScale64.squircle(
          cornerRadius,
          side: effectiveEditing
              ? BorderSide(color: pal.blue, width: 1.5)
              : BorderSide(
                  color: Colors.white.withValues(alpha: 0.16),
                  width: 0.65,
                ),
        ),
      ),
      child: Container(
        key: _cardKey,
        constraints: BoxConstraints(maxWidth: maxBoxWidth),
        decoration: ShapeDecoration(
          color: scrimColor,
          shape: SurfaceScale64.squircle(cornerRadius),
          shadows: const [
            BoxShadow(
              color: Color(0x4D04060C),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: openHistory == null ? content : Semantics(
          button: true,
          label: ClientWords.of(context, '字幕记录'),
          onTap: openHistory,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              excludeFromSemantics: true,
              onTap: openHistory,
              child: ExcludeSemantics(child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: 48, minHeight: math.min(availH, 48.0)),
                child: content,
              )),
            ),
          ),
        ),
      ),
    );

    final effectiveAnchor = effectiveEditing ? _draftAnchor : widget.anchor;
    final ax = effectiveAnchor.dx.clamp(0.0, 1.0).toDouble();
    final ay = effectiveAnchor.dy.clamp(0.0, 1.0).toDouble();
    final alignment = Alignment(ax * 2 - 1, ay * 2 - 1);

    final estimatedTop =
        safeRect.top +
        (safeRect.height - measuredH).clamp(0.0, safeRect.height) * ay;
    final fallbackOccupiedRect = Rect.fromLTWH(
      safeRect.left,
      estimatedTop,
      safeRect.width,
      math.min(measuredH, safeRect.height),
    );
    _scheduleMeasureCardRect(fallbackOccupiedRect);

    final positionedSafeBox = AnimatedPositioned(
      // Parent resizes and changes to hard insets invalidate the previous
      // layout immediately, even while the controls are hidden.
      key: ValueKey((widget.geometry.viewport, widget.geometry.systemInsets,
          widget.geometry.modalPanel, widget.geometry.lockButton)),
      onEnd: () {
        if (mounted && widget.enabled && _cardKey.currentContext != null) {
          _scheduleMeasureCardRect(fallbackOccupiedRect);
        }
      },
      // Never slide through a newly visible bar or an expanding seek preview.
      duration: disableAnimations || effectiveEditing ||
              widget.geometry.topControls != null || widget.geometry.bottomControls != null
          ? Duration.zero
          : const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      left: safeRect.left,
      top: safeRect.top,
      width: safeRect.width,
      height: safeRect.height,
      child: Align(
        alignment: alignment,
        child: effectiveEditing
            ? Focus(
                autofocus: true,
                onKeyEvent: (_, event) => _positionKey(event, safeRect),
                child: Semantics(
                  label: ClientWords.of(context, '调整字幕位置'),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanUpdate: (details) => _moveAnchor(details.delta, safeRect),
                    child: card,
                  ),
                ),
              )
            : card,
      ),
    );

    if (!effectiveEditing) {
      return RepaintBoundary(
        key: _overlayKey,
        child: ExcludeFocus(
          excluding: openHistory == null,
          child: IgnorePointer(
            ignoring: openHistory == null,
            child: Stack(fit: StackFit.expand, children: [positionedSafeBox]),
          ),
        ),
      );
    }

    // Explicit edit mode: absorb background gestures outside the caption box
    // and present the compact top action toolbar.
    return RepaintBoundary(
      key: _overlayKey,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {},
              onVerticalDragUpdate: (_) {},
              onHorizontalDragUpdate: (_) {},
              child: const ColoredBox(color: Color(0x33000000)),
            ),
          ),
          Positioned.fromRect(
            rect: safeRect,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: pal.blue.withValues(alpha: 0.45),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
          positionedSafeBox,
          _editTools(pal, editTop),
        ],
      ),
    );
  }
}

/// Non-dismissible guardrail and resource-arbitration banner adhering strictly
/// to Studio `RecordSettings` light/dark flat notice card proportions.
class TranslateGuardBanner extends StatelessWidget {
  const TranslateGuardBanner({
    super.key,
    required this.model,
    this.onAction,
    this.television = false,
  });

  final GuardBannerModel model;
  final VoidCallback? onAction;
  final bool television;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: television);
    final (bg, fg, icon) = switch (model.kind) {
      GuardBannerKind.rtfOverload ||
      GuardBannerKind.thermalProtection ||
      GuardBannerKind.memoryDegraded => (
        pal.warnSoft,
        pal.warn,
        Icons.shield_outlined,
      ),
      GuardBannerKind.budgetExhausted => (
        pal.redSoft,
        pal.red,
        Icons.error_outline,
      ),
      GuardBannerKind.recordingPreempted => (
        pal.soft,
        pal.brand,
        Icons.fiber_manual_record_outlined,
      ),
      GuardBannerKind.playbackUnsupported => (
        pal.bar,
        pal.dim,
        Icons.info_outline,
      ),
    };

    return ExcludeFocus(
      excluding: television,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: fg.withValues(alpha: 0.24)),
        ),
        child: LayoutBuilder(builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final stacked = constraints.maxWidth < 380 * textScale;
          final action = onAction == null ? null : TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              foregroundColor: fg,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: Text(model.actionLabel, textAlign: TextAlign.center),
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(icon, size: 18, color: fg),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(model.title, style: TextStyle(
                            color: fg, fontSize: 13, fontWeight: FontWeight.w600,
                          )),
                          const SizedBox(height: 2),
                          Text(model.message, style: TextStyle(
                            color: pal.dim, fontSize: 12, height: 1.4,
                          )),
                        ],
                      ),
                    ),
                  ),
                  if (action != null && !stacked) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: constraints.maxWidth * .36),
                      child: action,
                    ),
                  ],
                ],
              ),
              if (action != null && stacked)
                Align(alignment: AlignmentDirectional.centerEnd, child: action),
            ],
          );
        }),
      ),
    );
  }
}

/// Non-invasive bilingual sidecar note displayed beneath a chat or SuperChat
/// message without mutating the underlying message widget or layout.
class ChatTranslationNote extends StatelessWidget {
  const ChatTranslationNote({
    super.key,
    required this.translatedText,
    this.isSuperChat = false,
  });

  final String translatedText;
  final bool isSuperChat;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final text = translatedText.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final largeText = MediaQuery.textScalerOf(context).scale(12) > 15;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 12, top: 4),
      child: Stack(
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isSuperChat ? pal.brand.withValues(alpha: 0.55) : pal.line,
                borderRadius: BorderRadius.circular(1),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Container(
                      margin: const EdgeInsetsDirectional.only(end: 5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: isSuperChat ? pal.soft : pal.bar,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '译',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: isSuperChat ? pal.brand : pal.sub,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                  TextSpan(
                    text: text,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: pal.sub,
                    ),
                  ),
                ],
              ),
              softWrap: true,
              maxLines: largeText ? null : 2,
              overflow: largeText ? TextOverflow.visible : TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
