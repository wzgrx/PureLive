import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/live_caption_overlay.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Non-dismissible guardrail and resource-arbitration banner.
class TranslateGuardBanner extends StatelessWidget {
  /// Creates a guardrail banner.
  const new({required this.model, this.onAction, this.television = false, super.key});

  /// Banner model to render.
  final GuardBannerModel model;

  /// Optional action callback.
  final VoidCallback? onAction;

  /// Whether TV palette should be used.
  final bool television;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context, television: television);
    final (bg, fg, icon) = switch (model.kind) {
      GuardBannerKind.thermalOrRtf ||
      GuardBannerKind.memoryDegraded => (pal.warnSoft, pal.warn, AppIcons.settingsCompatMode),
      GuardBannerKind.budgetExhausted => (pal.redSoft, pal.red, AppIcons.statusError),
      GuardBannerKind.recordingPreempted => (pal.soft, pal.brand, AppIcons.homeRecord),
      GuardBannerKind.playbackUnsupported => (pal.bar, pal.dim, AppIcons.about),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: fg.withValues(alpha: 0.24)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 18, color: fg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  model.title,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: fg, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  model.message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.dim, height: 1.4),
                ),
              ],
            ),
          ),
          if (onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: fg),
              child: Text(model.actionLabel),
            ),
          ],
        ],
      ),
    );
  }
}

/// Thin Riverpod-connected wrapper mounted over player video layers.
/// Returns `SizedBox.shrink()` with zero overhead while translation is OFF.
class RoomCaptionLayer extends ConsumerWidget {
  /// Creates a player-bound live caption layer.
  const new({
    required this.layoutKey,
    this.isDouyinVertical = false,
    this.isTelevision = false,
    this.controlsVisible = true,
    this.locked = false,
    this.suppressed = false,
    this.topObstruction = 0,
    this.bottomObstruction = 0,
    this.onOpenTranscript,
    super.key,
  });

  /// Form-factor key used to persist caption anchor position.
  final String layoutKey;

  /// Whether the active room is Douyin vertical fullscreen.
  final bool isDouyinVertical;

  /// Whether the active surface is Android TV.
  final bool isTelevision;

  /// Whether player chrome bars are currently shown.
  final bool controlsVisible;

  /// Whether screen lock is engaged.
  final bool locked;

  /// Suppresses live caption display while reconnecting, loading, offline, or failed.
  final bool suppressed;

  /// Measured top control bar height when visible.
  final double topObstruction;

  /// Measured bottom control/streamer bar height.
  final double bottomObstruction;

  /// Optional callback when narrow-viewport fallback requests transcript drawer.
  final VoidCallback? onOpenTranscript;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(translationHostProvider);
    final isLandscape = layoutKey == 'landscape' || MediaQuery.orientationOf(context) == Orientation.landscape;
    if (host.isLandscapeViewport != isLandscape) {
      WidgetsBinding.instance.addPostFrameCallback((_) => host.updateViewportOrientation(isLandscape: isLandscape));
    }
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        if (!host.preferences.enabled && !host.positionEditing) return const SizedBox.shrink();
        if (suppressed && !host.positionEditing) return const SizedBox.shrink();
        final entry = host.activeCaption;
        if (entry == null && !host.positionEditing) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (context, constraints) {
            final viewport = Offset.zero & constraints.biggest;
            final geometry = CaptionLayoutGeometry(
              viewport: viewport,
              videoContent: viewport,
              topControls: topObstruction > 0 ? Rect.fromLTWH(0, 0, viewport.width, topObstruction) : null,
              bottomControls: bottomObstruction > 0
                  ? Rect.fromLTWH(0, viewport.height - bottomObstruction, viewport.width, bottomObstruction)
                  : null,
            );
            return LiveCaptionOverlay(
              enabled: true,
              geometry: geometry,
              appearance: CaptionAppearanceConfig.fromPreferences(
                host.preferences,
                isLandscape: isLandscape,
                hasCustomFont: host.customFontPath.isNotEmpty,
              ),
              caption: entry == null ? null : CaptionLineModel.fromEntry(entry),
              playbackClockSynced: host.isPlaybackClockSynced,
              isDouyinVertical: isDouyinVertical,
              isTelevision: isTelevision,
              controlsVisible: controlsVisible,
              locked: locked,
              editing: host.positionEditing,
              anchor: host.captionAnchorFor(layoutKey),
              onAnchorChanged: (offset) => host.saveCaptionAnchor(layoutKey, offset),
              onEditComplete: () => host.setPositionEditing(editing: false),
              onEditCancel: () => host.setPositionEditing(editing: false),
              onOpenTranscript: onOpenTranscript,
            );
          },
        );
      },
    );
  }
}

/// Subtle read-only translated sidecar line rendered underneath chat or SuperChat text
/// without mutating original message objects.
/// Compact inline `译` pill used when chat translation is flipped above original text.
class ChatTranslationBadge extends StatelessWidget {
  /// Creates a compact inline badge.
  const new({this.ink, super.key});

  /// Optional override accent color.
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final color = ink ?? Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(right: 5),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(4)),
      child: Text(
        '译',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}

/// Subtle secondary original-text sidecar shown underneath when translation is flipped on top.
class ChatOriginalNote extends StatelessWidget {
  /// Creates a muted secondary original-text note.
  const new({required this.child, this.ink, super.key});

  /// Rendered original message widget (preserving platform emotes).
  final Widget child;

  /// Optional override ink color (e.g., SuperChat ink).
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = ink ?? cs.onSurfaceVariant;
    return Padding(
      key: const ValueKey('chat-original-sidecar'),
      padding: const EdgeInsets.only(top: 3, left: 6),
      child: Container(
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: color.withValues(alpha: 0.35), width: 2)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 2, right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(4)),
              child: Text(
                '原',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(fontWeight: FontWeight.w600, color: color.withValues(alpha: 0.85)),
              ),
            ),
            Expanded(
              child: DefaultTextStyle.merge(
                style: TextStyle(color: color.withValues(alpha: 0.78)),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Subtle read-only translated sidecar line rendered underneath or above chat/SuperChat text.
class ChatTranslationNote extends StatelessWidget {
  /// Creates a read-only sidecar translation note.
  const new({required this.text, this.ink, this.fontSize = 12, this.emphasized = false, super.key});

  /// Translated sidecar text.
  final String text;

  /// Optional override ink color (e.g., high-contrast ink on SuperChat card).
  final Color? ink;

  /// Font size matching chat density.
  final double fontSize;

  /// Whether rendered as the primary top line (flipped order).
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = ink ?? cs.primary;
    return Padding(
      key: const ValueKey('chat-translation-sidecar'),
      padding: emphasized ? const EdgeInsets.only(bottom: 3) : const EdgeInsets.only(top: 3, left: 6),
      child: Container(
        padding: const EdgeInsets.only(left: 8),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: color.withValues(alpha: emphasized ? 0.65 : 0.45), width: 2),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: ChatTranslationBadge(ink: color),
            ),
            Expanded(
              child: Text(
                text,
                softWrap: true,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.38,
                  fontWeight: emphasized ? FontWeight.w600 : FontWeight.w400,
                  color: color.withValues(alpha: emphasized ? 1.0 : 0.92),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Decoupled post-recording bilingual `.srt` card section rendered inside saved
/// recording cards without touching video recording status or FFmpeg parameters.
class RecordingSubtitleCardSection extends StatelessWidget {
  /// Creates a decoupled recording subtitle export section.
  const new({required this.job, this.onStartExport, super.key});

  /// Current export job state (null when idle).
  final RecordingSubtitleJobState? job;

  /// Triggers bilingual `.srt` post-processing export.
  final VoidCallback? onStartExport;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final current = job;
    if (current == null || current.phase == RecordingSubtitlePhase.idle) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
        child: Row(
          children: [
            Icon(AppIcons.localOverlay, size: 16, color: pal.brand),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '可独立生成双语 .srt 字幕（不影响成片）',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
              ),
            ),
            if (onStartExport != null)
              TextButton(
                key: const ValueKey('recorder-export-srt'),
                onPressed: onStartExport,
                child: const Text('生成字幕'),
              ),
          ],
        ),
      );
    }

    final (label, fg) = switch (current.phase) {
      RecordingSubtitlePhase.queued => ('等待录制空闲', pal.dim),
      RecordingSubtitlePhase.running ||
      RecordingSubtitlePhase.resuming => ('生成双语字幕 ${(current.progress * 100).round()}%', pal.brand),
      RecordingSubtitlePhase.paused => ('字幕导出已暂停', pal.dim),
      RecordingSubtitlePhase.preempted => ('新录制已抢占 · 等待恢复', pal.warn),
      RecordingSubtitlePhase.completed => ('已生成双语 .srt 字幕', pal.brand),
      RecordingSubtitlePhase.partialCompleted => ('部分字幕已生成', pal.warn),
      RecordingSubtitlePhase.failed => ('字幕生成失败 · 成片完好', pal.red),
      RecordingSubtitlePhase.cancelled => ('已取消字幕导出', pal.sub),
      RecordingSubtitlePhase.idle => ('', pal.sub),
    };

    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.line.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Icon(AppIcons.localOverlay, size: 16, color: fg),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: fg),
            ),
          ),
          if (onStartExport != null &&
              (current.phase == RecordingSubtitlePhase.failed ||
                  current.phase == RecordingSubtitlePhase.partialCompleted))
            TextButton(onPressed: onStartExport, child: const Text('重试')),
        ],
      ),
    );
  }
}
