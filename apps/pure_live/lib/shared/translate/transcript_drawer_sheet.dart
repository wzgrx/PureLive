import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_translate/live_translate.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/panels/room_panel.dart';
import 'package:pure_live/shared/translate/translation_host.dart';
import 'package:pure_live/shared/translate/translation_models.dart';

/// Opens the Sheet 02 bounded room transcript panel (`<= 2,000` entries / `8 MiB`)
/// inside PureLive's unified [RoomPanelScope] when inside a live room.
Future<void> showTranscriptDrawerSheet(BuildContext context) {
  final panels = RoomPanelScope.maybeOf(context);
  if (panels != null) {
    panels.open(RoomPanelKind.transcript);
    return Future<void>.value();
  }
  return showRoomPanelSheet(
    context,
    builder: (sheetContext, close) =>
        RoomTranscriptPanel(onClose: close, dragToClose: MediaQuery.sizeOf(sheetContext).width < sidePanelBreakpoint),
  );
}

/// Unified [RoomSidePanel] wrapper for [TranscriptDrawerSheet].
class RoomTranscriptPanel extends StatelessWidget {
  /// Creates the unified room transcript panel.
  const new({required this.onClose, this.onBack, this.dragToClose = false, super.key});

  /// Closes the panel.
  final VoidCallback onClose;

  /// Optional back callback returning to the translation control panel.
  final VoidCallback? onBack;

  /// A downward drag on the header closes the panel (portrait).
  final bool dragToClose;

  @override
  Widget build(BuildContext context) => RoomSidePanel(
    key: const ValueKey('live-play-transcript-panel'),
    title: '字幕记录',
    leading: onBack == null ? null : IconButton(tooltip: '返回', icon: const Icon(AppIcons.back), onPressed: onBack),
    onClose: onClose,
    dragToClose: dragToClose,
    child: TranscriptDrawerSheet(onClose: onClose),
  );
}

/// Sheet 02 Transcript drawer with search, adaptive timestamps, `.txt`/`.srt`
/// export menu, bounded memory notice, and floating jump-to-latest pill.
class TranscriptDrawerSheet extends ConsumerStatefulWidget {
  /// Creates a transcript drawer.
  const new({required this.onClose, super.key});

  /// Closes this drawer.
  final VoidCallback onClose;

  @override
  ConsumerState<TranscriptDrawerSheet> createState() => _TranscriptDrawerSheetState();
}

class _TranscriptDrawerSheetState extends ConsumerState<TranscriptDrawerSheet> {
  final _scroll = ScrollController();
  String _query = '';
  bool _atBottom = true;
  int _lastSeenCount = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final nearBottom = pos.maxScrollExtent - pos.pixels <= 48;
    if (nearBottom != _atBottom) {
      setState(() => _atBottom = nearBottom);
    }
  }

  void _jumpToLatest(int total) {
    _lastSeenCount = total;
    if (_scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _atBottom = true);
  }

  String _formatUs(int us) {
    final sec = us < 0 ? 0 : us ~/ 1000000;
    final h = (sec ~/ 3600).toString().padLeft(2, '0');
    final m = ((sec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatSrtUs(int us) {
    final clamped = us < 0 ? 0 : us;
    final ms = (clamped ~/ 1000) % 1000;
    final totalSec = clamped ~/ 1000000;
    final h = (totalSec ~/ 3600).toString().padLeft(2, '0');
    final m = ((totalSec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s,${ms.toString().padLeft(3, '0')}';
  }

  String _buildTxt(List<LiveCaptionEntry> entries, {required bool targetOnTop}) => entries
      .map((e) {
        final ts = '[${_formatUs(e.identity.mediaStartUs.us)}]';
        final t = e.translatedText?.trim() ?? '';
        if (t.isEmpty) return '$ts ${e.sourceText}';
        return targetOnTop ? '$ts $t\n${e.sourceText}' : '$ts ${e.sourceText}\n$t';
      })
      .join('\n\n');

  String _buildSrt(List<LiveCaptionEntry> entries, {required bool targetOnTop}) {
    final buf = StringBuffer();
    for (var i = 0; i < entries.length; i++) {
      final e = entries[i];
      final start = e.identity.mediaStartUs.us;
      final end = e.identity.mediaEndUs?.us ?? (start + 3500000);
      final t = e.translatedText?.trim() ?? '';
      buf
        ..writeln('${i + 1}')
        ..writeln('${_formatSrtUs(start)} --> ${_formatSrtUs(end > start ? end : start + 2000000)}');
      if (t.isNotEmpty && targetOnTop) {
        buf
          ..writeln(t)
          ..writeln(e.sourceText);
      } else {
        buf.writeln(e.sourceText);
        if (t.isNotEmpty) buf.writeln(t);
      }
      buf.writeln();
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(translationHostProvider);
    final pal = StudioTranslatePalette.of(context);
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: host,
      builder: (context, _) {
        final q = _query.trim().toLowerCase();
        final all = host.transcriptEntries;
        if (_atBottom) _lastSeenCount = all.length;
        final unread = (all.length - _lastSeenCount).clamp(0, 999);
        final filtered = q.isEmpty
            ? all
            : all
                  .where(
                    (e) => e.sourceText.toLowerCase().contains(q) || (e.translatedText ?? '').toLowerCase().contains(q),
                  )
                  .toList();

        return Stack(
          children: [
            Column(
              key: const ValueKey('transcript-drawer-sheet'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
                  child: Text(
                    '仅保留最近 2,000 条记录（<= 8 MiB）· 录制成片双语字幕请前往「录制中心」生成',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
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
                      const SizedBox(width: 6),
                      PopupMenuButton<String>(
                        tooltip: '导出与更多',
                        icon: const Icon(AppIcons.moreVertical),
                        onSelected: (action) {
                          switch (action) {
                            case 'txt':
                              unawaited(
                                Clipboard.setData(
                                  ClipboardData(text: _buildTxt(all, targetOnTop: host.preferences.targetOnTop)),
                                ),
                              );
                              AppNavigator.toast('已导出观看字幕记录 (.txt) 到剪贴板');
                            case 'srt':
                              unawaited(
                                Clipboard.setData(
                                  ClipboardData(text: _buildSrt(all, targetOnTop: host.preferences.targetOnTop)),
                                ),
                              );
                              AppNavigator.toast('已导出观看时间轴字幕 (.srt) 到剪贴板');
                            case 'clear':
                              host.clearTranscript();
                              AppNavigator.toast('已清空本房字幕记录');
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'txt', enabled: all.isNotEmpty, child: const Text('导出观看字幕记录 (.txt)')),
                          PopupMenuItem(value: 'srt', enabled: all.isNotEmpty, child: const Text('导出当前观看时间轴字幕 (.srt)')),
                          PopupMenuItem(value: 'clear', enabled: all.isNotEmpty, child: const Text('清空本房记录')),
                        ],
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
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 56),
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => Divider(height: 1, color: pal.line.withValues(alpha: 0.6)),
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final ts = _formatUs(item.identity.mediaStartUs.us);
                            return InkWell(
                              onTap: () {
                                final targetFirst = host.preferences.targetOnTop;
                                final hasT = item.translatedText?.isNotEmpty ?? false;
                                final line = hasT
                                    ? (targetFirst
                                          ? '${item.translatedText}\n${item.sourceText}'
                                          : '${item.sourceText}\n${item.translatedText}')
                                    : item.sourceText;
                                unawaited(Clipboard.setData(ClipboardData(text: line)));
                                AppNavigator.toast('已复制字幕');
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ts,
                                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                        color: pal.sub,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    if (host.preferences.targetOnTop) ...[
                                      if (item.translatedText != null && item.translatedText!.isNotEmpty)
                                        Text(
                                          item.translatedText!,
                                          style: Theme.of(context).textTheme.bodyMedium
                                              ?.copyWith(fontWeight: FontWeight.w600),
                                        ),
                                      Text(
                                        item.sourceText,
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                                      ),
                                    ] else ...[
                                      Text(
                                        item.sourceText,
                                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: pal.sub),
                                      ),
                                      if (item.translatedText != null && item.translatedText!.isNotEmpty)
                                        Text(
                                          item.translatedText!,
                                          style: Theme.of(context).textTheme.bodyMedium
                                              ?.copyWith(fontWeight: FontWeight.w600),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
            if (!_atBottom && filtered.isNotEmpty)
              Positioned(
                bottom: 14,
                left: 0,
                right: 0,
                child: Center(
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('transcript-jump-latest'),
                    onPressed: () => _jumpToLatest(all.length),
                    icon: const Icon(AppIcons.dropDown, size: 16),
                    label: Text(unread > 0 ? '回到最新 · 新增 $unread 条' : '回到最新'),
                    style: FilledButton.styleFrom(backgroundColor: cs.primaryContainer),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
