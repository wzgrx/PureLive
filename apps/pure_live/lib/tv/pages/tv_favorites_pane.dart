import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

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
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';
import 'package:pure_live/tv/home/tv_home_page.dart';
import 'package:pure_live/tv/pages/tv_popular_pane.dart' show showTvPlatformPicker;
import 'package:pure_live/tv/tv_theme.dart';
import 'package:pure_live/tv/widgets/tv_button.dart';
import 'package:pure_live/tv/widgets/tv_focus_region.dart';
import 'package:pure_live/tv/widgets/tv_room_grid.dart';
import 'package:pure_live/tv/widgets/tv_room_row.dart';
import 'package:pure_live/tv/widgets/tv_room_tools.dart';
import 'package:pure_live/tv/widgets/tv_settings_rows.dart';
import 'package:pure_live/tv/widgets/tv_status.dart';
import 'package:pure_live/tv/widgets/tv_tabs.dart';

/// Follows (pure_live_TV `FavoritePage` over v4's follows; A17.3 c2–c4):
/// one line of the states "已开播 / 录播 / 未开播" and, after a bar, the
/// platforms that have follows, all with their counts; the tags in a line
/// of small pills when there are tags; the follows off air as compact
/// rows, two to a line. OK on the current tab refreshes. The state, the
/// refresh rules and the order are the phone page's
/// (`favoriteControllerProvider`, M13.2).
class TvFavoritesPane extends ConsumerStatefulWidget {
  /// Creates the pane.
  const new({super.key});

  @override
  ConsumerState<TvFavoritesPane> createState() => _TvFavoritesPaneState();
}

class _TvFavoritesPaneState extends ConsumerState<TvFavoritesPane> {
  final GlobalKey<TvTabBarState> _groupTabs = GlobalKey();
  final GlobalKey<TvTabBarState> _platformTabs = GlobalKey();
  final GlobalKey<TvTabBarState> _tagTabs = GlobalKey();
  final Map<String, GlobalKey<TvRoomGridState>> _grids = {};
  final Map<String, GlobalKey<TvRoomRowsState>> _rows = {};
  FollowGroup _group = FollowGroup.live;
  String _platform = allPlatforms;
  String _tag = allTags;
  String? _viewId;
  int _page = 1;
  String _scopeStamp = '';
  final FocusNode _previousPage = FocusNode(debugLabel: 'tv follows previous page');
  final FocusNode _nextPage = FocusNode(debugLabel: 'tv follows next page');
  FocusNode? _lastPager;
  bool _fromPager = false;
  List<LiveRoom> _currentPage = const [];
  List<LiveRoom> _currentList = const [];
  Completer<void>? _autoStop;
  bool _autoRunning = false;
  FavoriteController? _observedController;
  ({int checked, int total})? _lastProgress;
  ({int checked, int total})? _completedProgress;
  Timer? _completeHold;

  /// How long the completed 100% progress bar stays visible after a pass ends (#285).
  static const Duration completionHold = Duration(milliseconds: 600);

  void _bindProgress(FavoriteController controller) {
    if (identical(_observedController, controller)) return;
    _observedController?.refreshProgress.removeListener(_onRefreshProgress);
    _observedController = controller;
    controller.refreshProgress.addListener(_onRefreshProgress);
    _lastProgress = controller.refreshProgress.value;
  }

  void _onRefreshProgress() {
    if (!mounted) return;
    final current = _observedController?.refreshProgress.value;
    if (current != null) {
      _completeHold?.cancel();
      _completeHold = null;
      _completedProgress = null;
      _lastProgress = current;
      setState(() {});
      return;
    }
    final finished = _lastProgress;
    _lastProgress = null;
    if (finished != null && finished.total > 0 && finished.checked >= finished.total) {
      _completeHold?.cancel();
      _completedProgress = finished;
      setState(() {});
      _completeHold = Timer(completionHold, () {
        if (!mounted) return;
        setState(() => _completedProgress = null);
      });
    } else if (_completedProgress != null) {
      setState(() => _completedProgress = null);
    }
  }

  void _autoRefresh(bool page) {
    final previous = _autoStop;
    if (previous != null && !previous.isCompleted) previous.complete();
    _autoStop = null;
    _autoRunning = false;
    final settings = ref.read(storeProvider).settings;
    if (!settings.get(page ? Settings.refreshFavoriteOnPageChange : Settings.refreshFavoriteOnCategoryChange)) return;
    final owner = _autoStop = Completer<void>();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _autoStop != owner) return;
      final controller = ref.read(favoriteControllerProvider);
      final runStamp = _scopeStamp;
      _autoRunning = true;
      unawaited(
        controller
            .refreshExact(
              page ? _currentPage : _currentList,
              bypassCooldown: false,
              cancelled: () => !mounted || _autoStop != owner || _scopeStamp != runStamp,
              whenCancelled: owner.future,
            )
            .whenComplete(() {
              if (identical(_autoStop, owner)) {
                _autoStop = null;
                _autoRunning = false;
              }
              if (!owner.isCompleted) owner.complete();
            }),
      );
    });
  }

  GlobalKey<TvTabBarState>? _lastHeader;
  final FocusNode _bodyFocus = FocusNode(debugLabel: 'tv favorites content');
  final FocusNode _actionsFocus = FocusNode(debugLabel: 'tv favorites actions');
  bool _drawerOpen = false;
  TvHomeHost? _host;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = TvHomeScope.maybeOf(context)?.host;
    if (identical(host, _host)) return;
    _host?.setBackHandler(TvPane.favorites, null);
    _host = host;
    host?.setBackHandler(TvPane.favorites, _back);
  }

  @override
  void dispose() {
    _completeHold?.cancel();
    _completeHold = null;
    _observedController?.refreshProgress.removeListener(_onRefreshProgress);
    _observedController = null;
    _host?.setBackHandler(TvPane.favorites, null);
    final stop = _autoStop;
    if (stop != null && !stop.isCompleted) stop.complete();
    _previousPage.dispose();
    _nextPage.dispose();
    _bodyFocus.dispose();
    _actionsFocus.dispose();
    super.dispose();
  }

  bool _focusHeader() =>
      (_lastHeader?.currentState?.focusRemembered() ?? false) || (_groupTabs.currentState?.focusRemembered() ?? false);

  Future<void> _choosePlatform(List<String> ids) async {
    final stamp = _scopeStamp;
    final picked = await showTvPlatformPicker(
      context,
      ids: List.of(ids),
      current: _platform,
      title: i18n('favorite_platform_picker'),
      hint: i18n('favorite_platform_picker_hint'),
      keyPrefix: 'tv-favorites',
      showSettings: false,
      labelFor: (id) => id == allPlatforms ? i18n('site_all') : platformName(id),
    );
    if (!mounted || picked == null || !ids.contains(picked) || stamp != _scopeStamp || picked == _platform) return;
    setState(() => _platform = picked);
    _autoRefresh(false);
  }

  /// Back leaves the content or tag row first. The header and side menu
  /// keep the home's next levels, including its exit confirmation.
  bool _back() {
    if (!(_host?.isShown(TvPane.favorites) ?? false)) return false;
    if (_drawerOpen) {
      setState(() => _drawerOpen = false);
      tvFocusFirst(_actionsFocus);
      return true;
    }
    if (!_bodyFocus.hasFocus &&
        !(_tagTabs.currentState?.hasFocus ?? false) &&
        !_previousPage.hasFocus &&
        !_nextPage.hasFocus) {
      return false;
    }
    return _focusHeader();
  }

  GlobalKey<TvRoomGridState> _grid(String key) => _grids[key] ??= GlobalKey();

  GlobalKey<TvRoomRowsState> _rowsKey(String key) => _rows[key] ??= GlobalKey();

  static const List<(FollowGroup, String)> _groups = [
    (FollowGroup.live, 'tv_follow_live'),
    (FollowGroup.replay, 'tv_follow_replay'),
    (FollowGroup.offline, 'tv_follow_offline'),
  ];

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(favoriteControllerProvider);
    _bindProgress(controller);
    final platformOrder = watchSetting(ref, Settings.hotAreasList);
    final pagingMode = watchSetting(ref, Settings.favoritePagingMode);
    final configuredSize = watchSetting(ref, Settings.favoritePageSize);
    final globalSize = watchSetting(ref, Settings.pageDefaultSize);

    final scale = TvScale.of(context);
    final palette = TvTheme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final platforms = controller.platformsForCategory(
          _group,
          _platform,
          tagId: _tag,
          viewId: _viewId,
          platformOrder: platformOrder,
        );
        if (!platforms.contains(_platform)) _platform = allPlatforms;
        final tags = controller.tags;
        if (_viewId == null && _tag != allTags && _tag != untaggedTag && !tags.any((tag) => tag.id == _tag)) {
          _tag = allTags;
        }
        final counts = groupCounts(controller.rooms, _platform);
        List<LiveRoom> listOf(String platform) =>
            controller.roomsForCategory(_group, platform, tagId: _tag, viewId: _viewId);
        final allRooms = listOf(_platform);
        final view = controller.views.where((view) => view.id == _viewId).firstOrNull;
        final viewAvailable =
            _viewId == null ||
            view != null &&
                view.enabled &&
                followRefreshReferencesValid(
                  FollowRefreshScope.view(view.id, view.revision),
                  controller.views,
                  tags.map((tag) => tag.id).toSet(),
                );
        final paged = pagingMode == 'on';
        final pageSize = configuredSize > 0 ? configuredSize : (globalSize > 0 ? globalSize : 20);
        final stamp =
            '${_group.name}|$_platform|$_tag|${_viewId ?? ''}|${view?.revision ?? 0}|${view?.enabled ?? false}|$pagingMode|$pageSize|${controller.listOrder.name}';
        if (_scopeStamp != stamp) {
          _scopeStamp = stamp;
          _page = 1;
          final stop = _autoStop;
          if (_autoRunning && stop != null && !stop.isCompleted) stop.complete();
        }
        final lastPage = allRooms.isEmpty ? 1 : (allRooms.length / pageSize).ceil();
        final page = _page.clamp(1, lastPage);
        final rooms = paged
            ? allRooms.sublist((page - 1) * pageSize, (page * pageSize).clamp(0, allRooms.length))
            : allRooms;
        _currentPage = List.unmodifiable(rooms);
        _currentList = List.unmodifiable(allRooms);
        void goTo(int next) {
          setState(() => _page = next.clamp(1, lastPage));
          _autoRefresh(true);
        }

        bool enterPager() {
          if (!paged || lastPage <= 1) return false;
          (_lastPager?.canRequestFocus == true ? _lastPager! : (page < lastPage ? _nextPage : _previousPage))
              .requestFocus();
          return true;
        }

        final tagSummary = tagSummaryOf(
          controller.rooms,
          group: _group,
          platform: _platform,
          tags: tags,
          assignments: controller.assignments,
        );
        final tagEntries = [
          (id: allTags, label: i18n('tv_all_tags')),
          (id: untaggedTag, label: i18n('favorite_untagged')),
          for (final tag in tags) (id: tag.id, label: tag.name),
          for (final view in controller.views.where((view) => view.enabled)) (id: '@view:${view.id}', label: view.name),
          if (_viewId != null && !controller.views.any((view) => view.id == _viewId && view.enabled))
            (id: '@view:$_viewId', label: i18n('favorite_view_unavailable')),
        ];
        final key = '${_group.name}/$_platform/$_tag/${_viewId ?? ''}';
        final gridKey = _grid(key);
        final rowsKey = _rowsKey(key);
        final offline = _group == FollowGroup.offline;
        final rtl = Directionality.of(context) == TextDirection.rtl;
        bool enter() =>
            (offline ? rowsKey.currentState?.enter() ?? false : gridKey.currentState?.enter() ?? false) ||
            tvFocusFirst(_bodyFocus);
        bool enterFrom(GlobalKey<TvTabBarState> header) {
          _lastHeader = header;
          // All/untagged remain available via Up from content. With no user
          // tags they are equivalent, so keep the established one-Down entry.
          if ((tags.isNotEmpty || controller.views.isNotEmpty) && (_tagTabs.currentState?.focusRemembered() ?? false)) {
            return true;
          }
          if (enterPager()) return true;
          _fromPager = false;
          return enter();
        }

        void leaveUp() {
          if (_fromPager && enterPager()) return;
          if (_tagTabs.currentState?.focusRemembered() ?? false) return;
          _focusHeader();
        }

        void refresh() {
          if (paged || _viewId != null) {
            unawaited(controller.refreshExact(_currentPage));
          } else {
            unawaited(controller.refreshVisible(platform: _platform, tagId: _tag));
          }
        }

        KeyEventResult pagerKey(FocusNode node, KeyEvent event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
            _fromPager = true;
            enter();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
            _fromPager = false;
            if (!(_tagTabs.currentState?.focusRemembered() ?? false)) _focusHeader();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        }

        final Widget body;
        if (!controller.loaded) {
          body = const TvSkeletonGrid();
        } else if (controller.rooms.isEmpty) {
          // c4: the phone's words, the remote's way.
          body = TvStatusView(
            icon: TvIcons.noFollows,
            title: i18n('empty_favorite_title'),
            subtitle: i18n('tv_empty_follows_hint'),
            actions: [
              TvStatusAction(
                icon: TvIcons.menuSearch,
                label: i18n('search_live'),
                onTap: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kSearch)),
              ),
            ],
          );
        } else if (rooms.isEmpty) {
          body = TvStatusView(
            icon: TvIcons.noFollows,
            title: i18n('tv_no_rooms'),
            subtitle: i18n(viewAvailable ? 'tv_empty_follow_group' : 'favorite_view_unavailable'),
            actions: [TvStatusAction(icon: AppIcons.refresh, label: i18n('tv_refresh'), onTap: refresh)],
          );
        } else if (offline) {
          body = TvRoomRows(key: rowsKey, rooms: rooms, onLeaveUp: leaveUp);
        } else {
          body = TvRoomGrid(
            key: gridKey,
            rooms: rooms,
            showPlatform: _platform == allPlatforms,
            showFollowed: false,
            syncFollows: _group == FollowGroup.live,
            onLeaveUp: leaveUp,
          );
        }
        final showTagBar = controller.rooms.isNotEmpty && tagEntries.length > 1;
        final mainContent = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: Status tabs | Platform tabs | Single `筛选与整理` TV drawer trigger (Sheet 11)
            Row(
              children: [
                Flexible(
                  flex: 2,
                  child: TvTabBar(
                    key: _groupTabs,
                    tabs: [
                      for (final (group, label) in _groups)
                        TvTab(id: group.name, label: i18n(label), badge: counts[group]),
                    ],
                    selected: _groups.indexWhere((entry) => entry.$1 == _group),
                    busy:
                        (controller.refreshing || controller.verifying) &&
                        (controller.refreshProgress.value ?? _completedProgress) == null,
                    progress: switch (controller.refreshProgress.value ?? _completedProgress) {
                      final p? => p.total <= 0 ? 1.0 : p.checked / p.total,
                      null => null,
                    },
                    onSelect: (index) {
                      setState(() => _group = _groups[index].$1);
                      _autoRefresh(false);
                    },
                    onRefresh: refresh,
                    onUp: () => true,
                    onDown: () => enterFrom(_groupTabs),
                    onLeft: rtl
                        ? (platforms.length > 2
                              ? () => _platformTabs.currentState?.focusRemembered() ?? false
                              : () => tvFocusFirst(_actionsFocus))
                        : null,
                    onRight: !rtl
                        ? (platforms.length > 2
                              ? () => _platformTabs.currentState?.focusRemembered() ?? false
                              : () => tvFocusFirst(_actionsFocus))
                        : null,
                  ),
                ),
                if (platforms.length > 2) ...[
                  SizedBox(
                    key: const ValueKey('tv-follow-divider'),
                    height: scale.px(24),
                    child: VerticalDivider(width: scale.px(16), thickness: scale.px(1.5), color: palette.divider),
                  ),
                  Expanded(
                    flex: 3,
                    child: TvTabBar(
                      key: _platformTabs,
                      small: true,
                      tabs: [
                        for (final id in platforms)
                          if (id == allPlatforms)
                            TvTab(id: id, label: i18n('tv_all_platforms'), icon: TvIcons.allPlatforms)
                          else
                            TvTab(id: id, label: platformName(id), logo: id, badge: listOf(id).length),
                      ],
                      selected: platforms.indexOf(_platform),
                      onSelect: (index) {
                        setState(() => _platform = platforms[index]);
                        _autoRefresh(false);
                      },
                      onRefresh: refresh,
                      onUp: () => true,
                      onDown: () => enterFrom(_platformTabs),
                      onLeft: !rtl
                          ? () => _groupTabs.currentState?.focusRemembered() ?? false
                          : () => tvFocusFirst(_actionsFocus),
                      onRight: rtl
                          ? () => _groupTabs.currentState?.focusRemembered() ?? false
                          : () => tvFocusFirst(_actionsFocus),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (controller.refreshProgress.value ?? _completedProgress case final progress?
                    when progress.total > 0) ...[
                  SizedBox(width: scale.px(8)),
                  Text(
                    '${progress.checked}/${progress.total}',
                    key: const ValueKey('tv-favorites-refresh-progress'),
                    style: scale.font(TvTextSize.small, weight: FontWeight.w600, color: palette.accent).tabular,
                  ),
                ],
                SizedBox(width: scale.px(10)),
                TvFocusRegion(
                  horizontal: true,
                  onLeft: () {
                    if (platforms.length > 2) {
                      _platformTabs.currentState?.focusRemembered();
                    } else {
                      _groupTabs.currentState?.focusRemembered();
                    }
                  },
                  onDown: () {
                    if (showTagBar) {
                      _tagTabs.currentState?.focusRemembered();
                    } else {
                      enterPager() || enter();
                    }
                  },
                  child: Focus(
                    focusNode: _actionsFocus,
                    skipTraversal: true,
                    canRequestFocus: false,
                    child: TvButton(
                      key: const ValueKey('tv-favorites-filter-drawer'),
                      small: true,
                      icon: AppIcons.filter,
                      label: i18n('tv_favorites_filter_drawer'),
                      selected: _drawerOpen,
                      onTap: () => setState(() => _drawerOpen = !_drawerOpen),
                    ),
                  ),
                ),
              ],
            ),
            // Row 2: Compact tag bar (only shown when custom tags or views exist)
            if (showTagBar)
              TvTabBar(
                key: _tagTabs,
                small: true,
                tabs: [
                  for (final tag in tagEntries)
                    TvTab(id: tag.id, label: tag.label, badge: tagSummary.counts[tag.id] ?? 0),
                ],
                selected: tagEntries
                    .indexWhere((tag) => tag.id == (_viewId == null ? _tag : '@view:$_viewId'))
                    .clamp(0, tagEntries.length - 1),
                onSelect: (index) {
                  final id = tagEntries[index].id;
                  setState(() {
                    if (id.startsWith('@view:')) {
                      _viewId = id.substring(6);
                      _tag = allTags;
                    } else {
                      _viewId = null;
                      _tag = id;
                    }
                    _page = 1;
                  });
                  _autoRefresh(false);
                },
                onRefresh: refresh,
                onDown: () => enterPager() || enter(),
                onUp: _focusHeader,
              ),
            if (paged)
              Padding(
                padding: EdgeInsets.symmetric(vertical: scale.px(6)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TvButton(
                      key: const ValueKey('tv-favorite-prev-page'),
                      focusNode: _previousPage,
                      small: true,
                      label: i18n('prev_page'),
                      onTap: page > 1 ? () => goTo(page - 1) : null,
                      onKey: pagerKey,
                      onFocusChange: (focused) {
                        if (focused) _lastPager = _previousPage;
                      },
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: scale.px(16)),
                      child: Text('$page / $lastPage', style: scale.font(TvTextSize.body, color: palette.text).tabular),
                    ),
                    TvButton(
                      key: const ValueKey('tv-favorite-next-page'),
                      focusNode: _nextPage,
                      small: true,
                      label: i18n('next_page'),
                      onTap: page < lastPage ? () => goTo(page + 1) : null,
                      onKey: pagerKey,
                      onFocusChange: (focused) {
                        if (focused) _lastPager = _nextPage;
                      },
                    ),
                  ],
                ),
              ),
            Expanded(
              child: Focus(
                focusNode: _bodyFocus,
                skipTraversal: true,
                canRequestFocus: false,
                onKeyEvent: (_, event) {
                  if (event is KeyUpEvent) return KeyEventResult.ignored;
                  if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                    leaveUp();
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },
                child: body,
              ),
            ),
          ],
        );
        if (!_drawerOpen) return mainContent;
        final drawerWidth = math.min(scale.px(360), MediaQuery.sizeOf(context).width * 0.42);
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(child: mainContent),
            GestureDetector(
              onTap: () => setState(() => _drawerOpen = false),
              child: ColoredBox(color: palette.drawerScrim),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FocusScope(
                autofocus: true,
                child: Container(
                  key: const ValueKey('tv-favorites-drawer'),
                  width: drawerWidth,
                  decoration: BoxDecoration(
                    color: palette.drawerSurface,
                    borderRadius: BorderRadius.circular(scale.px(TvRadius.group)),
                    border: Border.all(color: palette.divider),
                  ),
                  padding: EdgeInsets.all(scale.px(20)),
                  child: ListView(
                    children: [
                      Text(
                        i18n('tv_favorites_filter_drawer'),
                        style: scale.font(TvTextSize.heading, weight: FontWeight.w600, color: palette.text),
                      ),
                      SizedBox(height: scale.px(14)),
                      TvSettingsGroup(
                        children: [
                          TvSettingsRow(
                            id: 'fav-drawer-sort',
                            icon: TvIcons.sort,
                            title: i18n('room_list_sort'),
                            autofocus: true,
                            onTap: () => unawaited(
                              showTvRoomListSort(
                                context,
                                store: controller.store,
                                surface: RoomListSurface.favorites,
                                rooms: () => _currentList,
                                scopeIdentity: () => _scopeStamp,
                              ),
                            ),
                          ),
                          TvSettingsRow(
                            id: 'fav-drawer-platforms',
                            icon: TvIcons.allPlatforms,
                            title: i18n('favorite_platform_picker'),
                            onTap: () => unawaited(_choosePlatform(platforms)),
                          ),
                          TvSettingsRow(
                            id: 'fav-drawer-refresh',
                            icon: AppIcons.refresh,
                            title: i18n('tv_refresh'),
                            onTap: () {
                              setState(() => _drawerOpen = false);
                              refresh();
                            },
                          ),
                          TvSettingsRow(
                            id: 'fav-drawer-batch',
                            icon: AppIcons.exportFile,
                            title: i18n('follow_batch_title'),
                            onTap: () =>
                                unawaited(showTvFollowBatchActions(context, ref: ref, rooms: rooms, export: true)),
                          ),
                        ],
                      ),
                      Padding(
                        padding: EdgeInsets.only(bottom: scale.px(12)),
                        child: FavoriteRefreshToolsButton(
                          key: const ValueKey('tv-favorite-refresh-tools'),
                          controller: controller,
                          currentPage: () => _currentPage,
                          currentList: () => _currentList,
                          resolveScope: (scope) => resolveFollowRefreshScope(ref.read(storeProvider), scope),
                          platform: _platform == allPlatforms ? '' : _platform,
                          group: _group.name,
                          nativeTv: true,
                          onViewSelected: (id) {
                            setState(() {
                              _viewId = id;
                              _tag = allTags;
                              _page = 1;
                              _drawerOpen = false;
                            });
                            _autoRefresh(false);
                          },
                        ),
                      ),
                      TvButton(
                        key: const ValueKey('tv-favorites-drawer-close'),
                        label: i18n('close'),
                        onTap: () {
                          setState(() => _drawerOpen = false);
                          tvFocusFirst(_actionsFocus);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
