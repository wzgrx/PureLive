part of '../astra_presentation.dart';

/// Owned by the playing room, since resizing, opening a highlight tab or
/// going fullscreen can temporarily unmount the transcript.
final class _ChatReadingPosition {
  ChatScrollback? held;
  double pixels=0;
  ChatScrollback? forSession(ChatSession session) {
    final view=held;
    if (view!=null && !view.belongsTo(session)) clear();
    return held;
  }
  void clear() {
    held?.release();
    held=null;
    pixels=0;
  }
}

String _latestLabel(BuildContext context,int unseen)=>unseen>0
    ? ClientWords.of(context,'{count} 条新消息',args:{'count':unseen})
    : ClientWords.of(context,'回到最新');

/// Only rebuild the visible transcript. The session can keep receiving
/// while hidden (audio playback, another route, or a minimized window).
class _ChatSurface extends StatefulWidget {
  const _ChatSurface({super.key,required this.revision,required this.builder});
  final ValueNotifier<int> revision;
  final WidgetBuilder builder;
  @override State<_ChatSurface> createState()=>_ChatSurfaceState();
}

class _ChatSurfaceState extends State<_ChatSurface> with WidgetsBindingObserver {
  bool _onstage=false;
  ValueNotifier<int>? _listening;
  void _changed() {
    if (mounted) setState((){});
  }
  void _sync() {
    final state=WidgetsBinding.instance.lifecycleState;
    final active=_onstage && state!=AppLifecycleState.hidden &&
        state!=AppLifecycleState.paused && state!=AppLifecycleState.detached;
    final next=active?widget.revision:null;
    if (identical(next,_listening)) return;
    _listening?.removeListener(_changed);
    _listening=next;
    next?.addListener(_changed);
  }
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }
  @override void didChangeDependencies() {
    super.didChangeDependencies();
    _onstage=TickerMode.valuesOf(context).enabled;
    _sync();
  }
  @override void didUpdateWidget(_ChatSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasVisible=_listening!=null;
    _sync();
    if (!wasVisible && _listening!=null) _changed();
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _listening?.removeListener(_changed);
    super.dispose();
  }
  @override Widget build(BuildContext context)=>widget.builder(context);
}

/// Keep the scrolling surface isolated from the video, controls and IME.
/// Only a live transcript follows new messages. Timed video comments and
/// highlighted messages retain their own seeking/expiry behaviour.
class _ChatLines extends StatefulWidget {
  const _ChatLines({super.key,required this.position,required this.session,
    required this.lines,required this.refresh,required this.visible,required this.row,
    this.onViewport});
  final void Function(ChatSession, List<ChatEvent>)? onViewport;
  final _ChatReadingPosition? position;
  final ChatSession session;
  final List<ChatEvent> lines;
  final VoidCallback refresh;
  final bool Function(ChatEvent) visible;
  final Widget Function(ChatEvent) row;
  @override State<_ChatLines> createState()=>_ChatLinesState();
}

class _ChatLinesState extends State<_ChatLines> with WidgetsBindingObserver {
  late final ScrollController _scroll;
  static const _bottom=24.0;
  bool _queued=false;
  ChatScrollback? get _held=>widget.position?.forSession(widget.session);
  final _rows = <_ViewportChatRowState>{};
  List<ChatEvent> _reported = const [];
  bool _measuring = false;
  bool _onstage = false;

  void _report(List<ChatEvent> rows) {
    if (listEquals(rows, _reported)) return;
    _reported = rows;
    widget.onViewport?.call(widget.session, rows);
  }

  void _measureViewport() {
    if (_measuring || widget.onViewport == null) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (!mounted || widget.onViewport == null) return;
      final clip = context.findRenderObject();
      if (!_onstage || !_foreground || clip is! RenderBox || !clip.attached ||
          !clip.hasSize || clip.size.isEmpty) {
        _report(const []);
        return;
      }
      // The reverse list can cache rows above and below a frozen scrollback.
      // Mounted children alone are not evidence of visibility.
      final visible = <ChatEvent>[];
      for (final row in _rows) {
        final box = row.context.findRenderObject();
        if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) continue;
        final top = box.localToGlobal(Offset.zero, ancestor: clip).dy;
        if (top < clip.size.height && top + box.size.height > 0) {
          visible.add(row.widget.event);
        }
      }
      _report(visible);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(_ChatLines oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onViewport == null && _reported.isNotEmpty) {
      _reported = const [];
      oldWidget.onViewport?.call(oldWidget.session, const []);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final offset=_held==null?0.0:widget.position!.pixels;
    _scroll=ScrollController(initialScrollOffset:offset,keepScrollOffset:false)
      ..addListener(_moved);
  }

  bool get _foreground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state != AppLifecycleState.hidden && state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_foreground) {
      _measureViewport();
    } else {
      _report(const []);
    }
  }

  void _refreshAfterLayout() {
    if (_queued) return;
    _queued=true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued=false;
      if (mounted) widget.refresh();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _hold() {
    final position=widget.position;
    if (position==null || _held!=null || widget.lines.isEmpty) return;
    position.held=widget.session.holdList(widget.lines);
    _refreshAfterLayout();
  }

  void _moved() {
    _measureViewport();
    if (!_scroll.hasClients || widget.position==null) return;
    final offset=math.max(0.0,_scroll.offset);
    if (offset>_bottom) _hold();
    if (_held!=null) widget.position!.pixels=offset;
  }

  bool _scrolling(ScrollNotification n) {
    if (widget.position==null || n.depth!=0) return false;
    if (n is ScrollStartNotification && n.dragDetails!=null) _hold();
    if (n is ScrollEndNotification && n.metrics.pixels<=_bottom && _held!=null) {
      widget.position!.clear();
      _refreshAfterLayout();
    }
    return false;
  }

  void _follow() {
    if (_held==null) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    widget.position!.clear();
    widget.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _report(const []);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onViewport != null) {
      _onstage = TickerMode.valuesOf(context).enabled && ModalRoute.isCurrentOf(context) != false;
      _measureViewport();
    }
    final held=_held;
    final count=held?.length??widget.lines.length;
    final list=NotificationListener<ScrollNotification>(onNotification:_scrolling,
      child:ListView.builder(reverse:true,controller:_scroll,primary:false,
        scrollCacheExtent:held==null?const ScrollCacheExtent.pixels(0):null,
        padding:const EdgeInsets.symmetric(vertical:7,horizontal:12),
        itemCount:count,itemBuilder:(ctx,index) {
          final i=count-index-1;
          final item=held==null?widget.lines[i]:held[i];
          if (item==null || held!=null && !widget.visible(item)) {
            return Padding(padding:const EdgeInsets.symmetric(vertical:4),
              child:AstraText('消息已移除',style:TextStyle(color:Theme.of(ctx).colorScheme.onSurfaceVariant)));
          }
          final child = widget.row(item);
          if (widget.onViewport == null || item.kind != ChatKind.text ||
              item.interfaceNotice || item.replayed) return child;
          return _ViewportChatRow(owner: this, event: item, child: child);
        }));
    return RepaintBoundary(child:Stack(fit:StackFit.expand,children:[
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          _measureViewport();
          return false;
        },
        child: NotificationListener<SizeChangedLayoutNotification>(
          onNotification: (_) {
            _measureViewport();
            return false;
          },
          child: list,
        ),
      ),
      if (held!=null) PositionedDirectional(bottom:6,start:12,end:12,
        child:Center(child:Tooltip(message:ClientWords.of(context,'回到最新'),
          child:FilledButton.tonalIcon(onPressed:_follow,
            style:FilledButton.styleFrom(visualDensity:VisualDensity.compact,
                shape:const StadiumBorder(),elevation:2),
            icon:const Icon(Icons.arrow_downward_rounded,size:17),
            label:Text(_latestLabel(context,held.unseen),maxLines:1,overflow:TextOverflow.ellipsis)))))
    ]));
  }
}

/// Track only materialized, eligible rows without allocating a global key for
/// every message in history. The owner is the enclosing list for this lifetime.
class _ViewportChatRow extends StatefulWidget {
  const _ViewportChatRow({required this.owner, required this.event, required this.child});
  final _ChatLinesState owner;
  final ChatEvent event;
  final Widget child;

  @override
  State<_ViewportChatRow> createState() => _ViewportChatRowState();
}

class _ViewportChatRowState extends State<_ViewportChatRow> {
  @override
  void initState() {
    super.initState();
    widget.owner._rows.add(this);
    widget.owner._measureViewport();
  }

  @override
  void dispose() {
    widget.owner._rows.remove(this);
    widget.owner._measureViewport();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeChangedLayoutNotifier(child: widget.child);
}
