import 'package:material_ui/material_ui.dart';
part 'room_card.dart';

enum FollowPhase { ready, loading, error }

enum FollowLane {
  live('已开播'),
  recorded('录播'),
  offline('未开播');

  const FollowLane(this.title);
  final String title;
}

@immutable
class FollowRoom {
  const FollowRoom({
    required this.id,
    required this.title,
    required this.host,
    required this.platform,
    required this.lane,
    this.cover,
    this.avatar,
    this.audience,
    this.elapsed,
  });

  /// Canonical identifier including the platform prefix.
  final String id, title, host, platform;
  final FollowLane lane;
  final ImageProvider? cover, avatar;
  final String? audience;
  final Duration? elapsed;
}

typedef UpdateRoomTags = Future<bool> Function(
  Set<String> ids, {
  required bool remove,
});

/// Body for both the default and the Following routes. The host owns navigation,
/// data access and the bottom bar. Use [onBulkChanged] to hide that bar.
class FollowingView extends StatefulWidget {
  const FollowingView({
    super.key,
    required this.rooms,
    required this.onSearch,
    required this.onOpen,
    required this.onRefresh,
    required this.onTags,
    this.onBulkChanged,
    this.onMenu,
    this.dockedPlayer,
    this.phase = FollowPhase.ready,
    this.showElapsed = false,
    this.scrollHost = false,
    this.initialSelection = const {},
    this.initialLane = FollowLane.live,
  });
  final Widget? dockedPlayer;
  final List<FollowRoom> rooms;
  final VoidCallback onSearch, onRefresh;
  final VoidCallback? onMenu;
  final ValueChanged<FollowRoom> onOpen;
  final UpdateRoomTags onTags;
  final ValueChanged<bool>? onBulkChanged;
  final FollowPhase phase;
  final bool showElapsed, scrollHost;
  final FollowLane initialLane;
  final Set<String> initialSelection;
  @override
  State<FollowingView> createState() => _FollowingViewState();
}

class _FollowingViewState extends State<FollowingView> {
  late FollowLane lane = widget.initialLane;
  String? site;
  bool reverse = false, saving = false;
  late final selected = {...widget.initialSelection};
  late bool bulk = selected.isNotEmpty;
  final scroll = ScrollController();
  Iterable<FollowRoom> get filtered =>
      widget.rooms.where((r) => site == null || site == r.platform);
  List<FollowRoom> get visible {
    final rooms = filtered.where((r) => r.lane == lane);
    return reverse ? rooms.toList().reversed.toList() : rooms.toList();
  }

  void setBulk(bool v) {
    setState(() {
      bulk = v;
      selected.clear();
    });
    widget.onBulkChanged?.call(v);
  }

  void change({FollowLane? to, String? platform, bool filter = false}) {
    setState(() {
      if (to != null) lane = to;
      if (filter) site = platform;
      selected.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  void initState() {
    super.initState();
    selected.retainAll(visible.map((e) => e.id));
    bulk = selected.isNotEmpty && widget.phase == FollowPhase.ready;
  }

  @override
  void didUpdateWidget(FollowingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.rooms.any((e) => e.platform == site)) site = null;
    selected.retainAll(visible.map((e) => e.id));
    if (bulk && (widget.rooms.isEmpty || widget.phase != FollowPhase.ready)) {
      bulk = false;
      selected.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !bulk) widget.onBulkChanged?.call(false);
      });
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void tap(FollowRoom r) {
    if (!bulk) {
      widget.onOpen(r);
      return;
    }
    setState(() {
      if (!selected.remove(r.id)) selected.add(r.id);
    });
  }

  Future<void> applyTags(bool remove) async {
    if (saving || selected.isEmpty) return;
    setState(() => saving = true);
    try {
      final accepted = await widget.onTags(
        Set.unmodifiable(selected),
        remove: remove,
      );
      if (mounted && accepted) setBulk(false);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(const SnackBar(content: Text('标签保存失败，请重试')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget header() {
    return Row(
      children: [
        if (widget.onMenu != null)
          IconButton(
            onPressed: widget.onMenu,
            tooltip: '菜单',
            icon: const Icon(Icons.menu),
          ),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in FollowLane.values)
                  Semantics(
                    selected: item == lane,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: item == lane
                                ? Theme.of(context).colorScheme.primary
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      child: TextButton(
                        key: ValueKey('lane-' + item.name),
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(48, 44),
                          foregroundColor: item == lane
                              ? null
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => change(to: item),
                        child: Text(
                          item.title +
                              ' ' +
                              (widget.phase == FollowPhase.ready
                                  ? filtered
                                        .where((r) => r.lane == item)
                                        .length
                                        .toString()
                                  : '—'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          onPressed: widget.onSearch,
          tooltip: '搜索',
          icon: const Icon(Icons.search),
        ),
      ],
    );
  }

  Widget filters() {
    if (bulk)
      return Row(
        children: [
          IconButton(
            tooltip: '取消整理',
            onPressed: () => setBulk(false),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Text(
              '已选 ' + selected.length.toString() + ' 个',
              overflow: TextOverflow.ellipsis,
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              final rooms = visible;
              if (rooms.length == selected.length) {
                selected.clear();
              } else {
                selected.addAll(rooms.map((e) => e.id));
              }
            }),
            child: Text(selected.length == visible.length ? '清空选择' : '全选当前'),
          ),
        ],
      );
    final sources = widget.rooms.map((e) => e.platform).toSet().toList();
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final cap = (c.maxWidth / 103).floor();
              final first = <String?>[null, ...sources];
              final shown = first.take(cap.clamp(1, first.length)).toList();
              if (!shown.contains(site)) shown[shown.length - 1] = site;
              return Row(
                children: [
                  for (final src in shown)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: ChoiceChip(
                          label: Text(
                            src ?? '全部平台',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          selected: src == site,
                          showCheckmark: false,
                          onSelected: (_) =>
                              change(platform: src, filter: true),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        PopupMenuButton<int>(
          tooltip: '选择关注平台',
          icon: const Icon(Icons.expand_more),
          onSelected: (i) =>
              change(filter: true, platform: i < 0 ? null : sources[i]),
          itemBuilder: (_) => [
            const PopupMenuItem(value: -1, child: Text('全部平台')),
            for (int i = 0; i < sources.length; i++)
              PopupMenuItem(value: i, child: Text(sources[i])),
          ],
        ),
        IconButton(
          tooltip: '刷新',
          onPressed: widget.onRefresh,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: '排序',
          onPressed: () => setState(() => reverse = !reverse),
          icon: Icon(reverse ? Icons.vertical_align_top : Icons.sort),
        ),
        IconButton(
          tooltip: '整理',
          onPressed: visible.isEmpty ? null : () => setBulk(true),
          icon: const Icon(Icons.checklist),
        ),
      ],
    );
  }

  Widget bottom() {
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          children: [
            TextButton(
              onPressed: () => setBulk(false),
              child: const Text('取消'),
            ),
            OutlinedButton(
              onPressed: selected.isEmpty ? null : () => applyTags(true),
              child: const Text('移除标签'),
            ),
            FilledButton(
              onPressed: selected.isEmpty ? null : () => applyTags(false),
              child: const Text('添加标签'),
            ),
          ],
        ),
      ),
    );
  }

  Widget stateNotice(
    String title,
    String body,
    String button,
    VoidCallback action,
    IconData icon,
  ) {
    return LayoutBuilder(
      builder: (context, c) {
        final mark = CircleAvatar(radius: 25, child: Icon(icon));
        final words = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              body,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
        final key = FilledButton.tonal(onPressed: action, child: Text(button));
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: c.maxWidth > 480 && c.maxHeight < 350
                  ? Row(
                      children: [
                        mark,
                        const SizedBox(width: 16),
                        Expanded(child: words),
                        const SizedBox(width: 16),
                        key,
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        mark,
                        const SizedBox(height: 12),
                        words,
                        const SizedBox(height: 15),
                        key,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget content() {
    final waiting = widget.phase == FollowPhase.loading;
    if (widget.phase == FollowPhase.error)
      return stateNotice(
        '关注列表加载失败',
        '请检查网络连接后再试。',
        '重新加载',
        widget.onRefresh,
        Icons.wifi_off,
      );
    if (!waiting && widget.rooms.isEmpty)
      return stateNotice(
        '还没有关注的主播',
        '找到喜欢的主播后，点关注就能在这里看到。',
        '搜索主播',
        widget.onSearch,
        Icons.favorite_outline,
      );
    final rooms = visible;
    if (!waiting && rooms.isEmpty) {
      final hasOffline = filtered.any((r) => r.lane == FollowLane.offline);
      return stateNotice(
        '当前筛选下暂无房间',
        hasOffline ? '关注的主播还没有开播。' : '换个平台或刷新看看。',
        hasOffline
            ? '查看未开播'
            : site != null
            ? '显示全部平台'
            : '刷新',
        hasOffline
            ? () => change(to: FollowLane.offline)
            : site != null
            ? () => change(filter: true)
            : widget.onRefresh,
        Icons.favorite_outline,
      );
    }
    return LayoutBuilder(
      builder: (context, c) {
        final full = MediaQuery.sizeOf(context).width;
        final gap = full >= 900 ? 12.0 : 8.0;
        final target = full >= 1200
            ? 200
            : full >= 600
            ? 180
            : 160;
        final columns = ((c.maxWidth - gap) / (target + gap)).floor().clamp(
          c.maxWidth >= 300 ? 2 : 1,
          7,
        );
        final scaler = MediaQuery.textScalerOf(context);
        final show = widget.showElapsed && lane == FollowLane.live;
        final contentHeight =
            22 +
            scaler.scale(14) * 1.45 +
            scaler.scale(12) * 1.5 +
            (show ? scaler.scale(12) * 1.5 + 3 : 0);
        final width = (c.maxWidth - (columns + 1) * gap) / columns;
        return GridView.builder(
          key: const ValueKey('following-grid'),
          controller: scroll,
          padding: EdgeInsets.all(gap),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: width * 9 / 16 + contentHeight,
          ),
          itemCount: waiting ? columns * 3 : rooms.length,
          itemBuilder: (context, i) {
            if (waiting) return const _RoomSkeleton();
            final room = rooms[i];
            return FollowRoomCard(
              key: ValueKey(room.id),
              room: room,
              bulk: bulk,
              selected: selected.contains(room.id),
              showElapsed: show,
              scrollHost: widget.scrollHost,
              onTap: () => tap(room),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = widget.phase == FollowPhase.ready && widget.rooms.isNotEmpty;
    return PopScope<Object?>(
      canPop: !bulk,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && bulk && !saving) setBulk(false);
      },
      child: AbsorbPointer(
        absorbing: saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header(),
            if (ready) filters(),
            if (widget.dockedPlayer != null) widget.dockedPlayer!,
            Expanded(child: content()),
            if (bulk && ready) bottom(),
          ],
        ),
      ),
    );
  }
}
