import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

import 'following.dart';

enum BrowseView { savedAreas, popular, areas, areaRooms }

enum RoomOrder { recommended, audience, recent }

/// The ID includes the platform. Identical display names must not share state.
@immutable
class LiveArea {
  const LiveArea({
    required this.id,
    required this.name,
    required this.platform,
    required this.mark,
    this.cover,
  });
  final String id, name, platform, mark;
  final ImageProvider? cover;
}

/// Sort, refresh, bookmark, and navigation are handled by the client.
/// This widget only owns transient selection and scroll position.
class BrowsePanel extends StatefulWidget {
  const BrowsePanel({
    super.key,
    required this.view,
    required this.platforms,
    required this.platform,
    required this.choosePlatform,
    required this.onBack,
    required this.onFind,
    required this.onRefresh,
    required this.onSaved,
    required this.onMenu,
    required this.onOpenRoom,
    required this.onOpenArea,
    required this.updateSelection,
    required this.onBookmark,
    required this.onOrder,
    required this.onCategory,
    this.phase = FollowPhase.ready,
    this.areas = const [],
    this.rooms = const [],
    this.categories = const [],
    this.category = '',
    this.bookmarked = false,
    this.area,
    this.order = RoomOrder.recommended,
    this.onSelection,
  });
  final BrowseView view;
  final FollowPhase phase;
  final List<String> platforms, categories;
  final String platform, category;
  final List<LiveArea> areas;
  final LiveArea? area;
  final bool bookmarked;
  final List<FollowRoom> rooms;
  final RoomOrder order;
  final ValueChanged<String> choosePlatform, onCategory;
  final ValueChanged<RoomOrder> onOrder;
  final ValueChanged<bool>? onSelection;
  final VoidCallback onBack, onFind, onRefresh, onSaved, onMenu, onBookmark;
  final ValueChanged<FollowRoom> onOpenRoom;
  final ValueChanged<LiveArea> onOpenArea;

  /// The client confirms removals and returns true only on success.
  final Future<bool> Function(Set<String> ids, {required bool removing})
  updateSelection;
  @override
  State<BrowsePanel> createState() => _BrowsePanelState();
}

class _BrowsePanelState extends State<BrowsePanel> {
  final selected = <String>{};
  bool bulk = false, busy = false;
  int revision = 0;
  bool get saved => widget.view == BrowseView.savedAreas;
  bool get areas => widget.view == BrowseView.areas;
  bool get rooms => widget.view == BrowseView.areaRooms;
  bool get grid => saved || areas;
  bool get ready => widget.phase == FollowPhase.ready;
  List<LiveArea> get uniqueAreas =>
      {for (final a in widget.areas) a.id: a}.values.toList();
  List<FollowRoom> get uniqueRooms =>
      {for (final a in widget.rooms) a.id: a}.values.toList();
  Set<String> get visible => grid
      ? uniqueAreas.map((a) => a.id).toSet()
      : uniqueRooms.map((r) => r.id).toSet();
  bool get available => ready && visible.isNotEmpty;
  @override
  void didUpdateWidget(BrowsePanel old) {
    super.didUpdateWidget(old);
    if (old.view != widget.view ||
        old.platform != widget.platform ||
        old.area?.id != widget.area?.id ||
        !available) {
      revision++;
      busy = false;
      selected.clear();
      if (bulk) {
        bulk = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !bulk) widget.onSelection?.call(false);
        });
      }
    } else {
      selected.retainAll(visible);
    }
  }

  void toggle(String id) => setState(() {
    if (!selected.remove(id)) selected.add(id);
  });
  void manage(bool value) {
    setState(() {
      bulk = value;
      selected.clear();
    });
    widget.onSelection?.call(value);
  }

  Future<void> commit() async {
    if (busy || selected.isEmpty) return;
    setState(() => busy = true);
    final current = revision;
    try {
      final accepted = await widget.updateSelection(
        Set.unmodifiable(selected),
        removing: saved,
      );
      if (accepted && mounted && current == revision) manage(false);
    } catch (_) {
      if (mounted && current == revision)
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('操作未完成，请重试')));
    } finally {
      if (mounted && current == revision) setState(() => busy = false);
    }
  }

  Widget command(IconData icon, String hint, VoidCallback action) =>
      IconButton(tooltip: hint, onPressed: action, icon: Icon(icon, size: 21));
  Widget tab(String text, bool active, VoidCallback action) {
    final palette = Theme.of(context).colorScheme;
    return Semantics(
      selected: active,
      child: InkWell(
        onTap: action,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          constraints: const BoxConstraints(minHeight: 46),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? palette.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            text,
            maxLines: 1,
            style: TextStyle(
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? palette.primary : palette.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  Widget platforms() {
    final choices = widget.platforms.toSet().toList();
    if (choices.remove(widget.platform)) choices.insert(0, widget.platform);
    return Expanded(
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final site in choices)
                    tab(
                      site,
                      site == widget.platform,
                      () => widget.choosePlatform(site),
                    ),
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: '切换平台',
            icon: const Icon(Icons.expand_more),
            initialValue: widget.platform,
            itemBuilder: (_) => [
              for (final site in choices)
                PopupMenuItem(value: site, child: Text(site)),
            ],
            onSelected: widget.choosePlatform,
          ),
        ],
      ),
    );
  }

  Widget header() {
    final media = MediaQuery.sizeOf(context);
    final compact = media.width < 600 && media.width <= media.height;
    if (bulk)
      return Row(
        children: [
          command(Icons.close, '取消选择', () => manage(false)),
          Expanded(
            child: Text(
              '已选 ' + selected.length.toString() + ' 项',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              final keys = visible;
              selected.length == keys.length
                  ? selected.clear()
                  : selected.addAll(keys);
            }),
            child: Text(selected.length == visible.length ? '清空' : '全选'),
          ),
          FilledButton(
            onPressed: selected.isEmpty ? null : commit,
            child: Text(saved ? '移除' : '关注'),
          ),
          const SizedBox(width: 8),
        ],
      );
    final title = saved ? '关注的分区' : widget.area?.name ?? '分区直播';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (saved || rooms)
              command(Icons.arrow_back, '返回', widget.onBack)
            else if (compact)
              command(Icons.menu, '菜单', widget.onMenu),
            if (areas) command(AstraIcons.heart, '关注的分区', widget.onSaved),
            if (!saved && !rooms)
              platforms()
            else
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    if (rooms)
                      Text(
                        widget.platform,
                        style: const TextStyle(fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            if (saved && available)
              TextButton(
                onPressed: () => manage(true),
                child: const AstraText('管理'),
              ),
            if (rooms)
              TextButton.icon(
                onPressed: widget.onBookmark,
                icon: Icon(
                  widget.bookmarked ? AstraIcons.heartActive : AstraIcons.heart,
                  size: 18,
                ),
                label: Text(widget.bookmarked ? '已关注' : '关注'),
              ),
            command(AstraIcons.search, '搜索', widget.onFind),
          ],
        ),
        if (saved) Row(children: [platforms()]),
        if (areas)
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final name in widget.categories)
                    tab(
                      name,
                      widget.category == name,
                      () => widget.onCategory(name),
                    ),
                ],
              ),
            ),
          ),
        if (!grid && available)
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final choice in RoomOrder.values)
                        tab(
                          const ['推荐', '热度', '最新开播'][choice.index],
                          widget.order == choice,
                          () => widget.onOrder(choice),
                        ),
                    ],
                  ),
                ),
              ),
              command(AstraIcons.refresh, '刷新', widget.onRefresh),
              TextButton(
                onPressed: () => manage(true),
                child: const AstraText('批量关注'),
              ),
            ],
          ),
      ],
    );
  }

  Widget body() {
    if (widget.phase == FollowPhase.error || ready && !available) {
      final fail = widget.phase == FollowPhase.error;
      final name = areas
          ? '分区列表'
          : rooms
          ? '分区直播'
          : saved
          ? '关注的分区'
          : '热门直播';
      final title = fail
          ? name + '加载失败'
          : areas
          ? '当前分类暂无分区'
          : saved
          ? '还没有关注的分区'
          : rooms
          ? '该分区暂无直播'
          : '当前平台暂无热门直播';
      final hint = fail
          ? '检查网络连接后再试。'
          : areas
          ? '试试其他分类，或切换平台。'
          : rooms
          ? '可以先关注分区，稍后再来看。'
          : saved
          ? '浏览分区后点关注，快速回到常看的内容。'
          : '切换平台看看其他直播。';
      return Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(fail ? Icons.wifi_off : Icons.explore_outlined, size: 32),
                const SizedBox(height: 9),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(hint, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: !fail && saved ? widget.onBack : widget.onRefresh,
                  child: Text(
                    fail
                        ? '重新加载'
                        : saved
                        ? '浏览分区'
                        : '刷新',
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final items = uniqueAreas, results = uniqueRooms;
    return LayoutBuilder(
      builder: (ctx, layout) {
        final width = MediaQuery.sizeOf(ctx).width;
        final scaler = MediaQuery.textScalerOf(ctx);
        final columns =
            (width < 600
                ? 2
                : width < 1100
                ? 4
                : width < 1320
                ? 5
                : 6) +
            (grid ? 1 : 0);
        final gap = width < 600 ? 8.0 : 12.0;
        final cell = (layout.maxWidth - gap * (columns + 1)) / columns;
        final height = grid
            ? cell / 1.63 +
                  18 +
                  scaler.scale(13) * 1.5 +
                  (saved ? scaler.scale(11) * 1.5 : 0)
            : cell * 9 / 16 +
                  24 +
                  scaler.scale(14) * 1.45 +
                  scaler.scale(12) * 1.5;
        final loading = widget.phase == FollowPhase.loading;
        return GridView.builder(
          key: PageStorageKey(
            [
              widget.view,
              widget.platform,
              widget.category,
              widget.area?.id,
            ].join('/'),
          ),
          padding: EdgeInsets.all(gap),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: height,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
          ),
          itemCount: loading
              ? columns * 3
              : grid
              ? items.length
              : results.length,
          itemBuilder: (context, i) {
            if (loading)
              return ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AspectRatio(
                      aspectRatio: grid ? 1.63 : 16 / 9,
                      child: ColoredBox(
                        color: Theme.of(ctx)
                            .colorScheme
                            .surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: 7),
                    FractionallySizedBox(
                      widthFactor: .65,
                      child: Container(
                        height: 8,
                        color: Theme.of(ctx)
                            .colorScheme
                            .surfaceContainerHighest,
                      ),
                    ),
                  ],
                ),
              );
            if (grid) {
              final v = items[i];
              return AreaTile(
                key: ValueKey(v.id),
                area: v,
                index: i,
                showPlatform: saved,
                selecting: bulk,
                selected: selected.contains(v.id),
                onTap: () => bulk ? toggle(v.id) : widget.onOpenArea(v),
              );
            }
            final r = results[i];
            return FollowRoomCard(
              key: ValueKey(r.id),
              room: r,
              bulk: bulk,
              selected: selected.contains(r.id),
              showPlatform: false,
              onTap: () => bulk ? toggle(r.id) : widget.onOpenRoom(r),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: !bulk,
    onPopInvokedWithResult: (popped, result) {
      if (!popped && bulk && !busy) manage(false);
    },
    child: AbsorbPointer(
      absorbing: busy,
      child: Column(
        children: [
          header(),
          Expanded(child: body()),
        ],
      ),
    ),
  );
}

class AreaTile extends StatelessWidget {
  const AreaTile({
    super.key,
    required this.area,
    required this.index,
    required this.showPlatform,
    required this.selecting,
    this.artwork,
    this.imageRatio=1.63,
    required this.selected,
    required this.onTap,
  });
  final LiveArea area;
  final Widget Function(Widget fallback)? artwork;
  final double imageRatio;
  final int index;
  final bool showPlatform, selecting, selected;
  final VoidCallback onTap;
  static const colors = [
    0xff843356,
    0xff16465a,
    0xff9c3646,
    0xff046157,
    0xff2a468e,
    0xff745432,
    0xff9b381d,
    0xff4b4176,
  ];
  @override
  Widget build(BuildContext context) {
    final tone = Color(colors[index % colors.length]);
    Widget fallback() => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [Color.alphaBlend(Colors.black26, tone), tone],
        ),
      ),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              area.mark,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 31,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(12),
        color: selected
            ? Theme.of(context).colorScheme.primaryContainer
            : Theme.of(context).colorScheme.surface,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AspectRatio(
                aspectRatio: imageRatio,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (artwork!=null)
                      artwork!(fallback())
                    else if (area.cover == null)
                      fallback()
                    else
                      Image(
                        image: area.cover!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => fallback(),
                      ),
                    if (selecting)
                      Positioned(
                        top: 5,
                        right: 5,
                        child: Icon(
                          selected ? Icons.check_circle : Icons.circle_outlined,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 8, 0),
                child: Text(
                  area.name,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                ),
              ),
              if (showPlatform)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    area.platform,
                    style: const TextStyle(fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
