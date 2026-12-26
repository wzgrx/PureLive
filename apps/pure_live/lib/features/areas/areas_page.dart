import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/areas/favorite_areas_view.dart';
import 'package:pure_live/features/areas/platform_areas_view.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/areas/area_catalog.dart';
import 'package:pure_live/shared/areas/areas_common.dart';
import 'package:pure_live/shared/navigation/home_menu.dart';
import 'package:pure_live/shared/navigation/home_menu_button.dart';
import 'package:pure_live/shared/rooms/iptv_room_feed.dart';
import 'package:pure_live/shared/rooms/platform_picker.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Synthetic tab id for Tab 0 ("关注分区") inside [AreasView] (`BR-048`).
const String _followedTabId = '_followed_areas';

/// Areas and followed areas (3.x `lib/modules/areas`).
///
/// Routes: `RoutePath.kAreas` (also the home tab), `RoutePath.kFavoriteAreas`.
class AreasPage extends StatelessWidget {
  /// Creates the page for [route].
  const new({required this.route, super.key});

  /// The path and arguments the page was opened with.
  final RouteArgs route;

  @override
  Widget build(BuildContext context) =>
      route.path == RoutePath.kFavoriteAreas ? FavoriteAreasView(route: route) : AreasView(route: route);
}

/// The areas of the platforms on the user's list (v6.0 `BR-046`..`BR-048`):
/// Tab 0 hosts Followed Areas (`已关注分区`) followed by each platform tab aligned
/// to `TabAlignment.start`, retiring detached floating action buttons.
class AreasView extends ConsumerStatefulWidget {
  /// Creates the view.
  const new({required this.route, super.key});

  /// How the page was opened.
  final RouteArgs route;

  @override
  ConsumerState<AreasView> createState() => _AreasViewState();
}

class _AreasViewState extends ConsumerState<AreasView> with TickerProviderStateMixin {
  List<String> _ids = const [];
  TabController? _tabs;
  Timer? _warm;

  @override
  void initState() {
    super.initState();
    HomeSignals.resumedAfterBackground.addListener(_onResumed);
  }

  @override
  void dispose() {
    HomeSignals.resumedAfterBackground.removeListener(_onResumed);
    _warm?.cancel();
    _tabs?.removeListener(_onTab);
    _tabs?.dispose();
    // The catalogues stay in the app (I03.2 c2, [areaCatalogsProvider]).
    super.dispose();
  }

  AreaCatalog _catalog(String id) => ref.read(areaCatalogsProvider).of(id);

  String? get _currentTabId {
    final tabs = _tabs;
    if (tabs == null || _ids.isEmpty) return null;
    if (tabs.index == 0) return _followedTabId;
    return _ids[(tabs.index - 1).clamp(0, _ids.length - 1)];
  }

  String? get _currentPlatformId {
    final id = _currentTabId;
    return id == null || id == _followedTabId ? null : id;
  }

  /// Follows the platform list: Tab 0 is Followed Areas, Tabs 1..N are [_ids].
  /// Keeps the shown tab when still present, else opens on the preferred platform.
  void _sync(List<String> ids) {
    if (_listEquals(ids, _ids) && (_tabs != null || ids.isEmpty)) return;
    final previous = _tabs == null ? ref.read(storeProvider).settings.get(Settings.preferPlatform) : _currentTabId;
    final old = _tabs;
    _ids = ids;
    _tabs = null;
    if (old != null) {
      old.removeListener(_onTab);
      // The old tab bar is still mounted in this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
    ref.read(areaCatalogsProvider).retain(ids);
    if (ids.isEmpty) return;
    final int initialIndex;
    if (previous == _followedTabId) {
      initialIndex = 0;
    } else {
      final platformIndex = ids.indexOf(previous ?? '');
      initialIndex = platformIndex < 0 ? 1 : platformIndex + 1;
    }
    _tabs = TabController(
      length: ids.length + 1,
      initialIndex: initialIndex,
      vsync: this,
      animationDuration: pureLiveTabTransitionDuration,
    )..addListener(_onTab);
    // Not during build: loading notifies the platform pages.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCurrent();
    });
  }

  void _onTab() {
    final tabs = _tabs;
    if (tabs == null || tabs.indexIsChanging) return;
    _loadCurrent();
  }

  void _loadCurrent() {
    final id = _currentPlatformId;
    if (id == null || id == SiteIds.iptv) return;
    _warm?.cancel();
    final catalog = _catalog(id);
    catalog.ensureLoaded().then((_) {
      if (!mounted || _currentPlatformId != id || catalog.categories.isEmpty) return;
      _warm = Timer(const Duration(milliseconds: 800), () => _warmNext(id));
    }).ignore();
  }

  void _warmNext(String id) {
    if (!mounted || _currentPlatformId != id || _ids.length < 2) return;
    final index = _ids.indexOf(id);
    final next = index + 1 < _ids.length ? index + 1 : index - 1;
    if (next >= 0 && _ids[next] != SiteIds.iptv) _catalog(_ids[next]).ensureLoaded().ignore();
  }

  void _onResumed() {
    final signal = HomeSignals.resumedAfterBackground.value;
    if (!widget.route.inHome || signal?.$1 != HomeMenu.areas) return;
    final id = _currentPlatformId;
    if (id != null && id != SiteIds.iptv) _catalog(id).refresh().ignore();
  }

  Future<void> _pickPlatform(TabController tabs, List<String> ids) async {
    final screen = MediaQuery.sizeOf(context);
    final side = screen.width >= 600;
    final tall =
        !side &&
        PlatformPicker.heightOf(ids.length, width: screen.width, textScaler: MediaQuery.textScalerOf(context)) >
            screen.height * platformPickerOpenHeight;
    final currentPlatformIndex = tabs.index > 0 ? (tabs.index - 1).clamp(0, ids.length - 1) : 0;
    final picked = await showAdaptivePanel<int>(
      context,
      side: side,
      openHeight: tall ? platformPickerOpenHeight : null,
      builder: (_) => PlatformPicker(ids: ids, current: currentPlatformIndex),
    );
    if (mounted && picked != null && identical(tabs, _tabs)) tabs.animateTo(picked + 1);
  }

  @override
  Widget build(BuildContext context) {
    final ids = ref.read(sitesProvider).availableIds(watchSetting(ref, Settings.hotAreasList));
    _sync(ids);
    final phoneTab = showsHomeBarButtons(context, inHome: widget.route.inHome);
    final tabs = _tabs;
    return Scaffold(
      appBar: hidesHomeBar(context, inHome: widget.route.inHome)
          ? null
          : AppBar(
              centerTitle: centredPageTitle,
              automaticallyImplyLeading: !widget.route.inHome,
              leading: phoneTab ? const MenuButton() : null,
              actions: phoneTab ? const [CommonAppBarActions()] : null,
              titleSpacing: phoneTab ? 4 : 16,
              title: tabs == null
                  ? Text(i18n('areas_title'))
                  : Row(
                      children: [
                        Expanded(
                          child: ScrollableTabBar(
                            key: const ValueKey('areas-platform-tabs'),
                            controller: tabs,
                            isScrollable: true,
                            tabAlignment: TabAlignment.start,
                            dividerHeight: 0,
                            physics: const PureLiveBoundedScrollPhysics(),
                            endFade: tabStripEndFade,
                            tabs: [
                              TabLabel(
                                key: const ValueKey('areas-followed-button'),
                                leading: const Icon(AppIcons.followArea, size: 18),
                                label: i18n('favorite_areas'),
                              ),
                              for (final id in ids)
                                TabLabel(
                                  leading: PlatformLogo(id, size: 20),
                                  label: platformName(id, fallback: ref.read(sitesProvider).of(id).name),
                                ),
                            ],
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('areas-all-platforms'),
                          tooltip: i18n('popular_all_platforms'),
                          icon: const Icon(AppIcons.dropDown, size: 22),
                          onPressed: () => unawaited(_pickPlatform(tabs, ids)),
                        ),
                      ],
                    ),
            ),
      body: tabs == null
          ? AppStatusView(
              type: AppStatusType.empty,
              icon: AppIcons.areas,
              title: i18n('areas_no_platforms'),
              subtitle: i18n('areas_no_platforms_subtitle'),
              buttonText: i18n('platform_display'),
              buttonIcon: AppIcons.platformSettings,
              onButtonPressed: () => AppNavigator.toNamed<void>(RoutePath.kSettingsHotAreas).ignore(),
            )
          : TabBarView(
              controller: tabs,
              // Each platform pages its categories horizontally; the platform
              // tabs switch by tap only, so two horizontal drags never fight
              // (3.x).
              physics: const NeverScrollableScrollPhysics(),
              children: [
                FavoriteAreasBody(
                  key: const ValueKey('areas-followed-tab'),
                  onGoToAreas: () {
                    if (identical(tabs, _tabs) && tabs.length > 1) tabs.animateTo(1);
                  },
                ),
                for (final id in ids)
                  if (id == SiteIds.iptv)
                    _AreasIptvTab(key: ValueKey('areas-$id'))
                  else
                    PlatformAreasView(key: ValueKey('areas-$id'), catalog: _catalog(id)),
              ],
            ),
    );
  }
}

/// IPTV browse tab inside [AreasView] with a quick "管理源" action (`BR-044`, `BR-087`).
class _AreasIptvTab extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.sm, AppSpacing.xs, AppSpacing.sm, AppSpacing.xxs),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: AppChip(
            key: const ValueKey('areas-iptv-manage'),
            leading: const Icon(AppIcons.settings, size: 16),
            label: i18n('iptv_manage'),
            selected: false,
            showCheckmark: false,
            onSelected: () => unawaited(AppNavigator.toNamed<void>(RoutePath.kIptv)),
          ),
        ),
      ),
      const Expanded(child: IptvRoomsView()),
    ],
  );
}

bool _listEquals(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
