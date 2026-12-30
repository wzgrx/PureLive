import 'dart:async';

import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/translate/translation_engine_status.dart';
import 'package:pure_live/shared/translate/live_caption_overlay.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';
import 'package:pure_live/shared/translate/translation_widgets.dart';

/// Live WYSIWYG caption + chat/danmaku preview stage supporting dark/bright/OLED backdrops,
/// portrait/landscape display preview, and 3-state progressive chips (`已定稿` / `稳定预览` / `草稿中`).
/// Designed to stay fixed/pinned at the top of `TranslationSettingsPage` inside a [RepaintBoundary]
/// so scrolling and slider adjustments below update at 120fps with zero jank.
class TranslationPreviewBanner extends StatefulWidget {
  /// Creates a live preview stage driven by [preferences].
  const new({
    required this.preferences,
    this.hasCustomFont = false,
    this.anchorY = 1.0,
    this.pinned = false,
    this.collapsed = false,
    this.onToggleCollapsed,
    this.landscapePreview,
    this.onLandscapePreviewChanged,
    super.key,
  });

  /// Active (or live-draft) translation preferences governing font, colors, stroke, glow, and layout.
  final TranslationPreferences preferences;

  /// Whether a local custom font file has been loaded.
  final bool hasCustomFont;

  /// Live vertical anchor (`0..1`) reflected via subtle position alignment inside the preview stage.
  final double anchorY;

  /// When true, uses compact pinned-header chrome so the scrollable settings below get maximum room.
  final bool pinned;

  /// When true, collapses the stage to a 1-line summary bar with an expand button.
  final bool collapsed;

  /// Optional callback for toggling collapsed state in pinned header mode.
  final VoidCallback? onToggleCollapsed;

  /// Optional controlled orientation preview state (`false` = Portrait Zone 1+2, `true` = Landscape Zone 3+4).
  final bool? landscapePreview;

  /// Optional callback invoked when the user flips Portrait/Landscape preview in the header.
  final ValueChanged<bool>? onLandscapePreviewChanged;

  @override
  State<TranslationPreviewBanner> createState() => _TranslationPreviewBannerState();
}

class _TranslationPreviewBannerState extends State<TranslationPreviewBanner> {
  CaptionPhase _phase = CaptionPhase.committed;
  int _backdrop = 0; // 0 = dark cinema, 1 = bright gameplay gradient, 2 = OLED black
  bool _internalLandscape = false;

  bool get _previewLandscape => widget.landscapePreview ?? _internalLandscape;

  void _toggleOrientation() {
    final next = !_previewLandscape;
    if (widget.onLandscapePreviewChanged != null) {
      widget.onLandscapePreviewChanged!(next);
    } else {
      setState(() => _internalLandscape = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = StudioTranslatePalette.of(context);
    final prefs = widget.preferences;
    final app = CaptionAppearanceConfig.fromPreferences(
      prefs,
      hasCustomFont: widget.hasCustomFont,
      isLandscape: _previewLandscape,
    );
    final scheme = Theme.of(context).colorScheme;
    final verticalAlign = (widget.anchorY.clamp(0.0, 1.0) * 2.0) - 1.0;

    if (widget.collapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Icon(AppIcons.localOverlay, size: 16, color: pal.brand),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '实时预览已收起 · 译 ${prefs.targetFontSize.round()}sp · 原 ${prefs.sourceFontSize.round()}sp',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
              ),
            ),
            TextButton.icon(
              key: const ValueKey('translate-preview-toggle-collapse'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              onPressed: widget.onToggleCollapsed,
              icon: const Icon(AppIcons.dropDown, size: 16),
              label: const Text('展开预览'),
            ),
          ],
        ),
      );
    }

    final sample = switch (_phase) {
      CaptionPhase.draft => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: CaptionPhase.draft,
        sourceText: 'So basically the edge of the map…',
      ),
      CaptionPhase.stabilized => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: CaptionPhase.stabilized,
        sourceText: 'So basically the edge of the map, right at the bottom…',
        stablePrefixLength: 32,
        targetText: '基本上地图的边缘、最底部这里……',
      ),
      CaptionPhase.committed => const CaptionLineModel(
        utteranceId: 'preview-1',
        phase: CaptionPhase.committed,
        sourceText: 'So basically the edge of the map is going to be downtown!',
        targetText: '基本上地图的边缘这里会是市中心区域！',
      ),
    };
    final targetInk = app.targetTextColor ?? pal.capTarget;
    final sourceInk = app.sourceTextColor ?? pal.capSource;
    final scrimBase = app.scrimColor ?? CaptionOverlayColors.scrimBase;
    final crossAlign = switch (app.horizontalAlign) {
      TextAlign.left || TextAlign.start => CrossAxisAlignment.start,
      TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
      _ => CrossAxisAlignment.center,
    };

    return Padding(
      padding: widget.pinned ? const EdgeInsets.fromLTRB(14, 8, 14, 8) : const EdgeInsets.only(top: 6, bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: widget.pinned ? 6 : 10,
        children: [
          if (widget.pinned)
            Row(
              children: [
                Icon(AppIcons.localOverlay, size: 15, color: pal.brand),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '固定实时预览 · 译 ${prefs.targetFontSize.round()}sp / 原 ${prefs.sourceFontSize.round()}sp',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: pal.sub,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                InkWell(
                  key: const ValueKey('translate-preview-orientation-toggle'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: _toggleOrientation,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(color: pal.soft, borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      _previewLandscape ? '横屏预览（区3+4）' : '竖屏预览（区1+2）',
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: pal.brand, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => _backdrop = (_backdrop + 1) % 3),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    child: Text(switch (_backdrop) {
                      1 => '明亮',
                      2 => '纯黑',
                      _ => '深蓝',
                    }, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: pal.sub)),
                  ),
                ),
                if (widget.onToggleCollapsed != null)
                  InkWell(
                    key: const ValueKey('translate-preview-toggle-collapse'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: widget.onToggleCollapsed,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      child: Text('收起', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: pal.sub)),
                    ),
                  ),
              ],
            ),
          Container(
            key: const ValueKey('translate-preview-canvas'),
            constraints: BoxConstraints(minHeight: widget.pinned ? (_previewLandscape ? 116 : 92) : 136),
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: widget.pinned ? 8 : 12),
            decoration: BoxDecoration(
              color: _backdrop == 2 ? CaptionOverlayColors.previewOledBg : pal.previewBg,
              gradient: _backdrop == 1
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        CaptionOverlayColors.previewBrightStart,
                        CaptionOverlayColors.previewBrightMid,
                        CaptionOverlayColors.previewBrightEnd,
                      ],
                    )
                  : null,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: pal.line.withValues(alpha: 0.55)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 6,
              children: [
                if (_previewLandscape) _buildLandscapeDanmakuPreview(context, prefs),
                Align(
                  alignment: Alignment(0, verticalAlign.clamp(-0.65, 0.65)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: scrimBase.withValues(alpha: app.scrimOpacity.clamp(0.0, 1.0)),
                      borderRadius: BorderRadius.circular(app.cornerRadius.clamp(0.0, 20.0)),
                    ),
                    child: Builder(
                      builder: (_) {
                        final showTarget =
                            sample.effectiveTarget != null && app.displayMode != TranslationDisplayMode.sourceOnly;
                        final showSource =
                            app.displayMode != TranslationDisplayMode.targetOnly && sample.sourceText.trim().isNotEmpty;
                        final targetLine = showTarget
                            ? StyledCaptionText(
                                text: sample.effectiveTarget!,
                                appearance: app,
                                maxLines: app.maxLines,
                                textAlign: app.horizontalAlign,
                                style: TextStyle(
                                  fontFamily: app.fontFamily,
                                  fontSize: app.targetFontSize,
                                  height: 1.32,
                                  fontWeight: _phase == CaptionPhase.committed ? app.fontWeight : FontWeight.w400,
                                  color: _phase == CaptionPhase.committed
                                      ? targetInk
                                      : targetInk.withValues(alpha: 0.9),
                                ),
                              )
                            : null;
                        final sourceLine = showSource
                            ? StyledCaptionText(
                                text: sample.sourceText,
                                appearance: app,
                                maxLines: app.maxLines,
                                textAlign: app.horizontalAlign,
                                stablePrefixLength: _phase == CaptionPhase.stabilized
                                    ? sample.stablePrefixLength
                                    : null,
                                unstableTailColor: pal.capDraft,
                                style: TextStyle(
                                  fontFamily: app.fontFamily,
                                  fontSize: app.sourceFontSize,
                                  height: 1.28,
                                  color: _phase == CaptionPhase.draft ? pal.capDraft : sourceInk,
                                ),
                              )
                            : null;
                        if (targetLine == null && sourceLine == null) {
                          return Text(
                            '仅译文模式 · 等待译文就绪',
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(color: pal.capDraft),
                          );
                        }
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: crossAlign,
                          children: app.targetFirst
                              ? [?targetLine, if (showTarget && showSource) const SizedBox(height: 2), ?sourceLine]
                              : [?sourceLine, if (showTarget && showSource) const SizedBox(height: 2), ?targetLine],
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Live chat & danmaku zone preview (Portrait Zone 2 below video; Landscape summarizes Zone 3+4).
          if (!_previewLandscape)
            Container(
              key: const ValueKey('settings-chat-order-preview'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _buildChatPreviewLines(context, prefs),
              ),
            ),
          Row(
            spacing: 6,
            children: [
              for (final opt in const [
                (CaptionPhase.committed, '已定稿'),
                (CaptionPhase.stabilized, '稳定预览'),
                (CaptionPhase.draft, '草稿中'),
              ])
                Expanded(
                  child: Material(
                    color: _phase == opt.$1 ? pal.soft : pal.bar,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      key: ValueKey('preview-chip-${opt.$1.name}'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _phase = opt.$1),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: widget.pinned ? 30 : 36),
                        child: Center(
                          child: Text(
                            opt.$2,
                            style: Theme.of(context).textTheme.labelMedium?.copyWith(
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
          if (!widget.pinned)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '译 ${prefs.targetFontSize.round()}sp · 原 ${prefs.sourceFontSize.round()}sp · 底衬 ${(prefs.scrimOpacity * 100).round()}% · ${prefs.glowEnabled ? '发光开' : '发光关'} · ${prefs.captionMaxLines}行',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: pal.sub, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  onPressed: () => setState(() => _backdrop = (_backdrop + 1) % 3),
                  child: Text(switch (_backdrop) {
                    1 => '明亮画面',
                    2 => '纯黑背景',
                    _ => '深蓝影院',
                  }),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildLandscapeDanmakuPreview(BuildContext context, TranslationPreferences prefs) {
    final theme = Theme.of(context);
    final mode = prefs.danmakuDisplayMode;
    final targetTop = prefs.effectiveDanmakuTargetOnTop;
    final primaryStyle = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w600,
      color: OnVideoColors.foreground,
      height: 1.2,
      shadows: const [Shadow(blurRadius: 3)],
    );
    final subStyle = theme.textTheme.labelSmall?.copyWith(
      color: OnVideoColors.secondary,
      height: 1.15,
      shadows: const [Shadow(blurRadius: 3)],
    );
    return Container(
      key: const ValueKey('settings-landscape-danmaku-preview'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: OnVideoColors.ground.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: OnVideoColors.foreground.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text('飘屏弹幕', style: theme.textTheme.labelSmall?.copyWith(color: OnVideoColors.secondary)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: switch (mode) {
              TranslationDisplayMode.sourceOnly => Text(
                'Insane clutch play right there!',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: primaryStyle,
              ),
              TranslationDisplayMode.targetOnly => Text(
                '这波残局操作太秀了！',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: primaryStyle,
              ),
              TranslationDisplayMode.bilingual => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: targetTop
                    ? [
                        Text('这波残局操作太秀了！', maxLines: 1, overflow: TextOverflow.ellipsis, style: primaryStyle),
                        Text(
                          'Insane clutch play right there!',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subStyle,
                        ),
                      ]
                    : [
                        Text(
                          'Insane clutch play right there!',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: primaryStyle,
                        ),
                        Text('这波残局操作太秀了！', maxLines: 1, overflow: TextOverflow.ellipsis, style: subStyle),
                      ],
              ),
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _buildChatPreviewLines(BuildContext context, TranslationPreferences prefs) {
    final theme = Theme.of(context);
    final nameStyle = theme.textTheme.labelSmall?.copyWith(
      fontWeight: FontWeight.w600,
      color: theme.colorScheme.primary,
    );
    final mainStyle = theme.textTheme.bodySmall;
    final subStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    if (prefs.chatDisplayMode == TranslationDisplayMode.sourceOnly) {
      return [
        Row(
          children: [
            Text('弹幕 · ', style: nameStyle),
            Expanded(
              child: Text(
                'Insane clutch play right there!',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mainStyle,
              ),
            ),
          ],
        ),
      ];
    }
    if (prefs.chatDisplayMode == TranslationDisplayMode.targetOnly) {
      return [
        Row(
          children: [
            Text('弹幕 · ', style: nameStyle),
            const ChatTranslationBadge(),
            Expanded(
              child: Text('这波残局操作太秀了！', maxLines: 1, overflow: TextOverflow.ellipsis, style: mainStyle),
            ),
          ],
        ),
      ];
    }
    return prefs.chatTargetOnTop
        ? [
            Row(
              children: [
                Text('弹幕 · ', style: nameStyle),
                const ChatTranslationBadge(),
                Expanded(
                  child: Text('这波残局操作太秀了！', maxLines: 1, overflow: TextOverflow.ellipsis, style: mainStyle),
                ),
              ],
            ),
            ChatOriginalNote(
              child: Text(
                'Insane clutch play right there!',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: subStyle,
              ),
            ),
          ]
        : [
            Row(
              children: [
                Text('弹幕 · ', style: nameStyle),
                Expanded(
                  child: Text(
                    'Insane clutch play right there!',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: mainStyle,
                  ),
                ),
              ],
            ),
            const ChatTranslationNote(text: '这波残局操作太秀了！'),
          ];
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
  int _resultLoadMs = 0;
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
        _resultLoadMs = widget.host.lastQuickTranslateLoadMs ?? 0;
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
                    Text(
                      _resultLoadMs > 0
                          ? '${result.engine} · 推理 ${result.latencyMs} ms（首次加载模型 ${(_resultLoadMs / 1000).toStringAsFixed(1)} s）'
                          : '${result.engine} · ${result.latencyMs} ms',
                      style: Theme.of(context).textTheme.labelSmall?.tabular,
                    ),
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
