import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/app/services.dart';
import 'package:pure_live/features/areas/area_card.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/routes/app_navigator.dart';
import 'package:pure_live/routes/route_args.dart';
import 'package:pure_live/routes/route_path.dart';
import 'package:pure_live/shared/areas/areas_common.dart';
import 'package:pure_live/shared/areas/douyin_area_manager.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// The tab to show among [siteIds]: [selectedSiteId] when it is still there,
/// else [fallback] clamped (3.x `resolveFavoriteAreaSiteIndex`).
int resolveFavoriteAreaSiteIndex({
  required List<String> siteIds,
  required String selectedSiteId,
  required int fallback,
}) {
  if (siteIds.isEmpty) return 0;
  final selected = siteIds.indexOf(selectedSiteId);
  return selected >= 0 ? selected : fallback.clamp(0, siteIds.length - 1);
}

/// The platform tabs of the followed areas (docs/A-界面设计/A09-浏览界面/A09.6-热门分区、关注的分区 c4, choice
/// Z1): "all", then the platforms that have followed areas, in the order of
/// "platform display" ([platformOrder]) and the others after them; none
/// without followed areas.
List<String> favoriteAreaTabs(Iterable<LiveArea> areas, List<String> platformOrder) {
  final present = {for (final area in areas) area.platform};
  if (present.isEmpty) return const [];
  final ordered = <String>[SiteIds.all];
  for (final id in [...platformOrder, ...SiteIds.supported, ...(present.toList()..sort())]) {
    final key = id.trim().toLowerCase();
    if (present.contains(key) && !ordered.contains(key)) ordered.add(key);
  }
  return ordered;
}

/// Reusable body for followed areas: used both inside `AreasView` Tab 0
/// (`已关注分区`, `BR-048`) and standalone [FavoriteAreasView] (`/favoriteAreas`).
class FavoriteAreasBody extends ConsumerStatefulWidget {
  /// Creates the followed areas content.
  const new({this.onGoToAreas, super.key});

  /// Switches back to platform areas when empty.
  final VoidCallback? onGoToAreas;

  @override
  ConsumerState<FavoriteAreasBody> createState() => _FavoriteAreasBodyState();
}

class _FavoriteAreasBodyState extends ConsumerState<FavoriteAreasBody> with TickerProviderStateMixin {
  TabController? _tabs;
  List<String> _ids = const [];
  String _selectedId = SiteIds.all;

  @override
  void dispose() {
    _tabs?.dispose();
    super.dispose();
  }

  void _sync(List<String> ids) {
    if (ids.length == _ids.length && ids.indexed.every((entry) => entry.$2 == _ids[entry.$1])) return;
    final index = resolveFavoriteAreaSiteIndex(siteIds: ids, selectedSiteId: _selectedId, fallback: _tabs?.index ?? 0);
    final old = _tabs;
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    _ids = ids;
    if (ids.isEmpty) {
      _tabs = null;
      return;
    }
    final tabs = TabController(
      length: ids.length,
      initialIndex: index,
      vsync: this,
      animationDuration: pureLiveTabTransitionDuration,
    );
    tabs.addListener(() {
      if (identical(_tabs, tabs)) _selectedId = _ids[tabs.index];
    });
    _tabs = tabs;
    _selectedId = ids[index];
  }

  void _toAreas() {
    if (widget.onGoToAreas case final go?) {
      go();
      return;
    }
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    } else {
      AppNavigator.toNamed<void>(RoutePath.kAreas).ignore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final sites = ref.read(sitesProvider);
    final followed = ref.watch(followedAreasProvider);
    final areas = followed.value ?? const <LiveArea>[];
    _sync(favoriteAreaTabs(areas, watchSetting(ref, Settings.hotAreasList)));
    final tabs = _tabs;
    String label(String id) =>
        id == SiteIds.all ? i18n('site_all') : platformName(id, fallback: sites.maybeOf(id)?.name);

    if (followed.isLoading && !followed.hasValue) {
      return const AreaGridSkeleton();
    }
    if (tabs == null) {
      return AppStatusView(
        type: AppStatusType.empty,
        icon: AppIcons.areas,
        title: i18n('empty_areas_title'),
        subtitle: i18n('favorite_areas_empty_hint'),
        buttonText: i18n('favorite_areas_go_to_areas'),
        buttonIcon: AppIcons.areas,
        onButtonPressed: _toAreas,
      );
    }
    return Column(
      children: [
        ScrollableTabBar(
          key: const ValueKey('favorite-areas-platform-tabs'),
          controller: tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          dividerHeight: 0,
          endFade: tabStripEndFade,
          physics: const PureLiveBoundedScrollPhysics(),
          tabs: [
            for (final id in _ids)
              TabLabel(leading: id == SiteIds.all ? null : PlatformLogo(id, size: 20), label: label(id)),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: tabs,
            physics: const PureLivePageScrollPhysics(),
            children: [
              for (final id in _ids)
                AreaGrid(
                  key: PageStorageKey('favorite_areas_$id'),
                  areas: id == SiteIds.all
                      ? areas
                      : [
                          for (final area in areas)
                            if (area.platform == id) area,
                        ],
                  caption: id == SiteIds.all ? AreaCaption.platformAndCategory : AreaCaption.category,
                  bottomPadding: 16,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The followed areas (3.x `FavoriteAreasPage`, docs/A-界面设计/A09-浏览界面/A09.6-热门分区、关注的分区):
/// standalone page for `/favoriteAreas` wrapping [FavoriteAreasBody] with an
/// explicitly labelled Douyin custom-area action (`BR-052`).
class FavoriteAreasView extends StatelessWidget {
  /// Creates the view.
  const new({required this.route, super.key});

  /// How the page was opened.
  final RouteArgs route;

  @override
  Widget build(BuildContext context) {
    final douyinAction = '${platformName(SiteIds.douyin)} · ${i18n('custom_area_title')}';
    return Scaffold(
      appBar: AppBar(
        title: Text(i18n('favorite_areas')),
        actions: [
          Tooltip(
            message: douyinAction,
            child: TextButton.icon(
              key: const ValueKey('favorite-areas-custom-add'),
              icon: const Icon(AppIcons.add, size: 18),
              label: Text(douyinAction),
              onPressed: () => unawaited(showDouyinAreaManager(context)),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: const FavoriteAreasBody(),
    );
  }
}
