import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';

// Desktop pages of the browsing lists (3.x `BasePageView` with
// `DesktopPaginationBar`): popular, follows, areas and area rooms show
// numbered pages on desktops; phones and tablets grow the list at its end.

/// Rooms of the first phone load and of each "load more" (3.x's phone
/// page size).
const int phonePageSize = 20;

/// The "automatic" page size (V02.47): as many rooms as the window fits,
/// measured from the grid (rows × columns) and refilled when it changes.
const int autoPageSize = 0;

/// Whether a window of [width] uses desktop pages (3.x: wider than 680 and
/// not a phone OS); otherwise the list grows at the end.
bool usesDesktopPages(double width) => width > 680 && !isPhoneDevice;

/// Rooms per desktop page and the choices (3.x `PageSettingsController`:
/// 0 means as many as the window fits, else the stored size).
({int size, List<int> options, bool auto}) pageSizesOf(SettingsStore settings, double width) {
  final wide = width > 960;
  final raw = settings.get(Settings.pageSizeOptions);
  final parsed = {
    for (final match in RegExp(r'\d+').allMatches(raw))
      if (int.tryParse(match.group(0)!) case final value? when value >= 1 && value <= 100) value,
  }.toList()..sort();
  final options = parsed.isEmpty ? (wide ? const [20, 40, 60, 80] : const [12, 24, 36, 48]) : parsed;
  final stored = settings.get(Settings.pageDefaultSize);
  final auto = stored <= 0;
  // Before the grid is laid out, [size] is the old fixed fallback.
  final size = auto ? (wide ? 20 : 12) : stored;
  return (size: size, options: options.contains(size) ? options : ([...options, size]..sort()), auto: auto);
}

/// Applies a measured page capacity once per change, after the frame that
/// measured it: a grid cannot resize itself during build (V02.47).
final class PageFillScheduler {
  int? _applied;
  int? _pending;
  bool _scheduled = false;

  /// Forgets the last capacity: a new grid (another platform, another page
  /// list) has to be filled even when its capacity happens to be the same.
  void reset() {
    _applied = null;
    _pending = null;
  }

  /// Reports [capacity] from a build; [enabled] and [apply] are read after
  /// the frame. Nothing happens while [enabled] is false.
  void report(int capacity, {required bool Function() enabled, required void Function(int capacity) apply}) {
    if (!enabled()) {
      _applied = null;
      _pending = null;
      return;
    }
    if (capacity == _applied) {
      _pending = null;
      return;
    }
    if (capacity == _pending) return;
    _pending = capacity;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      final next = _pending;
      _pending = null;
      if (next == null || !enabled() || next == _applied) return;
      _applied = next;
      apply(next);
    });
  }
}

/// The smart desktop / paged footer bar (BR-033, BR-114):
/// - Auto-hides cleanly when [totalItems] is 0 or when only 1 page exists.
/// - Removes the duplicate Refresh pill.
/// - Adapts compactly for narrow viewports and 2× text scale with unified
///   light/dark/OLED hairline borders.
class PaginationBar extends StatefulWidget {
  /// Creates the bar.
  const new({
    required this.page,
    required this.lastPage,
    required this.canNext,
    required this.busy,
    required this.pageSize,
    required this.pageSizes,
    required this.showGoto,
    required this.onPage,
    required this.onPageSize,
    this.onRefresh,
    this.totalItems,
    this.auto = false,
    this.allowAuto = false,
    super.key,
  });

  /// The page shown.
  final int page;

  /// The last page once the platform said there are no more; null while
  /// unknown.
  final int? lastPage;

  /// Total items across pages when known; 0 auto-hides the bar.
  final int? totalItems;

  /// Whether a next page exists or may exist.
  final bool canNext;

  /// A request is running.
  final bool busy;

  /// Rooms per page.
  final int pageSize;

  /// The page-size choices; null hides the selector (setting).
  final List<int>? pageSizes;

  /// Shows "go to page" (setting `page_show_goto_button`, which 3.x
  /// stored but never read).
  final bool showGoto;

  /// The page size follows the window ([autoPageSize]).
  final bool auto;

  /// Offers [autoPageSize] in the size menu (the room grids, not the area
  /// cards).
  final bool allowAuto;

  /// Go to a page.
  final ValueChanged<int> onPage;

  /// Pick rooms per page; [autoPageSize] means "fill the window".
  final ValueChanged<int> onPageSize;

  /// Retained for caller compatibility; refresh now lives directly in the page header.
  final VoidCallback? onRefresh;

  @override
  State<PaginationBar> createState() => _PaginationBarState();
}

class _PaginationBarState extends State<PaginationBar> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _jump() {
    final target = int.tryParse(_input.text.trim());
    if (target == null || target < 1) return;
    final last = widget.lastPage;
    widget.onPage(last != null && target > last ? last : target);
    _input.clear();
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final empty = widget.totalItems != null && widget.totalItems! <= 0;
    final singlePage = widget.lastPage != null && widget.lastPage! <= 1 && widget.page <= 1 && !widget.canNext;
    if (empty || singlePage) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final scaler = MediaQuery.textScalerOf(context);
    final current = widget.page;
    final last = widget.lastPage;
    final busy = widget.busy;

    Widget dots() => Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Text('...', style: styles.t13.copyWith(color: tokens.inkMuted)),
    );

    Widget number(int page) {
      final selected = page == current;
      return InkWell(
        key: ValueKey('pager-page-$page'),
        borderRadius: AppRadii.sm,
        onTap: selected || busy ? null : () => widget.onPage(page),
        child: Container(
          constraints: const BoxConstraints(minWidth: kMinInteractiveDimension, minHeight: kMinInteractiveDimension),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xxs),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? scheme.primary : tokens.surface2,
            borderRadius: AppRadii.sm,
            border: Border.all(color: selected ? scheme.primary : tokens.borderSubtle),
          ),
          child: Text(
            '$page',
            style: selected
                ? styles.t13.emphasis.tabular.copyWith(color: scheme.onPrimary)
                : styles.t13.tabular.copyWith(color: tokens.ink),
          ),
        ),
      );
    }

    final pages = <Widget>[number(1)];
    if (current > 3) pages.add(dots());
    var end = current + 1;
    if (last != null && end >= last) end = last - 1;
    for (var page = current - 1 < 2 ? 2 : current - 1; page <= end; page++) {
      if (last == null && !widget.canNext && page > current) break;
      pages.add(number(page));
    }
    if (last != null && last > 1) {
      if (end < last - 1) pages.add(dots());
      pages.add(number(last));
    } else if (last == null && widget.canNext) {
      pages.add(dots());
    }

    final sizes = widget.pageSizes;
    final gotoWidth = math.max<double>(56, scaler.scale(52));
    final inputBorder = OutlineInputBorder(
      borderRadius: AppRadii.sm,
      borderSide: BorderSide(color: tokens.borderStrong),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < scaler.scale(540);
        return Container(
          key: const ValueKey('pager'),
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
          decoration: BoxDecoration(
            color: tokens.surface,
            border: Border(top: BorderSide(color: tokens.borderSubtle)),
          ),
          child: Center(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const PureLiveBoundedScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (compact)
                    IconButton(
                      tooltip: i18n('prev_page'),
                      onPressed: current > 1 && !busy ? () => widget.onPage(current - 1) : null,
                      icon: const Icon(AppIcons.previousPage, size: 16),
                    )
                  else
                    TextButton(
                      onPressed: current > 1 && !busy ? () => widget.onPage(current - 1) : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(AppIcons.previousPage, size: 14),
                          const SizedBox(width: AppSpacing.xxs),
                          Text(i18n('prev_page')),
                        ],
                      ),
                    ),
                  for (final item in pages) ...[const SizedBox(width: AppSpacing.xxs), item],
                  const SizedBox(width: AppSpacing.xxs),
                  if (compact)
                    IconButton(
                      tooltip: i18n('next_page'),
                      onPressed: widget.canNext && !busy ? () => widget.onPage(current + 1) : null,
                      icon: busy
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(AppIcons.nextPage, size: 16),
                    )
                  else
                    TextButton(
                      onPressed: widget.canNext && !busy ? () => widget.onPage(current + 1) : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(i18n('next_page')),
                          const SizedBox(width: AppSpacing.xxs),
                          if (busy)
                            const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                          else
                            const Icon(AppIcons.nextPage, size: 14),
                        ],
                      ),
                    ),
                  if (sizes != null) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('${i18n('per_page')}: ', style: styles.t13.copyWith(color: tokens.inkSecondary)),
                        Builder(
                          builder: (anchor) => Tooltip(
                            message: i18n('per_page'),
                            child: InkWell(
                              key: const ValueKey('pager-size'),
                              borderRadius: AppRadii.sm,
                              onTap: () async {
                                final picked = await showAppMenu<int>(
                                  anchor,
                                  selected: widget.auto && widget.allowAuto ? autoPageSize : widget.pageSize,
                                  entries: [
                                    if (widget.allowAuto)
                                      AppMenuEntry(value: autoPageSize, label: i18n('settings_page_size_auto')),
                                    for (final size in sizes) AppMenuEntry(value: size, label: '$size'),
                                  ],
                                );
                                if (picked != null) widget.onPageSize(picked);
                              },
                              child: Container(
                                constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                  vertical: AppSpacing.xxs,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.surface2,
                                  borderRadius: AppRadii.sm,
                                  border: Border.all(color: tokens.borderStrong),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      widget.auto ? i18n('settings_page_size_auto') : '${widget.pageSize}',
                                      style: styles.t13.tabular.copyWith(color: tokens.ink),
                                    ),
                                    const SizedBox(width: AppSpacing.xxs),
                                    Icon(AppIcons.pageSize, size: 18, color: tokens.inkSecondary),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (widget.showGoto) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(i18n('go_to'), style: styles.t13.copyWith(color: tokens.inkSecondary)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                          child: SizedBox(
                            width: gotoWidth,
                            child: TextField(
                              key: const ValueKey('pager-goto'),
                              controller: _input,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                              style: styles.t13.tabular.copyWith(color: tokens.ink, height: 1.2),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: tokens.surface2,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: AppSpacing.xs,
                                  horizontal: AppSpacing.xxs,
                                ),
                                border: inputBorder,
                                enabledBorder: inputBorder,
                                focusedBorder: inputBorder.copyWith(
                                  borderSide: BorderSide(color: tokens.focus, width: 1.5),
                                ),
                              ),
                              onSubmitted: (_) => _jump(),
                            ),
                          ),
                        ),
                        Text(i18n('page_unit'), style: styles.t13.copyWith(color: tokens.inkSecondary)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
