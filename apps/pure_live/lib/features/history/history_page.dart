import 'dart:async';
import 'dart:developer';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/history/history_journal_tab.dart';
import 'package:pure_live/features/history/history_limit_dialog.dart';
import 'package:pure_live/features/history/history_refresh.dart';
import 'package:pure_live/features/history/history_sections.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/shared/rooms/follow_batch_page.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/shared/rooms/room_list_projection.dart';
import 'package:pure_live/shared/rooms/room_list_tools.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/watch_history/watch_journal_page.dart';

/// The history, newest first, again after every change.
final StreamProvider<List<LiveRoom>> historyRoomsProvider = StreamProvider.autoDispose<List<LiveRoom>>(
  (ref) => ref.watch(storeProvider).history.watchAll(),
);

/// How the page loads a room's current detail on refresh (tests replace it).
final Provider<HistoryRoomLoader> historyLoaderProvider = Provider<HistoryRoomLoader>(
  (ref) => siteHistoryLoader(ref.watch(sitesProvider)),
);

/// The page's clock, for the day sections (tests replace it).
final Provider<DateTime Function()> historyClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Watch history (3.x `lib/modules/history`, docs/A-界面设计/A09-浏览界面/A09.9-观看历史).
///
/// Routes: `RoutePath.kHistory`.
///
/// The rooms come from `LiveStore.history` (the live room records them).
/// The app bar: "观看记录" with "18 / 50 条" under it (c2), filter, refresh,
/// the limit and clear (Z2 A); the rooms by day (c3) in a grid whose columns
/// follow the width (c8), each card with 3.x's delete button. The page
/// refreshes their state (button or pull, c4), removes one or all of them,
/// filters them (c5) and sets how many are kept (c6).
class HistoryPage extends ConsumerStatefulWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> with SingleTickerProviderStateMixin {
  final _refreshView = GlobalKey<AppRefreshViewState>();
  final _journalKey = GlobalKey<HistoryWatchJournalBodyState>();
  final _query = TextEditingController();
  final _queryFocus = FocusNode();
  late final TabController _tabs = TabController(
    length: 2,
    vsync: this,
    animationDuration: pureLiveTabTransitionDuration,
  )..addListener(_onTabChanged);

  /// Refresh progress (0..1), null when no refresh runs.
  final _progress = ValueNotifier<double?>(null);
  Future<void>? _refreshTask;
  bool _mutating = false;
  bool _filtering = false;
  int _tabIndex = 0;

  void _onTabChanged() {
    if (!mounted || _tabs.index == _tabIndex) return;
    setState(() => _tabIndex = _tabs.index);
  }

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTabChanged)
      ..dispose();
    _query.dispose();
    _queryFocus.dispose();
    _progress.dispose();
    super.dispose();
  }

  LiveStore get _store => ref.read(storeProvider);

  List<LiveRoom> get _rooms => ref.read(historyRoomsProvider).value ?? const [];

  List<LiveRoom> get _shown => filterHistory(_rooms, _filtering ? _query.text : '');

  /// One refresh at a time; a second pull joins the running one (3.x).
  Future<void> _refresh() => _refreshTask ??= _runRefresh().whenComplete(() => _refreshTask = null);

  Future<void> _runRefresh() async {
    final rooms = _shown;
    if (rooms.isEmpty) return;
    final store = _store;
    final load = ref.read(historyLoaderProvider);
    _progress.value = 0;
    final result = await refreshHistoryRooms(
      rooms,
      load: load,
      maxConcurrent: store.settings.get(Settings.maxConcurrentRefresh),
      onProgress: (done) {
        if (mounted) _progress.value = done / rooms.length;
      },
      isCancelled: () => !mounted,
    );
    if (mounted) _progress.value = null;
    try {
      // What was fetched is kept even when the page has closed meanwhile.
      await store.history.update(result.rooms);
    } on Object catch (error, stack) {
      log('Saving the refreshed history failed', name: 'HistoryPage', error: error, stackTrace: stack);
      if (mounted) AppNavigator.toast(i18n('history_changes_save_failed'));
      return;
    }
    if (!mounted || result.cancelled) return;
    AppNavigator.toast(
      result.failed == 0
          ? i18n('history_refresh_done', args: {'count': '${result.succeeded}'})
          : i18n('history_refresh_partial', args: {'failed': '${result.failed}', 'count': '${rooms.length}'}),
    );
  }

  Future<bool> _confirm({required String title, required String message, required String action}) async {
    final confirmed = await showAppConfirmDialog(
      context: context,
      title: title,
      message: message,
      confirmLabel: action,
      danger: true,
      confirmKey: const ValueKey('history-confirm'),
    );
    return confirmed;
  }

  /// Runs [change] unless another change is running, telling the user when
  /// it failed (3.x `_historyMutationBusy`).
  Future<void> _mutate(Future<bool> Function() change) async {
    if (_mutating || !mounted) return;
    setState(() => _mutating = true);
    try {
      await change();
    } on Object catch (error, stack) {
      log('Changing the history failed', name: 'HistoryPage', error: error, stackTrace: stack);
      AppNavigator.toast(i18n('history_changes_save_failed'));
    } finally {
      if (mounted) setState(() => _mutating = false);
    }
  }

  /// Removes [room] after asking; one watched again since stays (3.x
  /// `_deleteHistoryRoom`).
  Future<void> _remove(LiveRoom room) => _mutate(() async {
    final confirmed = await _confirm(
      title: i18n('delete'),
      message: i18n('remove_history_confirm_named', args: {'title': roomLabel(room)}),
      action: i18n('delete'),
    );
    if (!confirmed) return false;
    await _store.history.clear([room]);
    AppNavigator.toast(i18n('history_removed'));
    return true;
  });

  /// Removes the entries shown (all, or those the filter matches) after
  /// asking; entries watched again since stay (3.x `_clearHistory`).
  Future<void> _clear() => _mutate(() async {
    final shown = _shown;
    if (shown.isEmpty) return false;
    final filtered = shown.length != _rooms.length;
    final count = {'count': '${shown.length}'};
    final confirmed = await _confirm(
      title: i18n('clear_history'),
      message: filtered
          ? i18n('history_clear_filtered_confirm', args: count)
          : i18n('clear_history_confirm_named', args: count),
      action: i18n('clear'),
    );
    if (!confirmed) return false;
    await _store.history.clear(shown);
    AppNavigator.toast(i18n('history_cleared', args: count));
    return true;
  });

  Future<void> _editLimit() => showHistoryLimitDialog(
    context,
    limit: _store.settings.get(Settings.historyLimit),
    count: _rooms.length,
    save: _store.history.setLimit,
  );

  void _toggleFilter() {
    setState(() {
      _filtering = !_filtering;
      if (!_filtering) _query.clear();
    });
    if (_filtering) _queryFocus.requestFocus();
  }

  /// Back and Esc close the filter first (button 1).
  void _back() {
    if (_filtering) {
      _toggleFilter();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  void _openMenu(LiveRoom room) => unawaited(
    showRoomMenu(
      context,
      store: _store,
      room: room,
      detail: historyWatchedLabel(room.lastWatchedAt, ref.read(historyClockProvider)()),
      actions: [
        RoomMenuAction(
          key: const ValueKey('history-menu-remove'),
          icon: AppIcons.delete,
          label: i18n('remove_history_entry_named', args: {'title': roomLabel(room)}),
          danger: true,
          onSelected: () => unawaited(_remove(room)),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rooms = ref.watch(historyRoomsProvider);
    final limit = watchSetting(ref, Settings.historyLimit);
    final all = rooms.value ?? const <LiveRoom>[];
    final shown = projectRoomList(ref, filterHistory(all, _filtering ? _query.text : ''), RoomListSurface.history);
    final onHistoryTab = _tabIndex == 0;
    return PopScope(
      canPop: !(_filtering && onHistoryTab),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _filtering && onHistoryTab) _toggleFilter();
      },
      child: EscapeBack(
        // Esc is Back: the filter closes first.
        onEscape: _back,
        child: Scaffold(
          appBar: AppBar(
            centerTitle: centredPageTitle,
            titleSpacing: 4,
            // "观看记录" with "18 / 50 条" under it (c2, Z1 A), centred as 3.x.
            title: PageTitle(
              centred: true,
              title: i18n('watch_history'),
              subtitle: limit == unlimitedHistoryLimit
                  ? i18n('history_count_unlimited', args: {'count': '${all.length}'})
                  : i18n('history_count_of_limit', args: {'count': '${all.length}', 'limit': '$limit'}),
            ),
            // BR-069: trimmed to filter + ⋮ (AppAnchoredMenu) on Tab 0, ⋮ on Tab 1.
            actions: [
              if (onHistoryTab)
                IconButton(
                  key: const ValueKey('history-filter'),
                  tooltip: i18n(_filtering ? 'history_filter_close' : 'history_filter'),
                  icon: Icon(_filtering ? AppIcons.filterOff : AppIcons.filter),
                  onPressed: all.isEmpty && !_filtering ? null : _toggleFilter,
                ),
              ValueListenableBuilder(
                valueListenable: _progress,
                builder: (context, progress, _) => AppMenuButton<_HistoryMenuAction>(
                  buttonKey: const ValueKey('history-more'),
                  tooltip: i18n('more'),
                  icon: const Icon(AppIcons.more),
                  entries: () => onHistoryTab
                      ? [
                          AppMenuEntry(
                            key: const ValueKey('history-refresh'),
                            value: _HistoryMenuAction.refresh,
                            icon: AppIcons.refresh,
                            label: i18n('history_refresh_status'),
                            enabled: shown.isNotEmpty && progress == null,
                          ),
                          AppMenuEntry(
                            key: const ValueKey('history-limit'),
                            value: _HistoryMenuAction.limit,
                            icon: AppIcons.historyLimit,
                            label: i18n('history_limit'),
                          ),
                          if (shown.isNotEmpty)
                            AppMenuEntry(
                              key: const ValueKey('history-clear'),
                              value: _HistoryMenuAction.clear,
                              icon: AppIcons.clearHistory,
                              label: i18n('clear_history'),
                              danger: true,
                              divider: true,
                              enabled: !_mutating,
                            ),
                        ]
                      : [
                          AppMenuEntry(
                            key: const ValueKey('watch-journal-export'),
                            value: _HistoryMenuAction.journalExport,
                            icon: AppIcons.exportFile,
                            label: i18n('watch_journal_export'),
                            enabled: !(_journalKey.currentState?.busy ?? false),
                          ),
                          AppMenuEntry(
                            key: const ValueKey('watch-journal-clear'),
                            value: _HistoryMenuAction.journalClear,
                            icon: AppIcons.clearLog,
                            label: i18n('watch_journal_clear'),
                            danger: true,
                            divider: true,
                            enabled: !(_journalKey.currentState?.busy ?? false),
                          ),
                        ],
                  onSelected: (action) => switch (action) {
                    _HistoryMenuAction.refresh => unawaited(_refreshView.currentState?.show()),
                    _HistoryMenuAction.limit => unawaited(_editLimit()),
                    _HistoryMenuAction.clear => unawaited(_clear()),
                    _HistoryMenuAction.journalExport => unawaited(_journalKey.currentState?.exportJournal()),
                    _HistoryMenuAction.journalClear => unawaited(_journalKey.currentState?.clearJournal()),
                  },
                ),
              ),
              const SizedBox(width: 4),
            ],
            bottom: TabBar(
              key: const ValueKey('history-tabs'),
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerHeight: 0,
              tabs: [
                Tab(key: const ValueKey('history-tab-recent'), text: i18n('history')),
                Tab(key: const ValueKey('history-watch-journal'), text: i18n('watch_journal_title')),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabs,
            physics: const PureLivePageScrollPhysics(),
            children: [
              Column(
                children: [
                  if (_filtering) _filterField(context, shown.length),
                  if (all.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.xxs,
                          children: [
                            RoomListSortButton(
                              key: const ValueKey('history-sort'),
                              store: _store,
                              surface: RoomListSurface.history,
                              rooms: () => _shown,
                              scopeIdentity: () => '$_filtering|${_query.text}',
                            ),
                            FollowBatchButton(key: const ValueKey('history-batch-follows'), rooms: () => _shown),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: switch (rooms) {
                            AsyncValue(value: final _?) when all.isEmpty => AppStatusView(
                              key: const ValueKey('history-empty'),
                              type: AppStatusType.empty,
                              icon: AppIcons.historyEmpty,
                              title: i18n('empty_history'),
                              subtitle: i18n('history_empty_hint'),
                            ),
                            AsyncValue(value: final _?) when shown.isEmpty => AppStatusView(
                              key: const ValueKey('history-filter-empty'),
                              type: AppStatusType.empty,
                              icon: AppIcons.noResults,
                              title: i18n('history_filter_empty'),
                              subtitle: '',
                            ),
                            AsyncValue(value: final _?) => _grid(context, shown, mixed: mixesPlatforms(all)),
                            AsyncValue(error: final error?) => AppStatusView(
                              type: AppStatusType.error,
                              details: '$error',
                              buttonText: i18n('status_retry_button'),
                              onButtonPressed: () => ref.invalidate(historyRoomsProvider),
                            ),
                            // A list's first load is a static skeleton (U.1c c3).
                            _ => const RoomGridSkeleton(key: ValueKey('history-skeleton')),
                          },
                        ),
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: ValueListenableBuilder(
                            valueListenable: _progress,
                            builder: (context, progress, _) => progress == null
                                ? const SizedBox.shrink()
                                : LinearProgressIndicator(
                                    key: const ValueKey('history-progress'),
                                    value: progress,
                                    minHeight: 2,
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              HistoryWatchJournalBody(key: _journalKey, store: _store),
            ],
          ),
        ),
      ),
    );
  }

  /// Inline pill filter field for Tab 0 (`BR-070`).
  Widget _filterField(BuildContext context, int matches) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final border = OutlineInputBorder(
      borderRadius: AppRadii.pill,
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: TextField(
          key: const ValueKey('history-filter-field'),
          controller: _query,
          focusNode: _queryFocus,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          style: styles.t14,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: tokens.surface2,
            hintText: i18n('history_filter_hint'),
            hintStyle: styles.t14.copyWith(color: tokens.inkSecondary),
            prefixIcon: Icon(AppIcons.filter, size: 18, color: tokens.inkSecondary),
            suffixText: _query.text.isEmpty ? null : i18n('history_filter_matches', args: {'count': '$matches'}),
            suffixStyle: styles.t12Muted.tabular,
            border: border,
            enabledBorder: border,
            focusedBorder: border,
            contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 10),
          ),
        ),
      ),
    );
  }

  /// The rooms by day (c3): each day's heading with its count, then a grid
  /// whose columns follow the width (c8, docs/specs/UI.md §5.3).
  Widget _grid(BuildContext context, List<LiveRoom> rooms, {required bool mixed}) {
    final appearance = watchCardAppearance(ref);
    final fontSizes = watchFontSizes(ref);
    final policy = watchAudiencePolicy(ref);
    // Issue #10: followed rooms have their heart here too.
    final followed = ref.watch(followKeysProvider).value ?? const <String>{};
    final windowWidth = MediaQuery.sizeOf(context).width;
    final padding = roomGridPaddingFor(windowWidth);
    final spacing = roomGridGapFor(windowWidth, watchSetting(ref, Settings.crossAxisSpacing));
    final mainSpacing = roomGridGapFor(windowWidth, watchSetting(ref, Settings.mainAxisSpacing));
    final sections = roomListOrderOf(ref, RoomListSurface.history) == RoomListOrder.legacy
        ? historySections(rooms, ref.read(historyClockProvider)())
        : [(null, rooms)];
    final showJournal = watchSetting(ref, Settings.watchJournalEnabled);
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        var journal = showJournal ? watchJournalCaptionMetrics(context) : (height: 0.0, width: 0.0);
        var geometry = RoomGridGeometry.ofGrid(
          context,
          ref,
          width: constraints.maxWidth,
          spacing: spacing,
          appearance: appearance,
          fontSizes: fontSizes,
        );
        final availableWidth = constraints.maxWidth - padding * 2;
        final itemWidth = (availableWidth - spacing * (geometry.columns - 1)) / geometry.columns;
        if (showJournal && journal.width > itemWidth) {
          final columns = ((availableWidth + spacing) / (journal.width + spacing)).floor().clamp(1, geometry.columns);
          geometry = RoomGridGeometry.of(
            context,
            width: constraints.maxWidth,
            spacing: spacing,
            appearance: appearance,
            fontSizes: fontSizes,
            minColumns: columns,
            maxColumns: columns,
          );
        }
        if (showJournal) {
          final captionWidth = (availableWidth - spacing * (geometry.columns - 1)) / geometry.columns;
          journal = watchJournalCaptionMetrics(context, maxWidth: captionWidth > 0 ? captionWidth : 1);
        }
        final journalHeight = journal.height;
        return AppRefreshView(
          key: _refreshView,
          onRefresh: _refresh,
          builder: (context, physics) => CustomScrollView(
            key: const ValueKey('history-grid'),
            physics: physics,
            slivers: [
              for (final (section, sectionRooms) in sections) ...[
                if (section != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(padding, 12, padding, 6),
                      child: Text(
                        '${historySectionTitle(section)} · ${sectionRooms.length}',
                        key: ValueKey('history-section-${section.name}'),
                        style: context.textStyles.t13SemiBold.copyWith(color: scheme.primary).tabular,
                      ),
                    ),
                  ),
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: padding),
                  sliver: SliverGrid.builder(
                    gridDelegate: showJournal
                        ? SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: geometry.columns,
                            crossAxisSpacing: spacing,
                            mainAxisSpacing: mainSpacing,
                            mainAxisExtent: geometry.extent + journalHeight,
                          )
                        : geometry.delegate(spacing: spacing, mainSpacing: mainSpacing),
                    itemCount: sectionRooms.length,
                    itemBuilder: (context, index) {
                      final room = sectionRooms[index];
                      final card = LiveRoomCard(
                        key: ValueKey('history-card-${room.identityKey}'),
                        data: policy.cardOf(room),
                        appearance: appearance,
                        // The history mixes platforms: an automatic badge shows (U.4a c2).
                        mixedPlatforms: mixed,
                        followed: followed.contains(room.identityKey),
                        showDelete: true,
                        deleteTooltip: i18n('remove_history_entry_named', args: {'title': roomLabel(room)}),
                        onDelete: _mutating ? null : () => unawaited(_remove(room)),
                        onTap: () => unawaited(AppNavigator.toLiveRoomDetail(liveRoom: room)),
                        onLongPress: () => _openMenu(room),
                      );
                      if (!showJournal) return card;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: card),
                          SizedBox(
                            height: journalHeight,
                            child: WatchJournalSummary(store: _store, room: room, compact: true),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
              const SliverToBoxAdapter(child: SizedBox(height: roomGridPadding + 12)),
            ],
          ),
        );
      },
    );
  }
}

enum _HistoryMenuAction { refresh, limit, clear, journalExport, journalClear }
