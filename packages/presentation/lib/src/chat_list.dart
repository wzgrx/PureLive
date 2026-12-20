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
    required this.lines,required this.refresh,required this.visible,required this.row});
  final _ChatReadingPosition? position;
  final ChatSession session;
  final List<ChatEvent> lines;
  final VoidCallback refresh;
  final bool Function(ChatEvent) visible;
  final Widget Function(ChatEvent) row;
  @override State<_ChatLines> createState()=>_ChatLinesState();
}

class _ChatLinesState extends State<_ChatLines> {
  late final ScrollController _scroll;
  static const _bottom=24.0;
  bool _queued=false;
  ChatScrollback? get _held=>widget.position?.forSession(widget.session);

  @override
  void initState() {
    super.initState();
    final offset=_held==null?0.0:widget.position!.pixels;
    _scroll=ScrollController(initialScrollOffset:offset,keepScrollOffset:false)
      ..addListener(_moved);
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
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
          return widget.row(item);
        }));
    return RepaintBoundary(child:Stack(fit:StackFit.expand,children:[
      list,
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
