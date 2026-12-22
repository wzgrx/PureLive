import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Accept decimal currency only. Rounding an invalid fraction down to zero
/// would silently disable the selected translation limit.
int? parseTranslationBudgetCents(String input, {required int maxCents}) {
  final match = RegExp(r'^([0-9]{1,6})(?:[.,]([0-9]{1,2}))?$')
      .firstMatch(input.trim());
  if (match == null) return null;
  final cents = int.parse(match[1]!) * 100 +
      int.parse((match[2] ?? '').padRight(2, '0'));
  return cents <= maxCents ? cents : null;
}

/// Studio semantic palette for live translation UI across Light, Dark, OLED,
/// and Android TV surfaces. Inherits dynamic [ColorScheme] tokens rather than
/// hardcoding brand blue when dynamic/custom accent colors are enabled.
final class StudioTranslatePalette {
  const StudioTranslatePalette({
    required this.bg,
    required this.canvas,
    required this.bar,
    required this.ink,
    required this.dim,
    required this.sub,
    required this.line,
    required this.brand,
    required this.soft,
    required this.blue,
    required this.markTint,
    required this.red,
    required this.redSoft,
    required this.warn,
    required this.warnSoft,
    required this.previewBg,
    required this.capScrim,
    required this.capTarget,
    required this.capSource,
    required this.capDraft,
    required this.overlayPill,
    required this.isDark,
    required this.isOled,
    required this.isTv,
  });

  final Color bg;
  final Color canvas;
  final Color bar;
  final Color ink;
  final Color dim;
  final Color sub;
  final Color line;
  final Color brand;
  final Color soft;
  final Color blue;
  final Color markTint;
  final Color red;
  final Color redSoft;
  final Color warn;
  final Color warnSoft;
  final Color previewBg;
  final Color capScrim;
  final Color capTarget;
  final Color capSource;
  final Color capDraft;
  final Color overlayPill;
  final bool isDark;
  final bool isOled;
  final bool isTv;

  static const TextStyle tabularFiguresStyle = TextStyle(
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static StudioTranslatePalette of(
    BuildContext context, {
    bool television = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final oled = dark && scheme.surface.toARGB32() == 0xFF000000;
    if (television) {
      return StudioTranslatePalette(
        bg: const Color(0xFF0D1017),
        canvas: const Color(0xFF1C2331),
        bar: const Color(0xFF252E40),
        ink: const Color(0xFFF3F6FF),
        dim: const Color(0xFFCAD3DE),
        sub: const Color(0xFFB8C3D8),
        line: const Color(0xFF2B3548),
        brand: const Color(0xFFB5CEFF),
        soft: const Color(0xFF2A487A),
        blue: const Color(0xFF62A7FF),
        markTint: const Color(0xFF254573),
        red: const Color(0xFFFFADAE),
        redSoft: const Color(0x29FFADAE),
        warn: const Color(0xFFFFD982),
        warnSoft: const Color(0x29FFD982),
        previewBg: const Color(0xFF0D1017),
        capScrim: const Color(0xCC0D1017),
        capTarget: const Color(0xFFFFFFFF),
        capSource: const Color(0xFFDCE6F5),
        capDraft: const Color(0xB8DCE6F5),
        overlayPill: const Color(0xFF1C2331),
        isDark: true,
        isOled: false,
        isTv: true,
      );
    }
    if (oled) {
      return StudioTranslatePalette(
        bg: const Color(0xFF000000),
        canvas: const Color(0xFF0B0C0E),
        bar: const Color(0xFF121316),
        ink: const Color(0xFFFFFFFF),
        dim: const Color(0xFFC8D1E0),
        sub: const Color(0xFF9CA7BA),
        line: const Color(0xFF1E222B),
        brand: scheme.primary,
        soft: Color.alphaBlend(
          scheme.primary.withValues(alpha: 0.18),
          const Color(0xFF0B0C0E),
        ),
        blue: const Color(0xFF5B93F5),
        markTint: const Color(0xFF223E65),
        red: const Color(0xFFFF9AA3),
        redSoft: const Color(0x24FF9AA3),
        warn: const Color(0xFFF8CF73),
        warnSoft: const Color(0x24F8CF73),
        previewBg: const Color(0xFF080A0F),
        capScrim: const Color(0xD1000000),
        capTarget: const Color(0xFFFFFFFF),
        capSource: const Color(0xFFD4DFEE),
        capDraft: const Color(0xADD4DFEE),
        overlayPill: const Color(0xB3080C14),
        isDark: true,
        isOled: true,
        isTv: false,
      );
    }
    if (dark) {
      return StudioTranslatePalette(
        bg: scheme.surface,
        canvas: scheme.surfaceContainerLow,
        bar: scheme.surfaceContainer,
        ink: const Color(0xFFF2F4F8),
        dim: const Color(0xFFBDC8DB),
        sub: const Color(0xFFA6B0C3),
        line: const Color(0xFF2B303D),
        brand: scheme.primary,
        soft: scheme.secondaryContainer,
        blue: const Color(0xFF5B93F5),
        markTint: const Color(0xFF254573),
        red: const Color(0xFFFF9AA3),
        redSoft: const Color(0x24FF9AA3),
        warn: const Color(0xFFF8CF73),
        warnSoft: const Color(0x24F8CF73),
        previewBg: const Color(0xFF101520),
        capScrim: const Color(0xBD080C14),
        capTarget: const Color(0xFFFFFFFF),
        capSource: const Color(0xFFD4DFEE),
        capDraft: const Color(0xADD4DFEE),
        overlayPill: const Color(0x99081524),
        isDark: true,
        isOled: false,
        isTv: false,
      );
    }
    final lightMarkTint = Color.lerp(scheme.primary, Colors.white, 0.82)!;
    return StudioTranslatePalette(
      bg: const Color(0xFFF4F6FA),
      canvas: const Color(0xFFFFFFFF),
      bar: const Color(0xFFE9EEF7),
      ink: const Color(0xFF11141C),
      dim: const Color(0xFF3F4859),
      sub: const Color(0xFF536179),
      line: const Color(0xFFDFE4EC),
      brand: scheme.primary,
      soft: scheme.secondaryContainer,
      blue: const Color(0xFF235FD0),
      markTint: lightMarkTint,
      red: const Color(0xFFB82838),
      redSoft: const Color(0x1CB82838),
      warn: const Color(0xFF7A5200),
      warnSoft: const Color(0x1A9A6B0A),
      previewBg: const Color(0xFF101520),
      capScrim: const Color(0xBD080C14),
      capTarget: const Color(0xFFFFFFFF),
      capSource: const Color(0xFFD4DFEE),
      capDraft: const Color(0xADD4DFEE),
      overlayPill: const Color(0x99081524),
      isDark: false,
      isOled: false,
      isTv: false,
    );
  }
}

/// Studio Scheme A geometric rounded wireframe icons for live translation.
/// Inactive = clean 2px rounded stroke; active = brand stroke + dedicated
/// [markTint] inner fill (strictly separate from list/pill `--soft`).
enum StudioTranslateGlyph {
  translateCaption,
  aiOffline,
  companionLink,
  transcriptHistory,
  glossaryBook,
  srtExport,
}

class StudioTranslateIcon extends StatelessWidget {
  const StudioTranslateIcon(
    this.glyph, {
    super.key,
    this.size = 20,
    this.active = false,
    this.onVideo = false,
    this.color,
    this.fillTint,
    this.semanticLabel,
  });

  final StudioTranslateGlyph glyph;
  final double size;
  final bool active;
  final bool onVideo;
  final Color? color;
  final Color? fillTint;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final strokeColor =
        color ??
        (onVideo
            ? (active ? const Color(0xFF93BAFF) : Colors.white)
            : (active ? pal.brand : pal.ink));
    final innerFill = active
        ? (fillTint ??
              (onVideo
                  ? const Color(0xFF93BAFF).withValues(alpha: 0.24)
                  : pal.markTint))
        : null;
    final painter = _StudioGlyphPainter(
      glyph: glyph,
      strokeColor: strokeColor,
      fillColor: innerFill,
    );
    final box = SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: painter),
    );
    if (semanticLabel == null) return box;
    return Semantics(label: semanticLabel, child: box);
  }
}

class _StudioGlyphPainter extends CustomPainter {
  const _StudioGlyphPainter({
    required this.glyph,
    required this.strokeColor,
    this.fillColor,
  });

  final StudioTranslateGlyph glyph;
  final Color strokeColor;
  final Color? fillColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24.0;
    final stroke = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = (2.0 * s).clamp(1.3, 2.6)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = fillColor == null
        ? null
        : (Paint()
            ..color = fillColor!
            ..style = PaintingStyle.fill);

    switch (glyph) {
      case StudioTranslateGlyph.translateCaption:
        final rect = RRect.fromRectAndRadius(
          Rect.fromLTWH(2.5 * s, 4.5 * s, 19 * s, 15 * s),
          Radius.circular(3.5 * s),
        );
        if (fill != null) canvas.drawRRect(rect, fill);
        canvas.drawRRect(rect, stroke);
        // Clean bilingual twin bars inside caption frame (never stacked CC+译).
        canvas.drawLine(
          Offset(6.5 * s, 10.2 * s),
          Offset(17.5 * s, 10.2 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(6.5 * s, 14.2 * s),
          Offset(14.2 * s, 14.2 * s),
          stroke,
        );
      case StudioTranslateGlyph.aiOffline:
        final outer = RRect.fromRectAndRadius(
          Rect.fromLTWH(5.5 * s, 5.5 * s, 13 * s, 13 * s),
          Radius.circular(3 * s),
        );
        if (fill != null) canvas.drawRRect(outer, fill);
        canvas.drawRRect(outer, stroke);
        final core = RRect.fromRectAndRadius(
          Rect.fromLTWH(9.5 * s, 9.5 * s, 5 * s, 5 * s),
          Radius.circular(1.2 * s),
        );
        canvas.drawRRect(core, stroke);
        for (final offset in [9.0, 15.0]) {
          canvas.drawLine(
            Offset(offset * s, 2.5 * s),
            Offset(offset * s, 5.5 * s),
            stroke,
          );
          canvas.drawLine(
            Offset(offset * s, 18.5 * s),
            Offset(offset * s, 21.5 * s),
            stroke,
          );
          canvas.drawLine(
            Offset(2.5 * s, offset * s),
            Offset(5.5 * s, offset * s),
            stroke,
          );
          canvas.drawLine(
            Offset(18.5 * s, offset * s),
            Offset(21.5 * s, offset * s),
            stroke,
          );
        }
      case StudioTranslateGlyph.companionLink:
        final screen = RRect.fromRectAndRadius(
          Rect.fromLTWH(3 * s, 5 * s, 13 * s, 10 * s),
          Radius.circular(2.5 * s),
        );
        if (fill != null) canvas.drawRRect(screen, fill);
        canvas.drawRRect(screen, stroke);
        canvas.drawLine(
          Offset(6.5 * s, 18.5 * s),
          Offset(12.5 * s, 18.5 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(9.5 * s, 15 * s),
          Offset(9.5 * s, 18.5 * s),
          stroke,
        );
        // Wireless arcs
        canvas.drawArc(
          Rect.fromCircle(center: Offset(16 * s, 12 * s), radius: 3.5 * s),
          -math.pi / 3,
          2 * math.pi / 3,
          false,
          stroke,
        );
        canvas.drawArc(
          Rect.fromCircle(center: Offset(16 * s, 12 * s), radius: 6.2 * s),
          -math.pi / 3,
          2 * math.pi / 3,
          false,
          stroke,
        );
      case StudioTranslateGlyph.transcriptHistory:
        final doc = RRect.fromRectAndRadius(
          Rect.fromLTWH(4 * s, 3 * s, 16 * s, 18 * s),
          Radius.circular(3 * s),
        );
        if (fill != null) canvas.drawRRect(doc, fill);
        canvas.drawRRect(doc, stroke);
        canvas.drawLine(
          Offset(7.5 * s, 8.2 * s),
          Offset(16.5 * s, 8.2 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(7.5 * s, 12 * s),
          Offset(16.5 * s, 12 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(7.5 * s, 15.8 * s),
          Offset(13 * s, 15.8 * s),
          stroke,
        );
      case StudioTranslateGlyph.glossaryBook:
        final book = RRect.fromRectAndRadius(
          Rect.fromLTWH(4.5 * s, 3 * s, 15 * s, 18 * s),
          Radius.circular(2.8 * s),
        );
        if (fill != null) canvas.drawRRect(book, fill);
        canvas.drawRRect(book, stroke);
        canvas.drawLine(
          Offset(8.5 * s, 3 * s),
          Offset(8.5 * s, 21 * s),
          stroke,
        );
        canvas.drawLine(Offset(11.5 * s, 9 * s), Offset(16 * s, 9 * s), stroke);
        canvas.drawLine(
          Offset(11.5 * s, 13 * s),
          Offset(15.2 * s, 13 * s),
          stroke,
        );
      case StudioTranslateGlyph.srtExport:
        final frame = RRect.fromRectAndRadius(
          Rect.fromLTWH(3 * s, 3.5 * s, 18 * s, 12 * s),
          Radius.circular(2.8 * s),
        );
        if (fill != null) canvas.drawRRect(frame, fill);
        canvas.drawRRect(frame, stroke);
        canvas.drawLine(
          Offset(7 * s, 9.5 * s),
          Offset(17 * s, 9.5 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(12 * s, 15.5 * s),
          Offset(12 * s, 21 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(9 * s, 18.2 * s),
          Offset(12 * s, 21 * s),
          stroke,
        );
        canvas.drawLine(
          Offset(15 * s, 18.2 * s),
          Offset(12 * s, 21 * s),
          stroke,
        );
    }
  }

  @override
  bool shouldRepaint(_StudioGlyphPainter old) =>
      old.glyph != glyph ||
      old.strokeColor != strokeColor ||
      old.fillColor != fillColor;
}

/// Measured player-local coordinate geometry used to place [LiveCaptionOverlay]
/// without colliding with top/bottom controls, Douyin streamer bar, lock
/// button, VOD progress bar, modal drawer, keyboard, or danmaku lanes.
final class CaptionLayoutGeometry {
  const CaptionLayoutGeometry({
    required this.viewport,
    required this.videoContent,
    this.letterboxBottom,
    this.systemInsets = EdgeInsets.zero,
    this.topControls,
    this.bottomControls,
    this.streamerBar,
    this.lockButton,
    this.progressBar,
    this.modalPanel,
    this.keyboard,
    this.statusPill,
  });

  final Rect viewport;
  final Rect videoContent;
  final Rect? letterboxBottom;
  final EdgeInsets systemInsets;
  final Rect? topControls;
  final Rect? bottomControls;
  final Rect? streamerBar;
  final Rect? lockButton;
  final Rect? progressBar;
  final Rect? modalPanel;
  final Rect? keyboard;
  final Rect? statusPill;

  static const double douyinVerticalMinBottomInset = 152.0;

  /// Computes the hard safe rectangle in player-local coordinates.
  /// In Douyin vertical fullscreen (`isDouyinVertical == true`), strictly
  /// enforces `bottomInset = max(152.0, measuredBottomObstruction + 8.0)`
  /// regardless of lock state (no lock-screen downward exception).
  Rect computeSafeRect({
    bool isDouyinVertical = false,
    bool isTelevision = false,
    bool controlsVisible = true,
    bool preferLetterboxBottom = false,
  }) {
    // Use logical viewport dimensions. A fixed 64/36 inset describes only
    // 720p, and would reserve too little on a larger television surface.
    final side = isTelevision ? viewport.width * 0.05 : 12.0;
    final vertical = isTelevision ? viewport.height * 0.05 : 10.0;
    final contentLeft = viewport.left + systemInsets.left;
    final contentRight = viewport.right - systemInsets.right;
    double top = viewport.top + systemInsets.top + vertical;
    double bottomInset = systemInsets.bottom +
        (isTelevision && controlsVisible ? math.max(164.0, vertical) : vertical);

    if (topControls != null) {
      top = math.max(top, topControls!.bottom + 8.0);
    }
    if (statusPill != null && statusPill!.center.dy < viewport.center.dy) {
      top = math.max(top, statusPill!.bottom + 8.0);
    }

    double measuredBottomObstruction = 0.0;
    for (final obstacle in [
      bottomControls,
      streamerBar,
      progressBar,
      keyboard,
    ]) {
      if (obstacle == null) continue;
      final heightFromBottom = (viewport.bottom - obstacle.top).clamp(
        0.0,
        viewport.height,
      );
      measuredBottomObstruction = math.max(
        measuredBottomObstruction,
        heightFromBottom,
      );
    }
    if (measuredBottomObstruction > 0) {
      bottomInset = math.max(bottomInset, measuredBottomObstruction + 8.0);
    }

    if (isDouyinVertical) {
      bottomInset = math.max(
        bottomInset,
        math.max(douyinVerticalMinBottomInset, measuredBottomObstruction + 8.0),
      );
    }

    // Shrink decorative margins only. A wide side sheet may cross the
    // midpoint and a narrow cell may already exclude a rounded edge.
    var hardLeft = contentLeft;
    var hardRight = contentRight;
    for (final obstacle in [lockButton, modalPanel]) {
      if (obstacle == null || !obstacle.overlaps(viewport)) continue;
      if (obstacle.center.dx >= viewport.center.dx) {
        hardRight = math.min(hardRight, obstacle.left - 8.0);
      } else {
        hardLeft = math.max(hardLeft, obstacle.right + 8.0);
      }
    }
    var left = math.max(hardLeft, contentLeft + side);
    var right = math.min(hardRight, contentRight - side);
    if (!isTelevision && right - left < 48) {
      if (hardRight - hardLeft < 48) return Rect.zero;
      left = ((left + right) / 2 - 24).clamp(hardLeft, hardRight - 48).toDouble();
      right = left + 48;
    }

    double bottom = viewport.bottom - bottomInset;

    if (preferLetterboxBottom &&
        !isDouyinVertical &&
        letterboxBottom != null &&
        letterboxBottom!.height >= 56.0 &&
        !controlsVisible) {
      final lbTop = math.max(top, letterboxBottom!.top + 4.0);
      final lbBottom = math.min(
        bottom,
        letterboxBottom!.bottom - 4.0,
      );
      if (lbBottom - lbTop >= 48.0 && right > left + 40.0) {
        return Rect.fromLTRB(left, lbTop, right, lbBottom);
      }
    }

    // P1-13: Strictly preserve hard top/bottom obstruction boundaries.
    // Never relax `top` above a measured top control bar; return Rect.zero when exhausted.
    if (right <= left + 16.0 || bottom <= top + 20.0) {
      return Rect.zero;
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }
}

enum StudioCaptionPhase { draft, stabilized, committed }

enum CaptionDisplayFormat { bilingual, targetOnly, sourceOnly }

enum CaptionPreset { clean, cinema, highContrast, standard }

enum TranslationEngineMode { cloudByok, companion, localOffline }

enum TranslationInputOrigin { autoPreferSubtitle, subtitleOnly, speechOnly }

enum StudioSilenceGateLevel { standard, strictMusic }

enum GuardBannerKind {
  rtfOverload,
  thermalProtection,
  memoryDegraded,
  recordingPreempted,
  budgetExhausted,
  playbackUnsupported,
}

enum OfflineModelPhase {
  notInstalled,
  downloading,
  paused,
  verifying,
  waitingForResource,
  loadingTest,
  ready,
  updating,
  failed,
}

enum StudioRecordingSubtitlePhase {
  idle,
  queued,
  running,
  yieldedForRecording,
  paused,
  resuming,
  completed,
  partialCompleted,
  failed,
  cancelled,
}

final class CaptionCapabilityFlags {
  const CaptionCapabilityFlags({
    this.supportsSource = true,
    this.supportsTarget = true,
    this.supportsBilingual = true,
    this.supportsSpeech = true,
    this.sourceDisabledReason,
    this.targetDisabledReason,
    this.bilingualDisabledReason,
  });

  final bool supportsSource;
  final bool supportsTarget;
  final bool supportsBilingual;
  final bool supportsSpeech;
  final String? sourceDisabledReason;
  final String? targetDisabledReason;
  final String? bilingualDisabledReason;

  bool supportsFormat(CaptionDisplayFormat format) => switch (format) {
    CaptionDisplayFormat.bilingual => supportsBilingual,
    CaptionDisplayFormat.targetOnly => supportsTarget,
    CaptionDisplayFormat.sourceOnly => supportsSource,
  };

  String? disabledReasonFor(CaptionDisplayFormat format) => switch (format) {
    CaptionDisplayFormat.bilingual => bilingualDisabledReason ?? '当前引擎不支持双语对照',
    CaptionDisplayFormat.targetOnly => targetDisabledReason ?? '当前引擎仅输出原文',
    CaptionDisplayFormat.sourceOnly => sourceDisabledReason ?? '端到端直译源不可用',
  };
}

final class CaptionAppearanceConfig {
  const CaptionAppearanceConfig({
    this.format = CaptionDisplayFormat.bilingual,
    this.preset = CaptionPreset.standard,
    this.targetFontSize = 15.0,
    this.sourceFontSize = 12.0,
    this.scrimOpacity = 0.74,
    this.strokeEnabled = true,
    this.targetFirst = true,
    this.preferLetterboxBottom = false,
  });

  final CaptionDisplayFormat format;
  final CaptionPreset preset;
  final double targetFontSize;
  final double sourceFontSize;
  final double scrimOpacity;
  final bool strokeEnabled;
  final bool targetFirst;
  final bool preferLetterboxBottom;

  CaptionAppearanceConfig copyWith({
    CaptionDisplayFormat? format,
    CaptionPreset? preset,
    double? targetFontSize,
    double? sourceFontSize,
    double? scrimOpacity,
    bool? strokeEnabled,
    bool? targetFirst,
    bool? preferLetterboxBottom,
  }) => CaptionAppearanceConfig(
    format: format ?? this.format,
    preset: preset ?? this.preset,
    targetFontSize: targetFontSize ?? this.targetFontSize,
    sourceFontSize: sourceFontSize ?? this.sourceFontSize,
    scrimOpacity: scrimOpacity ?? this.scrimOpacity,
    strokeEnabled: strokeEnabled ?? this.strokeEnabled,
    targetFirst: targetFirst ?? this.targetFirst,
    preferLetterboxBottom: preferLetterboxBottom ?? this.preferLetterboxBottom,
  );
}

/// View model representing a single utterance in [LiveCaptionOverlay].
/// Guarantees no cross-utterance target borrowing in `draft` phase.
final class CaptionLineModel {
  const CaptionLineModel({
    required this.utteranceId,
    required this.phase,
    required this.sourceText,
    this.stablePrefixLength,
    this.targetText,
    this.translationFailed = false,
  });

  final String utteranceId;
  final StudioCaptionPhase phase;
  final String sourceText;
  final int? stablePrefixLength;
  final String? targetText;
  final bool translationFailed;

  /// Effective target text respecting strict R4 anti-mismatch rule:
  /// `draft` phase NEVER displays a target line.
  String? get effectiveTarget {
    if (phase == StudioCaptionPhase.draft || translationFailed) return null;
    final trimmed = targetText?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}

final class TranscriptEntryView {
  const TranscriptEntryView({
    required this.id,
    required this.timestampLabel,
    required this.sourceText,
    this.targetText,
  });

  final String id;
  final String timestampLabel;
  final String sourceText;
  final String? targetText;
}

final class GuardBannerModel {
  const GuardBannerModel({
    required this.kind,
    required this.title,
    required this.message,
    required this.actionLabel,
  });

  final GuardBannerKind kind;
  final String title;
  final String message;
  final String actionLabel;
}

final class OfflineModelItem {
  const OfflineModelItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.diskSizeMb,
    required this.ramEstimateMb,
    required this.metadataNote,
    required this.phase,
    this.progress = 0.0,
    this.downloadedMb = 0.0,
    this.downloadAvailable = true,
    this.inActiveUse = false,
    this.errorReason,
  });

  final String id;
  final String title;
  final String subtitle;
  final double diskSizeMb;
  final double ramEstimateMb;
  final String metadataNote;
  final OfflineModelPhase phase;
  final double progress;
  final double downloadedMb;
  final bool downloadAvailable;
  final bool inActiveUse;
  final String? errorReason;
}

final class CompanionHostView {
  const CompanionHostView({
    required this.id,
    required this.name,
    required this.endpoint,
    required this.acceleratorSummary,
    required this.latencyMs,
    this.connected = false,
    this.configured = false,
  });

  final String id;
  final String name;
  final String endpoint;
  final String acceleratorSummary;
  /// Negative when discovery has only supplied an address.
  final int latencyMs;
  final bool connected;
  final bool configured;

  String get details => latencyMs < 0
      ? acceleratorSummary : '$acceleratorSummary · $latencyMs ms';
}

enum GlossaryScopeView { room, streamer, global }

final class GlossaryItemView {
  const GlossaryItemView({
    required this.id,
    required this.sourceTerm,
    required this.targetTerm,
    required this.languagePairLabel,
    required this.scope,
    required this.note,
  });

  final String id;
  final String sourceTerm;
  final String targetTerm;
  final String languagePairLabel;
  final GlossaryScopeView scope;
  final String note;
}

final class StudioRecordingSubtitleFile {
  const StudioRecordingSubtitleFile({
    required this.fileName,
    required this.succeeded,
    this.error,
  });

  final String fileName;
  final bool succeeded;
  final String? error;
}

final class RecordingSubtitleView {
  const RecordingSubtitleView({
    required this.recordingId,
    required this.phase,
    this.stageLabel = '',
    this.progress = 0.0,
    this.progressTimeLabel = '',
    this.checkpointLabel,
    this.fallbackNotice,
    this.cueCount = 0,
    this.files = const [],
    this.errorReason,
  });

  final String recordingId;
  final StudioRecordingSubtitlePhase phase;
  final String stageLabel;
  final double progress;
  final String progressTimeLabel;
  final String? checkpointLabel;
  final String? fallbackNotice;
  final int cueCount;
  final List<StudioRecordingSubtitleFile> files;
  final String? errorReason;
}
