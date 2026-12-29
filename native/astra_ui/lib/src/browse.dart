import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'design64/feedback_island_64.dart';
import 'design64/tokens_64.dart';
import 'following.dart';
import 'media_icons.dart';
import 'screens/platform_strip.dart';
import 'tokens/surface_scale.dart';
import 'words.dart';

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
    final tokens = PureLiveTokens64.of(context);
    return Semantics(
      selected: active,
      child: InkWell(
        customBorder: SurfaceScale64.squircle(10),
        onTap: action,
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          constraints: const BoxConstraints(minHeight: 46),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  text,
                  maxLines: 1,
                  style: TextStyle(
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? tokens.accent : tokens.inkMuted,
                  ),
                ),
              ),
              if (active)
                Positioned(
                  left: 2,
                  right: 2,
                  bottom: 2,
                  child: Container(
                    height: 2.8,
                    decoration: BoxDecoration(
                      color: tokens.accent,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget platforms() {
    final choices = widget.platforms.toSet().toList();
    return Expanded(
      child: AstraPlatformStrip(
        items: [for (final site in choices) (id: site, title: site)],
        current: widget.platform,
        select: widget.choosePlatform,
        picker: (choose) => PopupMenuButton<String>(
          tooltip: ClientWords.of(context, '切换平台'),
          icon: const Icon(Icons.expand_more),
          initialValue: widget.platform,
          itemBuilder: (_) => [
            for (final site in choices)
              PopupMenuItem(value: site, child: Text(site)),
          ],
          onSelected: choose,
        ),
      ),
    );
  }

  Widget header() {
    final tokens = PureLiveTokens64.of(context);
    final media = MediaQuery.sizeOf(context);
    final compact = media.width < 600 && media.width <= media.height;
    Widget wrapBar(Widget child) => DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.canvas,
        border: Border(
          bottom: BorderSide(
            color: tokens.hairline,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: child,
    );
    if (bulk)
      return wrapBar(
        Row(
          children: [
            command(Icons.close, '取消选择', () => manage(false)),
            Expanded(
              child: Text(
                '已选 ' + selected.length.toString() + ' 项',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: tokens.ink,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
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
              style: FilledButton.styleFrom(
                shape: SurfaceScale64.squircle(12),
              ),
              onPressed: selected.isEmpty ? null : commit,
              child: Text(saved ? '移除' : '关注'),
            ),
            const SizedBox(width: 8),
          ],
        ),
      );
    final title = saved ? '关注的分区' : widget.area?.name ?? '分区直播';
    return wrapBar(
      Column(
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
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: tokens.ink,
                        ),
                        overflow: TextOverflow.ellipsis,
                        maxLines: 1,
                      ),
                      if (rooms)
                        Text(
                          widget.platform,
                          style: TextStyle(
                            fontSize: 12,
                            color: tokens.inkMuted,
                          ),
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
      ),
    );
  }

  Widget body() {
    final tokens = PureLiveTokens64.of(context);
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
      final badgeColor = fail
          ? tokens.danger.withValues(alpha: tokens.isDark ? 0.16 : 0.10)
          : tokens.accentSoft;
      final badgeBorder = fail
          ? tokens.danger.withValues(alpha: tokens.isDark ? 0.34 : 0.24)
          : tokens.cardHairline;
      return Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: badgeColor,
                    shape: SurfaceScale64.squircle(
                      16,
                      side: BorderSide(
                        color: badgeBorder,
                        width: tokens.borderWidth,
                      ),
                    ),
                  ),
                  child: Icon(
                    fail ? Icons.wifi_off_rounded : Icons.explore_outlined,
                    size: 26,
                    color: fail ? tokens.danger : tokens.accent,
                  ),
                ),
                const SizedBox(height: 11),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: tokens.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.accentSoft,
                    foregroundColor: tokens.onAccentSoft,
                    shape: SurfaceScale64.squircle(12),
                  ),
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
        final areas = grid
            ? AreaGridLayout.resolve(ctx, layout.maxWidth, showPlatform: saved)
            : null;
        final columns = areas?.columns ?? (width < 600
            ? 2
            : width < 1100
            ? 4
            : width < 1320
            ? 5
            : 6);
        final gap = width < 600 ? 8.0 : 12.0;
        final cell = (layout.maxWidth - gap * (columns + 1)) / columns;
        final height = cell * 9 / 16 +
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
          padding: areas?.padding ?? EdgeInsets.all(gap),
          gridDelegate: areas?.delegate ?? SliverGridDelegateWithFixedCrossAxisCount(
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
                      aspectRatio: areas?.imageRatio ?? 16 / 9,
                      child: ClipPath.shape(
                        shape: SurfaceScale64.squircle(12),
                        child: const InkSkeleton64(
                          width: double.infinity,
                          height: double.infinity,
                          radius: 0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 7),
                    const FractionallySizedBox(
                      widthFactor: .65,
                      child: InkSkeleton64(
                        width: double.infinity,
                        height: 8,
                        radius: 4,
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
                imageRatio: areas!.imageRatio,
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

/// Shared by Studio, the live category browser and its loading grid.
/// The available pane can be much narrower than the application window.
class AreaGridLayout {
  const AreaGridLayout._(this.columns, this.gap, this.height, this.imageRatio, this.imageEdge);

  final int columns;
  final double gap, height, imageRatio, imageEdge;
  EdgeInsets get padding => const EdgeInsets.fromLTRB(12, 8, 12, 32);
  SliverGridDelegateWithFixedCrossAxisCount get delegate =>
      SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: gap,
        mainAxisSpacing: gap,
        mainAxisExtent: height,
      );

  static AreaGridLayout resolve(BuildContext context, double width,
      {required bool showPlatform, bool television = false}) {
    final viewport = MediaQuery.sizeOf(context);
    final scaler = MediaQuery.textScalerOf(context);
    final compact = !television && viewport.shortestSide < 600;
    final gap = compact ? 9.0 : 12.0;
    final available = math.max(1.0, width - 24);
    final desired = viewport.width < 600 ? 3 : viewport.width < 1100 ? 5
        : viewport.width < 1320 ? 6 : 7;
    final minimum = math.max(86.0, 16 + scaler.scale(13) * 5.25);
    final count = ((available + gap) / (minimum + gap)).floor().clamp(1, desired);
    final cell = math.max(1.0, (available - gap * (count - 1)) / count);
    final edge = compact ? math.min(cell, 72.0) : cell / 1.63;
    final height = edge + 16 + scaler.scale(13) * 1.5 +
        (showPlatform ? scaler.scale(11) * 1.5 : 0);
    return AreaGridLayout._(count, gap, height, cell / edge, edge);
  }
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
    final tokens = PureLiveTokens64.of(context);
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    final tone = Color(colors[index % colors.length]);
    Widget fallback() => DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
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
    final content = InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: imageRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // Reserve the same inset for opaque logos, transparent icons
                // and fallback marks. Sprite cropping stays with the source.
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: ClipPath.shape(
                        shape: SurfaceScale64.squircle(10),
                        child: artwork != null
                            ? artwork!(fallback())
                            : area.cover == null
                            ? fallback()
                            : Image(
                                image: area.cover!,
                                fit: BoxFit.contain,
                                errorBuilder: (_, _, _) => fallback(),
                              ),
                      ),
                    ),
                  ),
                ),
                if (selecting)
                  Positioned(
                    top: 5,
                    right: 5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: tokens.cardHairline,
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: Icon(
                        selected ? Icons.check_circle : Icons.circle_outlined,
                        color: selected ? tokens.accent : tokens.inkMuted,
                        size: 22,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 3, 8, 0),
            child: Text(
              area.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.5,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? tokens.onAccentSoft : tokens.ink,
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
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: tokens.inkMuted,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
        ],
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        clipBehavior: Clip.antiAlias,
        surfaceTintColor: Colors.transparent,
        shape: SurfaceScale64.squircle(
          14,
          side: BorderSide(
            color: selected ? tokens.accent : tokens.cardHairline,
            width: selected ? 1.5 : tokens.borderWidth,
          ),
        ),
        color: selected ? tokens.accentSoft : tokens.surface,
        child: showTopRim
            ? Stack(
                fit: StackFit.passthrough,
                children: [
                  content,
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 1,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: tokens.topSpecularRim,
                        ),
                      ),
                    ),
                  ),
                ],
              )
            : content,
      ),
    );
  }
}
