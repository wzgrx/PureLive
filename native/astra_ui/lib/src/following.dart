import 'words.dart';
import 'package:material_ui/material_ui.dart';
import 'activity.dart';
import 'package:flutter/services.dart';
import 'home.dart' show AstraHomeHeader, AstraFocusScale;
part 'room_card.dart';
part 'room_paging.dart';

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
    this.visibleCover,
    this.visibleAvatar,
    this.avatar,
    this.audience,
    this.elapsed,
    this.startedAt,
  });

  /// Canonical identifier including the platform prefix.
  final String id, title, host, platform;
  final FollowLane lane;
  final ImageProvider? cover, avatar;
  final Widget? visibleCover,visibleAvatar;
  final String? audience;
  final Duration? elapsed;
  final DateTime? startedAt;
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
    this.onOpenFrom,
    required this.onRefresh,
    required this.onTags,
    this.onBulkChanged,
    this.onUnfollow,
    this.tools,
    this.onSort,
    this.orderName,
    this.pageChanged,
    this.pageSize=0,
    this.onSize,
    this.sizeOptions=const [],
    this.jump=true,
    this.group='',
    this.groupKeys,
    this.exitFilter,
    this.targetWidth,
    this.style=const AstraCardStyle(),
    this.cardOptions,
    this.siteBadge,
    this.pickSite,
    this.hideEmpty=false,
    this.onMenu,
    this.onRoomMenu,
    this.dockedPlayer,
    this.onGoLeft,
    this.phase = FollowPhase.ready,
    this.showElapsed = false,
    this.scrollHost = false,
    this.horizontal,
    this.vertical,
    this.initialSelection = const {},
    this.initialLane = FollowLane.live,
  });
  final Widget? dockedPlayer;
  final VoidCallback? onGoLeft;
  final List<FollowRoom> rooms;
  final VoidCallback onSearch, onRefresh;
  final VoidCallback? onMenu;
  final ValueChanged<FollowRoom>? onRoomMenu;
  final ValueChanged<FollowRoom> onOpen;
  final void Function(FollowRoom current,Iterable<String> visible)? onOpenFrom;
  final UpdateRoomTags onTags;
  final void Function(Set<String> page,Set<String> current)? tools;
  final void Function(Set<String> visible)? onSort;
  final String? orderName;
  final void Function(Set<String> page,bool category)? pageChanged;
  /// Zero shows all follows. A negative value follows the viewport.
  final int pageSize;
  final ValueChanged<int>? onSize;
  final List<int> sizeOptions;
  final bool jump;
  final String group;
  final Set<String>? groupKeys;
  final VoidCallback? exitFilter,cardOptions;
  final double? targetWidth;
  final AstraCardStyle style;
  final bool hideEmpty;
  final Widget? Function(String platform)? siteBadge;
  final Future<String?> Function(String? current,Map<String,int> counts)? pickSite;
  final Future<bool> Function(Set<String>)? onUnfollow;
  final ValueChanged<bool>? onBulkChanged;
  final FollowPhase phase;
  final bool showElapsed, scrollHost;
  final double? horizontal,vertical;
  final FollowLane initialLane;
  final Set<String> initialSelection;
  @override
  State<FollowingView> createState() => FollowingViewState();
}

class FollowingViewState extends State<FollowingView> {
  late FollowLane lane = widget.initialLane;
  String? site;
  bool reverse = false, saving = false;
  int page=0;
  int _measured=0, _pageAnchor=0;
  int get _perPage=>widget.pageSize<0?_measured:widget.pageSize;
  late final selected = {...widget.initialSelection};
  late bool bulk = selected.isNotEmpty;
  final scroll = ScrollController();
  final _lanes = {for (final tab in FollowLane.values) tab:FocusNode(debugLabel:tab.title)};
  final _filters = <String?,FocusNode>{};
  final _grid = FocusNode(debugLabel:'关注内容');
  final _empty = FocusNode(debugLabel:'空列表操作');
  FocusNode? _last;
  bool get _remote => widget.onGoLeft != null;

  void focusFilters() {
    final target = _last;
    final node = target != null && target.context != null && target.canRequestFocus
        ? target : _lanes[lane]!;
    node.requestFocus();
    final c = node.context;
    if (c != null) Scrollable.ensureVisible(c,alignment:.5);
  }

  bool stepBack() {
    if (bulk) {
      if (!saving) setBulk(false);
      return true;
    }
    if (!_grid.hasFocus) return false;
    focusFilters();
    return true;
  }

  void _enter() {
    if (_empty.context != null) {
      _empty.requestFocus();
      return;
    }
    final first = _grid.traversalDescendants.where((n) => n.canRequestFocus).firstOrNull;
    first?.requestFocus();
  }
  KeyEventResult _topKey(FocusNode _,KeyEvent e) {
    if (!_remote || e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowDown && !bulk &&
        (_empty.context != null || _filters.values.any((node) => node.hasFocus))) {
      _enter();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft &&
        (_lanes[FollowLane.live]!.hasFocus || _filters[null]?.hasFocus == true)) {
      widget.onGoLeft?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
  Widget _remoteCard(int index,int columns,Widget card) {
    if (!_remote) return card;
    return Focus(canRequestFocus:false,skipTraversal:true,
      onKeyEvent:(_,e) {
        if (e is KeyUpEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.arrowUp && index < columns) {
          focusFilters();
          return KeyEventResult.handled;
        }
        if (e.logicalKey == LogicalKeyboardKey.arrowLeft && index % columns == 0) {
          widget.onGoLeft?.call();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child:Builder(builder:(ctx) {
        final active = Focus.of(ctx).hasFocus;
        return AstraFocusScale(active,child:DecoratedBox(position:DecorationPosition.foreground,
          decoration:BoxDecoration(borderRadius:BorderRadius.circular(13),
            border:Border.all(width:3,color:active ?
              (Theme.of(ctx).brightness == Brightness.dark ? Colors.white : const Color(0xff1b55ba)) : Colors.transparent)),
          child:card));
      }));
  }
  Iterable<FollowRoom> get filtered =>
      widget.rooms.where((r) => (site == null || site == r.platform) &&
          (widget.groupKeys==null || widget.groupKeys!.contains(r.id)));
  List<FollowRoom> get visible {
    final rooms = filtered.where((r) => r.lane == lane);
    return reverse ? rooms.toList().reversed.toList() : rooms.toList();
  }

  List<FollowRoom> get current {
    final all=visible;
    if (_perPage<1) return all;
    return all.skip(page*_perPage).take(_perPage).toList();
  }
  int get pages=>_perPage<1?1:((visible.length+_perPage-1)~/_perPage).clamp(1,1000000);
  void _notifyPage(bool category) {
    final keys=current.map((r)=>r.id).toSet();
    if (keys.isNotEmpty) widget.pageChanged?.call(keys,category);
  }
  void _go(int n) {
    if (n<0 || n>=pages) return;
    setState((){page=n;_pageAnchor=n*_perPage;selected.clear();});
    if (scroll.hasClients) scroll.jumpTo(0);
    _notifyPage(false);
  }
  void _tools() {
    widget.tools?.call(current.map((r)=>r.id).toSet(),visible.map((r)=>r.id).toSet());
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
      page=0;
      _pageAnchor=0;
      if (to != null) lane = to;
      if (filter) site = platform;
      selected.clear();
    });
    if (scroll.hasClients) scroll.jumpTo(0);
    _notifyPage(true);
  }

  @override
  void initState() {
    super.initState();
    selected.retainAll(current.map((e) => e.id));
    bulk = selected.isNotEmpty && widget.phase == FollowPhase.ready;
  }

  @override
  void didUpdateWidget(FollowingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.rooms.any((e) => e.platform == site)) site = null;
    if (oldWidget.group!=widget.group || oldWidget.pageSize!=widget.pageSize ||
        oldWidget.orderName!=widget.orderName) {
      page=0;
      _pageAnchor=0;
    }
    if (page>=pages) {
      page=pages-1;
      _pageAnchor=page*_perPage;
    }
    selected.retainAll(current.map((e) => e.id));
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
    _grid.dispose();
    _empty.dispose();
    for (final node in [..._lanes.values,..._filters.values]) { node.dispose(); }
    scroll.dispose();
    super.dispose();
  }

  void tap(FollowRoom r) {
    if (!bulk) {
      final withSource=widget.onOpenFrom;
      if(withSource==null) {
        widget.onOpen(r);
      } else {
        withSource(r,visible.map((item)=>item.id));
      }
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

  Map<String,int> get counts {
    final result=<String,int>{};
    for (final item in widget.rooms) {
      result.putIfAbsent(item.platform,()=>0);
      if (item.lane==lane && (widget.groupKeys==null || widget.groupKeys!.contains(item.id))) {
        result[item.platform]=result[item.platform]!+1;
      }
    }
    return result;
  }

  Future<void> _selectSite() async {
    final selection=await widget.pickSite?.call(site,counts);
    if (mounted && selection!=null) change(filter:true,platform:selection.isEmpty?null:selection);
  }

  Widget header() {
    return Row(
      children: [
        if (widget.onMenu != null)
          IconButton(
            onPressed: widget.onMenu,
            tooltip: ClientWords.of(context,'菜单'),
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
                        focusNode:_lanes[item],
                        onFocusChange:(active) { if (active) _last=_lanes[item]; },
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(48, 44),
                          foregroundColor: item == lane
                              ? null
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        onPressed: () => change(to: item),
                        child: Text(
                          ClientWords.of(context,item.title,role:'lane') +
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
        if (widget.pickSite!=null && widget.rooms.isNotEmpty)
          IconButton(tooltip:'快捷筛选平台',icon:const Icon(Icons.filter_alt_outlined),onPressed:_selectSite),
        if (widget.cardOptions!=null)
          IconButton(tooltip:'房间卡片',icon:const Icon(Icons.grid_view),onPressed:widget.cardOptions),
        IconButton(
          onPressed: widget.onSearch,
          tooltip: ClientWords.of(context,'搜索'),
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
              final rooms = current;
              if (rooms.length == selected.length) {
                selected.clear();
              } else {
                selected.addAll(rooms.map((e) => e.id));
              }
            }),
            child: Text(selected.length == current.length ? '清空选择' : '全选当前'),
          ),
        ],
      );
    final amounts=counts;
    final sources=[for (final pair in amounts.entries)
      if(!widget.hideEmpty || pair.value>0 || pair.key==site) pair.key];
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
                          focusNode:_filters.putIfAbsent(src,() => FocusNode(debugLabel:src ?? '全部平台')..addListener(() {
                            if (_filters[src]?.hasPrimaryFocus == true) _last=_filters[src];
                          })),
                          avatar:src==null?null:widget.siteBadge?.call(src),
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
        if(widget.pickSite==null) PopupMenuButton<int>(
          tooltip: '选择关注平台',
          icon: const Icon(Icons.expand_more),
          onSelected: (i) =>
              change(filter: true, platform: i < 0 ? null : sources[i]),
          itemBuilder: (_) => [
            const PopupMenuItem(value: -1, child: AstraText('全部平台')),
            for (int i = 0; i < sources.length; i++)
              PopupMenuItem(value: i, child: Text(sources[i])),
          ],
        ),
        IconButton(
          tooltip: widget.tools==null?'刷新':'分类与刷新',
          onPressed: widget.tools==null?widget.onRefresh:_tools,
          icon: const Icon(Icons.refresh),
        ),
        IconButton(
          tooltip: widget.orderName==null?'排序':'排序 · '+widget.orderName!,
          onPressed: () {
            if(widget.onSort!=null) {
              widget.onSort!(visible.map((r)=>r.id).toSet());
            } else {
              setState(() => reverse = !reverse);
            }
          },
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
              child: const AstraText('取消'),
            ),
            if (widget.onUnfollow!=null)
              TextButton(onPressed:selected.isEmpty || saving?null:() async {
                final accepted=await widget.onUnfollow!(Set.unmodifiable(selected));
                if (mounted && accepted && bulk) setBulk(false);
              },child:const AstraText('取消关注')),
            OutlinedButton(
              onPressed: selected.isEmpty ? null : () => applyTags(true),
              child: const AstraText('移除标签'),
            ),
            FilledButton(
              onPressed: selected.isEmpty ? null : () => applyTags(false),
              child: const AstraText('添加标签'),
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
        final key = FilledButton.tonal(focusNode:_empty,onPressed: action, child: Text(button));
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

  RoomGridSpec _gridSpec(BuildContext ctx,double width) {
    final full=MediaQuery.sizeOf(ctx).width;
    final gap=(widget.horizontal??(full>=900?12.0:8.0)).clamp(0.0,width*.12).toDouble();
    final scale=MediaQuery.textScalerOf(ctx);
    final show=(widget.showElapsed || widget.style.duration) && lane==FollowLane.live;
    final caption=widget.style.caption(scale,showTime:show);
    return RoomGridSpec(available:width,tileTarget:widget.targetWidth??
        (full>=1200?200.0:full>=600?180.0:160.0),captionHeight:caption,compact:widget.style.compact,
        gap:gap,vertical:widget.vertical??gap,padding:EdgeInsets.all(gap),
        readability:(scale.scale(14)/16).clamp(1.0,2.0).toDouble(),
        maxColumns:widget.targetWidth!=null?14:7);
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
        _remote ? '搜索直播' : '搜索主播',
        widget.onSearch,
        Icons.favorite_outline,
      );
    final rooms = current;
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
        final spec = _gridSpec(context,c.maxWidth);
        final columns=spec.columns;
        final show=(widget.showElapsed || widget.style.duration) && lane==FollowLane.live;
        return GridView.builder(
          key: const ValueKey('following-grid'),
          controller: scroll,
          padding:spec.padding,
          gridDelegate:spec.layout,
          itemCount: waiting ? columns * 3 : rooms.length,
          itemBuilder: (context, i) {
            if (waiting) return _RoomSkeleton(compact:widget.style.compact);
            final room = rooms[i];
            final menu = widget.onRoomMenu;
            return KeyedSubtree(key:ValueKey(room.id),child:_remoteCard(i,columns,GestureDetector(
              onLongPress: bulk || menu == null ? null : () => menu(room),
              onSecondaryTap: bulk || menu == null ? null : () => menu(room),
              child: FollowRoomCard(
                room: room,
                bulk: bulk,
                selected: selected.contains(room.id),
                showElapsed: show,
                scrollHost: widget.scrollHost,
                style:widget.style,
                onTap: () => tap(room),
              ),
            )));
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
        if (!popped && bulk && !saving && !_remote) setBulk(false);
      },
      child: AbsorbPointer(
        absorbing: saving,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AstraHomeHeader(child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:_topKey,child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,
              children:[header(),if (ready) filters()]))),
            if (widget.dockedPlayer != null) widget.dockedPlayer!,
            Expanded(child:LayoutBuilder(builder:(context,box) {
              if(widget.pageSize<0 && !bulk) {
                final spec=_gridSpec(context,box.maxWidth);
                final needsBar=widget.group.isNotEmpty || visible.length>spec.capacity(box.maxHeight);
                final next=spec.capacity(box.maxHeight-(needsBar?48:0));
                if(_measured!=next) {
                  _measured=next;
                  page=(_pageAnchor~/next).clamp(0,pages-1);
                }
              }
              return Column(children:[
                if(!bulk && (widget.group.isNotEmpty || pages>1))
                  RoomPager(page:page,pages:pages,onMove:_go,jump:widget.jump,
                    size:widget.pageSize<0?0:widget.pageSize,choices:widget.sizeOptions,onSize:widget.onSize,
                    label:widget.group,clear:widget.group.isNotEmpty?widget.exitFilter:null),
                Expanded(child:Focus(focusNode:_grid,canRequestFocus:false,skipTraversal:true,
              onKeyEvent:(_,e) {
                if (!_remote || e is KeyUpEvent || !_empty.hasFocus) return KeyEventResult.ignored;
                if (e.logicalKey == LogicalKeyboardKey.arrowUp) { focusFilters(); return KeyEventResult.handled; }
                if (e.logicalKey == LogicalKeyboardKey.arrowLeft) { widget.onGoLeft?.call(); return KeyEventResult.handled; }
                return KeyEventResult.ignored;
              },child:content())),
              ]);
            })),
            if (bulk && ready) bottom(),
          ],
        ),
      ),
    );
  }
}
