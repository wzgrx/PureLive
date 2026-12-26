import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/favorite/favorite_controller.dart';
import 'package:pure_live/features/favorite/favorite_refresh_scope.dart';
import 'package:pure_live/features/favorite/favorite_refresh_tools.dart';
import 'package:pure_live/features/favorite/favorite_rules.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/navigation/home_menu_button.dart';
import 'package:pure_live/shared/navigation/page_back_handlers.dart';
import 'package:pure_live/shared/rooms/follow_batch_page.dart';
import 'package:pure_live/shared/rooms/paging.dart';
import 'package:pure_live/shared/rooms/platform_picker.dart';
import 'package:pure_live/shared/rooms/room_cards.dart';
import 'package:pure_live/shared/rooms/room_grid.dart';
import 'package:pure_live/shared/rooms/room_list_tools.dart';
import 'package:pure_live/shared/rooms/room_live_alert.dart';
import 'package:pure_live/shared/rooms/room_menu.dart';
import 'package:pure_live/shared/rooms/room_selection.dart';
import 'package:pure_live/shared/rooms/room_tags_dialog.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// The page width from which the platform tabs join the status tabs in the
/// app bar (docs/A-界面设计/A09-浏览界面/A09.3-关注 c3, choice C3).
const double favoriteOneRowWidth = 840;

/// The smallest large card when "compact mode" is off (U.4c c6: one column
/// on phones, like 3.x).
const double favoriteLargeCardMinWidth = 300;

/// The smallest row of the offline tab on wide screens (U.4c c5).
const double favoriteRowMinWidth = 320;

/// Follows (3.x `lib/modules/favorite`, docs/A-界面设计/A09-浏览界面/A09.3-关注): the live,
/// replay and offline tabs where the title would be, the platform tabs
/// ("all" and every platform with follows) and the tag strip, and one grid
/// per platform (swipe between them).
///
/// Kept from 3.x (c1): tag order, the start check, "view offline", pull to
/// refresh and refresh on selecting follows again, the desktop pages. Both
/// tab rows show their numbers (c4); from [favoriteOneRowWidth] the
/// platform tabs sit in the app bar right of the status tabs (c3); offline
/// follows are compact rows (c5); the grid follows popular's (c6); "all"
/// cards show their platform (c10).
///
/// Routes: `RoutePath.kFavorite`; also the first home tab.
class FavoritePage extends ConsumerStatefulWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  @override
  ConsumerState<FavoritePage> createState() => _FavoritePageState();
}

class _FavoritePageState extends ConsumerState<FavoritePage> with TickerProviderStateMixin {
  final Map<String, ({String stamp, List<LiveRoom> rooms})> _pageSnapshots = {};
  List<LiveRoom> _currentListRooms() => _controller.roomsFor(_controller.group, _controller.platform);
  List<LiveRoom> _currentPageRooms() {
    final item = _pageSnapshots[_controller.platform];
    if (item == null || item.stamp != _controller.categoryStamp(_controller.platform)) return const [];
    if (_controller.viewId != null && !_controller.selectedViewAvailable) return const [];
    return item.rooms;
  }

  late final FavoriteController _controller = ref.read(favoriteControllerProvider);
  late final TabController _status = TabController(
    length: FollowGroup.values.length,
    initialIndex: _controller.group.index,
    vsync: this,
    animationDuration: pureLiveTabTransitionDuration,
  );
  TabController? _platformTabs;
  List<String> _platforms = const [];
  bool _selecting = false;
  final Set<String> _selected = {};
  final FocusNode _selectionFocus = FocusNode(debugLabel: 'favorite room selection');
  PageBackHandlers? _homeBack;

  @override
  void initState() {
    super.initState();
    _status.addListener(_statusChanged);
    _controller
      ..requestedGroup.addListener(_showRequested)
      ..addListener(_changed);
    _syncPlatforms();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final handlers = widget.route.inHome ? PageBackScope.maybeOf(context) : null;
    if (identical(handlers, _homeBack)) return;
    _homeBack?.remove(this);
    _homeBack = handlers;
    handlers?.register(
      this,
      page: HomeMenu.favorites.id,
      consume: () {
        if (!mounted || !_selecting) return false;
        _toggleSelection();
        return true;
      },
    );
  }

  @override
  void dispose() {
    _homeBack?.remove(this);
    _selectionFocus.dispose();
    _controller
      ..requestedGroup.removeListener(_showRequested)
      ..removeListener(_changed);
    _status
      ..removeListener(_statusChanged)
      ..dispose();
    _platformTabs
      ?..removeListener(_platformChanged)
      ..dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    final existing = {for (final room in _controller.rooms) room.identityKey};
    _selected.retainWhere(existing.contains);
    setState(_syncPlatforms);
  }

  /// One platform tab per platform with follows, keeping the platform shown
  /// by id (3.x `_FavoriteSiteTabs`); a platform that lost its last follow
  /// falls back to "all".
  void _syncPlatforms() {
    final platforms = _controller.rooms.isEmpty ? const <String>[] : _controller.platforms;
    if (listEquals(platforms, _platforms) && (_platformTabs != null || platforms.isEmpty)) return;
    final old = _platformTabs;
    _platforms = platforms;
    _platformTabs = null;
    if (old != null) {
      old.removeListener(_platformChanged);
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    if (platforms.isEmpty) return;
    final index = platforms.indexOf(_controller.platform);
    _platformTabs = TabController(
      length: platforms.length,
      initialIndex: index < 0 ? 0 : index,
      vsync: this,
      animationDuration: pureLiveTabTransitionDuration,
    )..addListener(_platformChanged);
    if (index < 0) WidgetsBinding.instance.addPostFrameCallback((_) => _platformChanged());
  }

  void _platformChanged() {
    final tabs = _platformTabs;
    if (!mounted || tabs == null || tabs.indexIsChanging) return;
    _controller.selectPlatform(_platforms[tabs.index]);
  }

  void _statusChanged() {
    if (_status.indexIsChanging) return;
    _controller.selectGroup(FollowGroup.values[_status.index]);
  }

  void _showRequested() {
    final group = _controller.requestedGroup.value;
    if (group == null) return;
    _controller.requestedGroup.value = null;
    _status.animateTo(group.index);
  }

  Future<void> _refreshDirect() async {
    final pagingMode = ref.read(storeProvider).settings.get(Settings.favoritePagingMode);
    final desktop = usesDesktopPages(MediaQuery.sizeOf(context).width);
    final paged = pagingMode == 'on' || (pagingMode == 'auto' && desktop);
    if (paged) {
      final pageRooms = _currentPageRooms();
      if (pageRooms.isNotEmpty) {
        final result = await _controller.refreshExact(pageRooms);
        if (!mounted) return;
        if (result.failedKeys.isNotEmpty) {
          AppNavigator.toast(i18n('favorite_refresh_failed', args: {'count': '${result.failedKeys.length}'}));
        }
        return;
      }
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    final int failed;
    if (_controller.viewId != null) {
      final result = await _controller.refreshExact(_currentListRooms());
      failed = result.failedKeys.length;
    } else {
      await _controller.refreshVisible();
      failed = _controller.lastFailed;
    }
    if (failed > 0) AppNavigator.toast(i18n('favorite_refresh_failed', args: {'count': '$failed'}));
  }

  Widget _statusTabs({required bool oneRow}) {
    final counts = groupCounts(_controller.rooms, _controller.platform);
    return TabBar(
      key: const ValueKey('favorite-status-tabs'),
      controller: _status,
      isScrollable: oneRow,
      tabAlignment: oneRow ? TabAlignment.start : TabAlignment.fill,
      labelPadding: oneRow ? const EdgeInsets.symmetric(horizontal: 12) : _statusTabPadding,
      dividerHeight: 0,
      physics: const PureLiveBoundedScrollPhysics(),
      tabs: [
        for (final group in FollowGroup.values)
          TabLabel(
            label: i18n(_groupTitleKeys[group]!),
            count: _controller.loaded ? counts[group]! : null,
            countKey: ValueKey('favorite-status-count-${i18n(_groupTitleKeys[group]!)}'),
          ),
      ],
    );
  }

  Future<void> _pickPlatform() async {
    final tabs = _platformTabs;
    if (tabs == null) return;
    final ids = List<String>.of(_platforms);
    final screen = MediaQuery.sizeOf(context);
    final side = screen.width >= 600;
    final tall =
        !side &&
        PlatformPicker.heightOf(ids.length, width: screen.width, textScaler: MediaQuery.textScalerOf(context)) >
            screen.height * platformPickerOpenHeight;
    final picked = await showAdaptivePanel<int>(
      context,
      side: side,
      openHeight: tall ? platformPickerOpenHeight : null,
      builder: (_) => PlatformPicker(
        ids: ids,
        current: tabs.index,
        keyPrefix: 'favorite',
        showSettings: false,
        title: i18n('favorite_platform_picker'),
        hint: i18n('favorite_platform_picker_hint'),
      ),
    );
    if (picked != null && mounted && _platformTabs == tabs && picked >= 0 && picked < ids.length) {
      tabs.animateTo(picked);
    }
  }

  int _platformCount(String id) {
    final group = _controller.group;
    return _controller.listPreferences.hideEmptyFavoritePlatforms
        ? _controller
              .roomsForCategory(group, id, tagId: _controller.tagId, viewId: _controller.viewId, ordered: false)
              .length
        : [
            for (final room in _controller.rooms)
              if (groupOf(room) == group && onPlatform(room, id)) room,
          ].length;
  }

  Widget _platformTabBar() {
    final sites = ref.read(sitesProvider);
    return Row(
      children: [
        Expanded(
          child: ScrollableTabBar(
            key: const ValueKey('favorite-platform-tabs'),
            controller: _platformTabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerHeight: 0,
            labelPadding: const EdgeInsets.symmetric(horizontal: 12),
            physics: const PureLiveBoundedScrollPhysics(),
            endFade: tabStripEndFade,
            tabs: [
              for (final id in _platforms)
                TabLabel(
                  leading: id == allPlatforms
                      ? const Icon(AppIcons.allPlatforms, size: 20)
                      : PlatformLogo(id, size: 20),
                  label: id == allPlatforms ? i18n('site_all') : platformName(id, fallback: sites.maybeOf(id)?.name),
                  count: _platformCount(id),
                ),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey('favorite-all-platforms'),
          tooltip: i18n('favorite_platform_picker'),
          icon: const Icon(AppIcons.dropDown, size: 22),
          onPressed: _pickPlatform,
        ),
      ],
    );
  }

  Future<void> _openRefreshTools() => showFavoriteRefreshTools(
    context,
    controller: _controller,
    currentPage: _currentPageRooms,
    currentList: _currentListRooms,
    resolveScope: (scope) => resolveFollowRefreshScope(ref.read(storeProvider), scope),
    platform: _controller.platform == allPlatforms ? '' : _controller.platform,
    group: _controller.group.name,
    onViewSelected: _controller.selectView,
  );

  Future<void> _openBatchFollow() =>
      showFollowBatchActions(context, ref: ref, rooms: _currentPageRooms(), export: true);

  void _toggleSelection() {
    setState(() {
      _selecting = !_selecting;
      if (!_selecting) _selected.clear();
    });
    if (_selecting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selecting) _selectionFocus.requestFocus();
      });
    }
  }

  void _toggleRoom(LiveRoom room) => setState(() {
    if (!_selected.remove(room.identityKey)) _selected.add(room.identityKey);
  });
  void _selectShown() {
    final shown = _controller.roomsFor(_controller.group, _controller.platform);
    setState(() {
      final all = shown.isNotEmpty && shown.every((room) => _selected.contains(room.identityKey));
      for (final room in shown) {
        if (all) {
          _selected.remove(room.identityKey);
        } else {
          _selected.add(room.identityKey);
        }
      }
    });
  }

  Future<void> _bulkTags({bool remove = false}) async {
    final selected = [
      for (final room in _controller.rooms)
        if (_selected.contains(room.identityKey)) room,
    ];
    final changed = await editBulkRoomTags(context, store: ref.read(storeProvider), rooms: selected, remove: remove);
    if (!mounted || changed == null) return;
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    AppNavigator.toast(i18n('favorite_bulk_tags_done', args: {'count': '$changed'}));
  }

  Widget _selectionBar() => Focus(
    focusNode: _selectionFocus,
    child: Padding(
      padding: EdgeInsets.only(bottom: GlassBarInset.of(context) + 8),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cancel = IconButton(
                key: const ValueKey('favorite-select-cancel'),
                tooltip: i18n('cancel'),
                onPressed: _toggleSelection,
                icon: const Icon(AppIcons.close),
              );
              final count = Text(
                i18n('favorite_selected_count', args: {'count': '${_selected.length}'}),
                key: const ValueKey('favorite-selected-count'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              );
              final all = TextButton(
                key: const ValueKey('favorite-select-all'),
                onPressed: _selectShown,
                child: Text(i18n('favorite_select_shown')),
              );
              final remove = TextButton(
                key: const ValueKey('favorite-bulk-remove-tags'),
                onPressed: _selected.isEmpty || _controller.tags.isEmpty
                    ? null
                    : () => unawaited(_bulkTags(remove: true)),
                child: Text(i18n('favorite_bulk_remove_tags')),
              );
              final add = FilledButton(
                key: const ValueKey('favorite-bulk-add-tags'),
                onPressed: _selected.isEmpty ? null : () => unawaited(_bulkTags()),
                child: Text(i18n('favorite_bulk_add_tags')),
              );
              if (constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(560)) {
                return Row(
                  children: [
                    cancel,
                    Expanded(child: count),
                    all,
                    remove,
                    const SizedBox(width: 8),
                    add,
                  ],
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      cancel,
                      Expanded(child: count),
                      all,
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(child: remove),
                      const SizedBox(width: 8),
                      Expanded(child: add),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_selecting || _homeBack != null,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _homeBack == null && _selecting) _toggleSelection();
    },
    child: CallbackShortcuts(
      bindings: {
        if (_selecting) const SingleActivator(LogicalKeyboardKey.escape): _toggleSelection,
        if (_selecting) const SingleActivator(LogicalKeyboardKey.keyA, control: true): _selectShown,
        if (_selecting) const SingleActivator(LogicalKeyboardKey.keyA, meta: true): _selectShown,
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final phoneTab = showsHomeBarButtons(context, inHome: widget.route.inHome);
          final oneRow = constraints.maxWidth >= favoriteOneRowWidth;
          final hasPlatforms = _platformTabs != null;
          final hideBar = hidesHomeBar(context, inHome: widget.route.inHome);
          final tokens = LiveColorTokens.of(context);
          final Widget title;
          if (oneRow && hasPlatforms) {
            title = Row(
              children: [
                _statusTabs(oneRow: true),
                Container(
                  width: 1,
                  height: 20,
                  margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                  color: tokens.borderSubtle,
                ),
                Expanded(child: _platformTabBar()),
              ],
            );
          } else {
            title = _statusTabs(oneRow: oneRow);
          }
          final sortTrigger = RoomListSortButton(
            key: const ValueKey('favorite-sort'),
            store: _controller.store,
            surface: RoomListSurface.favorites,
            rooms: _currentListRooms,
            scopeIdentity: () => _controller.categoryStamp(_controller.platform),
            iconOnly: true,
            icon: AppIcons.filter,
            onBatchFollow: _openBatchFollow,
            onRefreshTools: _openRefreshTools,
          );
          final refreshTrigger = FavoriteRefreshToolsButton(
            key: const ValueKey('favorite-refresh-tools'),
            controller: _controller,
            currentPage: _currentPageRooms,
            currentList: _currentListRooms,
            resolveScope: (scope) => resolveFollowRefreshScope(ref.read(storeProvider), scope),
            platform: _controller.platform == allPlatforms ? '' : _controller.platform,
            group: _controller.group.name,
            onViewSelected: _controller.selectView,
            onDirectRefresh: _refreshDirect,
          );
          final body = _body(
            context,
            oneRow: oneRow,
            hideFilterBar: hideBar,
            availableWidth: constraints.maxWidth,
            sortTrigger: sortTrigger,
            refreshTrigger: refreshTrigger,
          );
          return Scaffold(
            appBar: hideBar
                ? null
                : AppBar(
                    centerTitle: centredPageTitle && !oneRow,
                    automaticallyImplyLeading: !widget.route.inHome,
                    leading: phoneTab ? const MenuButton() : null,
                    actions: phoneTab ? const [CommonAppBarActions()] : null,
                    // The three tabs need the width more than the gaps around them.
                    titleSpacing: phoneTab ? AppSpacing.xxs : (oneRow ? AppSpacing.xs : null),
                    title: title,
                  ),
            body: _selecting
                ? Column(
                    children: [
                      Expanded(child: GlassBarInset(inset: 0, child: body)),
                      _selectionBar(),
                    ],
                  )
                : body,
          );
        },
      ),
    ),
  );

  Widget _body(
    BuildContext context, {
    required bool oneRow,
    required bool hideFilterBar,
    required double availableWidth,
    required Widget sortTrigger,
    required Widget refreshTrigger,
  }) {
    final controller = _controller;
    final tabs = _platformTabs;
    final Widget content;
    if (!controller.loaded) {
      content = RoomGridSkeleton(
        key: const ValueKey('favorite-skeleton'),
        dense: ref.read(storeProvider).settings.get(Settings.enableDenseFavorites),
      );
    } else if (controller.rooms.isEmpty || tabs == null) {
      content = Column(
        children: [
          if (!hideFilterBar)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                child: Row(mainAxisSize: MainAxisSize.min, children: [refreshTrigger, sortTrigger]),
              ),
            ),
          Expanded(
            child: AppStatusView(
              type: AppStatusType.empty,
              icon: AppIcons.emptyFollows,
              title: i18n('empty_favorite_title'),
              subtitle: i18n('empty_favorite_subtitle'),
              buttonText: i18n('search_live'),
              buttonIcon: AppIcons.search,
              onButtonPressed: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kSearch)),
            ),
          ),
        ],
      );
    } else {
      content = Column(
        children: [
          if (!hideFilterBar)
            _TagStrip(
              controller: controller,
              selecting: _selecting,
              onSelection: _toggleSelection,
              showInlinePlatforms: !oneRow,
              platforms: _platforms,
              platformIndex: tabs.index,
              platformCount: _platformCount,
              onPlatformSelected: tabs.animateTo,
              onPickPlatform: _pickPlatform,
              sortTrigger: sortTrigger,
              refreshTrigger: refreshTrigger,
              availableWidth: availableWidth,
            ),
          Expanded(
            child: TabBarView(
              controller: tabs,
              physics: const PureLivePageScrollPhysics(),
              children: [
                for (final id in _platforms)
                  _FollowGrid(
                    key: ValueKey('favorite-grid-$id'),
                    controller: controller,
                    platform: id,
                    categoryStamp: _controller.categoryStamp(id),
                    onPageRooms: (stamp, pageRooms) =>
                        _pageSnapshots[id] = (stamp: stamp, rooms: List.unmodifiable(pageRooms)),
                    onRefresh: _refresh,
                    selecting: _selecting,
                    selected: _selected,
                    onToggle: _toggleRoom,
                  ),
              ],
            ),
          ),
        ],
      );
    }
    return Stack(
      children: [
        Positioned.fill(child: content),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<double?>(
            valueListenable: controller.progress,
            builder: (context, value, _) => value == null
                ? const SizedBox.shrink()
                : LinearProgressIndicator(
                    key: const ValueKey('favorite-refresh-progress'),
                    value: value,
                    minHeight: 2.5,
                    backgroundColor: Theme.of(context).colorScheme.surface.withValues(alpha: 0),
                  ),
          ),
        ),
      ],
    );
  }
}

const Map<FollowGroup, String> _groupTitleKeys = {
  FollowGroup.live: 'online_room_title',
  FollowGroup.replay: 'recording_room_title',
  FollowGroup.offline: 'offline_room_title',
};

const Map<FollowGroup, String> _emptyTitleKeys = {
  FollowGroup.live: 'favorite_empty_online_title',
  FollowGroup.replay: 'favorite_empty_recording_title',
  FollowGroup.offline: 'favorite_empty_offline_title',
};

/// Horizontal padding of a status tab: the three tabs share the app bar's
/// title between the menu button and the actions, and the default 16 on
/// each side left a phone's label too little room (M13.16).
const EdgeInsets _statusTabPadding = EdgeInsets.symmetric(horizontal: 4);

/// Row 2 of the 2-layer Favorites shell (BR-024..BR-029):
/// - Left: horizontally scrollable platform (on `< 840 px`) and tag/view
///   filter chips behind a soft trailing edge fade so labels never hard-clip.
/// - Right: platform picker chevron (on `< 840 px`), direct Refresh (tap
///   refreshes; long-press opens Refresh Plans), 2-section Filter & Sort
///   popover, and a clearly labeled Multi-Select toggle.
class _TagStrip extends ConsumerWidget {
  const new({
    required this.controller,
    required this.selecting,
    required this.onSelection,
    required this.showInlinePlatforms,
    required this.platforms,
    required this.platformIndex,
    required this.platformCount,
    required this.onPlatformSelected,
    required this.onPickPlatform,
    required this.sortTrigger,
    required this.refreshTrigger,
    required this.availableWidth,
  });

  final FavoriteController controller;
  final bool selecting;
  final VoidCallback onSelection;
  final bool showInlinePlatforms;
  final List<String> platforms;
  final int platformIndex;
  final int Function(String id) platformCount;
  final ValueChanged<int> onPlatformSelected;
  final VoidCallback onPickPlatform;
  final Widget sortTrigger;
  final Widget refreshTrigger;
  final double availableWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = controller.visibleTagSummary;
    final tags = summary.tags;
    final counts = summary.counts;
    final sites = ref.read(sitesProvider);
    final tokens = LiveColorTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final showSelectIcon = availableWidth >= scaler.scale(520);
    final showSelectLabel = selecting || availableWidth >= scaler.scale(380);
    final barHeight = scaler.scale(20) + 16 + AppSpacing.xs;
    final rowHeight = barHeight < kMinInteractiveDimension ? kMinInteractiveDimension : barHeight;

    Widget chip(String id, String label) => Padding(
      padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
      child: Center(
        child: AppChip(
          key: ValueKey('favorite-tag-${id.isEmpty ? 'all' : id}'),
          label: label,
          selected: controller.viewId == null && controller.tagId == id,
          onSelected: () => controller.selectTag(id),
        ),
      ),
    );

    Widget platformPill(int index, String id) {
      final selected = index == platformIndex;
      final label = id == allPlatforms ? i18n('site_all') : platformName(id, fallback: sites.maybeOf(id)?.name);
      final count = platformCount(id);
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: AppSpacing.xxs),
        child: Semantics(
          button: true,
          selected: selected,
          label: '$label $count',
          child: InkWell(
            borderRadius: AppRadii.chip,
            onTap: () => onPlatformSelected(index),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: kMinInteractiveDimension,
                minHeight: kMinInteractiveDimension,
              ),
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected ? scheme.secondaryContainer : tokens.surface,
                    borderRadius: AppRadii.chip,
                    border: selected ? null : Border.all(color: tokens.borderSubtle),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (id == allPlatforms)
                        Icon(
                          AppIcons.allPlatforms,
                          size: 14,
                          color: selected ? scheme.onSecondaryContainer : tokens.inkSecondary,
                        )
                      else
                        PlatformLogo(id, size: 14),
                      const SizedBox(width: AppSpacing.xxs),
                      Text(
                        label,
                        maxLines: 1,
                        style: context.textStyles.t13.copyWith(
                          color: selected ? scheme.onSecondaryContainer : tokens.ink,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '$count',
                        maxLines: 1,
                        style: context.textStyles.t12.tabular.copyWith(
                          color: selected ? scheme.onSecondaryContainer : tokens.inkSecondary,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final Widget selectButton;
    if (showSelectIcon) {
      selectButton = Padding(
        padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
        child: TextButton.icon(
          key: const ValueKey('favorite-select-rooms'),
          onPressed: onSelection,
          style: TextButton.styleFrom(
            minimumSize: const Size(kMinInteractiveDimension, kMinInteractiveDimension),
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          ),
          icon: Icon(selecting ? AppIcons.close : AppIcons.pageSizeOptions, size: 18),
          label: Text(i18n(selecting ? 'cancel' : 'favorite_select_rooms')),
        ),
      );
    } else if (showSelectLabel) {
      selectButton = TextButton(
        key: const ValueKey('favorite-select-rooms'),
        onPressed: onSelection,
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size(kMinInteractiveDimension, kMinInteractiveDimension),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          tapTargetSize: MaterialTapTargetSize.padded,
          textStyle: context.textStyles.t13.emphasis,
        ),
        child: Text(i18n(selecting ? 'cancel' : 'favorite_select_rooms'), maxLines: 1),
      );
    } else {
      selectButton = IconButton(
        key: const ValueKey('favorite-select-rooms'),
        tooltip: i18n(selecting ? 'cancel' : 'favorite_select_rooms'),
        color: scheme.primary,
        onPressed: onSelection,
        icon: Icon(selecting ? AppIcons.close : AppIcons.pageSizeOptions, size: 20),
      );
    }

    return DecoratedBox(
      key: const ValueKey('favorite-tag-strip'),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: SizedBox(
        height: rowHeight,
        child: Row(
          children: [
            Expanded(
              child: ShaderMask(
                shaderCallback: (bounds) => LinearGradient(
                  begin: AlignmentDirectional.centerStart.resolve(Directionality.of(context)),
                  end: AlignmentDirectional.centerEnd.resolve(Directionality.of(context)),
                  stops: const [0.0, 0.90, 1.0],
                  colors: [scheme.onSurface, scheme.onSurface, OnVideoColors.clear],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const PureLiveBoundedScrollPhysics(),
                  padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.xs, 0, AppSpacing.md, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showInlinePlatforms && platforms.isNotEmpty) ...[
                        Row(
                          key: const ValueKey('favorite-platform-tabs'),
                          mainAxisSize: MainAxisSize.min,
                          children: [for (var i = 0; i < platforms.length; i++) platformPill(i, platforms[i])],
                        ),
                        Center(
                          child: Container(
                            width: 1,
                            height: 18,
                            margin: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                            color: tokens.borderSubtle,
                          ),
                        ),
                      ],
                      chip(allTags, '${i18n('recorder_tab_all')} ${counts[allTags] ?? 0}'),
                      chip(untaggedTag, '${i18n('favorite_untagged')} ${counts[untaggedTag] ?? 0}'),
                      for (final tag in tags) chip(tag.id, '${tag.name} ${counts[tag.id] ?? 0}'),
                      for (final view in controller.views.where((view) => view.enabled))
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                          child: Center(
                            child: AppChip(
                              key: ValueKey('favorite-view-${view.id}'),
                              label:
                                  '${view.name} ${controller.roomsForCategory(controller.group, controller.platform, viewId: view.id).length}',
                              selected: controller.viewId == view.id,
                              onSelected: () => controller.selectView(view.id),
                            ),
                          ),
                        ),
                      if (controller.viewId != null &&
                          !controller.views.any((view) => view.id == controller.viewId && view.enabled))
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
                          child: Center(
                            child: AppChip(
                              key: const ValueKey('favorite-view-unavailable'),
                              label: i18n('favorite_view_unavailable'),
                              selected: true,
                              onSelected: () => controller.selectView(null),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (showInlinePlatforms && platforms.isNotEmpty && !selecting)
              IconButton(
                key: const ValueKey('favorite-all-platforms'),
                tooltip: i18n('favorite_platform_picker'),
                icon: const Icon(AppIcons.dropDown, size: 22),
                onPressed: onPickPlatform,
              ),
            if (!selecting) ...[refreshTrigger, sortTrigger],
            selectButton,
          ],
        ),
      ),
    );
  }
}

/// The follows of one platform in the shown tab (3.x `RoomGridView`): cards
/// for live and replay follows, rows for offline ones; on desktops numbered
/// pages with ← → and the page bar's refresh (3.x), elsewhere pull to
/// refresh.
class _FollowGrid extends ConsumerStatefulWidget {
  const new({
    required this.controller,
    required this.platform,
    required this.onRefresh,
    required this.selecting,
    required this.selected,
    required this.onToggle,
    this.categoryStamp = '',
    this.onPageRooms,
    super.key,
  });

  final FavoriteController controller;
  final String categoryStamp;
  final void Function(String stamp, List<LiveRoom> rooms)? onPageRooms;
  final String platform;
  final Future<void> Function() onRefresh;
  final bool selecting;
  final Set<String> selected;
  final ValueChanged<LiveRoom> onToggle;

  @override
  ConsumerState<_FollowGrid> createState() => _FollowGridState();
}

class _FollowGridState extends ConsumerState<_FollowGrid> {
  final ScrollController _scroll = createPureLiveScrollController();
  final PageFillScheduler _fillScheduler = PageFillScheduler();
  int _page = 1;
  int? _configuredPageSize;
  List<LiveRoom> _renderedRooms = const [];
  Completer<void>? _pageStop;
  @override
  void didUpdateWidget(_FollowGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.categoryStamp != widget.categoryStamp) {
      _page = 1;
      _autoCapacity = null;
      _pendingAnchor = null;
      _fillScheduler.reset();
      final stop = _pageStop;
      if (stop != null && !stop.isCompleted) stop.complete();
    }
  }

  Future<Object?> _refreshPage() async {
    final result = await _controller.refreshExact(_renderedRooms);
    if (!mounted) return null;
    if (result.busy || result.cancelled || !result.persisted) return const AppRefreshFailure();
    if (result.failedKeys.isNotEmpty) {
      AppNavigator.toast(i18n('favorite_refresh_failed', args: {'count': '${result.failedKeys.length}'}));
    }
    return null;
  }

  int? _pageSize;
  int? _autoCapacity;
  int? _pendingAnchor;

  FavoriteController get _controller => widget.controller;

  @override
  void dispose() {
    final stop = _pageStop;
    if (stop != null && !stop.isCompleted) stop.complete();
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _page = page);
    final old = _pageStop;
    if (old != null && !old.isCompleted) old.complete();
    _pageStop = null;
    if (ref.read(storeProvider).settings.get(Settings.refreshFavoriteOnPageChange)) {
      final owner = _pageStop = Completer<void>();
      final stamp = widget.categoryStamp;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pageStop != owner || widget.categoryStamp != stamp) return;
        unawaited(
          _controller
              .refreshExact(
                _renderedRooms,
                bypassCooldown: false,
                cancelled: () => !mounted || _pageStop != owner,
                whenCancelled: owner.future,
              )
              .whenComplete(() {
                if (identical(_pageStop, owner)) _pageStop = null;
                if (!owner.isCompleted) owner.complete();
              }),
        );
      });
    }
  }

  bool get _autoPage {
    final sizes = pageSizesOf(ref.read(storeProvider).settings, MediaQuery.sizeOf(context).width);
    final preferred = ref.read(storeProvider).settings.get(Settings.favoritePageSize);
    return _pageSize == autoPageSize || (_pageSize == null && preferred == 0 && sizes.auto);
  }

  int get _currentPageSize {
    final sizes = pageSizesOf(ref.read(storeProvider).settings, MediaQuery.sizeOf(context).width);
    final preferred = ref.read(storeProvider).settings.get(Settings.favoritePageSize);
    if (_pageSize == autoPageSize || (_pageSize == null && preferred == 0 && sizes.auto)) {
      return _autoCapacity ?? sizes.size;
    }
    return _pageSize ?? (preferred > 0 ? preferred : sizes.size);
  }

  /// A measured capacity: keep the page that holds the room that led the old
  /// one and re-slice.
  void _applyAutoCapacity(int capacity) {
    if (!mounted || !_autoPage || capacity <= 0) return;
    final total = _controller.roomsFor(_controller.group, widget.platform).length;
    final old = _currentPageSize;
    final anchor = _pendingAnchor ?? (_page - 1) * old;
    _pendingAnchor = null;
    final last = total == 0 ? 1 : (total / capacity).ceil();
    final page = (anchor ~/ capacity + 1).clamp(1, last);
    final moved = page != _page;
    setState(() {
      _autoCapacity = capacity;
      _page = page;
    });
    if (moved && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _selectable(LiveRoom room, Widget child, {double radius = 24}) => !widget.selecting
      ? child
      : RoomSelectionFrame(
          key: ValueKey('favorite-selection-${room.identityKey}'),
          selected: widget.selected.contains(room.identityKey),
          label: '${room.displayNick(platformName(room.platform))}，${platformName(room.platform)}',
          onToggle: () => widget.onToggle(room),
          radius: radius,
          child: child,
        );

  @override
  Widget build(BuildContext context) {
    final dense = watchSetting(ref, Settings.enableDenseFavorites);
    final windowWidth = MediaQuery.sizeOf(context).width;
    final gridPadding = roomGridPaddingFor(windowWidth);
    final spacing = roomGridGapFor(windowWidth, watchSetting(ref, Settings.crossAxisSpacing));
    final mainSpacing = roomGridGapFor(windowWidth, watchSetting(ref, Settings.mainAxisSpacing));
    final appearance = watchCardAppearance(ref);
    final fontSizes = watchFontSizes(ref);
    final policy = watchAudiencePolicy(ref);
    final showJumps = watchSetting(ref, Settings.pageShowScrollTop);
    final showSizes = watchSetting(ref, Settings.pageShowSizeSelector);
    final showGoto = watchSetting(ref, Settings.pageShowGotoButton);
    final pagingMode = watchSetting(ref, Settings.favoritePagingMode);
    final preferred = watchSetting(ref, Settings.favoritePageSize);
    if (_configuredPageSize != preferred) {
      _configuredPageSize = preferred;
      _pageSize = null;
      _page = 1;
      _autoCapacity = null;
      _fillScheduler.reset();
    }

    final store = ref.read(storeProvider);
    final group = _controller.group;
    final all = _controller.roomsFor(group, widget.platform);
    final now = DateTime.now();
    final desktop = usesDesktopPages(windowWidth);
    final sizes = pageSizesOf(store.settings, windowWidth);
    final paged = pagingMode == 'on' || pagingMode == 'auto' && desktop;
    final auto = _pageSize == autoPageSize || (_pageSize == null && preferred == 0 && sizes.auto);
    final pageSize = auto ? (_autoCapacity ?? sizes.size) : (_pageSize ?? (preferred > 0 ? preferred : sizes.size));
    final lastPage = all.isEmpty ? 1 : (all.length / pageSize).ceil();
    final page = _page.clamp(1, lastPage);
    final rooms = paged ? all.sublist((page - 1) * pageSize, (page * pageSize).clamp(0, all.length)) : all;
    _renderedRooms = List.unmodifiable(rooms);
    widget.onPageRooms?.call(widget.categoryStamp, _renderedRooms);
    final mixed = widget.platform == allPlatforms;

    return LayoutBuilder(
      builder: (context, _) {
        // The physics come from the pull-to-refresh view on phones (3.x's
        // bounce, P02), else the app's own.
        Widget scrollable(ScrollPhysics physics) {
          if (rooms.isEmpty) {
            return CustomScrollView(
              key: PageStorageKey('favorite-empty-${widget.platform}'),
              physics: physics,
              slivers: [SliverFillRemaining(hasScrollBody: false, child: _emptyState(desktop: desktop))],
            );
          } else if (group == FollowGroup.offline) {
            return LayoutBuilder(
              builder: (context, gridConstraints) {
                final columns = GridColumns.count(
                  width: gridConstraints.maxWidth,
                  minItemWidth: favoriteRowMinWidth,
                  spacing: spacing,
                  min: 1,
                );
                final rowHeight = RoomRow.height - 16 + MediaQuery.textScalerOf(context).scale(15 + 13) * 1.4;
                final extent = rowHeight < RoomRow.height ? RoomRow.height : rowHeight;
                if (paged) {
                  _fillScheduler.report(
                    pageFillCount(
                      height: gridConstraints.maxHeight,
                      extent: extent,
                      columns: columns,
                      spacing: mainSpacing,
                    ),
                    enabled: () => mounted && _autoPage,
                    apply: _applyAutoCapacity,
                  );
                }
                return GridView.builder(
                  key: PageStorageKey('favorite-rows-${widget.platform}'),
                  controller: _scroll,
                  padding: EdgeInsets.all(gridPadding).withGlassBar(context),
                  physics: physics,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: spacing,
                    mainAxisSpacing: mainSpacing,
                    mainAxisExtent: extent,
                  ),
                  itemCount: rooms.length,
                  itemBuilder: (context, index) {
                    final room = rooms[index];
                    final pending = _pendingLabel(room);
                    final mark = roomMark(room);
                    final note = pending ?? mark;
                    return _selectable(
                      room,
                      RoomRow(
                        key: ValueKey(room.identityKey),
                        data: policy.cardOf(room),
                        trailing: note == null ? null : _RowNote(text: note),
                        onTap: () => unawaited(AppNavigator.toLiveRoomDetail(liveRoom: room, playlist: all)),
                        onLongPress: () => unawaited(
                          showRoomMenu(
                            context,
                            store: store,
                            room: room,
                            actions: [if (liveAlertsAvailable) roomLiveAlertAction(context, store: store, room: room)],
                          ),
                        ),
                      ),
                      radius: 12,
                    );
                  },
                );
              },
            );
          } else {
            return LayoutBuilder(
              builder: (context, gridConstraints) {
                final geometry = RoomGridGeometry.ofGrid(
                  context,
                  ref,
                  width: gridConstraints.maxWidth,
                  spacing: spacing,
                  appearance: appearance,
                  fontSizes: fontSizes,
                  dense: dense,
                  minItemWidth: dense ? null : favoriteLargeCardMinWidth,
                  minColumns: dense ? 2 : 1,
                  follows: true,
                );
                if (paged) {
                  _fillScheduler.report(
                    pageFillCount(
                      height: gridConstraints.maxHeight,
                      extent: geometry.extent,
                      columns: geometry.columns,
                      spacing: mainSpacing,
                    ),
                    enabled: () => mounted && _autoPage,
                    apply: _applyAutoCapacity,
                  );
                }
                return GridView.builder(
                  key: PageStorageKey('favorite-grid-${widget.platform}-${group.name}'),
                  controller: _scroll,
                  padding: EdgeInsets.all(gridPadding).withGlassBar(context),
                  physics: physics,
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  gridDelegate: geometry.delegate(spacing: spacing, mainSpacing: mainSpacing),
                  itemCount: rooms.length,
                  itemBuilder: (context, index) {
                    final room = rooms[index];
                    final pending = _pendingLabel(room);
                    return _selectable(
                      room,
                      RoomGridCard(
                        key: ValueKey(room.identityKey),
                        room: room,
                        sourceRooms: rooms,
                        dense: dense,
                        mixedPlatforms: mixed,
                        statusPending: pending != null,
                        statusPendingLabel: pending,
                        now: now,
                        // The group's rooms go along (U.2b2).
                        onOpen: () => unawaited(AppNavigator.toLiveRoomDetail(liveRoom: room, playlist: all)),
                        follow: true,
                      ),
                      radius: appearance.cornerRadius,
                    );
                  },
                );
              },
            );
          }
        }

        Widget list(ScrollPhysics physics) => Stack(
          children: [
            Positioned.fill(child: scrollable(physics)),
            if (showJumps && rooms.isNotEmpty)
              Positioned(
                right: 16,
                bottom: 16,
                child: JumpButtons(controller: _scroll, heroTag: 'favorite-${widget.platform}'),
              ),
          ],
        );
        if (!paged) {
          if (desktop) return list(const PureLiveScrollPhysics(parent: AlwaysScrollableScrollPhysics()));
          return AppRefreshView(onRefresh: widget.onRefresh, builder: (context, physics) => list(physics));
        }
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.arrowLeft): () {
              if (page > 1) _goTo(page - 1);
            },
            const SingleActivator(LogicalKeyboardKey.arrowRight): () {
              if (page < lastPage) _goTo(page + 1);
            },
          },
          child: Focus(
            autofocus: true,
            child: Column(
              children: [
                Expanded(
                  child: !desktop
                      ? AppRefreshView(onRefresh: _refreshPage, builder: (context, physics) => list(physics))
                      : list(const PureLiveScrollPhysics(parent: AlwaysScrollableScrollPhysics())),
                ),
                ValueListenableBuilder<double?>(
                  valueListenable: _controller.progress,
                  builder: (context, progress, _) => PaginationBar(
                    page: page,
                    lastPage: lastPage,
                    totalItems: all.length,
                    canNext: page < lastPage,
                    busy: paged ? _controller.exactRefreshing : progress != null,
                    pageSize: pageSize,
                    pageSizes: showSizes ? ({...sizes.options, pageSize}.toList()..sort()) : null,
                    showGoto: showGoto,
                    auto: auto,
                    allowAuto: true,
                    onPage: _goTo,
                    onPageSize: (size) {
                      final first = (page - 1) * pageSize;
                      setState(() {
                        _pageSize = size;
                        if (size == autoPageSize) {
                          _pendingAnchor = first;
                          _autoCapacity = null;
                          _page = first ~/ sizes.size + 1;
                        } else {
                          _page = first ~/ size + 1;
                        }
                      });
                    },
                    onRefresh: () => unawaited(_refreshPage()),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// "Verifying" during the start check, "status pending" after a failed
  /// check; null otherwise (a retired platform is never pending).
  String? _pendingLabel(LiveRoom room) {
    if (SiteIds.isRetired(room.platform)) return null;
    if (_controller.verifying) return i18n('favorite_status_verifying');
    if (room.isLiveStatusPending) return i18n('favorite_status_unknown');
    return null;
  }

  Widget _emptyState({required bool desktop}) {
    final counts = groupCounts(_controller.rooms, widget.platform);
    final total = counts.values.fold(0, (sum, count) => sum + count);
    final group = _controller.group;
    final canShowOffline = group != FollowGroup.offline && counts[FollowGroup.offline]! > 0;
    final String subtitle;
    if (group == FollowGroup.live && total > 0 && counts[FollowGroup.live] == 0) {
      subtitle = i18n('favorite_empty_none_live', args: {'count': '$total'});
    } else {
      subtitle = i18n(desktop ? 'favorite_empty_hint_desktop' : 'favorite_empty_hint_phone');
    }
    return AppStatusView(
      type: AppStatusType.empty,
      icon: AppIcons.emptyFollows,
      title: i18n(_emptyTitleKeys[group]!),
      subtitle: subtitle,
      buttonText: canShowOffline ? i18n('favorite_show_offline') : i18n('refresh'),
      buttonIcon: canShowOffline ? AppIcons.showHidden : null,
      onButtonPressed: canShowOffline
          ? () => _controller.showGroup(FollowGroup.offline)
          : () => unawaited(widget.onRefresh()),
      // U.1c C1: a second action is a text button.
      secondaryButtonText: canShowOffline ? i18n('refresh') : null,
      onSecondaryButtonPressed: canShowOffline ? () => unawaited(widget.onRefresh()) : null,
    );
  }
}

/// A short note at the end of an offline row: the pending check or the
/// room's mark (carousel, banned, retired platform …).
class _RowNote extends StatelessWidget {
  const new({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: scheme.surfaceContainer, borderRadius: BorderRadius.circular(10)),
      child: Text(text, style: context.textStyles.t12.copyWith(color: scheme.onSurfaceVariant)),
    );
  }
}
