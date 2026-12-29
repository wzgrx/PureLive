import 'package:purelive_astra_ui/layout_host_64.dart';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:purelive_astra_ui/recording_controls_64.dart';

import '../media_icons.dart';
import '../words.dart';

/// Library and Studio supply task/file rows, operations and storage status.
/// The header, filters, empty states and row layout are the same in both.
class AstraRecordingCenter extends StatelessWidget {
  const AstraRecordingCenter({
    super.key,
    required this.files,
    required this.selectFiles,
    required this.counts,
    required this.filter,
    required this.selectFilter,
    required this.itemCount,
    required this.itemBuilder,
    required this.goLive,
    this.tv = false,
    this.showEmpty = true,
    this.refresh,
    this.notices = const [],
    this.controller,
    this.decorateRow,
  });

  final bool files, tv, showEmpty;
  final ValueChanged<bool> selectFiles;
  final Map<String, int> counts;
  final String filter;
  final ValueChanged<String> selectFilter;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final VoidCallback goLive;
  final Widget? refresh;
  final List<Widget> notices;
  final ScrollController? controller;
  // Studio's numbered scroll anchors must exist before the first scroll.
  final Widget Function(int index, Widget child)? decorateRow;

  Widget _section(BuildContext context, bool saved) {
    final active = files == saved;
    final c = Theme.of(context).colorScheme;
    final name = ClientWords.of(context, saved ? '已保存文件' : '任务');
    return Flexible(
      child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          key: ValueKey(saved ? 'recorder-saved-tab' : 'recorder-tasks-tab'),
          autofocus: tv && active,
          onTap: () => selectFiles(saved),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 68),
            padding: const EdgeInsetsDirectional.fromSTEB(10, 7, 10, 8),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Text(
                  name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: active ? c.primary : c.onSurfaceVariant,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (active)
                  Positioned(
                    bottom: -7,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: c.primary,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: const SizedBox(width: 28, height: 3),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _filterKeySuffix(String key) => switch (key) {
    '全部' => 'all',
    '录制中' => 'active',
    '正在保存' => 'finalizing',
    '排队中' => 'queued',
    '重试中' => 'retry',
    '待开播' => 'waiting',
    '已保存' => 'saved',
    '异常' => 'failed',
    _ => 'idle',
  };

  Widget _filters(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final style = RecordingStatusFilterStyle64(
      backgroundColor: colors.surfaceContainerLow,
      selectedColor: colors.primaryContainer,
      borderColor: colors.outlineVariant.withValues(alpha: 0.8),
      selectedBorderColor: colors.primary.withValues(alpha: 0.45),
      focusBorderColor: colors.primary,
      interactionColor: colors.primary,
      labelStyle: TextStyle(
        color: colors.onSurfaceVariant,
        fontWeight: FontWeight.w500,
      ),
      selectedLabelStyle: TextStyle(
        color: colors.onPrimaryContainer,
        fontWeight: FontWeight.w700,
      ),
    );
    final entries = [
      for (final e in counts.entries)
        if (e.key == '全部' || e.value > 0 || e.key == filter) e,
    ];
    RecordingStatusFilterItem64 toItem(MapEntry<String, int> e) =>
        RecordingStatusFilterItem64(
          key: ValueKey('recorder-filter-${_filterKeySuffix(e.key)}'),
          label: '${ClientWords.of(context, e.key)} ${e.value}',
          selected: e.key == filter,
          onSelected: () => selectFilter(e.key),
        );
    if (tv) {
      return RecordingStatusFilterBar64(
        items: [for (final e in entries) toItem(e)],
        padding: const EdgeInsets.only(top: 8, bottom: 2),
        spacing: 8,
        runSpacing: 6,
        style: style,
      );
    }
    String zoneFor(String key) => switch (key) {
      '排队中' || '重试中' || '待开播' || '异常' => 'pending',
      _ => 'common',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 2),
      child: LayoutDock64(
        surface: 'recorddock',
        zones: const {'common': '常用状态', 'pending': '异常待处理'},
        parts: [
          for (final e in entries)
            Part64(
              _filterKeySuffix(e.key),
              ClientWords.of(context, e.key),
              zoneFor(e.key),
              RecordingStatusFilterBar64(
                items: [toItem(e)],
                padding: EdgeInsets.zero,
                spacing: 0,
                runSpacing: 0,
                style: style,
              ),
              removable: e.key != '全部',
            ),
        ],
        builder: (lane) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [lane('common'), lane('pending')],
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, double height) {
    final filtered = !files && filter != '全部';
    final colors = Theme.of(context).colorScheme;
    final short = height < 425;
    final title = files
        ? ClientWords.of(context, '暂无已保存文件')
        : filtered
        ? ClientWords.of(
            context,
            '没有“{filter}”任务',
            args: {'filter': ClientWords.of(context, filter)},
          )
        : ClientWords.of(context, '暂无录制任务');
    return RecordingEmptyState64(
      contentKey: ValueKey(
        filtered
            ? 'recorder-empty-filter'
            : files
            ? 'recorder-empty-files'
            : 'recorder-empty',
      ),
      showIcon: !short,
      icon: files ? Icons.video_library_outlined : AstraIcons.record,
      title: title,
      subtitle: filtered
          ? null
          : ClientWords.of(
              context,
              files ? '录制完成后，可以在这里播放或导出视频。' : '在直播间点击录制，即可在这里查看进度。',
            ),
      style: RecordingEmptyStateStyle64(
        iconColor: colors.primary,
        iconBackgroundColor: colors.primaryContainer.withValues(alpha: .65),
        iconBorderColor: colors.primary.withValues(alpha: .24),
        titleStyle: Theme.of(context).textTheme.titleMedium,
        subtitleStyle: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        padding: EdgeInsets.fromLTRB(
          10,
          short ? 8 : (height * .14).clamp(24.0, 100.0).toDouble(),
          10,
          8,
        ),
        actionSpacing: short ? 8 : 18,
      ),
      action: FilledButton.icon(
        onPressed: filtered ? () => selectFilter('全部') : goLive,
        style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
        icon: Icon(
          filtered ? Icons.filter_alt_off_outlined : AstraIcons.liveEdge,
          size: 19,
        ),
        label: Text(ClientWords.of(context, filtered ? '查看全部任务' : '去看直播')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colors = Theme.of(context).colorScheme;
      final width = math.min(1480.0, box.maxWidth);
      final pad = width < 600 ? 12.0 : 18.0;
      final grid = width - pad * 2;
      final minWidth = math.max(
        360.0,
        MediaQuery.textScalerOf(context).scale(224),
      );
      final cols = ((grid + 12) / (minWidth + 12)).floor().clamp(1, 4);
      final rows = (itemCount / cols).ceil();
      Widget line(BuildContext ctx, int row) {
        final content = Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (int i = row * cols; i < (row + 1) * cols; i++) ...[
                if (i != row * cols) const SizedBox(width: 12),
                Expanded(
                  child: i < itemCount
                      ? itemBuilder(ctx, i)
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        );
        return decorateRow?.call(row, content) ?? content;
      }

      final tabs = DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(width: .75, color: colors.outlineVariant),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Row(
                children: [_section(context, false), _section(context, true)],
              ),
            ),
            if (files && refresh != null) refresh!,
          ],
        ),
      );
      final pin =
          box.maxHeight >= MediaQuery.textScalerOf(context).scale(34) + 100;
      return Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: width,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: pad),
            child: Column(
              children: [
                if (pin) tabs,
                Expanded(
                  child: CustomScrollView(
                    primary: false,
                    controller: controller,
                    key: PageStorageKey(
                      files ? 'recorder-files' : 'recorder-tasks',
                    ),
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!pin) tabs,
                            ...notices,
                            if (!files &&
                                ((counts['全部'] ?? 0) > 0 || filter != '全部'))
                              _filters(context),
                            if (itemCount == 0 && showEmpty)
                              _empty(context, box.maxHeight),
                          ],
                        ),
                      ),
                      if (rows > 0)
                        SliverPadding(
                          padding: const EdgeInsets.only(top: 8),
                          sliver: decorateRow == null
                              ? SliverList.builder(
                                  itemCount: rows,
                                  itemBuilder: line,
                                )
                              : SliverToBoxAdapter(
                                  child: Column(
                                    children: [
                                      for (int i = 0; i < rows; i++)
                                        line(context, i),
                                    ],
                                  ),
                                ),
                        ),
                      const SliverToBoxAdapter(child: SizedBox(height: 100)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
