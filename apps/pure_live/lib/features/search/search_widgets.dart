import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:live_core/live_core.dart';
import 'package:live_store/live_store.dart';
import 'package:live_ui/live_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pure_live/features/search/search_capability.dart';
import 'package:pure_live/features/search/search_model.dart';
import 'package:pure_live/features/search/search_ranking.dart';
import 'package:pure_live/i18n/i18n.dart';
import 'package:pure_live/shared/rooms/room_texts.dart';

/// Height of the compact platform chip strip at 1× text scale.
const double searchPlatformStripHeight = 44;

/// Height of the compact platform chip strip at [context]'s text scale
/// (at least [searchPlatformStripHeight] at 1×, growing with text scale so
/// [AppChip]s never clip vertically at 2×).
double searchPlatformStripHeightFor(BuildContext context) {
  final textHeight = MediaQuery.textScalerOf(context).scale(14) * (20 / 14);
  // 16px chip vertical padding + 2px chip outline + 8px strip vertical padding + 2px headroom.
  return math.max(searchPlatformStripHeight, textHeight + 28);
}

/// The page width from which the search field and the platform row share
/// one line and the filters and the scope line another
/// (docs/A-界面设计/A09-浏览界面/A09.7-搜索: phones held sideways and wide windows).
const double searchOneRowWidth = 600;

/// The widest search field (U.5a c13).
const double searchFieldMaxWidth = 480;

/// The platform row (3.x `SearchPlatformStrip`): "all" and the user's
/// platforms as chips with their logos, the chosen one scrolled to the
/// middle. A mouse wheel scrolls it sideways (U.5a c16).
class SearchPlatformStrip extends StatefulWidget {
  /// Creates the row.
  const new({required this.sites, required this.selected, required this.onSelected, super.key});

  /// The platforms after "all".
  final List<LiveSite> sites;

  /// The chosen index (0 is all).
  final int selected;

  /// Chooses an index.
  final ValueChanged<int> onSelected;

  @override
  State<SearchPlatformStrip> createState() => _SearchPlatformStripState();
}

class _SearchPlatformStripState extends State<SearchPlatformStrip> {
  final ScrollController _scroll = ScrollController(keepScrollOffset: false);
  List<GlobalKey> _keys = const [];

  @override
  void initState() {
    super.initState();
    _keys = List.generate(widget.sites.length + 1, (_) => GlobalKey());
  }

  @override
  void didUpdateWidget(covariant SearchPlatformStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sites.length != widget.sites.length) {
      _keys = List.generate(widget.sites.length + 1, (_) => GlobalKey());
    }
    if (oldWidget.selected != widget.selected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final item = widget.selected < _keys.length ? _keys[widget.selected].currentContext : null;
        if (!mounted || item == null) return;
        Scrollable.ensureVisible(
          item,
          alignment: 0.5,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// A vertical wheel turn scrolls the row sideways (3.x needed Shift).
  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_scroll.hasClients) return;
    final delta = event.scrollDelta.dy == 0 ? event.scrollDelta.dx : event.scrollDelta.dy;
    if (delta == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final position = _scroll.position;
      _scroll.jumpTo((position.pixels + delta).clamp(position.minScrollExtent, position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: searchPlatformStripHeightFor(context),
      child: Listener(
        onPointerSignal: _wheel,
        // Stretches at its ends like the other strips (P02, research S10).
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: ListView.separated(
            key: const ValueKey('search-platform-strip'),
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            physics: const PureLiveBoundedScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
            itemCount: widget.sites.length + 1,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final selected = index == widget.selected;
              final site = index == 0 ? null : widget.sites[index - 1];
              return Center(
                key: _keys[index],
                // The one chip of the app (U.1c c13), the platform's logo
                // before its name.
                child: AppChip(
                  key: ValueKey('search-platform-$index'),
                  // "All" keeps its grid when chosen, with no tick (A09.7
                  // v4-phone; A09.12 c4).
                  leading: site == null
                      ? const Icon(AppIcons.allPlatforms, key: ValueKey('search-platform-all-icon'), size: 18)
                      : PlatformLogo(site.id, size: 18),
                  showCheckmark: site != null,
                  label: site == null ? i18n('site_all') : platformName(site.id, fallback: site.name),
                  selected: selected,
                  onSelected: () => widget.onSelected(index),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The unified single-row search controls bar (v6.0 2-layer header, `BR-059`..`BR-061`):
/// `[直播间 | 主播]` segmented toggle + Offline `AppChip` + single unified Sort
/// trigger + compact Scope `AppChip` + Web Search `AppChip` — all sharing `8px`
/// `AppRadii.chip` geometry.
class SearchOptionsBar extends StatelessWidget {
  /// Creates the bar.
  const new({
    required this.model,
    required this.onModeChanged,
    required this.onOpenWebSearch,
    required this.onOpenScope,
    this.loadedOrder = RoomListOrder.legacy,
    this.onSortChanged,
    this.onLoadedOrderChanged,
    this.oneLine = false,
    super.key,
  });

  /// The search.
  final SearchModel model;

  /// Switches rooms and streamers.
  final ValueChanged<SearchMode> onModeChanged;

  /// Opens the chosen platform's web search.
  final VoidCallback onOpenWebSearch;

  /// Opens the scope panel.
  final VoidCallback onOpenScope;

  /// Active client-side loaded-result order override (`RoomListSurface.search`).
  final RoomListOrder loadedOrder;

  /// Selects a search ranking mode (`SearchSortMode`); null falls back to `model.setSort`.
  final ValueChanged<SearchSortMode>? onSortChanged;

  /// Selects a client-side loaded-result order without re-fetching.
  final ValueChanged<RoomListOrder>? onLoadedOrderChanged;

  /// Wide layout hint.
  final bool oneLine;

  /// The words of [mode] in the order menu (3.x's whole sentences).
  static String sortLabel(SearchSortMode mode) => switch (mode) {
    SearchSortMode.smart => i18n('search_sort_smart'),
    SearchSortMode.platform => i18n('search_sort_platform'),
    SearchSortMode.audience => i18n('search_sort_audience'),
    SearchSortMode.followers => i18n('search_sort_followers'),
  };

  /// The words of [mode] on the order button (U.5a c4, X2 A: "综合 ⌄").
  static String sortShortLabel(SearchSortMode mode) => switch (mode) {
    SearchSortMode.smart => i18n('search_sort_smart_short'),
    SearchSortMode.platform => i18n('search_sort_platform_short'),
    SearchSortMode.audience => i18n('search_sort_audience_short'),
    SearchSortMode.followers => i18n('search_sort_followers_short'),
  };

  static String _loadedOrderLabel(RoomListOrder order) => switch (order) {
    RoomListOrder.legacy => i18n('room_list_order_legacy'),
    RoomListOrder.nameAscending => i18n('room_list_order_nameAscending'),
    RoomListOrder.nameDescending => i18n('room_list_order_nameDescending'),
    RoomListOrder.platform => i18n('room_list_order_platform'),
    _ => i18n('room_list_order_legacy'),
  };

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final excludedCount = model.sites.length - model.allScope.length;
    final scopeActive = model.selectedSite == null && excludedCount > 0;
    final scopeLabel = scopeActive
        ? '${i18n('search_scope')} ${model.allScope.length}/${model.sites.length}'
        : i18n('search_scope');
    final showSort = model.mode == SearchMode.rooms || model.anchors.isNotEmpty;
    return DecoratedBox(
      key: const ValueKey('search-options'),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: oneLine ? 6 : 6),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            key: const ValueKey('search-filters'),
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _SearchModeToggle(mode: model.mode, onChanged: onModeChanged),
              AppChip(
                key: const ValueKey('search-include-offline'),
                label: i18n('search_include_offline'),
                selected: model.includeOffline,
                onSelected: () => model.setIncludeOffline(value: !model.includeOffline),
              ),
              if (showSort)
                _SortButton(
                  model: model,
                  loadedOrder: loadedOrder,
                  onSortChanged: onSortChanged,
                  onLoadedOrderChanged: onLoadedOrderChanged,
                ),
              AppChip(
                key: const ValueKey('search-coverage'),
                leading: const Icon(AppIcons.info, size: 18),
                showCheckmark: false,
                selected: scopeActive,
                label: scopeLabel,
                tooltip: SearchCoverageLine.textOf(model),
                onSelected: onOpenScope,
              ),
              if (model.canOpenWebSearch)
                AppChip(
                  key: const ValueKey('search-web'),
                  leading: const Icon(AppIcons.webSearch, size: 18),
                  showCheckmark: false,
                  selected: false,
                  label: i18n('continue_web_search'),
                  onSelected: onOpenWebSearch,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact `8px`-radius segmented toggle (`[直播间 | 主播]`) unified with `AppChip`.
class _SearchModeToggle extends StatelessWidget {
  const new({required this.mode, required this.onChanged});

  final SearchMode mode;
  final ValueChanged<SearchMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;

    Widget segment(SearchMode value, String label) {
      final selected = mode == value;
      return Semantics(
        button: true,
        selected: selected,
        child: Material(
          type: selected ? MaterialType.canvas : MaterialType.transparency,
          color: selected ? scheme.secondaryContainer : null,
          borderRadius: AppRadii.xs,
          child: InkWell(
            key: ValueKey('search-mode-${value.name}'),
            borderRadius: AppRadii.xs,
            onTap: () => onChanged(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: styles.t13.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? scheme.onSecondaryContainer : tokens.inkSecondary,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      key: const ValueKey('search-mode'),
      decoration: BoxDecoration(
        color: tokens.surface2,
        borderRadius: AppRadii.chip,
        border: Border.all(color: tokens.borderSubtle),
      ),
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: appChipHeight - 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: segment(SearchMode.rooms, i18n('search_mode_rooms'))),
              Flexible(child: segment(SearchMode.anchors, i18n('search_mode_anchors'))),
            ],
          ),
        ),
      ),
    );
  }
}

@immutable
final class _SortChoice {
  const new search(this.searchMode) : loadedOrder = null;
  const new loaded(this.loadedOrder) : searchMode = null;

  final SearchSortMode? searchMode;
  final RoomListOrder? loadedOrder;

  @override
  bool operator ==(Object other) =>
      other is _SortChoice && other.searchMode == searchMode && other.loadedOrder == loadedOrder;

  @override
  int get hashCode => Object.hash(searchMode, loadedOrder);
}

/// The single unified order trigger (`≡ 综合 ⌄`) styled onto `8px` `AppRadii.chip`
/// and backed by [AppAnchoredMenu] (`BR-060`).
class _SortButton extends StatelessWidget {
  const new({
    required this.model,
    required this.loadedOrder,
    required this.onSortChanged,
    required this.onLoadedOrderChanged,
  });

  final SearchModel model;
  final RoomListOrder loadedOrder;
  final ValueChanged<SearchSortMode>? onSortChanged;
  final ValueChanged<RoomListOrder>? onLoadedOrderChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final roomsMode = model.mode == SearchMode.rooms;
    final customLoaded = loadedOrder != RoomListOrder.legacy;
    final active = customLoaded || (roomsMode && model.sort != SearchSortMode.smart);
    final label = customLoaded
        ? SearchOptionsBar._loadedOrderLabel(loadedOrder)
        : roomsMode
        ? SearchOptionsBar.sortShortLabel(model.sort)
        : i18n('search_sort');

    return Builder(
      builder: (anchor) => Tooltip(
        message: i18n('search_sort'),
        child: Material(
          key: const ValueKey('search-sort-selector'),
          type: active ? MaterialType.canvas : MaterialType.transparency,
          color: active ? scheme.secondaryContainer : null,
          shape: RoundedRectangleBorder(
            borderRadius: AppRadii.chip,
            side: active ? BorderSide.none : BorderSide(color: scheme.outlineVariant),
          ),
          child: InkWell(
            borderRadius: AppRadii.chip,
            onTap: () async {
              final entries = <AppMenuEntry<_SortChoice>>[
                if (roomsMode) ...[
                  for (final mode in SearchSortMode.values)
                    AppMenuEntry(
                      key: ValueKey('search-sort-${mode.name}'),
                      value: _SortChoice.search(mode),
                      label: SearchOptionsBar.sortLabel(mode),
                    ),
                  if (onLoadedOrderChanged != null) ...[
                    AppMenuEntry(
                      key: const ValueKey('room-list-option-nameAscending'),
                      value: const _SortChoice.loaded(RoomListOrder.nameAscending),
                      label: SearchOptionsBar._loadedOrderLabel(RoomListOrder.nameAscending),
                      divider: true,
                    ),
                    AppMenuEntry(
                      key: const ValueKey('room-list-option-nameDescending'),
                      value: const _SortChoice.loaded(RoomListOrder.nameDescending),
                      label: SearchOptionsBar._loadedOrderLabel(RoomListOrder.nameDescending),
                    ),
                  ],
                ] else if (onLoadedOrderChanged != null) ...[
                  for (final order in const [
                    RoomListOrder.legacy,
                    RoomListOrder.nameAscending,
                    RoomListOrder.nameDescending,
                    RoomListOrder.platform,
                  ])
                    AppMenuEntry(
                      key: ValueKey('room-list-option-${order.name}'),
                      value: _SortChoice.loaded(order),
                      label: SearchOptionsBar._loadedOrderLabel(order),
                    ),
                ],
              ];
              final selected = customLoaded || !roomsMode
                  ? _SortChoice.loaded(loadedOrder)
                  : _SortChoice.search(model.sort);
              final chosen = await AppAnchoredMenu.show<_SortChoice>(anchor, selected: selected, entries: entries);
              if (chosen == null) return;
              if (chosen.searchMode case final mode?) {
                if (onSortChanged != null) {
                  onSortChanged!(mode);
                } else {
                  model.setSort(mode);
                }
              } else if (chosen.loadedOrder case final order?) {
                onLoadedOrderChanged?.call(order);
              }
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: appChipHeight),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(AppIcons.sort, size: 18, color: active ? scheme.onSecondaryContainer : tokens.inkSecondary),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: styles.t14.copyWith(
                          fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                          color: active ? scheme.onSecondaryContainer : tokens.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      AppIcons.dropDown,
                      size: 18,
                      color: active ? scheme.onSecondaryContainer : tokens.inkSecondary,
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
}

/// What the chosen platforms find, in one plain sentence (used as tooltip and
/// accessibility summary for the compact Scope chip).
class SearchCoverageLine extends StatelessWidget {
  /// Creates the line.
  const new({required this.model, required this.onTap, this.oneLine = false, super.key});

  /// The search.
  final SearchModel model;

  /// Opens the scope panel.
  final VoidCallback onTap;

  /// One line only.
  final bool oneLine;

  /// The sentence.
  static String textOf(SearchModel model) {
    final site = model.selectedSite;
    if (site != null) {
      final name = platformName(site.id, fallback: site.name);
      if (model.mode == SearchMode.anchors && !SearchCapabilities.of(site.id).anchors) {
        return i18n('search_anchor_unsupported', args: {'site': name});
      }
      return searchCoverageText(SearchCapabilities.of(site.id), name);
    }
    if (model.mode == SearchMode.anchors) {
      final names = [
        for (final site in model.allScope)
          if (SearchCapabilities.of(site.id).anchors) platformName(site.id, fallback: site.name),
      ];
      return i18n('search_anchor_platforms', args: {'sites': names.join('、')});
    }
    final count = model.allScope.where((site) => SearchCapabilities.of(site.id).native).length;
    final left = model.sites.length - model.allScope.length;
    if (left > 0) {
      return i18n(
        'search_scope_summary_excluded',
        args: {'count': '$count', 'total': '${model.sites.length}', 'excluded': '$left'},
      );
    }
    return i18n('search_scope_summary', args: {'count': '$count'});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = context.textStyles.t12.copyWith(color: scheme.onSurfaceVariant, height: 1.3);
    return InkWell(
      key: const ValueKey('search-coverage'),
      borderRadius: AppRadii.chip,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 32),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(AppIcons.info, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  textOf(model),
                  key: const ValueKey('search-coverage-text'),
                  style: style,
                  maxLines: oneLine ? 1 : 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(AppIcons.openDetails, size: 18, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// "识别到直播链接 · 进入" over the results when the field holds a room
/// link (M13.4; U.5a c11).
class SearchLinkBanner extends StatelessWidget {
  /// Creates the banner.
  const new({required this.resolving, required this.onOpen, this.resource = false, super.key});

  /// The recognized content needs a general open/import action.
  final bool resource;

  /// The link is being read.
  final bool resolving;

  /// Opens the room.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final styles = context.textStyles;
    final ink = scheme.onSecondaryContainer;
    return Container(
      key: const ValueKey('search-link-banner'),
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i18n(resource ? 'input_link_detected' : 'search_link_detected'),
                  style: styles.t14SemiBold.copyWith(color: ink),
                ),
                const SizedBox(height: 2),
                Text(
                  i18n(
                    resolving
                        ? 'search_link_resolving'
                        : resource
                        ? 'input_link_desc'
                        : 'search_link_desc',
                  ),
                  style: styles.t12.copyWith(color: ink),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          if (resolving)
            const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
          else
            FilledButton(
              key: const ValueKey('search-link-open'),
              onPressed: onOpen,
              child: Text(i18n(resource ? 'input_link_open' : 'search_room_enter')),
            ),
        ],
      ),
    );
  }
}

/// "还有 N 个平台在搜索…" under a progress line while platforms answer
/// (M13.16; U.5a c8).
class SearchPendingRow extends StatelessWidget {
  /// Creates the row.
  const new({required this.count, super.key});

  /// Platforms still answering.
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: const ValueKey('search-pending'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(minHeight: 2),
          const SizedBox(height: 4),
          Text(
            i18n('search_pending', args: {'count': '$count'}),
            style: context.textStyles.t12.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Recent searches as chips; tapping one searches it again (M13.4; U.5a
/// c11).
class SearchHistoryPanel extends StatelessWidget {
  /// Creates the panel.
  const new({required this.words, required this.onSelected, required this.onRemove, required this.onClear, super.key});

  /// The words, newest first.
  final List<String> words;

  /// Searches a word.
  final ValueChanged<String> onSelected;

  /// Removes a word.
  final ValueChanged<String> onRemove;

  /// Removes every word.
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      key: const ValueKey('search-history'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(AppIcons.searchHistory, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(child: Text(i18n('search_history'), style: context.textStyles.t14.emphasis)),
              TextButton.icon(
                key: const ValueKey('search-history-clear'),
                onPressed: onClear,
                icon: const Icon(AppIcons.clearAll, size: 18),
                label: Text(i18n('search_history_clear')),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in words)
                _HistoryChip(word: word, onSelected: () => onSelected(word), onRemove: () => onRemove(word)),
            ],
          ),
        ],
      ),
    );
  }
}

/// Removable `8px`-radius search history chip aligned with [AppChip] (`BR-064`).
class _HistoryChip extends StatelessWidget {
  const new({required this.word, required this.onSelected, required this.onRemove});

  final String word;
  final VoidCallback onSelected;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = LiveColorTokens.of(context);
    return Material(
      color: tokens.surface2,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.chip,
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: appChipHeight),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            InkWell(
              onTap: onSelected,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 200),
                  child: Text(
                    word,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textStyles.t14.copyWith(color: tokens.ink),
                  ),
                ),
              ),
            ),
            Tooltip(
              message: i18n('search_history_remove'),
              child: InkWell(
                onTap: onRemove,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
                  child: Icon(AppIcons.close, size: 16, color: tokens.inkSecondary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A streamer in the results (`BR-065`): clean L1 card with semantic pill badge.
class AnchorResultTile extends StatelessWidget {
  /// Creates the tile.
  const new({required this.result, required this.platformName, required this.onTap, super.key});

  /// The streamer.
  final AnchorResult result;

  /// The platform's name.
  final String platformName;

  /// Opens the streamer's room.
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = LiveColorTokens.of(context);
    final styles = context.textStyles;
    final name = result.item.userName.trim().isEmpty ? platformName : result.item.userName.trim();
    return Material(
      color: tokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: AppRadii.md,
        side: BorderSide(color: tokens.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              CommonAvatar(avatarUrl: result.item.avatar, fallbackName: name),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: styles.t14.emphasis.copyWith(color: tokens.ink),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        PlatformLogo(result.platform, size: 14),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            i18n('room_menu_subtitle', args: {'platform': platformName, 'id': result.item.roomId}),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: styles.t12.copyWith(color: tokens.inkSecondary),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (result.isLive)
                DecoratedBox(
                  decoration: BoxDecoration(color: tokens.live.withValues(alpha: 0.14), borderRadius: AppRadii.pill),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 6,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: tokens.live, shape: BoxShape.circle),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(i18n('live'), style: styles.t12.emphasis.copyWith(color: tokens.live)),
                      ],
                    ),
                  ),
                )
              else
                Text(i18n('offline'), style: styles.t12.copyWith(color: tokens.inkMuted)),
            ],
          ),
        ),
      ),
    );
  }
}
