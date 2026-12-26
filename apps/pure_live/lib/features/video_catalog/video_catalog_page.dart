import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/app/ui_mode.dart';
import 'package:pure_live/app/video_catalog.dart';
import 'package:pure_live/app/vod.dart';
import 'package:pure_live/features/replay/replay_page.dart';
import 'package:pure_live/features/video_catalog/video_catalog_order.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/shared/rooms/archive/archive_player_page.dart';
import 'package:pure_live/shared/rooms/archive/archive_recording.dart';
import 'package:pure_live/shared/rooms/room_list_projection.dart';
import 'package:pure_live/shared/rooms/room_list_tools.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/shared/video_catalog/video_catalog_feed.dart';
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/video/video_widgets.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_grid.dart';
import 'package:pure_live/tv/widgets/tv_room_card.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

/// Ordinary videos on each platform, sharing the established room player.
class PublicVideoCatalogPage extends ConsumerStatefulWidget {
  /// Categories and public lists do not require an account.
  const new({super.key});
  @override
  ConsumerState<PublicVideoCatalogPage> createState() => _PublicVideoCatalogPageState();
}

class _PublicVideoCatalogPageState extends ConsumerState<PublicVideoCatalogPage> {
  final _scroll = ScrollController();
  final _platformTabs = GlobalKey<TvTabBarState>();
  final _categoryTabs = GlobalKey<TvTabBarState>();
  GlobalKey<TvGridState> _grid = GlobalKey<TvGridState>();
  VideoCatalogFeed? _feed;
  String? _site;
  bool _opening = false;
  RoomListOrder _order = RoomListOrder.legacy;
  final TextEditingController _filterController = TextEditingController();
  final FocusNode _batchFocus = FocusNode(debugLabel: 'video next batch');
  final FocusNode _filterFocus = FocusNode(debugLabel: 'video filter');
  final FocusNode _sortFocus = FocusNode(debugLabel: 'video loaded sort');
  String _filterQuery = '';
  bool _filterOpen = false;
  bool _toolbarFromCategory = true;
  Future<void> _retirement = Future.value();
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sources = ref.read(videoCatalogSourcesProvider);
      if (sources.isNotEmpty) _selectSite(sources.keys.first);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _platformTabs.currentState?.focusSelected();
      });
    });
  }

  void _nearEnd() {
    if (_scroll.hasClients && _scroll.position.extentAfter < 400) {
      final feed = _feed;
      if (feed != null && feed.error == null && feed.items.isNotEmpty) unawaited(feed.loadMore());
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _selectSite(String site) {
    if (_site == site) return;
    final source = ref.read(videoCatalogSourcesProvider)[site];
    if (source == null) return;
    _feed?.removeListener(_changed);
    _feed?.dispose();
    final feed = VideoCatalogFeed(source)..addListener(_changed);
    setState(() {
      _site = site;
      _feed = feed;
      _filterQuery = '';
      _filterOpen = false;
      _filterController.clear();
      _grid = GlobalKey<TvGridState>();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(feed.initialize());
  }

  void _selectCategory(VideoCatalogCategory category) {
    setState(() {
      _filterQuery = '';
      _filterOpen = false;
      _filterController.clear();
      _grid = GlobalKey<TvGridState>();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_feed!.select(category));
  }

  void _setFilter(String query) {
    if (_filterQuery == query) return;
    setState(() {
      _filterQuery = query;
      _grid = GlobalKey<TvGridState>();
    });
  }

  void _clearFilter() {
    _filterController.clear();
    setState(() {
      _filterQuery = '';
      _filterOpen = false;
      _grid = GlobalKey<TvGridState>();
    });
  }

  Future<void> _nextBatch() async {
    final feed = _feed;
    if (feed == null || feed.busy) return;
    final changed = await feed.nextBatch();
    if (!mounted || !identical(feed, _feed)) return;
    setState(() => _grid = GlobalKey<TvGridState>());
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (feed.error == null && !changed && feed.items.isNotEmpty) {
      AppNavigator.toast(i18n('video_catalog_batch_unchanged'));
    }
  }

  bool _focusNode(FocusNode node) {
    if (node.context == null) return false;
    node.requestFocus();
    return true;
  }

  bool _focusToolbarFromTabs({required bool secondary}) {
    _toolbarFromCategory = secondary;
    return _focusNode(_sortFocus) || _focusNode(_batchFocus) || _focusNode(_filterFocus);
  }

  bool _returnFromToolbar() {
    final origin = _toolbarFromCategory ? _categoryTabs : _platformTabs;
    return (origin.currentState?.focusRemembered() ?? false) ||
        (_categoryTabs.currentState?.focusSelected() ?? false) ||
        (_platformTabs.currentState?.focusSelected() ?? false);
  }

  Future<void> _openTvFilterDialog() async {
    final controller = TextEditingController(text: _filterQuery);
    try {
      final result = await showAppDialog<String>(
        context: context,
        builder: (dialogContext) => AppDialog(
          key: const ValueKey('video-filter-dialog'),
          title: i18n('video_catalog_filter'),
          content: TextField(
            key: const ValueKey('video-filter-dialog-field'),
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (value) => Navigator.pop(dialogContext, value),
            decoration: InputDecoration(
              hintText: i18n('video_catalog_filter_hint'),
              prefixIcon: const Icon(AppIcons.search),
            ),
          ),
          actions: [
            if (_filterQuery.isNotEmpty)
              TextButton(
                key: const ValueKey('video-filter-dialog-clear'),
                onPressed: () => Navigator.pop(dialogContext, ''),
                child: Text(i18n('video_catalog_filter_clear')),
              ),
            const DialogCancelButton(),
            DialogActionButton(
              key: const ValueKey('video-filter-dialog-apply'),
              label: i18n('confirm'),
              onPressed: () => Navigator.pop(dialogContext, controller.text),
            ),
          ],
        ),
      );
      if (mounted && result != null) {
        _filterController.text = result;
        _setFilter(result);
      }
    } finally {
      controller.dispose();
    }
    if (mounted) _focusNode(_filterFocus);
  }

  Future<void> _sortLoaded(bool tv) async {
    await chooseLoadedRoomListOrder(
      context,
      store: ref.read(storeProvider),
      surface: RoomListSurface.video,
      nativeTv: tv,
      labels: {
        RoomListOrder.nameAscending: i18n('video_catalog_sort_author_ascending'),
        RoomListOrder.nameDescending: i18n('video_catalog_sort_author_descending'),
      },
    );
    if (mounted && tv) _focusNode(_sortFocus);
  }

  ArchiveRecording _recording(CatalogVideo v) =>
      ArchiveRecording(v.video, title: v.title, cover: v.cover, date: v.publishedAt, duration: v.duration);
  Future<void> _play(CatalogVideo item) async {
    if (_opening) return;
    setState(() => _opening = true);
    final owner = _feed;
    final category = owner?.category?.key;
    final generation = owner?.generation;
    final visible = filterLoadedCatalogVideos(
      sortLoadedCatalogVideos(owner?.items ?? <CatalogVideo>[], _order),
      _filterQuery,
    );
    final entries = [for (final video in visible) _recording(video)];
    try {
      await ref.read(beforeArchivePlaybackProvider)();
      await _retirement;
      if (!mounted ||
          owner == null ||
          !identical(owner, _feed) ||
          category != _feed?.category?.key ||
          generation != owner.generation ||
          !owner.items.any((current) => current.site == item.site && current.id == item.id)) {
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ArchivePlayerPage(
            videoId: item.id,
            recording: _recording(item),
            recordings: entries,
            archiveVideo: item.video is HuyaArchiveVideo ? item.video as HuyaArchiveVideo : null,
            bilibiliVideo: item.video is VodArchive ? item.video as VodArchive : null,
            onRetire: (future) => _retirement = future,
          ),
        ),
      );
      await _retirement;
    } on Object {
      if (mounted) AppNavigator.toast(i18n('replay_open_failed'));
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  void dispose() {
    _feed?.removeListener(_changed);
    _feed?.dispose();
    _scroll.dispose();
    _filterController.dispose();
    _batchFocus.dispose();
    _filterFocus.dispose();
    _sortFocus.dispose();
    super.dispose();
  }

  String _categoryLabel(VideoCatalogCategory category) => switch ((category.site, category.id)) {
    ('kwai', 'Film&TV') => i18n('video_catalog_kwai_film'),
    ('kwai', 'Comedy') => i18n('video_catalog_kwai_comedy'),
    ('kwai', 'Liferecord') => i18n('video_catalog_kwai_liferecord'),
    ('kwai', 'Sports') => i18n('video_catalog_kwai_sports'),
    ('youtube', _) when category.name == 'Shorts · Shorts' => 'Shorts',
    _ => category.name,
  };

  KeyEventResult _handleToolbarKey(KeyEvent event, {FocusNode? left, FocusNode? right}) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown && (_grid.currentState?.enter() ?? false)) {
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight && right != null && _focusNode(right)) {
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      if (left != null && _focusNode(left)) return KeyEventResult.handled;
      if (_returnFromToolbar()) return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp && _returnFromToolbar()) {
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _errorBanner(BuildContext context, VideoCatalogFeed feed) => StatusBanner(
    key: const ValueKey('video-catalog-error-banner'),
    kind: StatusBannerKind.error,
    title: i18n('video_catalog_load_failed'),
    text: describeLoadError(feed.error),
    actions: [
      (
        key: const ValueKey('video-catalog-error-retry'),
        label: i18n('retry'),
        onPressed: feed.busy ? null : () => unawaited(feed.retry()),
      ),
    ],
  );

  String _formatDate(DateTime date) {
    final local = date.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    return '${local.year}-$month-$day';
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(videoCatalogSourcesProvider);
    final feed = _feed;
    _order = roomListOrderOf(ref, RoomListSurface.video);
    final sorted = sortLoadedCatalogVideos(feed?.items ?? const <CatalogVideo>[], _order);
    final items = filterLoadedCatalogVideos(sorted, _filterQuery);
    final hasFilter = _filterQuery.trim().isNotEmpty;
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode)).showsTv(television: TvDevice.isTelevision);
    final sites = sources.keys.toList();
    final categories = feed?.categories ?? <VideoCatalogCategory>[];
    final scheme = Theme.of(context).colorScheme;
    Widget tabs(
      List<String> ids,
      List<String> labels,
      int selected,
      ValueChanged<int> onSelect, {
      bool secondary = false,
    }) {
      if (tv) {
        return TvTabBar(
          key: secondary ? _categoryTabs : _platformTabs,
          onDown: secondary
              ? () => _grid.currentState?.enter() ?? false
              : () => _categoryTabs.currentState?.focusSelected() ?? false,
          onRight: () => _focusToolbarFromTabs(secondary: secondary),
          onUp: secondary ? () => _platformTabs.currentState?.focusSelected() ?? false : null,
          tabs: [for (var i = 0; i < ids.length; i++) TvTab(id: ids[i], label: labels[i])],
          selected: selected.clamp(0, (ids.length - 1).clamp(0, ids.length)),
          onSelect: onSelect,
          secondary: secondary,
        );
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const PureLiveBoundedScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        child: Row(
          spacing: AppSpacing.xs,
          children: [
            for (var i = 0; i < ids.length; i++)
              AppChip(
                key: ValueKey('video-category-${ids[i]}'),
                leading: secondary ? null : PlatformLogo(ids[i], size: 16),
                showCheckmark: false,
                label: labels[i],
                selected: i == selected,
                onSelected: () => onSelect(i),
              ),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(i18n('video_catalog_title')),
        actions: [
          IconButton(
            tooltip: i18n('refresh'),
            onPressed: feed == null || feed.busy ? null : () => unawaited(feed.initialize()),
            icon: const Icon(AppIcons.refresh),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: tabs(
              sites,
              [
                for (final site in sites)
                  switch (site) {
                    'bilibili' => i18n('video_catalog_site_bilibili'),
                    'huya' => i18n('video_catalog_site_huya'),
                    'douyu' => i18n('video_catalog_site_douyu'),
                    'kuaishou' => i18n('video_catalog_site_kuaishou'),
                    'kwai' => i18n('video_catalog_site_kwai'),
                    'instagram' => i18n('video_catalog_site_instagram'),
                    'douyin' => i18n('video_catalog_site_douyin'),
                    'xiaohongshu' => i18n('video_catalog_site_xiaohongshu'),
                    'youtube' => i18n('video_catalog_site_youtube'),
                    'tiktok' => i18n('video_catalog_site_tiktok'),
                    _ => ref.read(appServicesProvider).sites.of(site).name,
                  },
              ],
              sites.indexOf(_site ?? ''),
              (index) => _selectSite(sites[index]),
            ),
          ),
          if (categories.isNotEmpty)
            tabs(
              [for (final c in categories) c.key],
              [for (final c in categories) _categoryLabel(c)],
              categories.indexWhere((c) => c.key == feed?.category?.key),
              (index) => _selectCategory(categories[index]),
              secondary: true,
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: tv
                  ? Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.end,
                      children: [
                        TvButton(
                          key: const ValueKey('video-sort-loaded'),
                          focusNode: _sortFocus,
                          label: i18n('room_list_sort'),
                          onTap: () => unawaited(_sortLoaded(true)),
                          onKey: (_, event) => _handleToolbarKey(event, right: _batchFocus),
                        ),
                        TvButton(
                          key: const ValueKey('video-next-batch'),
                          focusNode: _batchFocus,
                          label: i18n('video_catalog_next_batch'),
                          onTap: feed == null || feed.busy ? null : () => unawaited(_nextBatch()),
                          onKey: (_, event) => _handleToolbarKey(event, left: _sortFocus, right: _filterFocus),
                        ),
                        TvButton(
                          key: const ValueKey('video-filter-toggle'),
                          focusNode: _filterFocus,
                          label: hasFilter
                              ? '${i18n('video_catalog_filter')}: ${_filterQuery.trim()}'
                              : i18n('video_catalog_filter'),
                          onTap: () => unawaited(_openTvFilterDialog()),
                          onKey: (_, event) => _handleToolbarKey(event, left: _batchFocus),
                        ),
                      ],
                    )
                  : Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton.icon(
                          key: const ValueKey('video-filter-toggle'),
                          icon: const Icon(AppIcons.search),
                          label: Text(i18n('video_catalog_filter')),
                          onPressed: () {
                            setState(() {
                              _filterOpen = !_filterOpen;
                              if (!_filterOpen && _filterQuery.isNotEmpty) {
                                _filterController.clear();
                                _filterQuery = '';
                              }
                            });
                          },
                        ),
                        TextButton.icon(
                          key: const ValueKey('video-next-batch'),
                          icon: const Icon(AppIcons.syncAll),
                          label: Text(i18n('video_catalog_next_batch')),
                          onPressed: feed == null || feed.busy ? null : () => unawaited(_nextBatch()),
                        ),
                        TextButton.icon(
                          key: const ValueKey('video-sort-loaded'),
                          icon: const Icon(AppIcons.sort),
                          label: Text(i18n('room_list_sort')),
                          onPressed: () => unawaited(_sortLoaded(false)),
                        ),
                      ],
                    ),
            ),
          ),
          if (!tv && (_filterOpen || hasFilter))
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xxs, AppSpacing.sm, AppSpacing.xxs),
              child: Builder(
                builder: (context) {
                  final tokens = LiveColorTokens.of(context);
                  final border = OutlineInputBorder(
                    borderRadius: AppRadii.pill,
                    borderSide: BorderSide(color: tokens.borderSubtle),
                  );
                  return ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: TextField(
                      key: const ValueKey('video-filter-field'),
                      controller: _filterController,
                      textInputAction: TextInputAction.search,
                      onChanged: _setFilter,
                      style: context.textStyles.t14,
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: tokens.surface2,
                        hintText: i18n('video_catalog_filter_hint'),
                        prefixIcon: Icon(AppIcons.search, size: 18, color: tokens.inkSecondary),
                        suffixIcon: hasFilter
                            ? IconButton(
                                key: const ValueKey('video-filter-clear'),
                                tooltip: i18n('video_catalog_filter_clear'),
                                onPressed: _clearFilter,
                                icon: const Icon(AppIcons.close, size: 18),
                              )
                            : null,
                        border: border,
                        enabledBorder: border,
                        focusedBorder: OutlineInputBorder(
                          borderRadius: AppRadii.pill,
                          borderSide: BorderSide(color: scheme.primary, width: 1.5),
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 10),
                      ),
                    ),
                  );
                },
              ),
            ),
          if (feed?.source case final LiveDirectoryNotice notice)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
              child: Text(
                i18n(notice.directoryNoticeKey),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          if (feed?.busy ?? true) const LinearProgressIndicator(),
          if (feed != null && feed.error != null && feed.items.isNotEmpty) _errorBanner(context, feed),
          Expanded(
            child: feed == null
                ? const SizedBox.shrink()
                : feed.error != null && feed.items.isEmpty
                ? AppStatusView(
                    key: const ValueKey('video-catalog-error'),
                    type: feed.error is NeedsLogin || feed.error is RiskControl
                        ? AppStatusType.restricted
                        : AppStatusType.error,
                    title: i18n('video_catalog_load_failed'),
                    subtitle: describeLoadError(feed.error),
                    buttonText: i18n('retry'),
                    buttonIcon: AppIcons.retry,
                    onButtonPressed: feed.busy ? null : () => unawaited(feed.retry()),
                  )
                : !feed.busy && feed.error == null && feed.items.isEmpty
                ? AppStatusView(
                    key: const ValueKey('video-catalog-empty'),
                    type: AppStatusType.empty,
                    icon: AppIcons.noResults,
                    title: i18n('video_catalog_empty'),
                    buttonText: i18n('refresh'),
                    buttonIcon: AppIcons.refresh,
                    onButtonPressed: () => unawaited(feed.initialize()),
                  )
                : !feed.busy && feed.items.isNotEmpty && items.isEmpty
                ? AppStatusView(
                    key: const ValueKey('video-catalog-filter-empty'),
                    type: AppStatusType.empty,
                    icon: AppIcons.search,
                    title: i18n('video_catalog_filter_empty', args: {'query': _filterQuery.trim()}),
                    buttonText: i18n('video_catalog_filter_clear'),
                    buttonIcon: AppIcons.close,
                    onButtonPressed: _clearFilter,
                  )
                : tv && items.isNotEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      final scale = TvScale.of(context);
                      final columns = tvRoomColumns(scale.textScale);
                      final width = (constraints.maxWidth - 32 - 16 * (columns - 1)) / columns;
                      final height = TvRoomCard.heightFor(
                        width,
                        scale,
                      ).clamp(1.0, (constraints.maxHeight - 32).clamp(1.0, double.infinity));
                      return TvGrid(
                        key: _grid,
                        itemCount: items.length,
                        columns: columns,
                        aspectRatio: width / height,
                        padding: const EdgeInsets.all(16),
                        mainSpacing: 16,
                        crossSpacing: 16,
                        onEndReached: () {
                          if (feed.error == null) unawaited(feed.loadMore());
                        },
                        onLeaveUp: () =>
                            (_categoryTabs.currentState?.focusSelected() ?? false) ||
                            (_platformTabs.currentState?.focusSelected() ?? false),
                        itemBuilder: (context, index, node, onKey) {
                          final item = items[index];
                          return TvVideoCard(
                            key: ValueKey('catalog-video-${item.key}'),
                            data: TvVideoCardData(
                              title: item.title,
                              cover: item.cover,
                              subtitle: item.author,
                              duration: item.duration > Duration.zero ? item.duration : null,
                            ),
                            focusNode: node,
                            onKey: onKey,
                            onTap: _opening ? null : () => unawaited(_play(item)),
                          );
                        },
                      );
                    },
                  )
                : LayoutBuilder(
                    builder: (context, constraints) {
                      const spacing = AppSpacing.sm;
                      final columns = mediaGridColumns(constraints.maxWidth);
                      final tileWidth = (constraints.maxWidth - spacing * (columns + 1)) / columns;
                      final extent = mediaCardExtent(context, tileWidth: tileWidth);
                      return CustomScrollView(
                        key: ValueKey('video-catalog-list-$_site'),
                        controller: _scroll,
                        physics: const PureLiveBoundedScrollPhysics(),
                        slivers: [
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(spacing, AppSpacing.xs, spacing, AppSpacing.md),
                            sliver: SliverGrid.builder(
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                crossAxisSpacing: spacing,
                                mainAxisSpacing: spacing,
                                mainAxisExtent: extent,
                              ),
                              itemCount: items.length,
                              itemBuilder: (context, index) {
                                final item = items[index];
                                final meta = [
                                  item.author,
                                  if (item.publishedAt case final date?) _formatDate(date),
                                ].where((part) => part.trim().isNotEmpty).join(' · ');
                                return ReplayMediaCard(
                                  key: ValueKey('catalog-video-${item.key}'),
                                  title: item.title,
                                  cover: item.cover,
                                  duration: item.duration,
                                  subtitle: meta,
                                  onTap: _opening ? null : () => unawaited(_play(item)),
                                );
                              },
                            ),
                          ),
                          if (feed.hasMore && !feed.busy && feed.error == null)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: AppSpacing.xl),
                                child: Center(
                                  child: OutlinedButton(
                                    onPressed: () => unawaited(feed.loadMore()),
                                    child: Text(i18n('video_catalog_more')),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
