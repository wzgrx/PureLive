import 'visual_elements.dart';
import 'materials/navigation.dart';
import 'media_icons.dart';
import 'dart:ui' show ImageFilter;
import 'words.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';
import 'design64/interaction_64.dart';
import 'design64/liquid_glass_surface64.dart';
import 'design64/motion_64.dart';
import 'design64/tokens_64.dart';
import 'tokens/surface_scale.dart';

/// Host shell. The page builder receives a callback that the following view
/// invokes on selection mode changes. Route state remains owned by the caller.
class AstraHomeShell extends StatefulWidget {
  const AstraHomeShell({
    super.key,
    required this.index,
    required this.onSelect,
    required this.body,
    this.pages=const [0,1,2,3],this.multi=false,
    this.selecting = false,
    this.showWallpaper = false,this.motionWallpaper=false,this.floatingPlayer=false,this.jumpEnabled=true,
    this.showLabels=true,this.sideLabels=true,this.wideBottom=false,
    this.compact=false,this.autoHide=false,this.glass=false,this.frost=.5,
  });
  final int index;
  final bool selecting,multi;
  final List<int> pages;
  final bool showWallpaper,motionWallpaper,floatingPlayer,jumpEnabled;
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
    (AstraIcons.heart, AstraIcons.heartActive, '关注'),
    (AstraIcons.hot, AstraIcons.hotActive, '热门'),
    (AstraIcons.area, AstraIcons.areaActive, '分区'),
    (AstraIcons.record, AstraIcons.recordActive, '录制中心'),
    (AstraIcons.search, AstraIcons.searchActive, '搜索'),
    (AstraIcons.recent, AstraIcons.recentActive, '历史记录'),
    (AstraIcons.prefs, AstraIcons.prefsActive, '设置'),
    (AstraIcons.grid, AstraIcons.gridActive, '多画面'),
  ];
  late bool selecting = widget.selecting;
  final _side=ScrollController();
  List<int> _slots(bool extended) {
    final ids = widget.pages.where((n)=>n>=0 && n<4).toSet();
    if (ids.isEmpty) ids.addAll(const [0,1,2,3]);
    if (widget.index>=0 && widget.index<4) ids.add(widget.index);
    if (extended) ids.addAll([4,5,if (widget.multi) 7,6]);
    return ids.toList(growable:false);
  }

  @override
  void dispose() { _side.dispose(); super.dispose(); }
  bool _hidden=false;
  ScrollableState? _jumpTarget;
  Size? _viewport;
  bool _scroll(ScrollNotification n) {
    if (n.depth!=0 || n.metrics.axis!=Axis.vertical || n.context==null) return false;
    final pos=Scrollable.maybeOf(n.context!);
    final edge=n.metrics.extentBefore<36;
    final view=MediaQuery.sizeOf(context);
    final handheld=view.width<600 && view.width<=view.height;
    final next=widget.jumpEnabled && n.metrics.extentBefore>n.metrics.viewportDimension*.7 &&
        widget.index<3 ? pos:null;
    var hidden=_hidden;
    if (edge || !widget.autoHide || selecting || MediaQuery.accessibleNavigationOf(context)) {
      hidden=false;
    } else if (n is UserScrollNotification && n.direction!=ScrollDirection.idle) {
      hidden=n.direction==ScrollDirection.reverse;
    } else if (n is ScrollUpdateNotification && n.dragDetails!=null) {
      final delta=n.scrollDelta??0;
      if (delta.abs()>1) hidden=delta>0;
    }
    if (handheld && n.metrics.extentAfter<=1 && n is ScrollEndNotification) hidden=false;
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
    final ids=_slots(wide && !widget.glass);
    final entries=[for (final i in ids)
      (destinations[i].$1,destinations[i].$2,ClientWords.of(context,destinations[i].$3,role:'nav'))];
    final current=ids.indexOf(widget.index);
    if (ids.length<2 || current<0) return const SizedBox.shrink();
    void choose(int slot) => widget.onSelect(ids[slot]);
    final pal=Theme.of(context).colorScheme;
    final tokens=PureLiveTokens64.of(context);
    final cfg=InteractionConfig64.of(context);
    final glassMode=widget.glass && cfg.materiality!=MaterialityTier64.solidContrast;
    final material=AstraNavigationMaterial.resolve(
      enabled:glassMode && cfg.materiality==MaterialityTier64.liquidGlass, wallpaper:widget.showWallpaper,
      moving:widget.motionWallpaper || widget.floatingPlayer,
      highContrast:MediaQuery.highContrastOf(context),
      reducedMotion:MediaQuery.disableAnimationsOf(context) || cfg.reducedMotion,
    );
    final frosted=material==AstraNavigationMaterial.frosted;
    final sigma=4+14*widget.frost;
    final labels=widget.showLabels && MediaQuery.textScalerOf(context).scale(12)<19;
    final capsuleTone=widget.glass ? tokens.navCapsuleFill : tokens.surface;
    final capsuleRadius=widget.compact ? 24.0 : 28.0;
    final navBar = widget.glass
      ? LiquidGlassSurface64(
          borderRadius: capsuleRadius,
          useSquircle: true,
          blurSigma: sigma,
          frost: widget.frost,
          enabled: glassMode,
          allowLiveBackdrop: frosted,
          floatingPlayer: widget.floatingPlayer,
          movingWallpaper: widget.motionWallpaper,
          tintColor: frosted ? material.fill(pal, widget.frost) : capsuleTone,
          borderColor: tokens.glassBorder,
          shadows: tokens.softShadows,
          child: _GlassTabs(
            index: current,
            labels: labels,
            key: ValueKey(ids.join(',')),
            compact: widget.compact,
            entries: entries,
            choose: choose,
            tone: Colors.transparent,
          ),
        )
      : DecoratedBox(
          decoration: ShapeDecoration(
            shape: SurfaceScale64.squircle(
              24,
              side: BorderSide(
                color: tokens.cardHairline,
                width: tokens.borderWidth,
              ),
            ),
            shadows: tokens.softShadows,
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(24)),
            child: NavigationBar(
              height: widget.compact ? 62 : 74,
              backgroundColor: tokens.surface,
              surfaceTintColor: Colors.transparent,
              indicatorColor: tokens.accentSoft,
              labelBehavior: labels
                  ? NavigationDestinationLabelBehavior.alwaysShow
                  : NavigationDestinationLabelBehavior.alwaysHide,
              selectedIndex: current,
              onDestinationSelected: choose,
              destinations: [
                for (final d in entries)
                  NavigationDestination(
                    icon: Icon(d.$1),
                    selectedIcon: AstraNavGlyph(d.$2),
                    label: d.$3,
                    tooltip: d.$3,
                  ),
              ],
            ),
          ),
        );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: widget.glass ? 560 : 850),
          child: navBar,
        ),
      ),
    );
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
    final hiding=_hidden && widget.autoHide && !selecting && !MediaQuery.accessibleNavigationOf(context);
    final bottom=!rail && !selecting && !hiding && _slots(wide && !widget.glass).length>=2;
    final padding=MediaQuery.paddingOf(context);
    final railWidth=!widget.sideLabels || media.height<480 ? 64.0 : 84.0;
    final inset=rail?railWidth+padding.left:0.0;
    final palette=Theme.of(context).colorScheme;
    final high=MediaQuery.highContrastOf(context);
    Widget surface(bool blur) {
      final fill=ColoredBox(color:palette.surface.withValues(alpha:high?1:.76));
      if (!blur || high || widget.motionWallpaper || widget.floatingPlayer || !widget.glass ||
          MediaQuery.disableAnimationsOf(context)) return fill;
      return ClipRect(child:_HomeFrost(8,fill));
    }
    return Scaffold(
      backgroundColor: widget.showWallpaper ? Colors.transparent : null,
      bottomNavigationBar:bottom?_navigation(context,wide):null,
      // Scaffold positions this above the measured navigation extent and
      // safe area. Never duplicate a physical inset or a fixed glass height.
      floatingActionButton:!selecting && _jumpTarget?.mounted==true
        ? FloatingActionButton.small(heroTag:null,tooltip:ClientWords.of(context,'回到顶部'),onPressed:_toTop,
            child:const Icon(Icons.keyboard_arrow_up))
        : null,
      body: Stack(fit:StackFit.expand,children:[
        if(widget.showWallpaper) ...[
          if(rail) Positioned(left:0,top:0,bottom:0,width:inset,child:IgnorePointer(child:surface(true))),
          Positioned(top:0,left:inset,right:0,height:padding.top+(!wide && hiding?0:56),
              child:IgnorePointer(child:surface(false))),
        ],
        SafeArea(
        bottom: !bottom,
        child: Row(
          children: [
            if (rail)
              SizedBox(
                width:railWidth,
                child: Scrollbar(controller:_side,interactive:true,child:ListView(
                  controller:_side,primary:false,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: [
                    for (final i in _slots(true))
                      Semantics(
                        selected: i == widget.index,
                        button: true,
                        label:widget.sideLabels?null:ClientWords.of(context,destinations[i].$3,role:'nav'),
                        child: InkWell(
                          onTap: () => widget.onSelect(i),
                          child: Container(
                            padding: EdgeInsets.symmetric(vertical:widget.sideLabels?8:14),
                            decoration: ShapeDecoration(
                              color: i == widget.index
                                  ? Theme.of(context)
                                        .colorScheme
                                        .secondaryContainer
                                  : null,
                              shape: SurfaceScale64.squircle(14),
                            ),
                            child: Column(
                              children: [
                                AstraNavGlyph(
                                  i == widget.index
                                      ? destinations[i].$2
                                      : destinations[i].$1,
                                  size: 20,
                                ),
                                if (widget.sideLabels) Text(
                                  ClientWords.of(context,destinations[i].$3,role:'nav'),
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
                )),
              ),
            Expanded(
              child: NotificationListener<ScrollNotification>(onNotification:_scroll,
                child:_HomeVisibility(!wide && hiding,padding.left+(rail?railWidth:0),Builder(builder:(ctx)=>widget.body(ctx,(v) {
                  if (mounted && selecting != v) setState(() { selecting=v;_hidden=false; });
                })))),
            ),
          ],
        ),
      ),
      ]),
    );
  }
}

/// The child stays mounted during the transition. Suppressing the filter,
/// instead of swapping in another navigation bar, keeps focus and tab state.
class _HomeFrost extends StatefulWidget {
  const _HomeFrost(this.sigma,this.child);
  final double sigma;
  final Widget child;

  @override
  State<_HomeFrost> createState()=>_HomeFrostState();
}

class _HomeFrostState extends State<_HomeFrost> {
  Animation<double>? _next;
  bool _resting=true;
  bool _visible=false;
  late ImageFilter _filter=ImageFilter.blur(sigmaX:widget.sigma,sigmaY:widget.sigma);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route=ModalRoute.of(context);
    _visible=TickerMode.valuesOf(context).enabled && (route?.isCurrent??true);
    final next=route?.secondaryAnimation;
    if (!identical(_next,next)) {
      _next?.removeStatusListener(_transition);
      _next=next;
      next?.addStatusListener(_transition);
    }
    _resting=next?.isDismissed??true;
  }

  @override
  void didUpdateWidget(_HomeFrost old) {
    super.didUpdateWidget(old);
    if (old.sigma!=widget.sigma) {
      _filter=ImageFilter.blur(sigmaX:widget.sigma,sigmaY:widget.sigma);
    }
  }

  // The route may reverse mid-gesture. Only the dismissed state means
  // that the foreground page is fully gone, even for an interrupted pop.
  void _transition(AnimationStatus status) {
    final resting=status==AnimationStatus.dismissed;
    if (resting==_resting) return;
    if (_visible) {
      setState(()=>_resting=resting);
    } else {
      _resting=resting;
    }
  }

  @override
  Widget build(BuildContext context)=>BackdropFilter(
      enabled:_visible && _resting,filter:_filter,child:widget.child);

  @override
  void dispose() {
    _next?.removeStatusListener(_transition);
    super.dispose();
  }
}

class _GlassTabs extends StatefulWidget {
  const _GlassTabs({super.key,required this.index,required this.entries,required this.choose,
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
    final cfg=InteractionConfig64.of(context);
    if (MediaQuery.disableAnimationsOf(context) || cfg.reducedMotion || cfg.motionProfile==MotionProfile64.ink) {
      position.stop();
      position.value=slot.toDouble();
    } else {
      final spring=MotionTokens64.springFor(cfg.motionProfile);
      position.animateWith(SpringSimulation(spring,position.value,slot.toDouble(),position.velocity));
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
    final pillShape = SurfaceScale64.squircle(widget.compact ? 19.0 : 23.0);
    final transparentTone = widget.tone.a == 0.0;
    return GestureDetector(
      behavior:HitTestBehavior.opaque,
      onHorizontalDragStart:(e){setState(()=>dragging=true);slide(e.localPosition);},
      onHorizontalDragUpdate:(e)=>slide(e.localPosition),
      onHorizontalDragEnd:(_)=>finish(true),onHorizontalDragCancel:(){if(dragging) finish(false);},
      child:Material(
        type: transparentTone ? MaterialType.transparency : MaterialType.canvas,
        color: transparentTone ? null : widget.tone,
        child:SizedBox(height:height,
        child:Stack(fit:StackFit.expand,children:[
          RepaintBoundary(child:AnimatedBuilder(animation:position,builder:(_,child)=>Align(
            alignment:Alignment.centerLeft,child:Transform.translate(offset:Offset(position.value*width,0),child:child)),
            child:Padding(padding:const EdgeInsets.all(5),child:Container(
              width:(width-10).clamp(0.0,double.infinity).toDouble(),height:height-10,
              decoration:ShapeDecoration(
                shape: pillShape.copyWith(
                  side: BorderSide(color:palette.primary.withValues(alpha:dragging ? .58 : .24),width:.8),
                ),
                color:dragging?palette.primaryContainer:
                    PureLiveTokens64.of(context).accentSoft))))),
          Row(children:[
            for(final item in widget.entries.indexed)
              Expanded(child:Semantics(selected:widget.index==item.$1,button:true,label:item.$2.$3,
                child:InkWell(
                  customBorder: pillShape,
                  onTap:()=>widget.choose(item.$1),
                  child:ExcludeSemantics(child:Center(
                  child:Column(mainAxisSize:MainAxisSize.min,children:[
                    AstraNavGlyph(widget.index==item.$1?item.$2.$2:item.$2.$1,
                      size:widget.compact?21:23,color:widget.index==item.$1?palette.primary:palette.onSurfaceVariant),
                    if(widget.labels) Text(item.$2.$3,maxLines:1,overflow:TextOverflow.ellipsis,
                      style:TextStyle(fontSize:11,fontWeight:widget.index==item.$1?FontWeight.w600:FontWeight.w500,
                          color:widget.index==item.$1?palette.primary:palette.onSurfaceVariant)),
                  ])))))),
          ]),
        ]))),
    );
  });
}

class _HomeVisibility extends InheritedWidget {
  const _HomeVisibility(this.hidden,this.left,Widget child):super(child:child);
  final double left;
  final bool hidden;
  @override
  bool updateShouldNotify(_HomeVisibility old)=>hidden!=old.hidden || left!=old.left;
}

/// Retain child state and the safe-area inset during phone-only scrolling.
class AstraHomeHeader extends StatelessWidget {
  const AstraHomeHeader({super.key,required this.child});
  static double leftInset(BuildContext context)=>
      context.dependOnInheritedWidgetOfExactType<_HomeVisibility>()?.left??0;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final hidden=context.dependOnInheritedWidgetOfExactType<_HomeVisibility>()?.hidden==true;
    return ExcludeFocus(excluding:hidden,child:Offstage(offstage:hidden,child:child));
  }
}

class AstraTvEffects extends InheritedWidget {
  const AstraTvEffects({super.key,required this.zoom,required super.child});
  final bool zoom;
  @override
  bool updateShouldNotify(AstraTvEffects old)=>zoom!=old.zoom;
}

/// Leave room for growth inside the tile so the viewport does not clip focus.
class AstraFocusScale extends StatelessWidget {
  const AstraFocusScale(this.focused,{super.key,required this.child}):_surface=false;

  /// Background only. A proportional inset on wide rows can put the first
  /// glyph and the trailing switch outside the contrasting background.
  const AstraFocusScale.surface(this.focused,{super.key,required this.child}):_surface=true;
  final bool _surface;
  final bool focused;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final enabled=context.dependOnInheritedWidgetOfExactType<AstraTvEffects>()?.zoom==true &&
        !MediaQuery.disableAnimationsOf(context) && !MediaQuery.accessibleNavigationOf(context);
    final duration=enabled?const Duration(milliseconds:125):Duration.zero;
    if (_surface) {
      return AnimatedPadding(
        padding:enabled && !focused
            ? const EdgeInsets.symmetric(horizontal:4,vertical:1)
            : EdgeInsets.zero,
        duration:duration,curve:Curves.easeOutCubic,child:child,
      );
    }
    return AnimatedScale(scale:enabled && !focused ? .96 : 1.0,
      duration:duration,
      curve:Curves.easeOutCubic,child:child);
  }
}
