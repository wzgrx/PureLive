import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_display_zones_card.dart';
import 'package:pure_live/shared/translate/translation_host.dart';

/// Curated color swatches for subtitle typography, scrims, strokes, and neon glow.
abstract final class SubtitleColorSwatches {
  /// Translated caption ink presets.
  static const List<(int, String)> targetColors = [
    (0xFFFFFFFF, '纯白'),
    (0xFFFFE066, '电影黄'),
    (0xFF67E8F9, '霓虹青'),
    (0xFF86EFAC, '薄荷绿'),
    (0xFFFDA4AF, '珊瑚粉'),
    (0xFF93C5FD, '冰川蓝'),
  ];

  /// Source caption ink presets.
  static const List<(int, String)> sourceColors = [
    (0xFFE2E8F0, '柔白'),
    (0xFFCBD5E1, '银灰'),
    (0xFFFDE68A, '浅金'),
    (0xFFA5F3FC, '冰青'),
    (0xFFFFFFFF, '纯白'),
  ];

  /// Caption scrim base color presets.
  static const List<(int, String)> scrimColors = [
    (0xFF0A0F1A, '深海黑'),
    (0xFF000000, '纯黑'),
    (0xFF1E293B, '碳灰'),
    (0xFF1A1033, '暗夜紫'),
  ];

  /// Text outline stroke color presets.
  static const List<(int, String)> strokeColors = [
    (0xFF000000, '纯黑'),
    (0xFF0F172A, '深蓝黑'),
    (0xFF1E3A8A, '深海蓝'),
    (0xFF4C1D95, '深紫'),
    (0xFF78350F, '深琥珀'),
  ];

  /// Neon / soft bloom glow color presets.
  static const List<(int, String)> glowColors = [
    (0xFF38BDF8, '电光青'),
    (0xFFF472B6, '赛博粉'),
    (0xFFFBBF24, '暖金光'),
    (0xFF34D399, '翡翠绿'),
    (0xFFA78BFA, '星云紫'),
    (0xFFFFFFFF, '纯白柔光'),
  ];
}

/// Compact swatch row for picking ARGB colors cleanly on mobile and desktop.
/// Uses zero-animation [DecoratedBox] circles to keep 120fps scroll performance.
class SubtitleColorSwatchRow extends StatelessWidget {
  /// Creates a color swatch selector row.
  const new({
    required this.label,
    required this.selectedArgb,
    required this.swatches,
    required this.onSelected,
    super.key,
  });

  /// Row heading label.
  final String label;

  /// Currently selected ARGB integer color.
  final int selectedArgb;

  /// Swatch list as `(argb, label)` tuples.
  final List<(int, String)> swatches;

  /// Callback when a color is tapped.
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            for (final (argb, name) in swatches)
              Tooltip(
                message: name,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelected(argb),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(argb),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selectedArgb == argb ? cs.primary : cs.outlineVariant,
                            width: selectedArgb == argb ? 2.8 : 1.2,
                          ),
                        ),
                        child: SizedBox(
                          width: 30,
                          height: 30,
                          child: selectedArgb == argb
                              ? Icon(
                                  AppIcons.selected,
                                  size: 16,
                                  color: Color(argb).computeLuminance() > 0.55
                                      ? CaptionOverlayColors.swatchDarkCheck
                                      : CaptionOverlayColors.swatchLightCheck,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Full advanced subtitle & danmaku appearance controls rendered inside the translation settings page.
class SubtitleAdvancedStyleSection extends StatelessWidget {
  /// Creates the advanced subtitle styling section.
  const new({
    required this.host,
    required this.prefs,
    this.anchorY,
    this.onPreviewChanged,
    this.onCommit,
    this.onAnchorPreviewChanged,
    this.onAnchorCommit,
    this.onZoneOrientationFocused,
    super.key,
  });

  /// Active translation host.
  final TranslationHost host;

  /// Current (or live-draft) portable preferences.
  final TranslationPreferences prefs;

  /// Optional live-draft vertical anchor ratio (`0..1`) during slider drag.
  final double? anchorY;

  /// In-memory preview callback fired during continuous slider drags (zero disk I/O).
  final ValueChanged<TranslationPreferences>? onPreviewChanged;

  /// Persistent commit callback fired on discrete taps and slider drag end.
  final ValueChanged<TranslationPreferences>? onCommit;

  /// In-memory anchor preview callback fired while dragging vertical position slider.
  final ValueChanged<double>? onAnchorPreviewChanged;

  /// Persistent anchor commit callback fired on drag end or preset tap.
  final ValueChanged<double>? onAnchorCommit;

  /// Optional callback syncing the fixed live preview orientation when editing a display zone.
  final ValueChanged<bool>? onZoneOrientationFocused;

  void _preview(TranslationPreferences next) {
    if (onPreviewChanged != null) {
      onPreviewChanged!(next);
    } else {
      unawaited(host.updatePreferences(next));
    }
  }

  void _commit(TranslationPreferences next) {
    if (onCommit != null) {
      onCommit!(next);
    } else {
      unawaited(host.updatePreferences(next));
    }
  }

  Future<void> _setAnchorY(double dx, double y) async {
    onAnchorPreviewChanged?.call(y);
    if (onAnchorCommit != null) {
      onAnchorCommit!(y);
      return;
    }
    await host.saveCaptionAnchor('inline', Offset(dx, y));
    await host.saveCaptionAnchor('landscape', Offset(dx, y));
  }

  Future<void> _pickCustomFont() async {
    try {
      final filterExt = !Platform.isAndroid;
      final picked = await FilePicker.pickFile(
        dialogTitle: '导入本机字幕字体（.ttf / .otf）',
        type: filterExt ? FileType.custom : FileType.any,
        allowedExtensions: filterExt ? const ['ttf', 'otf'] : null,
      );
      final path = picked?.path;
      if (path == null || path.trim().isEmpty) return;
      final lower = path.toLowerCase();
      if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) {
        AppNavigator.toast('请选择 .ttf 或 .otf 格式的字体文件');
        return;
      }
      await host.importCustomFontFile(path);
      await host.updatePreferences(host.preferences.copyWith(fontFamily: 'custom'));
      AppNavigator.toast('已导入自定义字幕字体：${host.customFontName}');
    } on Object catch (e) {
      AppNavigator.toast('导入字体失败：${TranslationSyncIsolation.redactDiagnostic(e.toString())}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inlineAnchor = host.captionAnchorFor('inline');
    final effectiveY = (anchorY ?? inlineAnchor.dy).clamp(0.0, 1.0);
    final verticalPct = (effectiveY * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              // Unified 4-Zone Independent Display Controls (Portrait Speech / Portrait Chat / Landscape Danmaku / Landscape Speech)
              TranslationDisplayZonesCard(
                keyPrefix: 'settings',
                preferences: prefs,
                onChanged: _commit,
                onOrientationFocused: onZoneOrientationFocused,
              ),
              const Divider(height: 1),
              // 3. Font family, custom local .ttf/.otf font, weight
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Text('自定义字体与字重', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (id, label) in const [
                        ('', '系统默认'),
                        ('sans', '无衬线'),
                        ('serif', '衬线体'),
                        ('rounded', '圆润体'),
                        ('mono', '等宽体'),
                        if (true) ('custom', '本机导入字体'),
                      ])
                        if (id != 'custom' || host.customFontPath.isNotEmpty)
                          ChoiceChip(
                            key: ValueKey('font-chip-${id.isEmpty ? 'default' : id}'),
                            label: Text(id == 'custom' ? '自定义 · ${host.customFontName}' : label),
                            selected: prefs.fontFamily == id,
                            onSelected: (_) => _commit(prefs.copyWith(fontFamily: id)),
                          ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.tonalIcon(
                          key: const ValueKey('settings-import-custom-font'),
                          onPressed: () => unawaited(_pickCustomFont()),
                          icon: const Icon(AppIcons.download, size: 18),
                          label: Text(host.customFontPath.isEmpty ? '导入本机 .ttf / .otf 字体' : '更换本机字体'),
                        ),
                      ),
                      if (host.customFontPath.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(
                          onPressed: () => unawaited(
                            host.clearCustomFont().then((_) {
                              if (host.preferences.fontFamily == 'custom') {
                                return host.updatePreferences(host.preferences.copyWith(fontFamily: ''));
                              }
                            }),
                          ),
                          child: const Text('清除'),
                        ),
                      ],
                    ],
                  ),
                  LiveSlidingSegmentBar<int>(
                    selected: prefs.fontWeightIndex,
                    options: const [
                      LiveSegmentOption(value: 0, label: '常规'),
                      LiveSegmentOption(value: 1, label: '半粗（推荐）'),
                      LiveSegmentOption(value: 2, label: '加粗'),
                    ],
                    onChanged: (idx) => _commit(prefs.copyWith(fontWeightIndex: idx)),
                  ),
                ],
              ),
              const Divider(height: 1),
              // 4. Colors (Target, Source, Background, Stroke)
              SubtitleColorSwatchRow(
                label: '译文颜色',
                selectedArgb: prefs.targetTextColor,
                swatches: SubtitleColorSwatches.targetColors,
                onSelected: (c) => _commit(prefs.copyWith(targetTextColor: c)),
              ),
              SubtitleColorSwatchRow(
                label: '原文颜色',
                selectedArgb: prefs.sourceTextColor,
                swatches: SubtitleColorSwatches.sourceColors,
                onSelected: (c) => _commit(prefs.copyWith(sourceTextColor: c)),
              ),
              SubtitleColorSwatchRow(
                label: '底衬背景色',
                selectedArgb: prefs.scrimColor,
                swatches: SubtitleColorSwatches.scrimColors,
                onSelected: (c) => _commit(prefs.copyWith(scrimColor: c)),
              ),
              Text('底衬圆角 · ${prefs.captionCornerRadius.round()} dp', style: theme.textTheme.bodyMedium),
              Slider(
                value: prefs.captionCornerRadius.clamp(0, 20),
                min: 0,
                max: 20,
                divisions: 20,
                onChanged: (v) => _preview(prefs.copyWith(captionCornerRadius: v)),
                onChangeEnd: (v) => _commit(prefs.copyWith(captionCornerRadius: v)),
              ),
              const Divider(height: 1),
              // 5. Outline stroke & Glow / Bloom effects
              if (prefs.strokeEnabled) ...[
                SubtitleColorSwatchRow(
                  label: '描边颜色',
                  selectedArgb: prefs.strokeColor,
                  swatches: SubtitleColorSwatches.strokeColors,
                  onSelected: (c) => _commit(prefs.copyWith(strokeColor: c)),
                ),
                Text('描边粗细 · ${prefs.strokeWidth.toStringAsFixed(1)} px', style: theme.textTheme.bodyMedium),
                Slider(
                  value: prefs.strokeWidth.clamp(0, 6),
                  min: 0,
                  max: 6,
                  divisions: 12,
                  onChanged: (v) => _preview(prefs.copyWith(strokeWidth: v)),
                  onChangeEnd: (v) => _commit(prefs.copyWith(strokeWidth: v)),
                ),
              ],
            ],
          ),
        ),
        SwitchListTile(
          key: const ValueKey('settings-caption-glow-switch'),
          title: const Text('字幕发光特效（柔光 / 霓虹光晕）'),
          subtitle: Text(prefs.glowEnabled ? '已开启 · 亮暗画面均有立体发光轮廓' : '关闭 · 保持纯净经典字幕'),
          value: prefs.glowEnabled,
          onChanged: (enabled) => _commit(prefs.copyWith(glowEnabled: enabled)),
        ),
        if (prefs.glowEnabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                SubtitleColorSwatchRow(
                  label: '发光颜色',
                  selectedArgb: prefs.glowColor,
                  swatches: SubtitleColorSwatches.glowColors,
                  onSelected: (c) => _commit(prefs.copyWith(glowColor: c)),
                ),
                Text('发光强度（半径） · ${prefs.glowRadius.round()} px', style: theme.textTheme.bodyMedium),
                Slider(
                  value: prefs.glowRadius.clamp(2, 24),
                  min: 2,
                  max: 24,
                  divisions: 22,
                  onChanged: (v) => _preview(prefs.copyWith(glowRadius: v)),
                  onChangeEnd: (v) => _commit(prefs.copyWith(glowRadius: v)),
                ),
              ],
            ),
          ),
        const Divider(height: 1),
        // 6. Position, alignment, max lines, auto-fade hold duration
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              Text('字幕位置、对齐与显示完整性', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final (label, y) in const [('顶部', 0.08), ('中上', 0.35), ('中下', 0.78), ('底部（默认）', 1.0)])
                    ChoiceChip(
                      label: Text(label),
                      selected: (effectiveY - y).abs() < 0.06,
                      onSelected: (_) => unawaited(_setAnchorY(inlineAnchor.dx, y)),
                    ),
                ],
              ),
              Text('垂直位置微调 · $verticalPct%', style: theme.textTheme.bodyMedium),
              Slider(
                value: effectiveY,
                divisions: 20,
                onChanged: (y) {
                  if (onAnchorPreviewChanged != null) {
                    onAnchorPreviewChanged!(y);
                  } else {
                    unawaited(_setAnchorY(inlineAnchor.dx, y));
                  }
                },
                onChangeEnd: (y) => unawaited(_setAnchorY(inlineAnchor.dx, y)),
              ),
              LiveSlidingSegmentBar<String>(
                selected: prefs.captionHorizontalAlign,
                options: const [
                  LiveSegmentOption(value: 'left', label: '左对齐'),
                  LiveSegmentOption(value: 'center', label: '居中对齐'),
                  LiveSegmentOption(value: 'right', label: '右对齐'),
                ],
                onChanged: (align) => _commit(prefs.copyWith(captionHorizontalAlign: align)),
              ),
              Text('最大显示行数 · ${prefs.captionMaxLines} 行（自动滚动尾句，防止长句截断）', style: theme.textTheme.bodyMedium),
              LiveSlidingSegmentBar<int>(
                selected: prefs.captionMaxLines,
                options: const [
                  LiveSegmentOption(value: 2, label: '2 行紧凑'),
                  LiveSegmentOption(value: 3, label: '3 行标准'),
                  LiveSegmentOption(value: 4, label: '4 行完整'),
                ],
                onChanged: (lines) => _commit(prefs.copyWith(captionMaxLines: lines)),
              ),
              Text(
                prefs.captionHoldSeconds == 0
                    ? '主播静音后自动淡出 · 常驻（直到下一句替换）'
                    : '主播静音后自动淡出 · ${prefs.captionHoldSeconds} 秒（防止字幕卡住）',
                style: theme.textTheme.bodyMedium,
              ),
              Slider(
                value: prefs.captionHoldSeconds.toDouble().clamp(0, 15),
                min: 0,
                max: 15,
                divisions: 15,
                onChanged: (sec) => _preview(prefs.copyWith(captionHoldSeconds: sec.round())),
                onChangeEnd: (sec) => _commit(prefs.copyWith(captionHoldSeconds: sec.round())),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
