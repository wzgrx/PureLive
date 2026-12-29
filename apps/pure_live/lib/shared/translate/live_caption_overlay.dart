import 'dart:async';
import 'dart:math' as math;

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Shared two-layer stroke + multi-radius bloom glow text renderer used by both
/// [LiveCaptionOverlay] and the live settings preview canvas so WYSIWYG matches 1:1.
class StyledCaptionText extends StatelessWidget {
  /// Creates a styled caption text widget.
  const new({
    required this.text,
    required this.style,
    required this.appearance,
    this.maxLines = 3,
    this.textAlign = TextAlign.center,
    this.stablePrefixLength,
    this.unstableTailColor,
    super.key,
  });

  /// Caption line text to render.
  final String text;

  /// Base fill [TextStyle].
  final TextStyle style;

  /// Active appearance config supplying stroke and glow parameters.
  final CaptionAppearanceConfig appearance;

  /// Maximum lines before tail-windowing / ellipsis.
  final int maxLines;

  /// Text alignment inside the caption container.
  final TextAlign textAlign;

  /// Optional stabilized prefix length for progressive source-text tinting.
  final int? stablePrefixLength;

  /// Color applied to the trailing unstable segment when [stablePrefixLength] is set.
  final Color? unstableTailColor;

  /// Builds glow + subtle drop shadow list for [appearance].
  static List<Shadow>? buildShadows(CaptionAppearanceConfig appearance) {
    final list = <Shadow>[];
    if (appearance.glowEnabled && appearance.glowRadius > 0.2) {
      final r = appearance.glowRadius.clamp(1.0, 24.0);
      list
        ..add(Shadow(color: appearance.glowColor.withValues(alpha: 0.92), blurRadius: r))
        ..add(Shadow(color: appearance.glowColor.withValues(alpha: 0.55), blurRadius: r * 1.85));
    }
    if (appearance.strokeEnabled) {
      list.add(
        Shadow(color: appearance.strokeColor.withValues(alpha: 0.82), blurRadius: 2.5, offset: const Offset(0, 1)),
      );
    }
    return list.isEmpty ? null : list;
  }

  /// Keeps the latest readable portion of a long live streaming utterance visible
  /// instead of freezing on the start and truncating new words into `...`.
  ///
  /// Uses script-aware width weighting (CJK full-width ~1.05em vs Latin ~0.60em)
  /// when called without a [TextPainter]; [LiveCaptionOverlay] uses exact
  /// [fitTailToBox] measurement for pixel-accurate zero-overflow wrapping.
  static String tailWindow(String text, {required int maxLines, required double maxWidth, required double fontSize}) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return trimmed;
    final safeFont = math.max<double>(8, fontSize);
    final budgetUnits = math.max<double>(10, (maxWidth / safeFont) * math.max<int>(1, maxLines) * 0.94);
    final units = _visualWidthUnits(trimmed);
    if (units <= budgetUnits) return trimmed;
    final runes = trimmed.runes.toList(growable: false);
    var acc = 1.0; // reserve width for leading '…'
    var startRune = runes.length;
    for (var i = runes.length - 1; i >= 0; i--) {
      final w = _runeWidthUnit(runes[i]);
      if (acc + w > budgetUnits) break;
      acc += w;
      startRune = i;
    }
    if (startRune <= 0) return trimmed;
    var tail = String.fromCharCodes(runes.sublist(startRune));
    // Prefer snapping forward to a word boundary for Latin scripts.
    final nextSpace = tail.indexOf(' ');
    if (nextSpace > 0 && nextSpace < 12 && _runeWidthUnit(runes[startRune]) < 0.8) {
      tail = tail.substring(nextSpace + 1);
    }
    return '…${tail.trimLeft()}';
  }

  /// Pixel-accurate [TextPainter]-measured tail windowing that guarantees the
  /// returned string fits completely within `(maxWidth, maxLines)` under the
  /// active [TextStyle] and [TextScaler] without trailing ellipsis clipping.
  static String fitTailToBox(
    String text, {
    required TextStyle style,
    required double maxWidth,
    required int maxLines,
    required TextScaler textScaler,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || maxLines <= 0) return trimmed;
    final safeW = math.max<double>(48, maxWidth);
    bool fits(String candidate) {
      final painter = TextPainter(
        text: TextSpan(text: candidate, style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        maxLines: maxLines,
      );
      try {
        painter.layout(maxWidth: safeW);
        return !painter.didExceedMaxLines;
      } finally {
        painter.dispose();
      }
    }

    if (fits(trimmed)) return trimmed;
    final runes = trimmed.runes.toList(growable: false);
    if (runes.length <= 2) return trimmed;

    // Binary-search the earliest rune index whose `…<suffix>` fits completely inside maxLines.
    var lo = 1;
    var hi = runes.length - 1;
    var best = hi;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final candidate = '…${String.fromCharCodes(runes.sublist(mid)).trimLeft()}';
      if (fits(candidate)) {
        best = mid;
        hi = mid - 1;
      } else {
        lo = mid + 1;
      }
    }
    var tail = String.fromCharCodes(runes.sublist(best));
    // Snap forward to the next space for Latin scripts so we don't start mid-word.
    if (best < runes.length && _runeWidthUnit(runes[best]) < 0.8) {
      final spaceIdx = tail.indexOf(' ');
      if (spaceIdx > 0 && spaceIdx < 12) {
        final snapped = tail.substring(spaceIdx + 1).trimLeft();
        if (snapped.isNotEmpty) tail = snapped;
      }
    }
    return '…${tail.trimLeft()}';
  }

  static double _visualWidthUnits(String s) {
    var sum = 0.0;
    for (final r in s.runes) {
      sum += _runeWidthUnit(r);
    }
    return sum;
  }

  static double _runeWidthUnit(int rune) {
    if (rune <= 0x007F) {
      if (rune == 0x20 || rune == 0x69 || rune == 0x6C || rune == 0x2E || rune == 0x2C) return 0.36;
      return 0.58;
    }
    // CJK Unified Ideographs, Hiragana, Katakana, Hangul, CJK symbols & fullwidth forms.
    if ((rune >= 0x2E80 && rune <= 0xA4CF) ||
        (rune >= 0xAC00 && rune <= 0xD7AF) ||
        (rune >= 0xF900 && rune <= 0xFAFF) ||
        (rune >= 0xFF00 && rune <= 0xFFEF)) {
      return 1.05;
    }
    return 0.72;
  }

  @override
  Widget build(BuildContext context) {
    final fillStyle = style.copyWith(shadows: buildShadows(appearance));
    final drawStroke = appearance.strokeEnabled && appearance.strokeWidth > 0.1;
    final stableLen = stablePrefixLength;
    final hasSplit = stableLen != null && stableLen > 0 && stableLen < text.length && unstableTailColor != null;

    final Widget fillChild = hasSplit
        ? Text.rich(
            TextSpan(
              children: [
                TextSpan(text: text.substring(0, stableLen), style: fillStyle),
                TextSpan(
                  text: text.substring(stableLen),
                  style: fillStyle.copyWith(color: unstableTailColor),
                ),
              ],
            ),
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
          )
        : Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, textAlign: textAlign, style: fillStyle);

    if (!drawStroke) return fillChild;

    final baseStyle = DefaultTextStyle.of(context).style.merge(style);
    final strokePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (appearance.strokeWidth * 1.45).clamp(0.8, 9.0)
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = appearance.strokeColor;
    final strokeStyle = TextStyle(
      fontFamily: baseStyle.fontFamily,
      fontFamilyFallback: baseStyle.fontFamilyFallback,
      fontSize: baseStyle.fontSize,
      height: baseStyle.height,
      fontWeight: baseStyle.fontWeight,
      fontStyle: baseStyle.fontStyle,
      letterSpacing: baseStyle.letterSpacing,
      wordSpacing: baseStyle.wordSpacing,
      fontFeatures: baseStyle.fontFeatures,
      foreground: strokePaint,
    );

    return CustomPaint(
      painter: _StrokeTextPainter(
        text: text,
        style: strokeStyle,
        maxLines: maxLines,
        textAlign: textAlign,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      ),
      child: fillChild,
    );
  }
}

class _StrokeTextPainter extends CustomPainter {
  const new({
    required this.text,
    required this.style,
    required this.maxLines,
    required this.textAlign,
    required this.textDirection,
    required this.textScaler,
  });

  final String text;
  final TextStyle style;
  final int maxLines;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final TextScaler textScaler;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter(
        text: TextSpan(text: text, style: style),
        textAlign: textAlign,
        textDirection: textDirection,
        maxLines: maxLines,
        ellipsis: '\u2026',
        textScaler: textScaler,
      )
      ..layout(minWidth: size.width, maxWidth: size.width)
      ..paint(canvas, Offset.zero)
      ..dispose();
  }

  @override
  bool shouldRepaint(_StrokeTextPainter old) =>
      old.text != text ||
      old.style != style ||
      old.maxLines != maxLines ||
      old.textAlign != textAlign ||
      old.textDirection != textDirection ||
      old.textScaler != textScaler;
}

/// Independent live bilingual caption overlay mounted above video and outside
/// any horizontal mirror transform.
///
/// Guarantees:
/// - Default-off returns `SizedBox.shrink()` with zero layout/paint cost.
/// - Non-interactive [IgnorePointer] during normal playback (never steals gestures).
/// - Explicit edit mode (`editing: true`) owns vertical/horizontal drag positioning.
/// - 4-level dynamic [TextScaler] degradation without clipping or fixed 64px cap.
/// - Tail-windowing ensures long streaming utterances keep latest words visible.
/// - Douyin vertical fullscreen enforces `bottomInset >= max(152, measured + 8)`.
class LiveCaptionOverlay extends StatefulWidget {
  /// Creates a live caption overlay.
  const new({
    required this.enabled,
    required this.geometry,
    required this.appearance,
    this.caption,
    this.playbackClockSynced = false,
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

  /// Font size, colors, stroke, glow, font family, and display-mode settings.
  final CaptionAppearanceConfig appearance;

  /// Active utterance model (null when nothing to show).
  final CaptionLineModel? caption;

  /// Whether the upstream caption stream is actively PTS-scheduled against the player clock.
  final bool playbackClockSynced;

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
  static const Duration _minCommittedDwell = Duration(milliseconds: 1150);
  static const Duration _syncedCommittedDwell = Duration(milliseconds: 350);
  static const Duration _targetOnlyGrace = Duration(milliseconds: 1800);

  late Offset _draftAnchor = widget.anchor;
  CaptionLineModel? _lastCommittedTranslated;
  DateTime? _lastCommittedAt;
  Timer? _dwellTimer;

  @override
  void initState() {
    super.initState();
    _rememberIfCommittedTranslated(widget.caption);
  }

  @override
  void didUpdateWidget(LiveCaptionOverlay old) {
    super.didUpdateWidget(old);
    if ((old.anchor != widget.anchor && !widget.editing) || (old.editing && !widget.editing)) {
      _draftAnchor = widget.anchor;
    }
    if (!widget.enabled || widget.caption == null) {
      _cancelDwell();
      _lastCommittedTranslated = null;
      _lastCommittedAt = null;
      return;
    }
    _rememberIfCommittedTranslated(widget.caption);
  }

  @override
  void dispose() {
    _cancelDwell();
    super.dispose();
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
  }

  void _rememberIfCommittedTranslated(CaptionLineModel? caption) {
    if (caption == null) return;
    if (caption.phase == CaptionPhase.committed && caption.effectiveTarget != null) {
      if (_lastCommittedTranslated?.utteranceId != caption.utteranceId ||
          _lastCommittedTranslated?.effectiveTarget != caption.effectiveTarget) {
        _lastCommittedTranslated = caption;
        _lastCommittedAt = DateTime.now();
        _cancelDwell();
      }
    }
  }

  CaptionLineModel? _resolveComfortableCaption(CaptionLineModel? incoming, {required bool disableAnimations}) {
    if (incoming == null) return null;
    final held = _lastCommittedTranslated;
    final heldAt = _lastCommittedAt;
    if (disableAnimations || held == null || heldAt == null || held.utteranceId == incoming.utteranceId) {
      _cancelDwell();
      return incoming;
    }
    final isTargetOnly = widget.appearance.displayMode == TranslationDisplayMode.targetOnly;
    final incomingHasTarget = incoming.effectiveTarget != null;
    if (widget.playbackClockSynced && incomingHasTarget) {
      _cancelDwell();
      return incoming;
    }
    final incomingUntranslated = !incomingHasTarget && !incoming.translationFailed;
    final elapsed = DateTime.now().difference(heldAt);
    final committedDwell = widget.playbackClockSynced ? _syncedCommittedDwell : _minCommittedDwell;
    final targetGrace = widget.playbackClockSynced ? _syncedCommittedDwell : _targetOnlyGrace;

    // Hold a freshly committed translated sentence for a comfortable dwell window when a
    // fast speaker immediately emits an untranslated 1-2 word draft for the next sentence.
    final shouldHold =
        (incomingUntranslated && incoming.phase != CaptionPhase.committed && elapsed < committedDwell) ||
        (isTargetOnly && incomingUntranslated && elapsed < targetGrace);

    if (shouldHold) {
      final limit = isTargetOnly ? targetGrace : committedDwell;
      final remaining = limit - elapsed;
      if (_dwellTimer == null && remaining > Duration.zero) {
        _dwellTimer = Timer(remaining, () {
          _dwellTimer = null;
          _lastCommittedTranslated = null;
          _lastCommittedAt = null;
          if (mounted) setState(() {});
        });
      }
      return held;
    }
    _cancelDwell();
    return incoming;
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
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final caption = _resolveComfortableCaption(widget.caption, disableAnimations: disableAnimations);
    if (caption == null && !effectiveEditing) return const SizedBox.shrink();

    final pal = StudioTranslatePalette.of(context, television: widget.isTelevision);
    final app = widget.appearance;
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
          sourceText: 'Welcome to the stream, let us check out the new map!',
          targetText: '欢迎来到直播间，一起看看这张新地图吧！',
        );

    final isCompactViewport = !widget.isTelevision && (safeRect.height < 220 || safeRect.width < 440);
    final haloInset =
        (app.strokeEnabled ? app.strokeWidth * 0.8 : 0.0) +
        (app.glowEnabled ? (app.glowRadius * 0.25).clamp(0.0, 4.0) : 0.0);
    final maxBoxWidth = math.max<double>(
      120,
      math.min(
        safeRect.width - haloInset * 2,
        widget.isTelevision ? 920.0 : (isCompactViewport ? safeRect.width - 4 : 760.0),
      ),
    );
    var targetSize = widget.isTelevision ? math.max<double>(24, app.targetFontSize) : app.targetFontSize;
    var sourceSize = widget.isTelevision ? math.max<double>(18, app.sourceFontSize) : app.sourceFontSize;
    // Portrait 16:9 inline video is compact (~400x225dp): gently scale oversized landscape font settings
    // so bilingual subtitles fit cleanly without clipping or overwhelming the picture.
    if (isCompactViewport && !app.highContrast) {
      final compactCap = safeRect.height < 155 ? 15.0 : 17.5;
      if (targetSize > compactCap) {
        final ratio = compactCap / targetSize;
        targetSize = compactCap;
        sourceSize = (sourceSize * ratio).clamp(10.5, 14.0);
      } else if (sourceSize > 14.0) {
        sourceSize = 14.0;
      }
    }
    final targetInk = app.targetTextColor ?? pal.capTarget;
    final sourceInk = app.sourceTextColor ?? pal.capSource;
    final sourcePromoted = activeCaption.translationFailed && activeCaption.phase == CaptionPhase.committed;

    TextStyle buildTargetStyle(double size) => TextStyle(
      fontFamily: app.fontFamily,
      fontSize: size,
      height: isCompactViewport ? 1.30 : 1.36,
      fontWeight: activeCaption.phase == CaptionPhase.committed ? app.fontWeight : FontWeight.w400,
      color: activeCaption.phase == CaptionPhase.committed ? targetInk : targetInk.withValues(alpha: 0.94),
    );

    TextStyle buildSourceStyle(double tSize, double sSize) => TextStyle(
      fontFamily: app.fontFamily,
      fontSize: sourcePromoted ? tSize : sSize,
      height: isCompactViewport ? 1.26 : 1.32,
      fontWeight: sourcePromoted ? app.fontWeight : FontWeight.w400,
      color: sourcePromoted
          ? targetInk
          : activeCaption.phase == CaptionPhase.draft
          ? pal.capDraft
          : sourceInk.withValues(alpha: 0.86),
    );

    final wantTarget = app.displayMode != TranslationDisplayMode.sourceOnly && activeCaption.effectiveTarget != null;
    // In `targetOnly` mode, strictly suppress untranslated source drafts so raw English never flashes
    // across a Chinese-only overlay; only promote source if translation genuinely failed.
    final wantSource =
        (app.displayMode != TranslationDisplayMode.targetOnly || sourcePromoted) &&
        activeCaption.sourceText.trim().isNotEmpty;
    if (!wantTarget && !wantSource && !effectiveEditing) return const SizedBox.shrink();

    // Responsive degradation: fit complete bilingual text cleanly inside `safeRect`
    // by first compacting padding / gently scaling font / capping lines before ever dropping source.
    var showSource = wantSource;
    final showTarget = wantTarget;
    var compactPadding = isCompactViewport;
    var overflowPrompt = false;
    var targetMaxLines = isCompactViewport ? math.min<int>(app.maxLines.clamp(2, 4), 2) : app.maxLines.clamp(2, 4);
    var sourceMaxLines = sourcePromoted
        ? targetMaxLines
        : (app.displayMode == TranslationDisplayMode.sourceOnly
              ? targetMaxLines
              : (isCompactViewport ? 1 : math.max<int>(1, targetMaxLines - 1)));
    final availH = safeRect.height;
    final textDir = Directionality.of(context);

    var targetStyle = buildTargetStyle(targetSize);
    var sourceStyle = buildSourceStyle(targetSize, sourceSize);
    var displayTarget = '';
    var displaySource = '';

    double refitAndEstimate() {
      targetStyle = buildTargetStyle(targetSize);
      sourceStyle = buildSourceStyle(targetSize, sourceSize);
      final hPad = compactPadding ? 10.0 : 14.0;
      final vPad = compactPadding ? 5.0 : 7.0;
      final contentW = math.max<double>(48, maxBoxWidth - hPad * 2 - haloInset);
      displayTarget = showTarget
          ? StyledCaptionText.fitTailToBox(
              activeCaption.effectiveTarget!,
              style: targetStyle,
              maxWidth: contentW,
              maxLines: targetMaxLines,
              textScaler: scaler,
              textDirection: textDir,
            )
          : '';
      displaySource = showSource
          ? StyledCaptionText.fitTailToBox(
              activeCaption.sourceText,
              style: sourceStyle,
              maxWidth: contentW,
              maxLines: sourceMaxLines,
              textScaler: scaler,
              textDirection: textDir,
            )
          : '';
      var h = vPad * 2 + (effectiveEditing ? 3.0 : 0.0);
      if (showTarget && displayTarget.isNotEmpty) {
        h += _measureTextHeight(displayTarget, targetStyle, contentW, targetMaxLines, scaler);
      }
      if (showSource && displaySource.isNotEmpty) {
        h += _measureTextHeight(displaySource, sourceStyle, contentW, sourceMaxLines, scaler);
      }
      if (showTarget && showSource && displayTarget.isNotEmpty && displaySource.isNotEmpty) {
        h += compactPadding ? 2.5 : 4.0;
      }
      return h;
    }

    var measuredH = refitAndEstimate();
    if (measuredH > availH && !compactPadding) {
      compactPadding = true;
      measuredH = refitAndEstimate();
    }
    if (measuredH > availH && sourceMaxLines > 1) {
      sourceMaxLines = 1;
      measuredH = refitAndEstimate();
    }
    // Step font down softly before sacrificing lines or bilingual completeness.
    while (measuredH > availH && targetSize > 12 && !widget.isTelevision) {
      targetSize = math.max<double>(12, targetSize - 1.5);
      sourceSize = math.max<double>(10, sourceSize - 1);
      measuredH = refitAndEstimate();
    }
    if (measuredH > availH && targetMaxLines > 2) {
      targetMaxLines = 2;
      measuredH = refitAndEstimate();
    }
    if (measuredH > availH && showSource && showTarget) {
      showSource = false;
      measuredH = refitAndEstimate();
    }
    if (measuredH > availH && showTarget && targetMaxLines > 1) {
      targetMaxLines = 1;
      measuredH = refitAndEstimate();
    }
    if (measuredH > availH && !effectiveEditing) overflowPrompt = true;

    final scrimBase = widget.isTelevision
        ? (app.highContrast ? CaptionOverlayColors.scrimTvHighContrast : CaptionOverlayColors.scrimTv)
        : (app.scrimColor ?? (pal.isOled ? OnVideoColors.ground : CaptionOverlayColors.scrimBase));
    final scrimColor = widget.isTelevision ? scrimBase : scrimBase.withValues(alpha: app.scrimOpacity.clamp(0.0, 1.0));

    final crossAlign = switch (app.horizontalAlign) {
      TextAlign.left || TextAlign.start => CrossAxisAlignment.start,
      TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };

    Widget buildSourceText() {
      final isTailTrimmed = displaySource.startsWith('…') && !activeCaption.sourceText.startsWith('…');
      final stableLen = isTailTrimmed ? null : activeCaption.stablePrefixLength;
      return StyledCaptionText(
        text: displaySource,
        style: sourceStyle,
        appearance: app,
        maxLines: sourceMaxLines,
        textAlign: app.horizontalAlign,
        stablePrefixLength: activeCaption.phase == CaptionPhase.stabilized ? stableLen : null,
        unstableTailColor: pal.capDraft,
      );
    }

    Widget buildTargetText() {
      final child = StyledCaptionText(
        key: ValueKey('${activeCaption.utteranceId}:$displayTarget'),
        text: displayTarget,
        style: targetStyle,
        appearance: app,
        maxLines: targetMaxLines,
        textAlign: app.horizontalAlign,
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
      constraints: BoxConstraints(maxWidth: maxBoxWidth, maxHeight: safeRect.height),
      padding: EdgeInsets.symmetric(horizontal: compactPadding ? 10 : 14, vertical: compactPadding ? 5 : 7),
      decoration: BoxDecoration(
        color: scrimColor,
        borderRadius: BorderRadius.circular(widget.isTelevision ? 12 : app.cornerRadius.clamp(0.0, 20.0)),
        border: effectiveEditing ? Border.all(color: pal.blue, width: 1.5) : null,
      ),
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: math.max<double>(48, maxBoxWidth - (compactPadding ? 20 : 28))),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: crossAlign,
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
                else if (app.targetFirst) ...[
                  if (showTarget) buildTargetText(),
                  if (showTarget && showSource) SizedBox(height: compactPadding ? 2.5 : 4.0),
                  if (showSource) buildSourceText(),
                ] else ...[
                  if (showSource) buildSourceText(),
                  if (showTarget && showSource) SizedBox(height: compactPadding ? 2.5 : 4.0),
                  if (showTarget) buildTargetText(),
                ],
              ],
            ),
          ),
        ),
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
