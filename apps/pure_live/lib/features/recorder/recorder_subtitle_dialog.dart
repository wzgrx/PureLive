import 'package:live_translate/live_translate.dart';
import 'package:material_ui/material_ui.dart';

/// User choices for decoupled recording `.srt` post-processing export.
final class RecordingSubtitleOptions {
  /// Creates an export option bundle.
  const new({required this.variants, required this.targetLanguage});

  /// Selected `.srt` output variants (`.bilingual.srt` / `.zh-CN.srt` / `.original.srt`).
  final Set<SubtitleExportVariant> variants;

  /// Target translation language code.
  final String targetLanguage;
}

/// Opens the Sheet 06 recording bilingual `.srt` configuration dialog.
Future<RecordingSubtitleOptions?> showRecordingSubtitleConfigDialog(
  BuildContext context, {
  required String title,
  required String defaultTargetLanguage,
  required int recordedCueCount,
}) {
  final variants = <SubtitleExportVariant>{SubtitleExportVariant.bilingual};
  var targetLang = defaultTargetLanguage;
  return showDialog<RecordingSubtitleOptions>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        key: const ValueKey('recording-subtitle-config-dialog'),
        title: const Text('生成录播双语字幕 (.srt)'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Text(
                  '已采集字幕条目：$recordedCueCount 条 · 新直播录制启动时将自动让渡并保留检查点，绝不影响录播成片。',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('双语字幕 (.bilingual.srt)'),
                  value: variants.contains(SubtitleExportVariant.bilingual),
                  onChanged: (v) => setLocal(() {
                    if (v ?? false) {
                      variants.add(SubtitleExportVariant.bilingual);
                    } else if (variants.length > 1) {
                      variants.remove(SubtitleExportVariant.bilingual);
                    }
                  }),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('仅译文字幕 (.target.srt)'),
                  value: variants.contains(SubtitleExportVariant.targetOnly),
                  onChanged: (v) => setLocal(() {
                    if (v ?? false) {
                      variants.add(SubtitleExportVariant.targetOnly);
                    } else if (variants.length > 1) {
                      variants.remove(SubtitleExportVariant.targetOnly);
                    }
                  }),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('仅原文字幕 (.original.srt)'),
                  value: variants.contains(SubtitleExportVariant.sourceOnly),
                  onChanged: (v) => setLocal(() {
                    if (v ?? false) {
                      variants.add(SubtitleExportVariant.sourceOnly);
                    } else if (variants.length > 1) {
                      variants.remove(SubtitleExportVariant.sourceOnly);
                    }
                  }),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: const ['zh-CN', 'en', 'ja', 'ko'].contains(targetLang) ? targetLang : 'zh-CN',
                  decoration: const InputDecoration(labelText: '目标语言', border: OutlineInputBorder(), isDense: true),
                  items: const [
                    DropdownMenuItem(value: 'zh-CN', child: Text('简体中文')),
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'ja', child: Text('日本語')),
                    DropdownMenuItem(value: 'ko', child: Text('한국어')),
                  ],
                  onChanged: (v) {
                    if (v != null) setLocal(() => targetLang = v);
                  },
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('取消')),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(RecordingSubtitleOptions(variants: Set.of(variants), targetLanguage: targetLang)),
            child: const Text('开始生成'),
          ),
        ],
      ),
    ),
  );
}
