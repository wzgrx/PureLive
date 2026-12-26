import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Pure `#101520` caption preview stage with outside 3-state progressive chips
/// (`已定稿` / `稳定预览` / `草稿中`).
class TranslationPreviewBanner extends StatefulWidget {
  /// Creates a live preview stage driven by [preferences].
  const new({required this.preferences, super.key});

  /// Active translation preferences governing font size, scrim, and stroke.
  final TranslationPreferences preferences;

  @override
  State<TranslationPreviewBanner> createState() => _TranslationPreviewBannerState();
}

class _TranslationPreviewBannerState extends State<TranslationPreviewBanner> {
  CaptionPhase _phase = CaptionPhase.committed;

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final prefs = widget.preferences;
    final sample = switch (_phase) {
      CaptionPhase.draft => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: CaptionPhase.draft,
        sourceText: '오늘 방송에 와 주셔서…',
      ),
      CaptionPhase.stabilized => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: CaptionPhase.stabilized,
        sourceText: '오늘 방송에 와 주셔서 감사…',
        stablePrefixLength: 14,
        targetText: '感谢大家来看今天的直播……',
      ),
      CaptionPhase.committed => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: CaptionPhase.committed,
        sourceText: '오늘 방송에 와 주셔서 감사합니다!',
        targetText: '感谢大家来看今天的直播！',
      ),
    };
    final shadows = prefs.strokeEnabled ? CaptionOverlayColors.previewShadow : null;

    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Container(
            key: const ValueKey('translate-preview-canvas'),
            constraints: const BoxConstraints(minHeight: 124),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
            decoration: BoxDecoration(
              color: pal.previewBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: pal.line.withValues(alpha: 0.55)),
            ),
            alignment: Alignment.center,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: CaptionOverlayColors.scrimBase.withValues(alpha: prefs.scrimOpacity.clamp(0.0, 0.96)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (sample.effectiveTarget != null && prefs.displayMode != TranslationDisplayMode.sourceOnly)
                    Text(
                      sample.effectiveTarget!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: prefs.targetFontSize,
                        height: 1.36,
                        fontWeight: _phase == CaptionPhase.committed ? FontWeight.w600 : FontWeight.w400,
                        color: _phase == CaptionPhase.committed ? pal.capTarget : pal.capTarget.withValues(alpha: 0.9),
                        shadows: shadows,
                      ),
                    ),
                  if (sample.effectiveTarget != null && prefs.displayMode == TranslationDisplayMode.bilingual)
                    const SizedBox(height: 3),
                  if (prefs.displayMode != TranslationDisplayMode.targetOnly || _phase == CaptionPhase.draft)
                    Text(
                      sample.sourceText,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: prefs.sourceFontSize,
                        height: 1.32,
                        color: _phase == CaptionPhase.draft ? pal.capDraft : pal.capSource,
                        shadows: shadows,
                      ),
                    ),
                ],
              ),
            ),
          ),
          Row(
            spacing: 8,
            children: [
              for (final opt in const [
                (CaptionPhase.committed, '已定稿'),
                (CaptionPhase.stabilized, '稳定预览'),
                (CaptionPhase.draft, '草稿中'),
              ])
                Expanded(
                  child: Material(
                    color: _phase == opt.$1 ? pal.soft : pal.bar,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      key: ValueKey('preview-chip-${opt.$1.name}'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _phase = opt.$1),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 40),
                        child: Center(
                          child: Text(
                            opt.$2,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: _phase == opt.$1 ? FontWeight.w600 : FontWeight.w400,
                              color: _phase == opt.$1 ? pal.brand : pal.dim,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows the 7-category bidirectional WebDAV & LAN isolation rule details dialog.
Future<void> showTranslationIsolationDialog(BuildContext context) {
  final pal = StudioTranslatePalette.of(context);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('translation-isolation-dialog'),
      title: const Text('WebDAV 与局域网 7 类双向隔离'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '导出与恢复导入双向拦截：即使开启「敏感数据备份」，以下 5 类本机凭据与模型资产也永久禁止同步，导入时自动过滤。',
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: pal.dim, height: 1.45),
            ),
            const SizedBox(height: 12),
            for (final rule in TranslationSyncIsolation.rules)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      rule.isPermanentlyBlocked ? AppIcons.banned : AppIcons.checkPassed,
                      size: 18,
                      color: rule.isPermanentlyBlocked ? pal.red : pal.brand,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(rule.label, style: Theme.of(ctx).textTheme.bodyMedium?.copyWith(color: pal.ink)),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      rule.isPermanentlyBlocked ? '双向禁止' : '允许同步',
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: rule.isPermanentlyBlocked ? pal.red : pal.brand,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('知道了'))],
    ),
  );
}
