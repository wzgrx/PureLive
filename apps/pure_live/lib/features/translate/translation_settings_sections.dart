import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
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
              child: Builder(
                builder: (_) {
                  final showTarget =
                      sample.effectiveTarget != null && prefs.displayMode != TranslationDisplayMode.sourceOnly;
                  final showSource =
                      prefs.displayMode != TranslationDisplayMode.targetOnly || _phase == CaptionPhase.draft;
                  final targetLine = showTarget
                      ? Text(
                          sample.effectiveTarget!,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: prefs.targetFontSize,
                            height: 1.36,
                            fontWeight: _phase == CaptionPhase.committed ? FontWeight.w600 : FontWeight.w400,
                            color: _phase == CaptionPhase.committed
                                ? pal.capTarget
                                : pal.capTarget.withValues(alpha: 0.9),
                            shadows: shadows,
                          ),
                        )
                      : null;
                  final sourceLine = showSource
                      ? Text(
                          sample.sourceText,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: prefs.sourceFontSize,
                            height: 1.32,
                            color: _phase == CaptionPhase.draft ? pal.capDraft : pal.capSource,
                            shadows: shadows,
                          ),
                        )
                      : null;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: prefs.targetOnTop
                        ? [?targetLine, if (showTarget && showSource) const SizedBox(height: 3), ?sourceLine]
                        : [?sourceLine, if (showTarget && showSource) const SizedBox(height: 3), ?targetLine],
                  );
                },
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
          const SizedBox(height: 8),
          Text(
            '译文 ${prefs.targetFontSize.round()}sp · 原文 ${prefs.sourceFontSize.round()}sp · 底衬 ${(prefs.scrimOpacity * 100).round()}% · ${prefs.targetOnTop ? '译文在上' : '原文在上'} · ${prefs.strokeEnabled ? '描边开' : '描边关'}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(color: pal.sub, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ],
      ),
    );
  }
}

typedef _TranslationTrial = ({bool ok, String translated, int latencyMs, String engine, String error});

/// Interactive end-to-end translation using the selected real engine.
class TranslationPlaygroundCard extends StatefulWidget {
  /// Creates the compact device translation playground.
  const new({required this.host, super.key});

  /// Host whose quickTranslate API performs the actual request.
  final TranslationHost host;

  @override
  State<TranslationPlaygroundCard> createState() => _TranslationPlaygroundCardState();
}

class _TranslationPlaygroundCardState extends State<TranslationPlaygroundCard> {
  final TextEditingController _text = TextEditingController(text: '配信ありがとう！');
  _TranslationTrial? _result;
  Object? _resultConfig;
  bool _busy = false;

  Object get _config => (
    widget.host,
    widget.host.preferences.mode,
    widget.host.cloudSelection,
    widget.host.companionHost,
    widget.host.preferences.sourceLanguage,
    widget.host.preferences.targetLanguage,
    widget.host.preferences.glossaryRevision,
    widget.host.maskedApiKey,
    _text.text,
  );

  Future<void> _translate() async {
    if (_busy || _text.text.trim().isEmpty) return;
    final config = _config;
    setState(() {
      _busy = true;
      _result = null;
    });
    try {
      final result = await widget.host.quickTranslate(_text.text);
      if (!mounted || config != _config) return;
      setState(() {
        _result = result;
        _resultConfig = config;
      });
    } on Object catch (error) {
      if (!mounted || config != _config) return;
      setState(() {
        _result = (
          ok: false,
          translated: '',
          latencyMs: 0,
          engine: translationEngineLabel(widget.host),
          error: TranslationSyncIsolation.redactDiagnostic(error.toString()),
        );
        _resultConfig = config;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final result = _resultConfig == _config ? _result : null;
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text('真机试译测试台', style: Theme.of(context).textTheme.titleMedium),
            Text('当前引擎 · ${translationEngineLabel(widget.host)}', style: Theme.of(context).textTheme.bodySmall),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final sample in const [('日语', '配信ありがとう！'), ('韩语', '오늘 방송 재밌다!'), ('英语', 'Welcome to the stream!')])
                  ActionChip(
                    label: Text('${sample.$1}: ${sample.$2}'),
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                            _text.text = sample.$2;
                            _result = null;
                          }),
                  ),
              ],
            ),
            TextField(
              controller: _text,
              minLines: 1,
              maxLines: 3,
              onChanged: (_) => setState(() => _result = null),
              decoration: const InputDecoration(labelText: '输入要试译的文本', border: OutlineInputBorder()),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy || _text.text.trim().isEmpty ? null : () => unawaited(_translate()),
                icon: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(AppIcons.settingsLanguage, size: 18),
                label: Text(_busy ? '试译中…' : '立即试译'),
              ),
            ),
            if (result != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: result.ok ? scheme.secondaryContainer : scheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 6,
                  children: [
                    SelectableText(
                      result.ok ? result.translated : result.error,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: result.ok ? scheme.onSecondaryContainer : scheme.onErrorContainer),
                    ),
                    Text('${result.engine} · ${result.latencyMs} ms', style: Theme.of(context).textTheme.labelSmall),
                  ],
                ),
              ),
          ],
        ),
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
