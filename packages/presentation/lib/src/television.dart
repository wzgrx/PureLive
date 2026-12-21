part of '../astra_presentation.dart';

const _layoutNames = {'auto':'自动识别','phone':'手机','tv':'电视'};
const _tvInk = Color(0xfff3f6ff);
const _tvSoft = Color(0xffb8c3d8);
const _tvPanel = Color(0xff1c2331);
Color _tvActiveColor(BuildContext context) {
  final seed=HSLColor.fromColor(Theme.of(context).colorScheme.primary);
  return seed.withLightness(.30).withSaturation(seed.saturation.clamp(.30,.72).toDouble()).toColor();
}

/// Once a long press opens a modal route, the original row loses focus.
/// Keep repeats and the matching release out of the new route. Ignore a
/// different button, and allow a fresh down even after a missing key-up.
abstract final class _TvConfirmRelease {
  static final Map<PhysicalKeyboardKey,Timer> _down={};
  static const keys=<LogicalKeyboardKey>[
    LogicalKeyboardKey.select,LogicalKeyboardKey.enter,LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,LogicalKeyboardKey.gameButtonA,
  ];
  static void capture(PhysicalKeyboardKey key) {
    if (_down.isEmpty) FocusManager.instance.addEarlyKeyEventHandler(_intercept);
    _down.remove(key)?.cancel();
    _down[key]=Timer(const Duration(seconds:12),()=>_forget(key));
  }
  static void _forget(PhysicalKeyboardKey key) {
    final timer=_down.remove(key);
    if (timer==null) return;
    timer.cancel();
    if (_down.isEmpty) FocusManager.instance.removeEarlyKeyEventHandler(_intercept);
  }
  static KeyEventResult _intercept(KeyEvent event) {
    final key=event.physicalKey;
    if (!_down.containsKey(key)) return KeyEventResult.ignored;
    if (event is KeyDownEvent && !event.synthesized) {
      _forget(key);
      return KeyEventResult.ignored;
    }
    if (event is KeyUpEvent) _forget(key);
    return KeyEventResult.handled;
  }
}

/// Resolution and measurement share the same base font and apply the
/// client's accessibility scaler exactly once, including in modal routes.
TextStyle _tvMenuText(BuildContext context) {
  final theme=Theme.of(context);
  final settings=context.dependOnInheritedWidgetOfExactType<_TvAppearance>();
  final base=settings?.menuText??theme.listTileTheme.titleTextStyle??theme.textTheme.titleMedium??const TextStyle();
  return base.copyWith(fontSize:base.fontSize??19,color:_tvInk);
}

double _tvMenuUnit(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(_tvMenuText(context).fontSize!);

// TitleLarge and TitleMedium are independent preferences. A dialog title
// must remain at least as large as its choices, even under a local Theme.
TextStyle _tvMenuHeading(BuildContext context) {
  final menu=_tvMenuText(context);
  final size=Theme.of(context).textTheme.titleLarge?.fontSize??menu.fontSize!;
  return menu.copyWith(fontSize:math.max(size,menu.fontSize!),fontWeight:FontWeight.bold);
}

TextStyle _tvMenuDetail(BuildContext context) =>
    _tvMenuText(context).copyWith(color:_tvSoft,fontWeight:FontWeight.w400);

/// One label style for all settings levels. Selection and focus are independent.
class _TvRow extends StatefulWidget {
  const _TvRow(
    this.label,
    this.act, {
    super.key,
    this.icon,
    this.compact = false,
    this.held,
    this.leading,
    this.value,
    this.description,
    this.autofocus = false,
    this.firstInPane = false,
    this.enabled = true,
    this.selected = false,
    this.toggled,
    this.translate=false,
    this.wrapTitle=false,
    this.focus,
  });
  final String label;
  final IconData? icon;
  final bool compact;
  final Widget? leading;
  final String? value;
  // Optional body for a focusable reading row. External text stays literal.
  final String? description;
  final bool autofocus, selected, firstInPane, enabled;
  // Opt in only for application labels. Never look up room names or log text.
  final bool translate;
  // Pretranslated settings can opt in too. Keep external titles and
  // diagnostic payloads bounded unless the caller knows this is a menu.
  final bool wrapTitle;
  final bool? toggled;
  final VoidCallback act;
  final VoidCallback? held;
  final FocusNode? focus;
  @override
  State<_TvRow> createState() => _TvRowState();
}

class _TvRowState extends State<_TvRow> {
  bool focused = false;
  Timer? _hold;
  PhysicalKeyboardKey? _heldKey;

  void _cancelHold() {
    _hold?.cancel();
    _hold = null;
    _heldKey = null;
  }

  @override
  void didUpdateWidget(_TvRow old) {
    super.didUpdateWidget(old);
    if (focused && (widget.compact!=old.compact || widget.label!=old.label ||
        widget.wrapTitle && (widget.value!=old.value || widget.description!=old.description) ||
        widget.firstInPane!=old.firstInPane)) {
      _reveal(first:widget.firstInPane);
    }
    if (!widget.enabled || widget.held == null || widget.label != old.label) {
      _cancelHold();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // A language, font or viewport change can move a row without changing
    // the primary focus. Re-align it after the new wrapping has settled.
    if (focused && (widget.translate || widget.wrapTitle)) _reveal(first:widget.firstInPane);
  }

  @override
  void dispose() {
    _cancelHold();
    super.dispose();
  }

  // Adding a sibling above the current row can move its focus ring out
  // of view without a focus change. Scroll only the affected viewport,
  // by the minimum distance, and leave oversized rows to _scrollTitle.
  static bool keepVisible(ScrollMetricsNotification change) {
    if (change.metrics.axis != Axis.vertical) return false;
    final owner = FocusManager.instance.primaryFocus?.context;
    if (owner == null || !owner.mounted) return false;
    final state = owner.findAncestorStateOfType<_TvRowState>();
    if (state == null || !state.mounted || !state.focused ||
        ModalRoute.isCurrentOf(state.context) != true) return false;
    final scroll = Scrollable.maybeOf(state.context, axis: Axis.vertical);
    if (scroll == null || scroll.notificationContext != change.context ||
        scroll.position.isScrollingNotifier.value) return false;
    final row = state.context.findRenderObject();
    final view = scroll.context.findRenderObject();
    final height = scroll.position.viewportDimension;
    if (row is! RenderBox || !row.attached || !row.hasSize || row.size.height > height ||
        view is! RenderBox || !view.attached) return false;
    final top = row.localToGlobal(Offset.zero, ancestor: view).dy;
    if (top.isFinite && (top < 0 || top + row.size.height > height)) {
      unawaited(scroll.position.ensureVisible(row, alignment: top < 0 ? 0 : 1));
    }
    return false;
  }

  void _reveal({bool first = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !focused || ModalRoute.isCurrentOf(context) == false) return;
      // Keep the summary above the first action visible whenever it fits.
      final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
      final row=context.findRenderObject();
      if (position!=null && position.hasViewportDimension &&
          row is RenderBox && row.hasSize && row.size.height>position.viewportDimension) {
        unawaited(Scrollable.ensureVisible(context,alignment:0));
        return;
      }
      if (first && position != null && position.hasContentDimensions &&
          position.pixels > position.minScrollExtent) {
        position.jumpTo(position.minScrollExtent);
      }
      unawaited(Scrollable.ensureVisible(context, alignment: first ? 1 : .5,
        alignmentPolicy:first ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.explicit));
    });
  }

  // A first choice can follow a long explanation or font preview. Its
  // first Up must scroll that content into view, and Down must reveal the
  // choice again before traversal can move to a different action.
  bool _scrollTitle(bool down) {
    if (!focused || !(widget.translate || widget.wrapTitle || widget.firstInPane)) return false;
    final scroll=Scrollable.maybeOf(context,axis:Axis.vertical);
    if (scroll==null) return false;
    final position=scroll.position;
    if (!position.hasContentDimensions || !position.hasViewportDimension ||
        position.axisDirection!=AxisDirection.down) return false;
    final row=context.findRenderObject(),view=scroll.context.findRenderObject();
    final height=position.viewportDimension;
    if (height<=0 || row is! RenderBox || !row.attached || !row.hasSize ||
        !widget.firstInPane && row.size.height<=height || view is! RenderBox || !view.attached) return false;
    final top=row.localToGlobal(Offset.zero,ancestor:view).dy;
    final hidden=down?top+row.size.height-height:
        widget.firstInPane?position.pixels-position.minScrollExtent:-top;
    if (!hidden.isFinite || hidden<1) return false;
    final distance=math.min(hidden,height*.8);
    final target=(position.pixels+(down?distance:-distance))
        .clamp(position.minScrollExtent,position.maxScrollExtent).toDouble();
    if ((target-position.pixels).abs()<1) return false;
    position.jumpTo(target);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final wallpaper=context.dependOnInheritedWidgetOfExactType<_TvAppearance>()?.scene!=null;
    final text=_tvMenuText(context);
    final secondary=_tvMenuDetail(context);
    final caption=widget.translate?ClientWords.of(context,widget.label):widget.label;
    final measured=_tvMenuUnit(context);
    final corners=BorderRadius.circular(10);
    final fill=focused || widget.selected ? _tvActiveColor(context) :
        wallpaper ? _tvPanel.withValues(alpha:.83) : _tvPanel;
    // Focus zoom belongs to the surface. Scaling the whole subtree also
    // changes type size, icon weight and the remote's effective target.
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
      child:Stack(children:[
        Positioned.fill(child:IgnorePointer(child:AstraFocusScale.surface(focused,
          child:DecoratedBox(decoration:BoxDecoration(color:fill,borderRadius:corners))))),
        Semantics(enabled:widget.enabled,toggled:widget.toggled,
          selected:widget.selected?true:null,
          label:widget.compact && widget.icon!=null?caption:null,child:Focus(
        skipTraversal:true,canRequestFocus:false,onKeyEvent:(_,event) {
          final key = event.logicalKey;
          final confirm = _TvConfirmRelease.keys.contains(key);
          if (event is! KeyUpEvent &&
              (confirm || key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown ||
                  key==LogicalKeyboardKey.arrowLeft || key==LogicalKeyboardKey.arrowRight) &&
              (event.synthesized || ModalRoute.isCurrentOf(context)==false)) {
            return KeyEventResult.handled;
          }
          if (widget.held != null && confirm) {
            if (event is KeyDownEvent) {
              _cancelHold();
              if (!widget.enabled) return KeyEventResult.handled;
              final physical=event.physicalKey;
              _heldKey = physical;
              _hold = Timer(const Duration(milliseconds: 550), () {
                final run = mounted && focused && widget.enabled &&
                    ModalRoute.isCurrentOf(context) != false ? widget.held : null;
                _cancelHold();
                if (run != null) {
                  _TvConfirmRelease.capture(physical);
                  run();
                }
              });
              return KeyEventResult.handled;
            }
            if (event is KeyRepeatEvent) return KeyEventResult.handled;
            if (event is KeyUpEvent) {
              final active = _heldKey == event.physicalKey;
              if (active) _cancelHold();
              if (active && !event.synthesized && mounted && focused && widget.enabled &&
                  ModalRoute.isCurrentOf(context) != false) {
                widget.act();
              }
              return KeyEventResult.handled;
            }
          }
          if (event is KeyDownEvent) _cancelHold();
          if (event is! KeyUpEvent &&
              (key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown) &&
              _scrollTitle(key==LogicalKeyboardKey.arrowDown)) return KeyEventResult.handled;
          if (widget.firstInPane && event is! KeyUpEvent &&
              key == LogicalKeyboardKey.arrowUp) {
            return KeyEventResult.handled;
          }
          if (event is KeyRepeatEvent && confirm) {
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },child:Material(
        clipBehavior: Clip.antiAlias,
        borderOnForeground:true,
        color: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: corners,
          side: BorderSide(
            color: focused ? _tvInk : Colors.transparent,
            width: 2.5,strokeAlign:BorderSide.strokeAlignInside,
          ),
        ),
        child: InkWell(
          borderRadius:corners,
          // Keep the same traversal node while an asynchronous task is busy.
          onTap: () {
            if (mounted && widget.enabled && ModalRoute.isCurrentOf(context)!=false) widget.act();
          },
          onLongPress:widget.enabled && widget.held!=null ? () {
            if (mounted && widget.enabled && ModalRoute.isCurrentOf(context)!=false) widget.held?.call();
          } : null,
          excludeFromSemantics:!widget.enabled,
          focusNode: widget.focus,
          autofocus: widget.autofocus,
          onFocusChange: (v) {
            if (!v) {
              _cancelHold();
            }
            setState(() => focused = v);
            if (v) _reveal(first:widget.firstInPane);
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight:widget.compact ? 48 : 58),
            child: widget.compact && widget.icon!=null
                ? Tooltip(message:caption,excludeFromSemantics:true,child:Center(
                    child:AstraNavGlyph(widget.icon!,size:23,color:_tvInk,selected:widget.selected)))
                : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
              child: LayoutBuilder(builder:(ctx,box) {
                final hasValue=widget.toggled==null && widget.value?.isNotEmpty==true;
                final wrap=!box.hasBoundedHeight && (widget.translate || widget.wrapTitle);
                final wrapValue=wrap && (widget.value?.length??0)<=512;
                final check=widget.selected && widget.icon==Icons.check;
                final label=Text(caption,style:widget.enabled ? text : secondary,
                    maxLines:wrap?null:2,softWrap:true,
                    overflow:wrap?TextOverflow.clip:TextOverflow.ellipsis,
                    textWidthBasis:TextWidthBasis.longestLine);
                // Wrap measures both labels inside the space that actually remains
                // after the logo, action icon and insets. Keep one font size and
                // one traversal node, including with a non-linear text scaler.
                if (widget.description case final content?) {
                  return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    label,
                    const SizedBox(height:6),
                    Text(content,maxLines:focused?12:3,overflow:TextOverflow.ellipsis,
                        style:text.copyWith(height:1.4,fontWeight:FontWeight.w400)),
                    if (hasValue) ...[
                      const SizedBox(height:6),
                      Text(widget.value!,style:secondary),
                    ],
                  ]);
                }
                final body=hasValue ? Wrap(spacing:12,runSpacing:4,
                    alignment:WrapAlignment.spaceBetween,crossAxisAlignment:WrapCrossAlignment.center,
                    children:[label,Text(widget.value!,style:secondary,
                      textWidthBasis:TextWidthBasis.longestLine,
                      maxLines:wrapValue?null:2,overflow:wrapValue?TextOverflow.clip:TextOverflow.ellipsis)]) : label;
                return Row(children:[
                  // The current choice remains marked when the user moves
                  // focus elsewhere. Sacrifice the decorative badge first.
                  if (widget.leading!=null && (!check || box.maxWidth>=measured*2+64))
                    ...[widget.leading!,const SizedBox(width:10)],
                  if (widget.icon!=null && (check?box.maxWidth>33:
                      box.maxWidth>=measured*6+(widget.toggled==null?0:40)+(widget.leading==null?0:30))) ...[
                    AstraNavGlyph(widget.icon!,size:21,color:_tvInk,selected:widget.selected),
                    const SizedBox(width:12),
                  ],
                  Expanded(child:body),
                  if (widget.toggled!=null) ...[
                    const SizedBox(width:8),
                    Icon(widget.toggled!?Icons.toggle_on:Icons.toggle_off,
                        size:32,color:widget.toggled!?_tvInk:_tvSoft),
                  ],
                ]);
              }),
            ),
          ),
        ),
        ))),
      ]),
    );
  }
}

class _TvAppearance extends InheritedWidget {
  const _TvAppearance(this.s,this.scene,this.physical,this.menuText,Widget child):super(child:child);
  // Resolve once above Navigator. A submenu's local Theme or Material
  // must not resize or reweight its rows relative to the settings rail.
  final TextStyle? menuText;
  final Services s;
  final WallpaperScene? scene;
  final bool physical;
  @override
  bool updateShouldNotify(_TvAppearance old)=>old.scene!=scene || physical!=old.physical || menuText!=old.menuText;
}

bool _compactSettingsRail(double width,double unit)=>width<700 || width*.235<unit*6.2+53;

class _TvLayout extends StatelessWidget {
  const _TvLayout(this.title,this.body,{this.railTitle,this.translate=false});
  final bool translate;
  final String title;
  final String? railTitle;
  final Widget body;
  @override
  Widget build(BuildContext context) {
    final style=context.dependOnInheritedWidgetOfExactType<_TvAppearance>();
    final scene=style?.scene;
    final palette=Theme.of(context).colorScheme;
    final size=MediaQuery.sizeOf(context);
    final safe=MediaQuery.paddingOf(context);
    final unit=_tvMenuUnit(context);
    final usable=size.width-safe.horizontal;
    final compact=usable<math.max(700.0,unit*26);
    final short=size.height-safe.vertical<math.max(410.0,unit*14);
    final text=palette.onSurface;
    final clock=MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.now(),
        alwaysUse24HourFormat:true);
    final contentWidth=usable-(compact?20:76);
    final roomForClock=contentWidth-(style?.physical==true?0:48);
    final preview=railTitle!=null && _compactSettingsRail(contentWidth,unit);
    // When the rail is icon-only this heading is the group's sole label.
    final heading=preview?railTitle!:translate?ClientWords.of(context,title):title;
    final showClock=!preview && roomForClock>=unit*11+12;
    return Scaffold(backgroundColor:palette.surface,body:Stack(fit:StackFit.expand,children:[
      if (scene!=null) ...[
        _WallpaperLayer(style!.s,scene),
        IgnorePointer(child:ColoredBox(color:palette.surface.withValues(alpha:.52))),
      ],
      SafeArea(child:Padding(
        padding:EdgeInsets.symmetric(horizontal:compact?10:38,vertical:short?5:12),
        child:Column(children:[
          Row(children:[
            if (style?.physical!=true) ExcludeFocus(child:BackButton(color:text)),
            Expanded(child:Semantics(header:true,child:Text(heading,maxLines:preview && !short?2:1,overflow:TextOverflow.ellipsis,
              style:_tvMenuHeading(context).copyWith(color:text)))),
            if (showClock) ...[
              const SizedBox(width:12),
              ConstrainedBox(constraints:BoxConstraints(maxWidth:roomForClock*.38),
                child:Text(clock,maxLines:1,overflow:TextOverflow.ellipsis,
                  style:TextStyle(color:text,fontSize:17))),
            ],
          ]),
          SizedBox(height:short?4:12),
          Expanded(child:NotificationListener<ScrollMetricsNotification>(
            onNotification:_TvRowState.keepVisible,child:FocusTraversalGroup(child:body))),
          if (!short) Padding(padding:const EdgeInsets.only(top:12),
            child:AstraText('方向键移动 · 确认打开或切换 · 返回上一级',
              maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:text,fontSize:15))),
        ]))),
    ]));
  }
}

/// Keep navigation on the TV stack. The host owns the file pickers, preview,
/// merge confirmation and export code used by every form factor.
Future<void> _tvTransfer(BuildContext context,Services s) async {
  if (!s.recorder.owner) {
    notice(context,'请在主窗口管理备份和同步');
    return;
  }
  await Navigator.of(context,rootNavigator:true).pushNamed<void>('/backup');
}

Widget _backupPage(Services s) {
  bool busy=false;
  return StatefulBuilder(builder:(ctx,redraw) {
    final tv=s.televisionLayout;
    Future<void> open(int index) async {
      if (busy || !s.recorder.owner || ModalRoute.isCurrentOf(ctx)!=true) return;
      redraw(()=>busy=true);
      try {
        await s.transferItem(ctx,index);
      } finally {
        if (ctx.mounted) redraw(()=>busy=false);
      }
    }
    Widget entry(int index,String label) {
      final icon=switch(index) {
        0 || 1 || 8=>Icons.file_open_outlined,
        5=>Icons.cloud_outlined,
        6=>Icons.devices,
        7=>Icons.folder_outlined,
        _=>Icons.file_download_outlined,
      };
      if (tv) return _TvRow(label,()=>open(index),translate:true,enabled:!busy,
          autofocus:index==0,firstInPane:index==0,icon:icon);
      return ListTile(title:AstraText(label),leading:Icon(icon),enabled:!busy,
          onTap:busy?null:()=>open(index));
    }
    return _systemPanel(ctx,tv,ClientWords.of(ctx,'备份与恢复'),[
      for (final option in transferOptions.indexed) entry(option.$1,option.$2),
      if (s.desktop!=null && !tv) entry(8,'选择旧版资料目录'),
      if (busy) const LinearProgressIndicator(),
      Padding(padding:const EdgeInsets.all(12),
        child:AstraText('导入时先查看预览，再选择合并范围。',style:tv?const TextStyle(color:_tvSoft):null)),
    ]);
  });
}

Future<void> _tvAbout(BuildContext context,Services s) async {
  await Navigator.of(context,rootNavigator:true).pushNamed<void>('/about');
}

Widget _aboutPage(Services s) {
  final tv=s.televisionLayout;
  final installed=s.releases.installed().then<ReleaseNumber?>((v)=>v,onError:(Object _)=>null);
  return StatefulBuilder(builder:(ctx,refresh) {
      final auto=s.library.preference('enableAutoCheckUpdate')!=false;
      return _systemPanel(ctx,tv,ClientWords.of(ctx,'关于 PureLive'),[
        Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:16),
          child:Row(children:[
            Image.asset('assets/brand.png',package:'purelive_astra_ui',width:64,height:64,
                excludeFromSemantics:true),
            const SizedBox(width:12),
            Expanded(child:FutureBuilder<ReleaseNumber?>(
              future:installed,builder:(_,snapshot)=>Text(
                'PureLive Astra  '+(snapshot.data?.label??''),
                style:_tvMenuHeading(ctx).copyWith(color:Theme.of(ctx).colorScheme.onSurface)))),
          ])),
        _systemLine(tv,'在线更新',() async {
          await _versions(ctx,s);
          if (ctx.mounted) refresh(() {});
        },first:true,icon:Icons.system_update_alt),
        _systemLine(tv,'自动检查更新',(){
          s.library.setPreference('enableAutoCheckUpdate',!auto);
          refresh(() {});
        },toggle:auto,icon:Icons.update),
        _systemLine(tv,'版本历史',()=>_versions(ctx,s,history:true),icon:AstraIcons.recent),
        _systemLine(tv,'项目主页',()=>_visitRelease(ctx,s,Uri.parse('https://github.com/wzgrx/PureLive')),
          icon:Icons.open_in_new),
        _systemLine(tv,'开源许可',()=>showLicensePage(context:ctx,applicationName:'PureLive Astra',
          useRootNavigator:false),icon:Icons.article_outlined),
      ]);
    });
}

class _TvSettings extends StatefulWidget {
  const _TvSettings(this.services,this.work,this.timer,this.pickTheme,this.paging,this.onUpdate,
      {this.showChat=false});
  final bool showChat;
  final Future<void> Function(BuildContext) paging;
  final FollowWork work;
  final Future<void> Function(BuildContext) pickTheme;
  final _ExitCountdown timer;
  final Services services;
  final VoidCallback onUpdate;
  @override
  State<_TvSettings> createState() => _TvSettingsState();
}

class _TvSettingsState extends State<_TvSettings> {
  Services get s => widget.services;
  Library get store => s.library;
  final groups = const [
    (AstraIcons.area, '外观与界面'),
    (Icons.push_pin_outlined, '导航与平台'),
    (Icons.play_circle_outline, '播放与声音'),
    (AstraIcons.dan, '弹幕设置'),
    (Icons.sync, '备份与同步'),
    (Icons.info_outline, '系统与诊断'),
  ];
  final first = FocusNode();
  final recordRow=FocusNode(debugLabel:'电视录制设置');
  final rail = List.generate(6, (_) => FocusNode());
  // Directional search must not jump diagonally into the rail at the end
  // of a short list. Tab can still leave the pane, Left and Back return
  // explicitly to the selected group.
  final _actions=FocusScopeNode(debugLabel:'电视设置内容',
      directionalTraversalEdgeBehavior:TraversalEdgeBehavior.stop,
      traversalEdgeBehavior:TraversalEdgeBehavior.parentScope);
  final _lastAction = <int, FocusNode>{};
  final _lastRow=<int,Object>{};
  bool _inActions=false;
  late final _back=_TvPaneBack(_returnToGroup);
  int _focusIntent=0;
  int? _entering;
  late int selected=widget.showChat?3:0;
  late int _highlighted=selected;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _back.bind(ModalRoute.of(context));
  }

  @override
  void initState() {
    super.initState();
    // In the collapsed rail the header is the only visible group name.
    // Preview it on focus without switching the pane until OK or Right.
    for (final (index,node) in rail.indexed) {
      node.addListener(() {
        if (!mounted || !node.hasFocus) return;
        // Up/Down can move away while a previous right press still waits
        // for the new section to be laid out. The latest rail choice wins.
        if (_entering!=null && selected!=index) _releasePane();
        if (_highlighted!=index) setState(()=>_highlighted=index);
      });
    }
  }

  void _rememberAction() {
    if (!mounted || !_inActions) return;
    final action=FocusManager.instance.primaryFocus;
    final owner=action?.context;
    if (action==null || owner==null || !owner.mounted || rail.contains(action) ||
        ModalRoute.of(owner)!=ModalRoute.of(context)) return;
    _lastAction[selected]=action;
    final row=owner.findAncestorWidgetOfExactType<_TvRow>();
    if (row==null) {
      _lastRow.remove(selected);
    } else {
      _lastRow[selected]=row.key??row.label;
    }
  }

  FocusNode _actionFor(int index) {
    final previous=_lastAction[index];
    if (previous!=null && previous.context?.mounted==true && previous.canRequestFocus &&
        previous.ancestors.contains(_actions)) return previous;
    // A different section replaces the scroll view and its internal InkWell
    // nodes. Match a recreated row only inside this pane and only if unique.
    final identity=_lastRow[index];
    if (identity==null) return first;
    FocusNode? match;
    for (final node in _actions.traversalDescendants) {
      final owner=node.context;
      if (owner==null || !owner.mounted || !node.canRequestFocus) continue;
      final row=owner.findAncestorWidgetOfExactType<_TvRow>();
      if (row==null || (row.key??row.label)!=identity) continue;
      if (match!=null) return first;
      match=node;
    }
    return match??first;
  }

  void _releasePane() {
    _focusIntent++;
    _entering=null;
    _back.canPopNotifier.value=true;
    if (_inActions) setState(()=>_inActions=false);
  }

  void _returnToGroup() {
    if (!mounted) return;
    if (_entering==null) _rememberAction();
    _releasePane();
    rail[selected].requestFocus();
  }
  bool _choosing = false;
  @override
  void dispose() {
    _back.dispose();
    first.dispose();
    recordRow.dispose();
    _actions.dispose();
    for (final n in rail) {
      n.dispose();
    }
    super.dispose();
  }

  void _restoreFocus(FocusNode? target) {
    if (!_inActions) return;
    final intent=_focusIntent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || intent!=_focusIntent || !_inActions || !s.televisionLayout ||
          ModalRoute.isCurrentOf(context) != true) return;
      if (_actions.hasFocus && target!=null && !target.hasFocus) return;
      final row=target?.context;
      if (target != null && row!=null && row.mounted && target.canRequestFocus) {
        target.requestFocus();
        // Changing text scale can move a still-focused row outside the
        // viewport without causing another onFocusChange notification.
        unawaited(Scrollable.ensureVisible(row,alignment:.5));
      } else if (FocusManager.instance.primaryFocus == null && first.context != null) {
        first.requestFocus();
      }
    });
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    widget.onUpdate();
  }

  Future<void> choose(
    String title,
    List<(String, String)> options,
    String key,
    String initial,
  ) async {
    if (_choosing) return;
    _choosing = true;
    final origin = FocusManager.instance.primaryFocus;
    try {
      final current = store.preference(key) as String? ?? initial;
      if (key == 'defaultSource') {
        final sites = _SiteOrder(s).visible.where((site) => options.any((o) => o.$1 == site.id)).toList();
        final choice = await _tvSources(context,sites,current,title:ClientWords.of(context,title));
        if (choice != null && mounted) {
          store.setPreference(key,choice);
          changed();
        }
        return;
      }
      final selectedIndex=options.indexWhere((entry)=>entry.$1==current);
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(18),
          backgroundColor: const Color(0xff151b28),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 570),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(ClientWords.of(ctx,title),style:_tvMenuHeading(ctx)),
                  if (key=='uiMode') Padding(padding:const EdgeInsets.only(top:10),child:AstraText(
                    '方向键移动，确认键选择，返回键取消。需要恢复时在此处选择「自动识别」。',
                    style:_tvMenuDetail(ctx))),
                  const SizedBox(height:14),
                  // These finite choices must all be mounted so the current
                  // row can request focus even when it starts below the fold.
                  for (final (i,option) in options.indexed)
                    _TvRow(
                      option.$2,
                      () => Navigator.pop(ctx,option.$1),translate:true,
                      selected:current==option.$1,
                      leading:current==option.$1?const Icon(Icons.check,color:_tvInk,size:21):null,
                      firstInPane:i==0,
                      autofocus:i==(selectedIndex<0?0:selectedIndex),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      if (choice != null && mounted) {
        store.setPreference(key, choice);
        changed();
      }
    } finally {
      _choosing = false;
      _restoreFocus(origin);
    }
  }

  Widget toggle(String key, String label, bool fallback, {bool top = false}) {
    final checked = store.preference(key) as bool? ?? fallback;
    return _TvRow(
      label,
      () {
        store.setPreference(key, !checked);
        if (const {'hardware','useHardStopOnExit','tvNativeSurfaceView'}.contains(key)) s.discardStandby();
        changed();
      },
      key:ValueKey(key),translate:true,toggled:checked,
      focus: top ? first : null,
    );
  }

  int get _scale=>(_metric(store,'textScaleFactor')*100).round();
  String _scalePercent()=>_scale.toString()+'%';

  Future<void> _readingSize() async {
    if (_choosing) return;
    _choosing = true;
    final origin = FocusManager.instance.primaryFocus;
    try {
      final current=_scale;
      final options={for (int i=50;i<=200;i+=5) i,current}.toList()..sort();
      final answer=await _systemChoice(context,true,ClientWords.of(context,'文字大小'),
        [for (final n in options) n.toString()+'%'+(n==100?' · '+ClientWords.of(context,'默认'):'')],
        selected:options.indexOf(current),info:ClientWords.of(context,'跟随系统无障碍缩放，调整后同时用于所有菜单。'));
      if (!mounted || answer==null || current==options[answer]) return;
      store.setPreference('textScaleFactor',options[answer]/100);
      changed();
    } finally {
      _choosing = false;
      _restoreFocus(origin);
    }
  }

  List<Widget> lines() {
    switch (selected) {
      case 0:
        return [
          _TvRow('界面模式',() async {
            await choose('界面模式',[for (final entry in _layoutNames.entries) (entry.key,entry.value)],
              'uiMode',store.interfaceChoice);
            if (mounted && !s.televisionLayout) Navigator.pop(context);
          },translate:true,value:ClientWords.of(context,_layoutNames[store.interfaceChoice]??'自动识别'),focus:first),
          _TvRow('语言',() async {
            if (await _chooseLanguage(context,store,true)) changed();
          },translate:true,value:_currentLanguage(context,store)),
          _TvRow('主题模式',()=>choose('主题模式',
              [for(final pair in _modes.entries) (pair.key,pair.value)],
              'themeMode',_themeChoice(store)),translate:true,value:ClientWords.of(context,_modes[_themeChoice(store)]??'跟随系统')),
          _TvRow('主题色',() async {
            await widget.pickTheme(context);
            if (mounted) changed();
          },translate:true,leading:Icon(Icons.circle,color:Theme.of(context).colorScheme.primary),
            value:store.preference('enableDynamicTheme')==true?ClientWords.of(context,'跟随系统'):
              '#'+_tint(store.preference('themeColorSwitch'),const Color(0xff2e6fe0))
                  .toARGB32().toRadixString(16).substring(2).toUpperCase()),
          _TvRow('文字大小',_readingSize,key:const ValueKey('tv-settings-size'),
              translate:true,value:_scalePercent(),icon:Icons.format_size),
          for (final overlay in [false,true])
            _TvRow(overlay?'弹幕字体':'应用字体',
              ()=>Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>_FontManager(s,overlay,changed))),
              translate:true,value:s.fonts.choices[s.fonts.selected(overlay)]??ClientWords.of(context,'系统默认')),
          toggle('reduceMotion','减少动态效果',false),
          toggle('pureBlackTheme','深色模式使用纯黑背景',false),
          toggle('showSplashPage','显示启动画面',true),
          _TvRow('加载样式',() async { if (await _activityPicker(context,s)) changed(); },translate:true,
            value:ClientWords.of(context,AstraActivityStyle.labels[AstraActivityStyle.resolve(store.preference('loadingStyle'))]!)),
          if (_displayRateFor(s).enabled) ...[
            _rateMode(context,s,true,changed),
            _matchRate(context,s,true,changed),
          ],
          toggle('tvFocusZoom','聚焦时放大',true),
          toggle('tvMenuAlwaysExpanded','侧栏始终展开',false),
          toggle('enableMultiView','显示多画面入口',true),
          _TvRow('导航显示',()=>Navigator.push(context,MaterialPageRoute<void>(
            builder:(_)=>_TvRailEditor(s,changed))),translate:true,icon:Icons.view_sidebar_outlined),
          _TvRow('背景设置', () async {
            final saved=await Navigator.push<bool>(context,MaterialPageRoute(
                builder:(_)=>_BackgroundPage(s)));
            if(saved==true) changed();
          },translate:true,key:const ValueKey('tv-settings-background')),
          _TvRow('房间卡片',() async {if (await _editCards(context,s)) changed();},translate:true,
            icon:AstraIcons.area),
        ];
      case 1:
        final order=_SiteOrder(s);
        final catalog=order.visible;
        final key=order.preferred;
        return [
          _TvRow(
            '首选直播平台',
            () => choose(
              '首选直播平台',
              [for (final row in catalog) (row.id, row.title)],
              'defaultSource',
              'bilibili',
            ),translate:true,
            focus: first,
            value:
                catalog.where((e) => e.id == key).firstOrNull?.title ?? '选择平台',
          ),
          _TvRow('分页与刷新',() async {
            await widget.paging(context);
            if (mounted) changed();
          },translate:true,icon:Icons.format_list_numbered),
          _TvRow('平台显示与排序',() async {
            await _platformList(context,s);
            changed();
          },key:const ValueKey('tv-settings-platforms'),translate:true,
            value:ClientWords.of(context,'共 {count} 个平台',args:{'count':catalog.length})),
          toggle('showUnplayableInDiscover','显示受限和轮播房间',false),
          _TvRow('观看数据与排行口径',()=>_audienceOptions(context,s,changed),translate:true),
          _TvRow('Twitch 语言筛选',()=>_twitchFilter(context,store,changed,tv:true),translate:true,
              value:_languageCaption(store,context:context)),
          _TvRow('平台账号',() => s.manageAccounts(context),translate:true,icon:Icons.manage_accounts_outlined),
          _TvRow('IPTV 设置', () async {
            await s.manageTv(context);
            changed();
          },translate:true,key:const ValueKey('tv-settings-iptv')),
          toggle('detectClipboardRooms', '识别剪贴板直播链接', false),
          if (s.recorder.owner) _ExitControl(widget.timer,tv:true,
              homeOnly:s.desktop==null && s.operatingSystem!='android'),
        ];
      case 2:
        return [
          toggle('hardware', '优先硬件解码', true, top: true),
          toggle('useHardStopOnExit','退出直播间时彻底释放播放器',false),
          toggle('bilibiliPreferRaw','B 站优先平台提供的原画源',false),
          _TvRow('播放信息显示',()=>_hudOptions(context,s),translate:true),
          if (s.recorder.owner)
            _TvRow('录制设置',_recordPreferences,translate:true,focus:recordRow,icon:AstraIcons.rec),
          ..._playbackMemory(context,store,true,changed),
          _fitControl(context,store,true,(_)=>changed()),
          toggle('globalVolumeMute','进房静音',false),
          _TvRow('全局音量增益',() async {
            const steps=[0,3,6,9,12];
            final index=await _systemChoice(context,true,ClientWords.of(context,'全局音量增益'),
                [for(final db in steps) _decibels(db)],info:ClientWords.of(context,'独立设置过增益的房间不受影响。'));
            if(!mounted || index==null) return;
            store.setPreference('volumeBoostDb',steps[index]);
            changed();
          },translate:true,value:_decibels(RoomAudio(store).globalTrim)),
          toggle('livePlayRewind','直播回退（下次进房生效）',false),
          if(s.diskRewind && store.preference('livePlayRewind')==true)
            _TvRow('单场缓存预算',() async {
              await _rewindLimit(context,s);
              changed();
            },translate:true,value:(store.preference('livePlayRewindMiB')??1024).toString()+' MiB'),
          if(s.diskRewind && store.preference('livePlayRewind')==true)
            const Padding(padding:EdgeInsets.symmetric(horizontal:18,vertical:6),
              child:AstraText('部分直播在暂停期间仍会消耗流量。',style:TextStyle(color:_tvSoft))),
          if (s.television)
            toggle('tvNativeSurfaceView', '原生视频输出（下次进房生效）', false),
          toggle('keepOn', '播放时保持屏幕常亮', true),
          toggle('autoRecover', '播放失败时自动恢复', true),
          _TvRow(
            '优先视频编码',
            () => choose(
              '优先视频编码',
              [for (final e in videoCodecs.entries) (e.key, e.value)],
              'preferredVideoCodec',
              store.playbackCodec,
            ),translate:true,
            value:videoCodecs[store.playbackCodec]!,
          ),
          toggle('mirror', '默认水平镜像', false),
          toggle('detailedLines', '显示详细线路信息', false),
          if(s.alerts!=null)
            _TvRow('开播提醒',()=>Navigator.push(context,MaterialPageRoute<void>(
                builder:(_)=>_AlertsPage(s))),translate:true,icon:Icons.notifications_active_outlined),
          if(store is TagLibrary) _TvRow('标签管理',()=>_manageLabels(context,s,widget.work),translate:true,icon:Icons.label_outline),
          _TvRow('观看计划',() => _watchPlans(context,s),translate:true,icon:Icons.event_available_outlined),
          _TvRow('自动换台与轮播',() async {
            await _autoSettings(context,s);
            if (mounted) changed();
          },translate:true,icon:AstraIcons.switchRoom),
          _TvRow('本地互动',() => _localTools(context,s),translate:true,icon:AstraIcons.localTools),
          _TvRow('弹幕屏蔽',() => Navigator.push(context,MaterialPageRoute<void>(
            builder:(_) => _Shield(s))),translate:true,icon:Icons.shield_outlined),
        ];
      case 3:
        final controls=_chatControls(context,store,changed,tv:true,initial:first);
        return [
          controls.first,
          _TvRow(
            ClientWords.of(context, '实时字幕与翻译'),
            () async {
              await _openTvTranslationMenu(context, s);
              if (mounted) changed();
            },
            icon: Icons.subtitles_outlined,
            value: _translationStatusSummary(context, _translationFor(s)),
          ),
          _TvRow(
            ClientWords.of(context, '局域网翻译主机')+' (Companion)',
            () async {
              await _openCompanionPairingPage(context, s, television: true);
              if (mounted) changed();
            },
            icon: Icons.cast_connected,
            value: _translationFor(s).companionConnectedHost ?? ClientWords.of(context, '配置局域网翻译主机'),
          ),
          _TvRow('弹幕渲染',() async {
            await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_TvChatDrawing(s)));
            if (mounted) changed();
          },translate:true,icon:AstraIcons.tune),
          ..._renderOptions(context,s,changed,tv:true),
          ...controls.skip(1),
          ..._giftRows(context,store,changed,tv:true),
          _TvRow('弹幕样式模板',() async {
            if (await _chooseLook(context,s)) changed();
          },translate:true),
          _TvRow('弹幕屏蔽',()=>Navigator.push(context,MaterialPageRoute<void>(
            builder:(_)=>_Shield(s))),translate:true,icon:Icons.shield_outlined),
          toggle('redChatPresence','小红书观众活动',false),
          toggle('youtubeShowAllChat','YouTube 显示全部聊天',false),
        ];
      case 4:
        return [
          _TvRow('播放遥控',() => s.showRemote(context),translate:true,icon:Icons.settings_remote_outlined,focus:first),
          _TvRow('我的数据与迁移',()=>Navigator.of(context,rootNavigator:true).pushNamed<void>('/mine'),translate:true,
            icon:Icons.folder_shared_outlined),
          _TvRow('批量管理关注',() async {
            if(await _organize(context,s) && mounted) changed();
          },translate:true,icon:Icons.playlist_add_check),
          _TvRow('导入与备份', () async {
            await _tvTransfer(context,s);
            changed();
          },translate:true),
        ];
      default:
        return [
          _TvRow('在线更新',()=>_versions(context,s),translate:true,focus:first,icon:Icons.system_update_alt),
          _TvRow('版本历史',()=>_versions(context,s,history:true),translate:true,icon:AstraIcons.recent),
          if (s.covers is ManagedCovers)
            _TvRow('图片缓存与刷新',()=>_cachePage(context,s,changed),translate:true,icon:Icons.storage),
          if (store is WatchJournal)
            _TvRow('观看历史上限',() async {
              if (await _historyCapacity(context,s) && mounted) changed();
            },translate:true,value:_historyLimitLabel(store,context:context),icon:AstraIcons.recent),
          _TvRow('网络与代理',()=>_networkSettings(context,s),translate:true,icon:Icons.dns_outlined),
          _TvRow('日志管理',()=>_diagnostics(context,s),translate:true,icon:Icons.receipt_long_outlined),
          _TvRow('本地配置预览',()=>_diagnostics(context,s,config:true),translate:true,icon:Icons.data_object),
          _TvRow('关于 PureLive',()=>_tvAbout(context,s),translate:true,icon:Icons.info_outline),
        ];
    }
  }

  Future<void> _recordPreferences() async {
    final group=selected,intent=_focusIntent;
    await _openRecordOptions(context,s);
    if (!mounted || group!=selected || intent!=_focusIntent) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || selected!=group || intent!=_focusIntent || !_inActions ||
          ModalRoute.isCurrentOf(context)!=true) return;
      final row=recordRow.context;
      if (row==null || !row.mounted) return;
      recordRow.requestFocus();
      unawaited(Scrollable.ensureVisible(row,alignment:.48));
    });
  }

  void _chooseGroup(int index) {
    if (!mounted || ModalRoute.isCurrentOf(context)!=true) return;
    final intent=++_focusIntent;
    _entering=intent;
    _back.canPopNotifier.value=false;
    setState(() => selected=index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _entering!=intent || _focusIntent!=intent) return;
      _entering=null;
      if (selected!=index || ModalRoute.isCurrentOf(context)!=true) {
        _releasePane();
        return;
      }
      final target=_actionFor(index);
      final row=target.context;
      if (row==null || !row.mounted || !target.canRequestFocus) {
        _returnToGroup();
        return;
      }
      target.requestFocus();
      unawaited(Scrollable.ensureVisible(row,alignment:target==first?0:.5));
    });
  }

  @override
  Widget build(BuildContext context) {
    final actions=lines();
    return _TvLayout(
    ClientWords.of(context,selected == 0 ? '设置' : groups[selected].$2),
    LayoutBuilder(builder:(ctx,box) {
      // Measure the pane inside the safe area and page padding. The frame
      // can be substantially narrower than the logical display on a TV.
      final railWidth=box.maxWidth*.235;
      final narrowRail=_compactSettingsRail(box.maxWidth,_tvMenuUnit(ctx));
      return Row(
      children: [
        SizedBox(
          width:narrowRail?64:railWidth,
          child: Focus(canRequestFocus:false,skipTraversal:true,
            onFocusChange:(inside) {
              if (mounted && inside && _inActions && _entering==null) _releasePane();
            },
            onKeyEvent:(_,e) {
            final i = rail.indexWhere((node) => node.hasFocus);
            if (i < 0 || e is KeyUpEvent) return KeyEventResult.ignored;
            if (e.synthesized) return KeyEventResult.handled;
            if (e.logicalKey==LogicalKeyboardKey.arrowLeft && _entering!=null) {
              _returnToGroup();
              return KeyEventResult.handled;
            }
            if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
              if (e is KeyDownEvent) _chooseGroup(i);
              return KeyEventResult.handled;
            }
            final key=e.logicalKey;
            if (key==LogicalKeyboardKey.arrowUp || key==LogicalKeyboardKey.arrowDown) {
              final next=i+(key==LogicalKeyboardKey.arrowDown?1:-1);
              if (next>=0 && next<rail.length) {
                if (_entering!=null) _releasePane();
                rail[next].requestFocus();
              }
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            for (final e in groups.indexed)
              _TvRow(e.$2.$2,() => _chooseGroup(e.$1),translate:true,icon:e.$2.$1,
                compact:narrowRail,
                selected:selected == e.$1,autofocus:e.$1 == selected,focus:rail[e.$1]),
          ]))),
        ),
        SizedBox(width: narrowRail ? 12 : 23),
        Expanded(
          child: FocusScope(
            node:_actions,
            onFocusChange:(inside) {
              // Preserve the active pane while a modal or a native picker has focus.
              if (mounted && inside) {
                _back.canPopNotifier.value=false;
                if (!_inActions) setState(()=>_inActions=true);
              }
            },
            onKeyEvent: (_, e) {
              if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
              if (e.logicalKey == LogicalKeyboardKey.arrowUp && first.hasFocus) {
                final target = first.context;
                if (target != null) unawaited(Scrollable.ensureVisible(target,alignment:0));
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
                _returnToGroup();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: SingleChildScrollView(key:ValueKey(selected),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:actions)),
          ),
        ),
      ],
      );
    }),railTitle:ClientWords.of(context,groups[_inActions?selected:_highlighted].$2),
  );
  }
}

/// App-hosted settings pages reuse the presentation controls without
/// depending on the client state or duplicating its theme and back policy.
abstract final class TelevisionSettings {
  static bool active(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TvAppearance>()?.s.televisionLayout == true;

  static Widget page(String title, Widget body) => _TvLayout(title,
    Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:980),child:body)));

  static Widget row(String title,VoidCallback action,{
    Key? key, String? value, IconData? icon, bool? checked, Widget? leading,
    bool first=false, bool busy=false,FocusNode? focus,bool selected=false,bool autofocus=false,
    bool translate=false,
  }) => _TvRow(title,action,key:key,icon:icon,leading:leading,value:value,toggled:checked,focus:focus,
      translate:translate,
      autofocus:first||autofocus,firstInPane:first,enabled:!busy,selected:selected,wrapTitle:true);

  static Widget rowGroup(List<Widget> rows)=>Material(color:_tvPanel,
    borderRadius:BorderRadius.circular(14),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:rows));

  // SimpleDialog requests intrinsic widths, while a TV row measures its
  // wrapping text against an actual width. Constrain the sheet first.
  static Widget options(BuildContext context,String title,List<Widget> rows,{String? hint}) =>
      Dialog(backgroundColor:_tvPanel,insetPadding:const EdgeInsets.symmetric(horizontal:24,vertical:16),
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:660),
          child:SingleChildScrollView(primary:false,padding:const EdgeInsets.all(18),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,
              mainAxisSize:MainAxisSize.min,children:[
                Semantics(header:true,child:Text(ClientWords.of(context,title),
                    style:_tvMenuHeading(context))),
                if (hint!=null) Padding(padding:const EdgeInsets.only(top:8),child:Text(
                    ClientWords.of(context,hint),style:_tvMenuDetail(context))),
                const SizedBox(height:10),
                ...rows,
                _TvRow('取消',()=>Navigator.of(context).maybePop(),translate:true,
                    autofocus:rows.isEmpty,icon:Icons.close),
              ]))));
}

class TelevisionLists extends StatelessWidget {
  const TelevisionLists({
    super.key,
    required this.items,
    required this.current,
    required this.onImport,
    required this.actions,
    this.toggles=const {},
    this.busy=false,
    required this.summary,this.counts,this.sources,this.progress,
    required this.onSelect,
    required this.onDelete,
  });
  final Map<String, String> items;
  final String? current;
  final ValueChanged<bool> onImport;
  final Map<String, VoidCallback> actions;
  final Map<String,({String label,bool active,VoidCallback flip})> toggles;
  final bool busy;
  final String summary;
  final TvSourceCounts? counts;
  final ValueNotifier<({int current,int total})?>? progress;
  final List<TvSourceEntry>? sources;
  final ValueChanged<String> onSelect, onDelete;
  @override
  Widget build(BuildContext context) {
    final unit=_tvMenuUnit(context);
    final detail=_tvMenuDetail(context).copyWith(color:Theme.of(context).colorScheme.onSurfaceVariant);
    final controls=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(counts!=null && summary.isNotEmpty)
        Padding(padding:const EdgeInsetsDirectional.fromSTEB(12,4,8,10),
          child:Semantics(liveRegion:true,child:Text(summary,style:detail))),
      _TvRow('从链接导入',()=>onImport(true),translate:true,icon:Icons.link,
          firstInPane:true,autofocus:true,enabled:!busy),
      _TvRow('从文件导入',()=>onImport(false),translate:true,enabled:!busy,icon:Icons.file_open),
      for (final e in toggles.entries)
        _TvRow(e.value.label,e.value.flip,key:ValueKey(e.key),wrapTitle:true,
            enabled:!busy,toggled:e.value.active),
      for (final e in actions.entries)
        _TvRow(e.key,e.value,enabled:!busy,key:ValueKey(e.key.split(' · ').first),wrapTitle:true),
    ]);
    final empty=Center(child:Padding(padding:const EdgeInsets.all(12),
        child:AstraText('支持 M3U 和 TXT 播放列表',style:detail)));
    final lists=items.entries.toList(growable:false);
    final catalog=sources;
    final length=catalog?.length??lists.length;
    Widget playlist(int index,{required bool separatePane,required double removeWidth}) {
      if(catalog!=null){
        final entry=catalog[index];
        return _TvSourceLine(entry,key:ValueKey((entry.guide,entry.key)),
          first:index==0 && separatePane,busy:busy,select:onSelect);
      }
      final pair=lists[index];
      final first=index==0 && separatePane;
      return Row(key:ValueKey(pair.key),children:[
        Expanded(child:_TvRow(pair.value,()=>onSelect(pair.key),
          enabled:!busy,firstInPane:first,wrapTitle:true,
          value:ClientWords.of(context,current==pair.key?'当前列表':'切换'),selected:current==pair.key)),
        SizedBox(width:removeWidth,
          child:_TvRow('移除',()=>onDelete(pair.key),translate:true,enabled:!busy,firstInPane:first)),
      ]);
    }
    return _TvLayout(ClientWords.of(context,'IPTV 设置'),LayoutBuilder(builder:(ctx,box) {
      final compact=box.maxWidth<math.max(680.0,unit*36);
      final paneWidth=compact?box.maxWidth:(box.maxWidth-20)*7/11;
      final removeWidth=math.min(paneWidth*.38,math.max(96.0,unit*2.6+48));
      final stats=counts==null?null:TvSourceSummary(counts!,busy:busy,progress:progress,television:true);
      final headerLimit=math.min(box.maxHeight*.36,box.maxHeight-64);
      final pinned=stats!=null && stats.fitsHeader(ctx,box.maxWidth,headerLimit);
      final actionsPane=Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (stats==null && summary.isNotEmpty)
          Padding(padding:const EdgeInsets.fromLTRB(6,2,6,10),child:Text(summary,style:detail)),
        if (stats!=null && !pinned) stats,
        KeyedSubtree(key:const ValueKey('tv-iptv-controls'),child:controls),
      ]);
      final surface=compact
          ?ListView.builder(primary:false,
            itemCount:1+math.max(1,length),itemBuilder:(_,i) {
              if(i==0)return actionsPane;
              if(length==0)return empty;
              return playlist(i-1,separatePane:false,removeWidth:removeWidth);
            })
          :Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Expanded(flex:4,child:SingleChildScrollView(primary:false,child:actionsPane)),
            const SizedBox(width:20),
            Expanded(flex:7,child:length==0?empty:ListView.builder(primary:false,
                itemCount:length,itemBuilder:(_,i)=>playlist(i,separatePane:true,removeWidth:removeWidth))),
          ]);
      return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if (stats!=null && pinned) stats,
        Expanded(key:const ValueKey('tv-iptv-surface'),child:surface),
      ]);
    }));
  }
}

/// Select with the D-pad, without introducing a text field or software keyboard.
/// Current selection is a check mark. Initial focus always starts in view.
Future<String?> _tvSources(BuildContext context,List<Source> choices,String current,
    {String title = '全部平台'}) => showDialog<String>(
      context:context, builder:(_)=>_TvSourcePicker(choices,current,title));

class _TvSourcePicker extends StatefulWidget {
  const _TvSourcePicker(this.sites,this.current,this.title);
  final List<Source> sites;
  final String current,title;
  @override
  State<_TvSourcePicker> createState()=>_TvSourcePickerState();
}

/// Every option is mounted (at most the catalog size). A focus node represents
/// a platform, never a grid coordinate, so a new column count is harmless.
class _TvSourcePickerState extends State<_TvSourcePicker> {
  late final _stops=List.generate(widget.sites.length+1,
      (i)=>FocusNode(debugLabel:'平台选项 '+i.toString()));
  int get _cancel=>widget.sites.length;
  int? _fromRow;
  int _columns=0;
  bool _scrollAll=false;
  int _reflow=0;

  @override
  void dispose() {
    for (final node in _stops) { node.dispose(); }
    super.dispose();
  }

  void _trackLayout(int columns,bool scrollAll) {
    if (_columns==columns && _scrollAll==scrollAll) return;
    final focused=_stops.indexWhere((node)=>node.hasFocus);
    _columns=columns;
    _scrollAll=scrollAll;
    final revision=++_reflow;
    if (focused<0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || revision!=_reflow || ModalRoute.isCurrentOf(context)!=true) return;
      final node=_stops[focused];
      final target=node.context;
      if (target==null || !target.mounted || !node.canRequestFocus) return;
      node.requestFocus();
      unawaited(Scrollable.ensureVisible(target,alignment:.5));
    });
  }

  KeyEventResult _move(FocusNode _,KeyEvent event) {
    final key=event.logicalKey;
    if (event is KeyUpEvent || !const [
      LogicalKeyboardKey.arrowLeft,LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowUp,LogicalKeyboardKey.arrowDown,
    ].contains(key)) return KeyEventResult.ignored;
    final i=_stops.indexWhere((node)=>node.hasFocus);
    if (i<0 || _columns<1) return KeyEventResult.ignored;
    int target=i;
    if (i==_cancel) {
      if (key==LogicalKeyboardKey.arrowUp && i>0) target=_fromRow??i-1;
    } else if (key==LogicalKeyboardKey.arrowLeft) {
      if (i%_columns!=0) target--;
    } else if (key==LogicalKeyboardKey.arrowRight) {
      if (i%_columns!=_columns-1 && i+1<_cancel) target++;
    } else if (key==LogicalKeyboardKey.arrowUp) {
      if (i>=_columns) target-=_columns;
    } else if ((i~/_columns+1)*_columns<_cancel) {
      target=math.min(i+_columns,_cancel-1);
    } else {
      _fromRow=i;
      target=_cancel;
    }
    if (target!=i) {
      _reflow++;
      _stops[target].requestFocus();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final unit=_tvMenuUnit(context);
    final choices=widget.sites;
    final current=widget.current;
    final active=math.max(0,choices.indexWhere((site)=>site.id==current));
    final title=Padding(padding:const EdgeInsets.fromLTRB(6,4,6,12),
      child:Text(widget.title,maxLines:2,overflow:TextOverflow.ellipsis,
        style:_tvMenuHeading(context)));
    final cancel=Padding(padding:const EdgeInsets.only(top:6),
        child:_TvRow('取消',()=>Navigator.pop(context),translate:true,
            focus:_stops[_cancel],autofocus:choices.isEmpty));
    return Dialog(insetPadding:const EdgeInsets.all(18),backgroundColor:const Color(0xff151b28),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:900,maxHeight:620),
        child:Padding(padding:const EdgeInsets.all(16),child:Focus(
          canRequestFocus:false,skipTraversal:true,onKeyEvent:_move,
          child:LayoutBuilder(builder:(_,bounds) {
            final width=math.max(0.0,bounds.maxWidth-8);
            final columns=((width+5)/math.max(194.0,unit*10.5)).floor().clamp(1,4).toInt();
            final cellWidth=(width-(columns-1)*5)/columns;
            final scrollAll=bounds.maxHeight<math.max(270.0,unit*10+100);
            _trackLayout(columns,scrollAll);
            final grid=SingleChildScrollView(primary:false,padding:const EdgeInsets.all(4),
              child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,
                children:[
                  if (scrollAll) title,
                  for (int row=0;row<choices.length;row+=columns)
                    Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      for (int i=row;i<math.min(row+columns,choices.length);i++) ...[
                        if (i!=row) const SizedBox(width:5),
                        SizedBox(width:cellWidth,child:_TvRow(choices[i].title,
                          ()=>Navigator.pop(context,choices[i].id),focus:_stops[i],
                          autofocus:i==active,selected:current==choices[i].id,firstInPane:i<columns,wrapTitle:true,
                          leading:_SiteBadge(choices[i]),icon:choices[i].id==current?Icons.check:null)),
                      ],
                    ]),
                  if (scrollAll) cancel,
                ]));
            if (scrollAll) return grid;
            return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              title,Expanded(child:grid),cancel,
            ]);
          })))));
  }
}

Future<int?> _tvThemePalette(BuildContext context,int current)=>
    _colorDraft(context,current,title:'主题色',tv:true);
