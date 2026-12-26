import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Opens the bounded room transcript drawer (`<= 2,000` entries).
Future<void> showTranscriptDrawerSheet(BuildContext context) => showLiveFluidSheet<void>(
  context,
  title: '字幕记录',
  scrollableBody: false,
  forcedDark: Theme.of(context).brightness == Brightness.dark,
  body: (sheetContext) => TranscriptDrawerSheet(onClose: () => Navigator.of(sheetContext).maybePop()),
);

/// Bounded Transcript drawer with search, single-line copy, and clear.
class TranscriptDrawerSheet extends ConsumerStatefulWidget {
  /// Creates a transcript drawer.
  const new({required this.onClose, super.key});

  /// Closes this drawer.
  final VoidCallback onClose;

  @override
  ConsumerState<TranscriptDrawerSheet> createState() => _TranscriptDrawerSheetState();
}

class _TranscriptDrawerSheetState extends ConsumerState<TranscriptDrawerSheet> {
  String _query = '';

  String _formatUs(int us) {
    final sec = us < 0 ? 0 : us ~/ 1000000;
    final h = (sec ~/ 3600).toString().padLeft(2, '0');
    final m = ((sec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(translationHostProvider);
    final pal = StudioTranslatePalette.of(context);
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final all = host.transcriptEntries;
        final filtered = q.isEmpty
            ? all
            : all
                  .where(
                    (e) => e.sourceText.toLowerCase().contains(q) || (e.translatedText ?? '').toLowerCase().contains(q),
                  )
                  .toList();

        return Column(
          key: const ValueKey('transcript-drawer-sheet'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText: '搜索原文或译文…',
                        prefixIcon: Icon(AppIcons.search, size: 18),
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '复制全部',
                    onPressed: all.isEmpty
                        ? null
                        : () {
                            final text = all
                                .map(
                                  (e) =>
                                      '[${_formatUs(e.identity.mediaStartUs.us)}] ${e.translatedText ?? ''}\n${e.sourceText}',
                                )
                                .join('\n\n');
                            unawaited(Clipboard.setData(ClipboardData(text: text)));
                            AppNavigator.toast('已复制全部字幕记录');
                          },
                    icon: const Icon(AppIcons.copy),
                  ),
                  IconButton(
                    tooltip: '清空记录',
                    onPressed: all.isEmpty ? null : host.clearTranscript,
                    icon: const Icon(AppIcons.delete),
                  ),
                ],
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        all.isEmpty ? '暂无已定稿字幕记录' : '没有匹配的字幕条目',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: pal.sub),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: pal.line.withValues(alpha: 0.6)),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(vertical: 4),
                          leading: Text(
                            _formatUs(item.identity.mediaStartUs.us),
                            style: (Theme.of(context).textTheme.bodySmall ?? const TextStyle()).tabular.copyWith(
                              color: pal.sub,
                            ),
                          ),
                          title: Text(
                            item.translatedText?.isNotEmpty ?? false ? item.translatedText! : item.sourceText,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600, color: pal.ink),
                          ),
                          subtitle: (item.translatedText?.isNotEmpty ?? false)
                              ? Text(
                                  item.sourceText,
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                                )
                              : null,
                          onTap: () {
                            final line = (item.translatedText?.isNotEmpty ?? false)
                                ? '${item.translatedText}\n${item.sourceText}'
                                : item.sourceText;
                            unawaited(Clipboard.setData(ClipboardData(text: line)));
                            AppNavigator.toast('已复制该条字幕');
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}
