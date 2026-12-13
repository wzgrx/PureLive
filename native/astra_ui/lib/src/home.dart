import 'dart:ui' show ImageFilter;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

/// Host shell. The page builder receives a callback that the following view
/// invokes on selection mode changes. Route state remains owned by the caller.
class AstraHomeShell extends StatefulWidget {
  const AstraHomeShell({
    super.key,
    required this.index,
    required this.onSelect,
    required this.body,
    this.selecting = false,
    this.showWallpaper = false,this.motionWallpaper=false,this.jumpEnabled=true,
    this.showLabels=true,this.sideLabels=true,this.wideBottom=false,
    this.compact=false,this.autoHide=false,this.glass=false,this.frost=.5,
  });
  final int index;
  final bool selecting;
  final bool showWallpaper,motionWallpaper,jumpEnabled;
  final bool showLabels,sideLabels,wideBottom,compact,autoHide,glass;
  final double frost;
  final ValueChanged<int> onSelect;
  final Widget Function(BuildContext context, ValueChanged<bool> onSelection)
  body;

  @override
  State<AstraHomeShell> createState() => _AstraHomeShellState();
}

class _AstraHomeShellState extends State<AstraHomeShell> {
  static const destinations = [
    (Icons.favorite_border, Icons.favorite, '关注'),
    (Icons.local_fire_department_outlined, Icons.local_fire_department, '热门'),
    (Icons.category_outlined, Icons.category, '分区'),
    (Icons.album_outlined, Icons.album, '录制中心'),
    (Icons.search, Icons.search, '搜索'),
    (Icons.history, Icons.history, '历史记录'),
    (Icons.settings_outlined, Icons.settings, '设置'),
  ];
  late bool selecting = widget.selecting;
  bool _hidden=false;
  ScrollableState? _jumpTarget;
  Size? _viewport;
  bool _scroll(ScrollNotification n) {
    if (n.depth!=0 || n.metrics.axis!=Axis.vertical || n.context==null) return false;
    final pos=Scrollable.maybeOf(n.context!);
    final edge=n.metrics.extentBefore<36 || n.metrics.extentAfter<24;
    final next=widget.jumpEnabled && n.metrics.extentBefore>n.metrics.viewportDimension*.7 &&
        widget.index<3 ? pos:null;
    var hidden=_hidden;
    if (edge || !widget.autoHide || MediaQuery.accessibleNavigationOf(context)) {
      hidden=false;
    } else if (n is UserScrollNotification && n.direction!=ScrollDirection.idle) {
      hidden=n.direction==ScrollDirection.reverse;
    }
    if (hidden!=_hidden || _jumpTarget!=next) setState((){
      _hidden=hidden;
      _jumpTarget=next;
    });
    return false;
  }
  void _toTop() {
    final view=_jumpTarget;
    if (view!=null && view.mounted) {
      final pos=view.position;
      if (MediaQuery.disableAnimationsOf(context)) {
        pos.jumpTo(pos.minScrollExtent);
      } else {
        pos.animateTo(pos.minScrollExtent,duration:const Duration(milliseconds:300),curve:Curves.easeOutCubic);
      }
    }
    if (mounted) setState((){ _hidden=false; _jumpTarget=null; });
  }

  Widget _navigation(BuildContext context,bool wide) {
    final count=wide && !widget.glass?destinations.length:4;
    final pal=Theme.of(context).colorScheme;
    final frosted=widget.glass && widget.showWallpaper && !MediaQuery.highContrastOf(context) &&
        !MediaQuery.disableAnimationsOf(context);
    final sigma=4+14*widget.frost;
    final labels=widget.showLabels && MediaQuery.textScalerOf(context).scale(12)<19;
    final bar=widget.glass?_GlassTabs(index:widget.index.clamp(0,3),labels:labels,
      compact:widget.compact,entries:destinations.take(4).toList(),choose:widget.onSelect,
      tone:pal.surfaceContainer.withValues(alpha:frosted ? .56+.29*widget.frost : .96)):
      NavigationBar(
      height:widget.compact?64:80,
      backgroundColor:frosted?pal.surfaceContainer.withValues(alpha:.56+.29*widget.frost):pal.surfaceContainer,
      labelBehavior:labels?NavigationDestinationLabelBehavior.alwaysShow:
          NavigationDestinationLabelBehavior.alwaysHide,
      selectedIndex:widget.index.clamp(0,count-1),
      onDestinationSelected:widget.onSelect,
      destinations:[for (final d in destinations.take(count))
        NavigationDestination(icon:Icon(d.$1),selectedIcon:Icon(d.$2),label:d.$3,tooltip:d.$3)],
    );
    return SafeArea(top:false,minimum:const EdgeInsets.fromLTRB(12,4,12,6),
      child:Align(heightFactor:1,child:ConstrainedBox(
        constraints:BoxConstraints(maxWidth:widget.glass?560:850),
        child:ClipRRect(borderRadius:BorderRadius.circular(36),
          child:frosted?BackdropFilter(filter:ImageFilter.blur(sigmaX:sigma,sigmaY:sigma),child:bar):bar))));
  }

  @override
  void didUpdateWidget(AstraHomeShell old) {
    super.didUpdateWidget(old);
    if (old.index!=widget.index || !widget.jumpEnabled) _jumpTarget=null;
    if (old.index!=widget.index || old.autoHide!=widget.autoHide || old.selecting!=widget.selecting) _hidden=false;
    if (old.index != widget.index || widget.selecting != old.selecting)
      selecting = widget.selecting;
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.sizeOf(context);
    if (media!=_viewport) { _hidden=false;_viewport=media; }
    final wide=media.width>=600 || media.width>media.height;
    final rail=wide && (!widget.wideBottom || media.width<560 || widget.glass && widget.index>=4);
    final bottom=!rail && !selecting && !(_hidden && widget.autoHide &&
        !MediaQuery.accessibleNavigationOf(context));
    final padding=MediaQuery.paddingOf(context);
    final railWidth=!widget.sideLabels || media.height<480 ? 64.0 : 84.0;
    final inset=rail?railWidth+padding.left:0.0;
    final palette=Theme.of(context).colorScheme;
    final high=MediaQuery.highContrastOf(context);
    Widget surface(bool blur) {
      final fill=ColoredBox(color:palette.surface.withValues(alpha:high?1:.76));
      if (!blur || high || widget.motionWallpaper || !widget.glass ||
          MediaQuery.disableAnimationsOf(context)) return fill;
      return ClipRect(child:BackdropFilter(filter:ImageFilter.blur(sigmaX:8,sigmaY:8),child:fill));
    }
    return Scaffold(
      backgroundColor: widget.showWallpaper ? Colors.transparent : null,
      bottomNavigationBar:bottom?_navigation(context,wide):null,
      // Scaffold positions this above the measured navigation extent and
      // safe area. Never duplicate a physical inset or a fixed glass height.
      floatingActionButton:!selecting && _jumpTarget?.mounted==true
        ? FloatingActionButton.small(heroTag:null,tooltip:'回到顶部',onPressed:_toTop,
            child:const Icon(Icons.keyboard_arrow_up))
        : null,
      body: Stack(fit:StackFit.expand,children:[
        if(widget.showWallpaper) ...[
          if(rail) Positioned(left:0,top:0,bottom:0,width:inset,child:IgnorePointer(child:surface(true))),
          Positioned(top:0,left:inset,right:0,height:padding.top+56,
              child:IgnorePointer(child:surface(false))),
        ],
        SafeArea(
        bottom: !bottom,
        child: Row(
          children: [
            if (rail)
              SizedBox(
                width:railWidth,
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    for (int i = 0; i < destinations.length; i++)
                      Semantics(
                        selected: i == widget.index,
                        button: true,
                        label:widget.sideLabels?null:destinations[i].$3,
                        child: InkWell(
                          onTap: () => widget.onSelect(i),
                          child: Container(
                            padding: EdgeInsets.symmetric(vertical:widget.sideLabels?8:14),
                            decoration: BoxDecoration(
                              color: i == widget.index
                                  ? Theme.of(context)
                                        .colorScheme
                                        .secondaryContainer
                                  : null,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  i == widget.index
                                      ? destinations[i].$2
                                      : destinations[i].$1,
                                  size: 20,
                                ),
                                if (widget.sideLabels) Text(
                                  destinations[i].$3,
                                  style: const TextStyle(fontSize: 11),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: NotificationListener<ScrollNotification>(onNotification:_scroll,child:widget.body(context, (v) {
                if (mounted && selecting != v) setState(() { selecting=v;_hidden=false; });
              })),
            ),
          ],
        ),
      ),
      ]),
    );
  }
}

class _GlassTabs extends StatefulWidget {
  const _GlassTabs({required this.index,required this.entries,required this.choose,
      required this.labels,required this.compact,required this.tone});
  final List<(IconData,IconData,String)> entries;
  final int index;
  final bool labels,compact;
  final Color tone;
  final ValueChanged<int> choose;
  @override
  State<_GlassTabs> createState()=>_GlassTabsState();
}

class _GlassTabsState extends State<_GlassTabs> with SingleTickerProviderStateMixin {
  late final AnimationController position=AnimationController.unbounded(
    vsync:this,value:widget.index.toDouble());
  bool dragging=false;

  @override
  void dispose() {position.dispose();super.dispose();}

  @override
  void didUpdateWidget(_GlassTabs old) {
    super.didUpdateWidget(old);
    if (old.index!=widget.index && !dragging) _settle(widget.index);
  }
  void _settle(int slot) {
    if (MediaQuery.disableAnimationsOf(context)) {
      position.value=slot.toDouble();
    } else {
      position.animateTo(slot.toDouble(),duration:const Duration(milliseconds:190),curve:Curves.easeOutCubic);
    }
  }
  @override
  Widget build(BuildContext context)=>LayoutBuilder(builder:(context,box){
    final palette=Theme.of(context).colorScheme;
    final width=box.maxWidth/widget.entries.length;
    final height=widget.compact?56.0:68.0;
    void slide(Offset p) {
      if (width>0) position.value=(p.dx/width-.5).clamp(0.0,widget.entries.length-1.0).toDouble();
    }
    void finish(bool choose) {
      final slot=choose?position.value.round():widget.index;
      setState(()=>dragging=false);
      _settle(slot);
      if (choose && slot!=widget.index) widget.choose(slot);
    }
    return GestureDetector(
      behavior:HitTestBehavior.opaque,
      onHorizontalDragStart:(e){setState(()=>dragging=true);slide(e.localPosition);},
      onHorizontalDragUpdate:(e)=>slide(e.localPosition),
      onHorizontalDragEnd:(_)=>finish(true),onHorizontalDragCancel:(){if(dragging) finish(false);},
      child:Material(color:widget.tone,child:SizedBox(height:height,
        child:Stack(fit:StackFit.expand,children:[
          RepaintBoundary(child:AnimatedBuilder(animation:position,builder:(_,child)=>Align(
            alignment:Alignment.centerLeft,child:Transform.translate(offset:Offset(position.value*width,0),child:child)),
            child:Padding(padding:const EdgeInsets.all(5),child:Container(
              width:(width-10).clamp(0.0,double.infinity).toDouble(),height:height-10,
              decoration:BoxDecoration(
                borderRadius:BorderRadius.circular(36),
                border:Border.all(color:dragging?palette.primary:palette.outlineVariant),
                color:dragging?palette.primaryContainer:palette.surfaceContainerHighest))))),
          Row(children:[
            for(final item in widget.entries.indexed)
              Expanded(child:Semantics(selected:widget.index==item.$1,button:true,label:item.$2.$3,
                child:InkWell(onTap:()=>widget.choose(item.$1),child:ExcludeSemantics(child:Center(
                  child:Column(mainAxisSize:MainAxisSize.min,children:[
                    Icon(widget.index==item.$1?item.$2.$2:item.$2.$1,
                      size:widget.compact?21:23,color:widget.index==item.$1?palette.primary:palette.onSurfaceVariant),
                    if(widget.labels) Text(item.$2.$3,maxLines:1,overflow:TextOverflow.ellipsis,
                      style:TextStyle(fontSize:11,color:widget.index==item.$1?palette.primary:palette.onSurface)),
                  ])))))),
          ]),
        ]))),
    );
  });
}
