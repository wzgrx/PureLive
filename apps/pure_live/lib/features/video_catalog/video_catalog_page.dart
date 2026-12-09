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
  final FocusNode _sortFocus = FocusNode(debugLabel: 'video loaded sort');
  bool _sortFromCategory = true;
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
      _grid = GlobalKey<TvGridState>();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(feed.initialize());
  }

  void _selectCategory(VideoCatalogCategory category) {
    setState(() => _grid = GlobalKey<TvGridState>());
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_feed!.select(category));
  }

  bool _focusSort() {
    if (_sortFocus.context == null) return false;
    _sortFocus.requestFocus();
    return true;
  }

  bool _focusSortFromTabs({required bool secondary}) {
    _sortFromCategory = secondary;
    return _focusSort();
  }

  bool _returnFromSort() {
    final origin = _sortFromCategory ? _categoryTabs : _platformTabs;
    return (origin.currentState?.focusRemembered() ?? false) ||
        (_categoryTabs.currentState?.focusSelected() ?? false) ||
        (_platformTabs.currentState?.focusSelected() ?? false);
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
    if (mounted && tv) _focusSort();
  }

  ArchiveRecording _recording(CatalogVideo v) =>
      ArchiveRecording(v.video, title: v.title, cover: v.cover, date: v.publishedAt, duration: v.duration);
  Future<void> _play(CatalogVideo item) async {
    if (_opening) return;
    setState(() => _opening = true);
    final owner = _feed;
    final category = owner?.category?.key;
    final generation = owner?.generation;
    final entries = [
      for (final item in sortLoadedCatalogVideos(owner?.items ?? <CatalogVideo>[], _order)) _recording(item),
    ];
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
    _sortFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(videoCatalogSourcesProvider);
    final feed = _feed;
    _order = roomListOrderOf(ref, RoomListSurface.video);
    final items = sortLoadedCatalogVideos(feed?.items ?? const <CatalogVideo>[], _order);
    final tv = UiMode.parse(watchSetting(ref, Settings.uiMode)).showsTv(television: TvDevice.isTelevision);
    final sites = sources.keys.toList();
    final categories = feed?.categories ?? <VideoCatalogCategory>[];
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
          onRight: () => _focusSortFromTabs(secondary: secondary),
          onUp: secondary ? () => _platformTabs.currentState?.focusSelected() ?? false : null,
          tabs: [for (var i = 0; i < ids.length; i++) TvTab(id: ids[i], label: labels[i])],
          selected: selected.clamp(0, (ids.length - 1).clamp(0, ids.length)),
          onSelect: onSelect,
          secondary: secondary,
        );
      }
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var i = 0; i < ids.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  key: ValueKey('video-category-${ids[i]}'),
                  label: Text(labels[i]),
                  selected: i == selected,
                  onSelected: (_) => onSelect(i),
                ),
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
              [
                for (final c in categories)
                  switch ((c.site, c.id)) {
                    ('kwai', 'Film&TV') => i18n('video_catalog_kwai_film'),
                    ('kwai', 'Comedy') => i18n('video_catalog_kwai_comedy'),
                    ('kwai', 'Liferecord') => i18n('video_catalog_kwai_liferecord'),
                    ('kwai', 'Sports') => i18n('video_catalog_kwai_sports'),
                    _ => c.name,
                  },
              ],
              categories.indexWhere((c) => c.key == feed?.category?.key),
              (index) => _selectCategory(categories[index]),
              secondary: true,
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: tv
                ? TvButton(
                    key: const ValueKey('video-sort-loaded'),
                    focusNode: _sortFocus,
                    label: i18n('room_list_sort'),
                    onTap: () => unawaited(_sortLoaded(true)),
                    onKey: (_, event) {
                      if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
                      if (event.logicalKey == LogicalKeyboardKey.arrowDown && (_grid.currentState?.enter() ?? false)) {
                        return KeyEventResult.handled;
                      }
                      if ((event.logicalKey == LogicalKeyboardKey.arrowUp ||
                              event.logicalKey == LogicalKeyboardKey.arrowLeft) &&
                          _returnFromSort()) {
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                  )
                : TextButton.icon(
                    key: const ValueKey('video-sort-loaded'),
                    icon: const Icon(AppIcons.sort),
                    label: Text(i18n('room_list_sort')),
                    onPressed: () => unawaited(_sortLoaded(false)),
                  ),
          ),
          if (feed?.source case final LiveDirectoryNotice notice)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
              child: Text(
                i18n(notice.directoryNoticeKey),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          if (feed?.busy ?? true) const LinearProgressIndicator(),
          if (tv && feed?.error != null && feed!.items.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                children: [
                  Text(i18n('video_catalog_load_failed')),
                  TextButton(onPressed: feed.busy ? null : () => unawaited(feed.retry()), child: Text(i18n('retry'))),
                ],
              ),
            ),
          Expanded(
            child: feed == null
                ? const SizedBox.shrink()
                : tv && feed.items.isNotEmpty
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
                : ListView(
                    key: ValueKey('video-catalog-list-$_site'),
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    children: [
                      if (feed.error != null)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              Text(describeLoadError(feed.error), textAlign: TextAlign.center),
                              TextButton(
                                onPressed: feed.busy ? null : () => unawaited(feed.retry()),
                                child: Text(i18n('retry')),
                              ),
                            ],
                          ),
                        ),
                      if (!feed.busy && feed.error == null && feed.items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.all(32),
                          child: Text(i18n('video_catalog_empty'), textAlign: TextAlign.center),
                        ),
                      for (final item in items)
                        Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 960),
                            child: ArchiveRecordingTile(
                              key: ValueKey('catalog-video-${item.key}'),
                              recording: _recording(item),
                              tv: tv,
                              showAuthor: true,
                              onTap: _opening ? null : () => unawaited(_play(item)),
                            ),
                          ),
                        ),
                      if (feed.hasMore && !feed.busy && feed.error == null)
                        Center(
                          child: TextButton(
                            onPressed: () => unawaited(feed.loadMore()),
                            child: Text(i18n('video_catalog_more')),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
