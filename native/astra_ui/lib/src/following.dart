import 'dart:async' show Timer;
import 'dart:ui' show DisplayFeatureType;
import 'package:flutter/rendering.dart' show SliverConstraints, SliverGridRegularTileLayout,
    SliverGridGeometry, SliverGridLayout, axisDirectionIsReversed;
import 'visual_elements.dart';
import 'collection_stats.dart';
import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';
import 'activity.dart';
import 'package:flutter/services.dart';
import 'package:purelive_astra_ui/feed_cover_64.dart';
import 'package:purelive_astra_ui/layout_host_64.dart';
import 'design64/single_cursor_bar_64.dart';
import 'design64/tokens_64.dart';
import 'tokens/surface_scale.dart';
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
    this.siteMark,
    this.avatar,
    this.audience,
    this.elapsed,
    this.startedAt,
    this.statusKnown=true,
    this.statusLabel,
    this.channelRerun=false,
    this.liveAlert=false,
  });

  /// Canonical identifier including the platform prefix.
  final String id, title, host, platform;
  final bool channelRerun;
  final FollowLane lane;
  /// A directory may provide only an anchor identity, without live status.
  /// This is a display property, independent of the three follow tabs.
  final bool statusKnown,liveAlert;
  /// Optional localized status key. It does not change the follow tab.
  final String? statusLabel;
  final ImageProvider? cover, avatar;
  final Widget? visibleCover,visibleAvatar;
  final ImageProvider? siteMark;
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
    this.resolveCard,
    required this.onSearch,
    this.onMigrate,
    required this.onOpen,
    this.onOpenFrom,
    required this.onRefresh,
    required this.onTags,
    this.onBulkChanged,
    this.backFromHost=false,
    this.onUnfollow,
    this.tools,
    this.onSort,
    this.pagePlayback,
    this.orderName,
    this.pageChanged,
    this.pageSize=0,
    this.pageCount=0,
    this.pickPage,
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
    this.captureMenuRelease,
    this.dockedPlayer,this.refreshStatus,
    this.onGoLeft,
    this.phase = FollowPhase.ready,
    this.showElapsed = false,
    this.scrollHost = false,
    this.horizontal,
    this.vertical,
    this.initialSelection = const {},
    this.initialLane = FollowLane.live,
  });
  final Widget? dockedPlayer,refreshStatus;
  final VoidCallback? onGoLeft;
  // Hosts that also own a landing tab must consume one Back event in
  // one place. The surface still vetoes popping while it is editing.
  final bool backFromHost;
  final List<FollowRoom> rooms;
  /// Filters and remote navigation use the full ordered rows. Only visible
  /// grid children need media widgets and formatted annotations.
  final FollowRoom Function(FollowRoom row)? resolveCard;
  final VoidCallback onSearch, onRefresh;
  final VoidCallback? onMigrate;
  final VoidCallback? onMenu;
  final ValueChanged<FollowRoom>? onRoomMenu;
  final ValueChanged<PhysicalKeyboardKey>? captureMenuRelease;
  final ValueChanged<FollowRoom> onOpen;
  final void Function(FollowRoom current,Iterable<String> visible)? onOpenFrom;
  final UpdateRoomTags onTags;
  final void Function(Set<String> page,Set<String> current)? tools;
  final void Function(Set<String> visible)? onSort;
  final Widget Function(Iterable<String> Function() ids)? pagePlayback;
  final String? orderName;
  final void Function(Set<String> page,bool category)? pageChanged;
  /// Zero shows all follows. A negative value follows the viewport.
  final int pageSize, pageCount;
  final PageNumberPicker? pickPage;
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

/// One projection per list update, filter and order. Page navigation reuses
/// the same ordered rows. Platform counts intentionally ignore the platform
/// filter while the three lane counts respect it.
final class _FollowProjection {
  _FollowProjection(FollowingView source,this.lane,this.site,this.reverse) {
    final keys=source.groupKeys;
    for (final room in source.rooms) {
      platforms.putIfAbsent(room.platform,()=>0);
      if (keys!=null && !keys.contains(room.id)) continue;
      if (room.lane==lane) platforms[room.platform]=platforms[room.platform]!+1;
      if (site!=null && site!=room.platform) continue;
      filtered.add(room);
      totals[room.lane]=(totals[room.lane]??0)+1;
      if (room.lane==lane) _view.add(room);
    }
    if (reverse) _view=_view.reversed.toList(growable:false);
  }
  final FollowLane lane;
  final String? site;
  final bool reverse;
  final platforms=<String,int>{};
  final totals=<FollowLane,int>{};
  final filtered=<FollowRoom>[];
  List<FollowRoom> _view=[];
  (int,int,int)? _last;
  List<FollowRoom> _page=const [];
  Map<String,int>? _positions;
  // The grid asks only when existing keyed children must be reconciled.
  // Resolve positions once per page instead of scanning all follows for
  // every focused or visible card on each refresh.
  int? position(String id) {
    final map=_positions??={for (var i=0;i<_page.length;i++) _page[i].id:i};
    return map[id];
  }

  List<FollowRoom> slice(RoomDivision division,int page) {
    final next=(division.size,division.count,page);
    if (_last!=next) {
      _page=division.pages(_view.length)==1?_view:division.slice(_view,page);
      _positions=null;
      _last=next;
    }
    return _page;
  }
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
  final _pager = FocusNode(debugLabel:'关注分页');
  final _grid = FocusNode(debugLabel:'关注内容');
  final _empty = FocusNode(debugLabel:'空列表操作');
  FocusNode? _last;
  bool get _remote => widget.onGoLeft != null;

  bool get _remoteEmpty=>_remote && widget.rooms.isEmpty && widget.phase==FollowPhase.ready;

  void focusFilters() {
    // When entering from the rail the search action is immediately
    // useful. Up from it returns to the originating lane, even if its
    // focus changed without committing a selection.
    if (_remoteEmpty && _empty.context!=null && _empty.canRequestFocus) {
      _empty.requestFocus();
      return;
    }
    _returnToHeader();
  }

  void _returnToHeader() {
    final target = _last;
    final node = target != null && target.context != null && target.canRequestFocus
        ? target : _lanes[lane]!;
    node.requestFocus();
    final c = node.context;
    if (c != null) Scrollable.ensureVisible(c,alignment:.5);
  }

  bool get editingSelection=>bulk;

  bool stepBack() {
    if (bulk) {
      if (!saving) setBulk(false);
      return true;
    }
    if (!_remote || _remoteEmpty || !_grid.hasFocus && !_pager.hasFocus) return false;
    focusFilters();
    return true;
  }

  bool _focusPager() {
    if (_pager.context == null) return false;
    final node = _pager.traversalDescendants.where((n) => n.canRequestFocus).firstOrNull;
    if (node == null) return false;
    node.requestFocus();
    return true;
  }

  KeyEventResult _pageKey(FocusNode _, KeyEvent e) {
    if (!_remote || e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
      focusFilters();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown) {
      _enter();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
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
    if (_remoteEmpty && e.logicalKey==LogicalKeyboardKey.arrowUp) {
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowDown && !bulk &&
        (_empty.context != null || _filters.values.any((node) => node.hasFocus))) {
      if (!_focusPager()) _enter();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.arrowLeft &&
        (_lanes[FollowLane.live]!.hasFocus || _filters[null]?.hasFocus == true)) {
      widget.onGoLeft?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }
  Timer? _cardHold;
  PhysicalKeyboardKey? _cardButton;
  String? _pressedCard;

  void _cancelCardPress() {
    _cardHold?.cancel();
    _cardHold=null;
    _cardButton=null;
    _pressedCard=null;
  }

  // A directory refresh can reorder a card while OK is down. Resolve the
  // current row by identity, never by the previous grid offset.
  FollowRoom? _activeCard(FocusNode owner,String id) {
    if (!mounted || !_remote || saving || bulk || !owner.hasFocus ||
        widget.phase!=FollowPhase.ready || ModalRoute.isCurrentOf(context)!=true ||
        WidgetsBinding.instance.lifecycleState!=null &&
            WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return null;
    final list=current;
    final index=_rows.position(id);
    return index==null?null:list[index];
  }

  Widget _remoteCard(FollowRoom room,int index,int columns,Widget card) {
    if (!_remote) return card;
    return Focus(canRequestFocus:false,skipTraversal:true,
      onFocusChange:(active) {
        if (!active && _pressedCard==room.id) _cancelCardPress();
      },
      onKeyEvent:(owner,e) {
        final key=e.logicalKey;
        final menuKey=key==LogicalKeyboardKey.contextMenu || key==LogicalKeyboardKey.keyM;
        final confirm=key==LogicalKeyboardKey.select || key==LogicalKeyboardKey.enter ||
            key==LogicalKeyboardKey.numpadEnter || key==LogicalKeyboardKey.gameButtonA;
        if (e is KeyDownEvent) _cancelCardPress();
        if (menuKey && widget.onRoomMenu!=null && !bulk) {
          if (e is KeyDownEvent && !e.synthesized) {
            final item=_activeCard(owner,room.id);
            if (item!=null) widget.onRoomMenu?.call(item);
          }
          return KeyEventResult.handled;
        }
        if (confirm && !bulk && widget.captureMenuRelease!=null && widget.onRoomMenu!=null) {
          final button=e.physicalKey;
          if (e is KeyDownEvent && !e.synthesized) {
            _cardButton=button;
            _pressedCard=room.id;
            _cardHold=Timer(const Duration(milliseconds:550),() {
              final item=_activeCard(owner,room.id);
              _cancelCardPress();
              if (item==null || widget.onRoomMenu==null) return;
              widget.captureMenuRelease?.call(button);
              widget.onRoomMenu?.call(item);
            });
          } else if (e is KeyUpEvent && _cardButton==button) {
            final item=_pressedCard==room.id && !e.synthesized?_activeCard(owner,room.id):null;
            _cancelCardPress();
            if (item!=null) tap(item);
          }
          return KeyEventResult.handled;
        }
        if (e is KeyUpEvent) return KeyEventResult.ignored;
        if (e.logicalKey == LogicalKeyboardKey.arrowUp && index < columns) {
          if (!_focusPager()) focusFilters();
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
          child:AstraRoomFocus(active,child:card)));
      }));
  }
  _FollowProjection? _projection;
  _FollowProjection get _rows {
    final last=_projection;
    if (last!=null && last.lane==lane && last.site==site && last.reverse==reverse) return last;
    return _projection=_FollowProjection(widget,lane,site,reverse);
  }
  Iterable<FollowRoom> get filtered=>_rows.filtered;
  List<FollowRoom> get visible=>_rows._view;
  RoomDivision get _division=>RoomDivision(size:_perPage,count:widget.pageCount);
  List<FollowRoom> get current=>_rows.slice(_division,page);
  int get pages=>_division.pages(visible.length);
  Timer? _pageTimer;

  void _notifyPage(bool category) {
    _pageTimer?.cancel();
    if (widget.pageChanged==null || widget.phase!=FollowPhase.ready || bulk) return;
    // Remote repeats and rapid page changes should not enqueue every
    // intermediate page. Explicit refresh remains immediate.
    _pageTimer=Timer(const Duration(milliseconds:240),() {
      if (!mounted || bulk || widget.phase!=FollowPhase.ready ||
          !TickerMode.valuesOf(context).enabled || ModalRoute.of(context)?.isCurrent==false ||
          WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return;
      final keys=current.map((r)=>r.id).toSet();
      if (keys.isNotEmpty) widget.pageChanged?.call(keys,category);
    });
  }
  void _go(int n) {
    if (n<0 || n>=pages || n==page) return;
    setState((){page=n;_pageAnchor=_division.start(visible.length,n);selected.clear();});
    if (scroll.hasClients) scroll.jumpTo(0);
    _notifyPage(false);
  }
  void _tools() {
    _pageTimer?.cancel();
    widget.tools?.call(current.map((r)=>r.id).toSet(),visible.map((r)=>r.id).toSet());
  }

  void setBulk(bool v) {
    _pageTimer?.cancel();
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
    if(selected.isNotEmpty) selected.retainAll(current.map((e) => e.id));
    bulk = selected.isNotEmpty && widget.phase == FollowPhase.ready;
  }

  @override
  void didUpdateWidget(FollowingView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed=!identical(widget.rooms,oldWidget.rooms) ||
        !identical(widget.groupKeys,oldWidget.groupKeys);
    if (changed) _projection=null;
    final wasEmpty=oldWidget.onGoLeft!=null && oldWidget.rooms.isEmpty && oldWidget.phase==FollowPhase.ready;
    if (_remote && wasEmpty!=_remoteEmpty) {
      final inside=_grid.hasFocus || _pager.hasFocus || _lanes.values.any((n)=>n.hasFocus) ||
          _filters.values.any((n)=>n.hasFocus);
      _last=null;
      if (inside) WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent==true) focusFilters();
      });
    }
    if (changed && site!=null && !widget.rooms.any((e)=>e.platform==site)) site=null;
    if (oldWidget.group!=widget.group || oldWidget.orderName!=widget.orderName) {
      _pageTimer?.cancel();
      page=0;
      _pageAnchor=0;
    } else if (oldWidget.pageSize!=widget.pageSize || oldWidget.pageCount!=widget.pageCount) {
      _pageTimer?.cancel();
      final previous=RoomDivision(size:oldWidget.pageSize<0?_measured:oldWidget.pageSize,
          count:oldWidget.pageCount);
      final lead=previous.start(visible.length,page);
      _pageAnchor=widget.pageSize==0 && widget.pageCount==0?0:lead;
      if (widget.pageSize<0 && !bulk) _measured=0;
      page=_division.pageOf(visible.length,_pageAnchor);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted && scroll.hasClients && !bulk) scroll.jumpTo(0);
      });
    }
    if (page>=pages) {
      page=pages-1;
      _pageAnchor=_division.start(visible.length,page);
    }
    if(selected.isNotEmpty) selected.retainAll(current.map((e) => e.id));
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
    _cancelCardPress();
    _pageTimer?.cancel();
    _pager.dispose();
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
            ?.showSnackBar(const SnackBar(content: AstraText('标签保存失败，请重试')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Map<String,int> get counts=>_rows.platforms;

  Future<void> _selectSite() async {
    final selection=await widget.pickSite?.call(site,counts);
    if (mounted && selection!=null) change(filter:true,platform:selection.isEmpty?null:selection);
  }

  bool get _ready => widget.phase == FollowPhase.ready && widget.rooms.isNotEmpty;
  bool get _docked => !_remote && _ready && !bulk;

  static final _headerIconStyle = IconButton.styleFrom(
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 44),
    fixedSize: const Size(44, 44),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );

  static final _toolIconStyle = IconButton.styleFrom(
    padding: const EdgeInsets.all(5),
    minimumSize: const Size(32, 34),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    visualDensity: VisualDensity.compact,
  );

  Widget header() {
    final trailing = <Widget>[
      if (!_docked && widget.pickSite != null && widget.rooms.isNotEmpty)
        IconButton(
          style: _headerIconStyle,
          iconSize: 21,
          tooltip: ClientWords.of(context, '快捷筛选平台'),
          icon: const Icon(Icons.filter_alt_outlined),
          onPressed: _selectSite,
        ),
      if (!_docked && widget.cardOptions != null)
        IconButton(
          style: _headerIconStyle,
          iconSize: 21,
          tooltip: ClientWords.of(context, '房间卡片'),
          icon: const Icon(AstraIcons.area),
          onPressed: widget.cardOptions,
        ),
      IconButton(
        style: _headerIconStyle,
        iconSize: 21,
        onPressed: widget.onSearch,
        tooltip: ClientWords.of(context, '搜索'),
        icon: const Icon(AstraIcons.search),
      ),
    ];
    final leadingCount = widget.onMenu != null ? 1 : 0;
    final trailingCount = trailing.length;
    final items = [
      for (final item in FollowLane.values)
        CursorTabItem64(
          id: item.name,
          key: ValueKey('lane-${item.name}'),
          label:
              '${ClientWords.of(context, item.title, role: 'lane')} ${widget.phase == FollowPhase.ready ? (_rows.totals[item] ?? 0) : '—'}',
          focusNode: _lanes[item],
          onFocusChange: (active) {
            if (active) _last = _lanes[item];
          },
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final compactTabs = width < 360 || textScale > 1.25;
        final tabBar = SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SingleCursorTabBar64(
            items: items,
            selectedIndex: FollowLane.values.indexOf(lane),
            onSelect: (i) => change(to: FollowLane.values[i]),
            compact: compactTabs,
            showCount: false,
            centerItems: true,
            height: 42,
          ),
        );

        // Symmetric safe-viewport centering (Blueprint A04 / ZONES.md):
        // Unequal left/right tool widths must never push the centered status
        // track off the viewport horizontal centerline when space permits.
        final maxSide = (leadingCount > trailingCount
                ? leadingCount
                : trailingCount) *
            44.0;
        final symmetricFits = width - maxSide * 2 >= (compactTabs ? 176.0 : 210.0);

        if (symmetricFits) {
          return SizedBox(
            height: 46,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (widget.onMenu != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: IconButton(
                      style: _headerIconStyle,
                      iconSize: 21,
                      onPressed: widget.onMenu,
                      tooltip: ClientWords.of(context, '菜单'),
                      icon: const Icon(Icons.menu),
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: maxSide),
                  child: Center(child: tabBar),
                ),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Row(mainAxisSize: MainAxisSize.min, children: trailing),
                ),
              ],
            ),
          );
        }

        return Row(
          children: [
            if (widget.onMenu != null)
              IconButton(
                style: _headerIconStyle,
                iconSize: 21,
                onPressed: widget.onMenu,
                tooltip: ClientWords.of(context, '菜单'),
                icon: const Icon(Icons.menu),
              ),
            Expanded(child: Center(child: tabBar)),
            ...trailing,
          ],
        );
      },
    );
  }

  void _statistics() {
    final all=widget.rooms;
    final selected=visible;
    AstraCountScope section(String title,Iterable<FollowRoom> rooms,{String hint=''})=>
        AstraCountScope(title,rooms.map((r)=>(platform:r.platform,group:ClientWords.of(context,r.lane.title,role:'lane'))),hint:hint);
    final label=[if (widget.group.isNotEmpty) widget.group,?site,ClientWords.of(context,lane.title,role:'lane')].join(' · ');
    showAstraCounts(context,'关注统计',[
      if (pages>1) section('当前页',current,hint:ClientWords.of(context,
          '第 {page} / {total} 页',args:{'page':page+1,'total':pages})+' · '+label),
      section('筛选结果',selected,hint:label),
      if (widget.groupKeys!=null || site!=null)
        section('全部状态',filtered,hint:[if(widget.group.isNotEmpty) widget.group,?site].join(' · ')),
      section('全部关注',all,hint:ClientWords.of(context,'按当前保存的开播状态统计，点按来源可展开明细。')),
    ]);
  }

  Widget _platformChips(List<String> sources, {bool shrink = false}) {
    final tokens = PureLiveTokens64.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final available = c.hasBoundedWidth
            ? c.maxWidth
            : MediaQuery.sizeOf(context).width;
        final textScale =
            (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 1.6);
        final reserve = shrink ? 38.0 : 0.0;
        final usable = (available - reserve).clamp(60.0, double.infinity);
        final cap = (usable / (66.0 * textScale)).floor();
        final first = <String?>[null, ...sources];
        final shown = first.take(cap.clamp(1, first.length)).toList();
        if (!shown.contains(site)) shown[shown.length - 1] = site;
        final row = Row(
          mainAxisSize: shrink ? MainAxisSize.min : MainAxisSize.max,
          children: [
            for (final (i, src) in shown.indexed)
              Flexible(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: shrink && i == shown.length - 1 ? 0 : 5,
                  ),
                  child: ChoiceChip(
                    focusNode: _filters.putIfAbsent(
                      src,
                      () => FocusNode(debugLabel: src ?? '全部平台')
                        ..addListener(() {
                          if (_filters[src]?.hasPrimaryFocus == true) {
                            _last = _filters[src];
                          }
                        }),
                    ),
                    avatar: src == null ? null : widget.siteBadge?.call(src),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: const VisualDensity(horizontal: -2, vertical: -3),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    backgroundColor: tokens.surface,
                    selectedColor: tokens.accentSoft,
                    side: BorderSide(
                      color: src == site
                          ? tokens.accent.withValues(alpha: tokens.isDark ? 0.45 : 0.35)
                          : tokens.cardHairline,
                      width: tokens.borderWidth,
                    ),
                    shape: SurfaceScale64.squircle(10),
                    labelStyle: TextStyle(
                      fontSize: 12.5,
                      fontWeight: src == site ? FontWeight.w600 : FontWeight.w500,
                      color: src == site ? tokens.onAccentSoft : tokens.inkMuted,
                      height: 1.2,
                    ),
                    label: Text(
                      src ??
                          ClientWords.of(
                            context,
                            usable / shown.length <
                                    MediaQuery.textScalerOf(context).scale(112)
                                ? '全部'
                                : '全部平台',
                          ),
                      semanticsLabel:
                          src == null ? ClientWords.of(context, '全部平台') : null,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: src == site,
                    showCheckmark: false,
                    onSelected: (_) => change(platform: src, filter: true),
                  ),
                ),
              ),
          ],
        );
        if (!shrink) return row;
        return ConstrainedBox(
          constraints: BoxConstraints(maxWidth: usable),
          child: row,
        );
      },
    );
  }

  Widget _sitePickerButton(List<String> sources) {
    if (widget.pickSite != null) {
      return IconButton(
        style: _toolIconStyle,
        iconSize: 18.5,
        tooltip: ClientWords.of(context, '快捷筛选平台'),
        icon: const Icon(Icons.filter_alt_outlined),
        onPressed: _selectSite,
      );
    }
    return PopupMenuButton<int>(
      tooltip: ClientWords.of(context, '选择关注平台'),
      padding: const EdgeInsets.all(5),
      iconSize: 18.5,
      style: _toolIconStyle,
      icon: const Icon(Icons.expand_more),
      onSelected: (i) =>
          change(filter: true, platform: i < 0 ? null : sources[i]),
      itemBuilder: (_) => [
        const PopupMenuItem(value: -1, child: AstraText('全部平台')),
        for (int i = 0; i < sources.length; i++)
          PopupMenuItem(value: i, child: Text(sources[i])),
      ],
    );
  }

  Widget _statsButton() {
    return IconButton(
      style: _toolIconStyle,
      iconSize: 18.5,
      tooltip: ClientWords.of(context, '关注统计'),
      icon: const Icon(Icons.bar_chart_rounded),
      onPressed: _statistics,
    );
  }

  Widget _refreshButton() {
    return IconButton(
      style: _toolIconStyle,
      iconSize: 18.5,
      tooltip: ClientWords.of(context, widget.tools == null ? '刷新' : '分类与刷新'),
      onPressed: widget.tools == null ? widget.onRefresh : _tools,
      icon: const Icon(AstraIcons.refresh),
    );
  }

  Widget _sortButton() {
    return IconButton(
      style: _toolIconStyle,
      iconSize: 18.5,
      tooltip: [
        ClientWords.of(context, '排序'),
        if (widget.orderName != null) ClientWords.of(context, widget.orderName!),
      ].join(' · '),
      onPressed: () {
        if (widget.onSort != null) {
          widget.onSort!(visible.map((r) => r.id).toSet());
        } else {
          setState(() => reverse = !reverse);
        }
      },
      icon: Icon(reverse ? Icons.vertical_align_top : Icons.sort),
    );
  }

  Widget _bulkButton() {
    return IconButton(
      style: _toolIconStyle,
      iconSize: 18.5,
      tooltip: ClientWords.of(context, '整理'),
      onPressed: visible.isEmpty ? null : () => setBulk(true),
      icon: const Icon(Icons.checklist),
    );
  }

  Widget _cardOptionsButton() {
    return IconButton(
      style: _toolIconStyle,
      iconSize: 18.5,
      tooltip: ClientWords.of(context, '房间卡片'),
      icon: const Icon(AstraIcons.area),
      onPressed: widget.cardOptions,
    );
  }

  Widget _followDock(List<String> sources) {
    final hasPlayback = widget.pagePlayback != null && current.length > 1;
    final hasCardOptions = widget.cardOptions != null;
    final toolCount = 4 + (hasPlayback ? 1 : 0) + (hasCardOptions ? 1 : 0);
    // Tool buttons (32px) + 6px default Workbench gap + wb-edit (34px) + 2px slack.
    final toolsWidth = toolCount * 32.0 + (toolCount - 1) * 6.0 + 36.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 1, 8, 4),
      child: LayoutDock64(
        surface: 'followdock',
        // Keep 'tools' first so Workbench64 docks its compact edit trigger at
        // the trailing edge of the compact 2-row chrome.
        zones: {
          'tools': ClientWords.of(context, '工具'),
          'filters': ClientWords.of(context, '筛选'),
        },
        parts: [
          Part64(
            'platforms',
            ClientWords.of(context, '平台筛选'),
            'filters',
            _platformChips(sources, shrink: true),
          ),
          Part64(
            'site_pick',
            ClientWords.of(
              context,
              widget.pickSite != null ? '快捷筛选平台' : '选择关注平台',
            ),
            'filters',
            _sitePickerButton(sources),
          ),
          Part64(
            'stats',
            ClientWords.of(context, '关注统计'),
            'tools',
            _statsButton(),
          ),
          Part64(
            'refresh',
            ClientWords.of(context, widget.tools == null ? '刷新' : '分类与刷新'),
            'tools',
            _refreshButton(),
          ),
          if (hasPlayback)
            Part64(
              'playback',
              ClientWords.of(context, '连续播放'),
              'tools',
              widget.pagePlayback!(() => current.map((row) => row.id)),
            ),
          Part64(
            'sort',
            ClientWords.of(context, '排序'),
            'tools',
            _sortButton(),
          ),
          Part64(
            'bulk',
            ClientWords.of(context, '整理'),
            'tools',
            _bulkButton(),
          ),
          if (hasCardOptions)
            Part64(
              'card_options',
              ClientWords.of(context, '房间卡片'),
              'tools',
              _cardOptionsButton(),
            ),
        ],
        builder: (lane) => LayoutBuilder(
          builder: (context, box) {
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final singleRow = box.maxWidth >= 360 &&
                textScale <= 1.18 &&
                (box.maxWidth - toolsWidth - 6) >= 132;
            if (singleRow) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: lane('filters')),
                  const SizedBox(width: 6),
                  SizedBox(width: toolsWidth, child: lane('tools')),
                ],
              );
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                lane('filters'),
                const SizedBox(height: 2),
                lane('tools'),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget filters() {
    if (bulk)
      return Row(
        children: [
          IconButton(
            tooltip: ClientWords.of(context,'取消整理'),
            onPressed: () => setBulk(false),
            icon: const Icon(Icons.close),
          ),
          Expanded(
            child: Text(
              ClientWords.of(context,'已选 {count} 个',args:{'count':selected.length}),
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
            child: AstraText(selected.length == current.length ? '清空选择' : '全选当前'),
          ),
        ],
      );
    final amounts=counts;
    final sources=[for (final pair in amounts.entries)
      if(!widget.hideEmpty || pair.value>0 || pair.key==site) pair.key];
    if (_docked) return _followDock(sources);
    return Row(
      children: [
        Expanded(child: _platformChips(sources)),
        _statsButton(),
        if(widget.pickSite==null) _sitePickerButton(sources),
        _refreshButton(),
        if(widget.pagePlayback!=null && current.length>1)
          widget.pagePlayback!(()=>current.map((row)=>row.id)),
        _sortButton(),
        _bulkButton(),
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
    IconData icon, {
    bool showSearch=false,
  }) {
    return LayoutBuilder(
      builder: (context, c) {
        final mark = AstraStateMark(icon);
        final words = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AstraText(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            AstraText(
              body,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
        final primary = FilledButton.tonal(focusNode:_empty,onPressed: action,
            child:AstraText(button,textAlign:TextAlign.center));
        final key = !showSearch ? primary : Column(mainAxisSize:MainAxisSize.min,children:[
          primary,
          TextButton(onPressed:widget.onSearch,
              child:AstraText(_remote?'搜索直播':'搜索主播',textAlign:TextAlign.center)),
        ]);
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: c.maxWidth > 480 && c.maxHeight < 350 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 18
                  ? Row(
                      children: [
                        mark,
                        const SizedBox(width: 16),
                        Expanded(child: words),
                        const SizedBox(width: 16),
                        Flexible(child: key),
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
    return RoomGridSpec(available:width,divider:RoomGridSpec.fold(ctx,width),tileTarget:widget.targetWidth??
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
        AstraIcons.loadError,
      );
    if (!waiting && widget.rooms.isEmpty && widget.onMigrate!=null) {
      return stateNotice(
        '还没有关注的主播',
        '本机有旧版资料，可先预览再合并。',
        '旧版数据迁移',
        widget.onMigrate!,
        AstraIcons.emptyFollowing,
        showSearch:true,
      );
    }
    if (!waiting && widget.rooms.isEmpty)
      return stateNotice(
        '还没有关注的主播',
        _remote?'按确定搜索直播，按左键返回导航。':'找到喜欢的主播后，点关注就能在这里看到。',
        _remote ? '搜索直播' : '搜索主播',
        widget.onSearch,
        AstraIcons.emptyFollowing,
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
        hasOffline ? AstraIcons.offline : AstraIcons.emptyFollowing,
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
          findChildIndexCallback:waiting?null:(key)=>key is ValueKey<String>?_rows.position(key.value):null,
          itemBuilder: (context, i) {
            if (waiting) return _RoomSkeleton(compact:widget.style.compact);
            final room = rooms[i];
            final menu = widget.onRoomMenu;
            return KeyedSubtree(key:ValueKey(room.id),child:_remoteCard(room,i,columns,GestureDetector(
              onLongPress: bulk || menu == null ? null : () => menu(room),
              onSecondaryTap: bulk || menu == null ? null : () => menu(room),
              child: FollowRoomCard(
                room: widget.resolveCard?.call(room)??room,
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
    final ready = _ready;
    final docked = _docked;
    return PopScope<Object?>(
      canPop: !bulk || !TickerMode.valuesOf(context).enabled,
      onPopInvokedWithResult:widget.backFromHost?null:(popped,_) {
        if (!popped && mounted && bulk && !saving) setBulk(false);
      },
      child: AbsorbPointer(
        absorbing: saving,
        child: LayoutBuilder(
          builder: (context, outer) {
            final maxRatio = widget.dockedPlayer != null ? 0.35 : 0.45;
            final maxDockHeight = outer.hasBoundedHeight
                ? (outer.maxHeight - 120.0).clamp(0.0, outer.maxHeight * maxRatio).toDouble()
                : 320.0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AstraHomeHeader(child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:_topKey,child:Column(
                  crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,
                  children:[
                    header(),
                    if (ready && docked)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxDockHeight),
                        child: SingleChildScrollView(
                          primary: false,
                          child: filters(),
                        ),
                      )
                    else if (ready)
                      filters(),
                  ]))),
                if (!bulk && ready && widget.refreshStatus!=null) widget.refreshStatus!,
                if (widget.dockedPlayer != null) widget.dockedPlayer!,
                Expanded(child:LayoutBuilder(builder:(context,box) {
                  if(widget.pageSize<0 && widget.pageCount==0 && !bulk) {
                    final spec=_gridSpec(context,box.maxWidth);
                    final needsBar=widget.group.isNotEmpty || visible.length>spec.capacity(box.maxHeight);
                    final next=spec.capacity(box.maxHeight-(needsBar?48:0));
                    if(_measured!=next) {
                      _measured=next;
                      page=(_pageAnchor~/next).clamp(0,pages-1);
                    }
                  }
                  return Column(children:[
                    if(!_remoteEmpty && !bulk && (widget.group.isNotEmpty || pages>1))
                      Focus(focusNode:_pager,canRequestFocus:false,skipTraversal:true,onKeyEvent:_pageKey,
                        child:RoomPager(page:page,pages:pages,onMove:_go,jump:widget.jump,pickPage:widget.pickPage,
                        size:widget.pageSize<0?0:widget.pageSize,choices:widget.sizeOptions,onSize:widget.onSize,
                        label:widget.group,clear:widget.group.isNotEmpty?widget.exitFilter:null)),
                    Expanded(child:Focus(focusNode:_grid,canRequestFocus:false,skipTraversal:true,
                  onKeyEvent:(_,e) {
                    if (!_remote || e is KeyUpEvent || !_empty.hasFocus) return KeyEventResult.ignored;
                    if (e.logicalKey == LogicalKeyboardKey.arrowUp) {
                      _returnToHeader();
                      return KeyEventResult.handled;
                    }
                    if (e.logicalKey == LogicalKeyboardKey.arrowLeft) { widget.onGoLeft?.call(); return KeyEventResult.handled; }
                    return KeyEventResult.ignored;
                  },child:content())),
                  ]);
                })),
                if (bulk && ready) bottom(),
              ],
            );
          },
        ),
      ),
    );
  }
}
