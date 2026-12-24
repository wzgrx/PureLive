import 'translation_tokens.dart';
import 'media_icons.dart';
import 'words.dart';
import 'screen_gestures.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, DragStartDetails, DragUpdateDetails;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'dart:math' as math;
part 'wall_plan.dart';

enum MatrixLayout { single, duo, grid, overlay, stacked, focus, vertical }

/// Stable room IDs are provided by the host, and include the platform ID.
@immutable
class Channel {
  const Channel(
    this.id,
    this.host,
    this.title, {
    this.preview,
    this.visiblePreview,
    this.description,
    this.live = true,
  });
  final String id, host, title;
  final String? description;
  final bool live;
  final ImageProvider? preview;
  final Widget? visiblePreview;
}

@immutable
class ViewingSelection {
  ViewingSelection({
    required List<String?> slots,
    this.layout = MatrixLayout.grid,
    this.auxiliary=3,
    this.rail=4,
    this.active = 0,
    this.sound = 0,
    this.full = false,
  }) : slots = List.unmodifiable(slots) {
    if (!const {2,4,6,9}.contains(slots.length) ||
        slots.whereType<String>().toSet().length !=
            slots.whereType<String>().length)
      throw ArgumentError('Expected distinct room IDs within the device capacity');
    if (active < 0 ||
        active >= count ||
        sound < -1 ||
        sound >= count ||
        sound >= 0 && slots[sound] == null)
      throw ArgumentError('Invalid selection or audio');
  }
  final List<String?> slots;
  final MatrixLayout layout;
  final int active, sound, auxiliary, rail;
  final bool full;
  int get count=>capacity(layout);
  int capacity(MatrixLayout mode,{int? windows,int? railCount}) => switch(mode) {
    MatrixLayout.single=>1,
    MatrixLayout.duo || MatrixLayout.stacked=>2,
    MatrixLayout.overlay=>(1+(windows??auxiliary).clamp(1,5)).clamp(2,slots.length),
    MatrixLayout.focus=>(railCount??rail).clamp(2,slots.length),
    _=>slots.length.clamp(2,4),
  };
  bool supports(MatrixLayout mode)=>slots.length>=4 ||
      {MatrixLayout.single,MatrixLayout.duo,MatrixLayout.stacked,MatrixLayout.overlay}.contains(mode);
  ViewingSelection copy({
    int? active,
    int? sound,
    int? auxiliary,
    int? rail,
    MatrixLayout? layout,
    bool? full,
    List<String?>? slots,
  }) => ViewingSelection(
    active: active ?? this.active,
    auxiliary:auxiliary??this.auxiliary,
    rail:rail??this.rail,
    sound: sound ?? this.sound,
    layout: layout ?? this.layout,
    full: full ?? this.full,
    slots: slots ?? this.slots,
  );
  ViewingSelection select(int n) =>
      copy(active: n, full: slots[n] == null ? false : full);
  ViewingSelection changeLayout(MatrixLayout value,{int? windows,int? railCount}) {
    final layout=supports(value)?value:MatrixLayout.duo;
    final size=capacity(layout,windows:windows,railCount:railCount);
    final next=layout==MatrixLayout.single && active!=0?swap(0):this;
    return next.copy(layout:layout,auxiliary:windows,rail:railCount,
      active:next.active<size?next.active:0,sound:next.sound<size?next.sound:-1);
  }

  ViewingSelection swap(int i) {
    if (i < 0 || i >= count) throw RangeError.index(i, slots);
    final next = [...slots];
    next[active] = slots[i];
    next[i] = slots[active];
    return copy(
      slots: next,
      active: i,
      sound: sound == active
          ? i
          : sound == i
          ? active
          : sound,
    );
  }

  ViewingSelection replace(String? id) {
    final next = [...slots], before = id == null ? -1 : slots.indexOf(id);
    if (before == active) return this;
    if (before >= 0) next[before] = slots[active];
    next[active] = id;
    var audio = sound;
    if (sound >= 0 && before == sound) {
      audio = active;
    } else if (sound == active && id == null) {
      audio = -1;
    } else if (sound == active && before >= 0) {
      audio = before < count ? before : -1;
    }
    return copy(slots: next, sound: audio, full: id == null ? false : full);
  }
}

/// Room decorations and live subtitles share these local exclusions.
/// The player itself always occupies the complete tile.
class WallOverlayInsets extends InheritedWidget {
  const WallOverlayInsets({super.key,required this.padding,required super.child});
  final EdgeInsets padding;

  static EdgeInsets of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WallOverlayInsets>()?.padding??EdgeInsets.zero;

  @override
  bool updateShouldNotify(WallOverlayInsets oldWidget)=>padding!=oldWidget.padding;
}

/// A controlled view. Decoder sessions, playlist data and keyboard navigation
/// across host windows stay with the owning application.
class MultiRoomPanel extends StatefulWidget {
  const MultiRoomPanel({
    super.key,
    required this.value,
    required this.onChange,
    required this.video,
    required this.sources,
    required this.catalogue,
    this.browseChannels,this.popularPage,
    required this.onBack,
    required this.onSettings,
    this.immersive = false,
    this.mixed = false,
    this.onLink,
    this.onSource,this.onSortSource,this.onExplore,this.onPick,
    this.onSlotMenu,this.retryTile,
    this.obscureLabels = false,
    this.plan,
    this.onPlan,
    this.onMode,this.onComments,this.chatActive=false,this.onEditSearch,
    this.record,
    this.vertical = false,
    this.television = false,
    this.televisionFrame,
    this.focusRevision=0,
    this.onTools,
    this.translationSlot,
    this.captionOverlay,
    this.translationEnabled=false,
    this.translationBadgeLabel,
    this.onTranslation,
    this.corner = Alignment.topLeft,
    this.autoHide = false,
    this.onFocused,this.onNavigate,this.captionHidden=false,
    this.onHoverBar,
    this.onSlide,
    this.onProjection,
    this.pickDisplay,
    this.projecting = false,this.audible,this.chooseAudio,this.onMute,this.onMix,
  });
  final bool television,autoHide,projecting;
  final bool Function(int)? audible;
  final ValueChanged<int>? chooseAudio;
  final VoidCallback? onMute,onMix;
  final Widget Function(Widget)? televisionFrame;
  final int focusRevision;
  final VoidCallback? onTools;
  final int? translationSlot;
  final bool translationEnabled;
  final String? translationBadgeLabel;
  final VoidCallback? onTranslation;
  final WallPlan? plan;
  final VoidCallback? onPlan,onMode,onComments,onEditSearch;
  final bool chatActive;
  final Widget? record;
  final ValueChanged<int?>? onFocused;
  final VoidCallback? onNavigate;
  final bool captionHidden;
  final ValueChanged<bool>? onHoverBar;
  final void Function(int,bool,double)? onSlide;
  final Alignment corner;
  final VoidCallback? onProjection,pickDisplay;
  final ViewingSelection value;
  final ValueChanged<ViewingSelection> onChange;
  final Widget Function(String id, bool audible) video;
  // Only the speech owner gets a caption layer. It can expose a transcript
  // action without making the underlying player intercept tile gestures.
  final Widget Function(String id, int slot, CaptionLayoutGeometry geometry)? captionOverlay;
  final List<Channel> catalogue;
  // A large source may expose only the placed channels in catalogue.
  // Bind the item builder to the same snapshot as its count.
  final ({int count,Channel Function(int) at,bool Function() current}) Function(String group,String query)? browseChannels;
  final Map<String, List<String>> sources;
  final VoidCallback onBack, onSettings;
  final bool immersive, mixed, obscureLabels, vertical;
  final ({String label,VoidCallback? action})? popularPage;
  final ValueChanged<String>? onLink, onSource, onSortSource, onExplore;
  final ValueChanged<int>? onSlotMenu;
  final VoidCallback? Function(int slot,String key)? retryTile;
  final void Function(String source,String key)? onPick;
  @override
  State<MultiRoomPanel> createState() => _MultiRoomPanelState();
}

// A drag belongs to one tile and one room. A different tile can accept
// another pointer without inheriting the first tile's brightness/volume side.
class _TileSlide {
  Offset? start;
  bool left = false;
  double previous = 0;
  String? room;
  VideoSwipeAxis axis = VideoSwipeAxis.pending;
  final _pointers=<int>{};
  Size? _bounds;
  bool _blocked=false;

  // Bind before the drag recognizer wins its arena. A second finger in this
  // tile cancels the whole gesture; another tile owns its own pointer set.
  VoidCallback? _held;
  void hold(Size size,VoidCallback? fallback) {
    // A screen reader can invoke the action without a pointer.
    if (_pointers.isEmpty) { fallback?.call(); return; }
    if (_blocked || _pointers.length!=1 || _bounds!=size) return;
    final action=_held;
    _held=null;
    action?.call();
  }

  void down(int pointer,String? id,Size size,{VoidCallback? action}) {
    if (!_pointers.add(pointer)) return;
    if (_pointers.length>1) { invalidate(); return; }
    _blocked=false;
    _held=action;
    room=id;
    _bounds=size;
  }

  void release(int pointer) {
    _pointers.remove(pointer);
    if (_pointers.isEmpty) { _held=null; clear(); }
  }

  void invalidate() {
    _blocked=true;
    _held=null;
    clear();
  }

  void begin(BuildContext context,DragStartDetails event,String? id,Size size) {
    if (_pointers.length!=1 || _blocked || room!=id || _bounds!=size) return;
    start=event.globalPosition;
    previous=0;
    left=event.localPosition.dx < size.width / 2;
    axis=VideoSystemEdge.at(context,event.globalPosition.dy,event.kind)==VideoSystemEdge.none
        ? VideoSwipeAxis.pending : VideoSwipeAxis.ignore;
  }

  double? move(DragUpdateDetails event,String? id,Size size) {
    final origin=start;
    if (origin==null || _blocked || axis==VideoSwipeAxis.ignore) return null;
    if (room!=id || _bounds!=size) { invalidate(); return null; }
    final shift=event.globalPosition-origin;
    if(axis==VideoSwipeAxis.pending) axis=VideoSwipeAxis.decide(shift);
    if(axis!=VideoSwipeAxis.vertical) return null;
    final delta=previous-shift.dy;
    previous=shift.dy;
    return delta==0?null:delta/size.height.clamp(100,900);
  }

  void clear() { start=null;room=null; }
}

class _MultiRoomPanelState extends State<MultiRoomPanel> {
  ViewingSelection get v => widget.value;
  final input = TextEditingController();
  final field = FocusNode(debugLabel:'多画面搜索');
  final tiles = List.generate(9,(i) => FocusNode(debugLabel:'多画面第 $i 格'));
  int? hot,_lastTile;
  int get _returnTile {
    final last=_lastTile;
    return last!=null && last>=0 && last<v.count?last:v.active;
  }
  final _slides = List.generate(9, (_) => _TileSlide());
  String? source;
  Object? _sourceMetrics;
  final _sourceWidths=<String,double>{};
  bool _audible(int slot)=>v.slots[slot]!=null && v.sound>=0 && (widget.mixed || v.sound==slot) &&
      (widget.audible?.call(slot)??true);
  bool get _hasAudio {
    for (var index=0;index<v.count;index++) {if(_audible(index)) return true;}
    return false;
  }
  String get sound=>!_hasAudio || widget.mixed
      ?ClientWords.of(context,_hasAudio?'多路声音':'已静音')
      :ClientWords.of(context,'声音 · {index} 号',args:{'index':v.sound+1});
  String get caption=>ClientWords.of(context,
      v.slots[v.active]==null?'添加到第 {index} 格':'更换第 {index} 格',args:{'index':v.active+1});
  String _slotLabel(int slot)=>ClientWords.of(context,'第 {index} 格',args:{'index':slot+1});
  late Map<String,Channel> catalogue=_indexChannels();
  Map<String,Channel> _indexChannels()=>{for(final item in widget.catalogue) item.id:item};
  @override
  void didUpdateWidget(MultiRoomPanel old) {
    super.didUpdateWidget(old);
    for (var i=0;i<old.value.count;i++) {
      if (i>=v.count || old.value.slots[i]!=v.slots[i] || old.value.layout!=v.layout ||
          old.value.full!=v.full || old.immersive!=widget.immersive) _slides[i].invalidate();
    }
    if(!identical(old.catalogue,widget.catalogue)) catalogue=_indexChannels();
    if (widget.television && (old.value.active!=v.active || (_lastTile??0)>=v.count)) {
      _lastTile=v.active;
    }
    if(widget.television && (widget.focusRevision!=old.focusRevision ||
        v.full!=old.value.full || v.layout!=old.value.layout || v.count!=old.value.count ||
        old.immersive && !widget.immersive)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted && !widget.immersive && ModalRoute.of(context)?.isCurrent==true) {
          tiles[_returnTile].requestFocus();
        }
      });
      return;
    }
    final before=hot;
    if(before!=null && before>=v.count) {
      hot=null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted && hot==null && ModalRoute.of(context)?.isCurrent==true) {
          tiles[v.active].requestFocus();
        }
      });
    }
  }
  @override
  void initState() {
    super.initState();
    field.addListener(_focusChanged);
  }

  void _focusChanged() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    field.removeListener(_focusChanged);
    field.dispose();
    for (final tile in tiles) { tile.dispose(); }
    input.dispose();
    super.dispose();
  }

  Widget button(IconData i, String tip, VoidCallback action) =>
      IconButton(tooltip:ClientWords.of(context,tip),icon:Icon(i),onPressed:action);
  Widget _layoutChoice(MatrixLayout layout, {required bool short}) {
    final title=ClientWords.of(context, switch(layout) {
      MatrixLayout.single=>'单画面',
      MatrixLayout.duo=>'左右双画面',
      MatrixLayout.grid=>'四宫格',
      MatrixLayout.overlay=>'主辅叠加',
      MatrixLayout.stacked=>'上下双画面',
      MatrixLayout.focus=>'主次分栏',
      MatrixLayout.vertical=>'1×4 竖排',
    });
    final selected=v.layout==layout;
    return Semantics(selected:selected,child:Tooltip(message:title,child:TextButton(
      key:ValueKey('wall-layout-${layout.name}'),
      style:TextButton.styleFrom(
        backgroundColor:selected?Theme.of(context).colorScheme.secondaryContainer:null,
        minimumSize:const Size(44,44),
        padding:EdgeInsets.symmetric(horizontal:short?0:8),
      ),
      onPressed:()=>widget.onChange(v.changeLayout(layout)),
      child:Text(short?const ['单屏','左右','四格','叠加','上下','主次','1×4'][layout.index]:title,
          maxLines:1,softWrap:false),
    )));
  }

  Widget get _planButton =>
      button(Icons.layers_outlined,'主辅叠加与画面标题',widget.onPlan!);

  Widget modes(bool portrait, {required bool separate}) {
    final available=MatrixLayout.values.where(v.supports);
    if(separate && MediaQuery.textScalerOf(context).scale(14)<=18) {
      return Row(children:[
        for(final layout in available) Expanded(child:_layoutChoice(layout,short:true)),
      ]);
    }
    return SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
      if(!separate && widget.onPlan!=null) _planButton,
      for(final layout in available) _layoutChoice(layout,short:portrait),
    ]));
  }

  List<Widget> _audioTools(double width) => [
    if(width>=270 && width<414 && widget.onTranslation!=null) translationButton,
    if(width>=220 && widget.onMix!=null) mixToggle,
    if(width>=220 && widget.onMute!=null) muteToggle,
    soundPicker,
  ];

  Widget get mixToggle=>Semantics(toggled:widget.mixed,child:IconButton(
    key:ValueKey(v.full?'multiview-bare-mix-audio':'multiview-mix-audio'),
    tooltip:ClientWords.of(context,'同时播放各格声音'),
    color:widget.mixed?(v.full?Colors.lightBlueAccent:Theme.of(context).colorScheme.primary):null,
    icon:Icon(widget.mixed?Icons.multitrack_audio:Icons.music_note_outlined),onPressed:widget.onMix));
  Widget get muteToggle=>IconButton(
    key:ValueKey(v.full?'multiview-bare-mute-all':'multiview-mute-all'),
    tooltip:ClientWords.of(context,_hasAudio?'全部静音':'取消静音'),
    icon:Icon(_hasAudio?Icons.volume_up_outlined:Icons.volume_off_outlined),onPressed:widget.onMute);

  // A popup can outlive a rotation, a fallback or a layout change. Its
  // selections refer to the rooms in the menu, not just their slot numbers.
  Widget get soundPicker => PopupMenuButton<(int,String?)>(
    tooltip:ClientWords.of(context,'声音来源'),
    icon:Icon(widget.onMute!=null?Icons.speaker_group_outlined:
        _hasAudio?AstraIcons.soundActive:AstraIcons.sound),
    onOpened:widget.onNavigate,onCanceled:widget.onNavigate,
    onSelected:(selection) {
      widget.onNavigate?.call();
      final (slot,id)=selection;
      if (slot>=v.count || slot>=0 && v.slots[slot]!=id) return;
      final choose=widget.chooseAudio;
      if (choose!=null) {choose(slot);} else {widget.onChange(v.copy(sound:slot));}
    },
    itemBuilder: (_) => [
      for (int i = 0; i < v.count; i++)
        if (v.slots[i] != null)
          PopupMenuItem(
            value: (i,v.slots[i]),
            child:Text(_slotLabel(i)+' · '+(catalogue[v.slots[i]]?.host??ClientWords.of(context,'直播间'))),
          ),
      const PopupMenuItem<(int,String?)>(value:(-1,null),child:AstraText('全部静音')),
    ],
  );
  Widget get actions => PopupMenuButton<(int,ViewingSelection)>(
    tooltip:ClientWords.of(context,'当前画面设置'),
    icon: const Icon(AstraIcons.adjust),
    onOpened:widget.onNavigate,onCanceled:widget.onNavigate,
    onSelected: (pick) {
      widget.onNavigate?.call();
      final (i,before)=pick;
      if (before.active!=v.active || before.slots[before.active]!=v.slots[v.active] ||
          i>=v.count || i>=0 && before.slots[i]!=v.slots[i]) return;
      if(i==-2) { widget.onSettings(); return; }
      widget.onChange(i<0?v.replace(null):v.swap(i));
    },
    itemBuilder: (_) => [
      PopupMenuItem(value:(-2,v),child:const AstraText('当前画面设置')),
      for (int i = 0; i < v.count; i++)
        if (i != v.active)
          PopupMenuItem(
            value:(i,v),
            child:Text(ClientWords.of(context,'和第 {index} 格交换',args:{'index':i+1})),
          ),
      if (v.slots[v.active] != null)
        PopupMenuItem(value:(-1,v),child:const AstraText('移除当前画面')),
    ],
  );
  String get _translationLabel {
    final slot=widget.translationSlot;
    return slot==null ? ClientWords.of(context,'实时字幕与翻译')
        : ClientWords.of(context,'实时翻译')+' · '+_slotLabel(slot);
  }

  Widget get translationButton => SizedBox.square(
    dimension: 44,
    child: IconButton(
      key: const ValueKey('multiview-translate-button'),
      tooltip: _translationLabel,
      onPressed: widget.onTranslation,
      icon: StudioTranslateIcon(
        StudioTranslateGlyph.translateCaption,
        size: 20,
        active: widget.translationSlot != null,
      ),
    ),
  );
  Widget get comments => button(widget.chatActive?AstraIcons.danActive:AstraIcons.dan,
      '多画面弹幕',widget.onComments!);
  Widget get displayMode => button(AstraIcons.grid,'显示模式',widget.onMode!);
  Widget get expand => button(
    v.full ? AstraIcons.fullActive : AstraIcons.full,
    v.full ? '退出全屏' : '全屏',
    () => widget.onChange(v.copy(full: !v.full)),
  );
  Widget _pickerTitle() {
    final host=catalogue[v.slots[v.active]]?.host??'';
    final slot=widget.translationSlot;
    final title=host.isEmpty?caption:caption+' · '+host;
    if (!widget.translationEnabled && slot==null) {
      return Row(children:[
        Expanded(child:Text(caption,maxLines:1,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontWeight:FontWeight.w600))),
        if(host.isNotEmpty) Flexible(child:Text(host,maxLines:1,
            overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13))),
      ]);
    }
    final short=slot==null?'CC —':ClientWords.of(context,'译 · {index} 号',args:{'index':slot+1});
    final audio=sound;
    final detail=audio+'   '+short;
    final text=Theme.of(context).textTheme;
    // Keep both owners independent of the highlighted replacement slot.
    // Large type gets one horizontally scrollable line within the same bar.
    final large=MediaQuery.textScalerOf(context).scale(16)>20;
    return Tooltip(message:title+' · '+detail,child:
      large?SingleChildScrollView(scrollDirection:Axis.horizontal,child:Text(
        title+'   '+detail,style:text.titleSmall,maxLines:1)):
      Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
        Flexible(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,
            style:text.titleSmall?.copyWith(fontWeight:FontWeight.w600,height:1.2))),
        Flexible(child:Row(children:[
          Flexible(child:Text(audio,maxLines:1,overflow:TextOverflow.ellipsis,
              style:text.labelMedium?.copyWith(height:1.2))),
          const SizedBox(width:8),
          Flexible(child:Text(short,maxLines:1,overflow:TextOverflow.ellipsis,
              style:text.labelMedium?.copyWith(height:1.2,color:Theme.of(context).colorScheme.primary))),
        ])),
      ]));
  }

  void _selectSource(String name) {
    if(!widget.sources.containsKey(name)) {
      if(name=='分区') widget.onExplore?.call(name);
      return;
    }
    setState(() {
      source=name;
      input.clear();
    });
    widget.onEditSearch?.call();
    widget.onSource?.call(name);
  }

  // Keep entire buttons ahead of the fixed sort and platform controls.
  // The popup exposes all sources to mouse, keyboard and touch alike.
  Widget _sourceTabs(String? group)=>LayoutBuilder(builder:(context,box) {
    final names={...widget.sources.keys,if(widget.onExplore!=null) '分区'};
    if(names.isEmpty) return const SizedBox.shrink();
    final labels={for(final name in names) name:ClientWords.of(context,name)};
    final style=Theme.of(context).textTheme.labelLarge??const TextStyle(fontSize:14);
    final direction=Directionality.of(context),scale=MediaQuery.textScalerOf(context);
    final locale=Localizations.maybeLocaleOf(context);
    final metrics=(style,direction,scale,locale);
    if(_sourceMetrics!=metrics || _sourceWidths.length>32) {
      _sourceMetrics=metrics;
      _sourceWidths.clear();
    }
    double width(String text) {
      final measure=TextPainter(textDirection:direction,maxLines:1,textScaler:scale,locale:locale,
        text:TextSpan(text:text,style:style.copyWith(fontWeight:FontWeight.bold)))..layout();
      final value=math.max(48.0,measure.width.ceilToDouble()+16);
      measure.dispose();
      return value;
    }
    final widths={for(final entry in labels.entries)
      entry.key:_sourceWidths.putIfAbsent(entry.value,()=>width(entry.value))};
    final more=widths.values.reduce((a,b)=>a+b)>box.maxWidth;
    var space=box.maxWidth-(more?48:0);
    final visible=<String>{};
    if(group!=null) {
      visible.add(group);
      space-=widths[group]!;
    }
    for(final name in names) {
      if(visible.contains(name)) continue;
      if(widths[name]!>space) break;
      visible.add(name);
      space-=widths[name]!;
    }
    Widget label(String name)=>Text(labels[name]!,maxLines:1,overflow:TextOverflow.ellipsis,
        style:style.copyWith(color:Theme.of(context).colorScheme.primary,
          fontWeight:group==name?FontWeight.bold:FontWeight.normal));
    final compact=more && (space<0 || visible.isEmpty);
    return Row(children:[
      if(!compact) for(final name in names.where(visible.contains))
        SizedBox(width:widths[name],child:Semantics(selected:group==name,child:TextButton(
          style:TextButton.styleFrom(padding:const EdgeInsets.symmetric(horizontal:6)),
          onPressed:()=>_selectSource(name),child:label(name)))),
      if(more) Flexible(child:PopupMenuButton<String>(
        tooltip:ClientWords.of(context,'更多来源'),initialValue:group,
        onSelected:_selectSource,
        itemBuilder:(_)=>[for(final name in names)
          PopupMenuItem(value:name,child:Text(labels[name]!))],
        child:SizedBox(height:48,width:compact?box.maxWidth:48,
          child:compact && group!=null?Row(children:[
            Expanded(child:label(group)),const Icon(Icons.arrow_drop_down),
          ]):const Icon(Icons.more_horiz)),
      )),
    ]);
  });

  Widget picker(double available) {
    final group = widget.sources.containsKey(source)
        ? source
        : widget.sources.keys.firstOrNull;
    final query = input.text.trim().toLowerCase();
    final list=group==null?null:widget.browseChannels?.call(group,query);
    final items=list==null
        ? (widget.sources[group]??const <String>[]).toSet()
            .map((key)=>catalogue[key]).whereType<Channel>()
            .where((c)=>query.isEmpty || c.host.toLowerCase().contains(query) ||
                c.title.toLowerCase().contains(query) || c.id.toLowerCase().contains(query))
            .toList()
        : const <Channel>[];
    final count=list?.count??items.length;
    final page=group=='热门'?widget.popularPage:null;
    final placed=v.slots.take(v.count).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Offstage(
            offstage:available < 216,
            child:SizedBox(
            height: 48,
            child: Row(
              children: [
                Expanded(child:_pickerTitle()),
                if(widget.onSlotMenu!=null)
                  button(AstraIcons.switchRoom,'换台',()=>widget.onSlotMenu!(v.active)),
                actions,
              ],
            ),
          )),
          SizedBox(
            height:available.clamp(0,54).toDouble(),
            child:Center(child:TextField(
            key:const ValueKey('multiview-picker-search'),focusNode:field,
            textInputAction:TextInputAction.search,
            maxLines:1,
            controller: input,
            onSubmitted: widget.onLink,
            onChanged: (_) { widget.onEditSearch?.call(); setState(() {}); },
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              prefixIcon: Icon(AstraIcons.search),
              hintText: '主播、标题、房间号或链接',
            ),
          ))),
          Offstage(offstage:available < 150, child:Row(children:[
            Expanded(child:_sourceTabs(group)),
            if (widget.onSortSource!=null && group!=null && const {'关注','历史记录','热门'}.contains(group))
              button(Icons.sort,ClientWords.of(context,'排序'),()=>widget.onSortSource!(group)),
            if (widget.onExplore!=null)
              button(AstraIcons.area,ClientWords.of(context,'选择平台'),
                  ()=>widget.onExplore!(group=='热门'?'热门':'分区')),
          ])),
          Expanded(
            child: count==0 && page==null
                ? Center(
                    child: TextButton(
                      onPressed: () {
                        setState(input.clear);
                        widget.onEditSearch?.call();
                      },
                      child: Text(query.isEmpty ? '暂无直播间' : '清除搜索'),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey((group, query)),
                    itemCount: count+(page==null?0:1),
                    itemBuilder: (context, i) {
                      if (page!=null && i==count) {
                        return Center(child:Wrap(alignment:WrapAlignment.center,children:[
                          if (count==0 && query.isNotEmpty)
                            TextButton(onPressed:(){
                              setState(input.clear);
                              widget.onEditSearch?.call();
                            },child:const AstraText('清除搜索')),
                          TextButton(key:const ValueKey('multiview-more'),onPressed:page.action,
                              child:AstraText(page.label)),
                        ]));
                      }
                      final room=list==null?items[i]:list.at(i);
                      final slot=placed.indexOf(room.id);
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        dense: true,
                        key: ValueKey('candidate-' + room.id),
                        selected: slot == v.active,
                        selectedTileColor: Theme.of(context)
                            .colorScheme
                            .secondaryContainer,
                        leading: room.visiblePreview!=null
                            ? SizedBox(width:64,height:36,child:room.visiblePreview)
                            : room.preview == null
                            ? const Icon(Icons.live_tv)
                            : Image(
                                image: room.preview!,
                                width: 64,
                                height: 36,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const Icon(Icons.live_tv),
                              ),
                        title: Text(
                          room.title,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                        subtitle: Text(
                          (slot < 0
                                  ? room.live
                                        ? '直播中'
                                        : '选台'
                                  : '第 ' + (slot + 1).toString() + ' 格') +
                              ' · ' +
                              (room.description ?? room.id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: Icon(
                          slot < 0
                              ? Icons.add_circle_outline
                              : slot == v.active
                              ? Icons.check_circle
                              : Icons.swap_horiz,
                        ),
                        onTap: () {
                          if (list!=null && (!list.current() || group!=(source??widget.sources.keys.firstOrNull) ||
                              input.text.trim().toLowerCase()!=query)) return;
                          if (input.text.isNotEmpty) {
                            setState(input.clear);
                            widget.onEditSearch?.call();
                          }
                          if (group!=null && widget.onPick!=null) {
                            widget.onPick!(group,room.id);
                          } else {
                            widget.onChange(v.replace(room.id));
                          }
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  late final _fallbackPlan=WallPlan();
  Map<int,Rect> _tileRects=const {};
  WallPlan get appearance=>widget.plan??_fallbackPlan;

  final _barKey=GlobalKey();
  Size? _barSize;

  Rect _floatingBar(Size size,double pad) {
    // Retain the measurement across auto-hide. Only labels depend on it,
    // so showing controls never requests a smaller native texture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final measured=_barKey.currentContext?.size;
      if (measured!=null && measured!=_barSize) setState(()=>_barSize=measured);
    });
    return widget.corner.inscribe(_barSize??Size(size.width,48),
        (Offset.zero & size).deflate(pad));
  }

  Widget tile(int i,Rect? bar) {
    final id = v.slots[i];
    final retry=id==null || widget.television?null:widget.retryTile?.call(i,id);
    final VoidCallback? held=retry??(widget.onSlotMenu==null?null:()=>widget.onSlotMenu?.call(i));
    final isAux = v.layout==MatrixLayout.overlay && i>0;
    final style=isAux?appearance.look(i):null;
    final corners=isAux?appearance.corners(i):BorderRadius.circular(6);
    final frame=_tileRects[i]!;
    final edge=style?.overlayInset(frame.size)??0.0;
    var insets=EdgeInsets.all(edge);
    if (bar!=null && frame.overlaps(bar)) {
      insets=widget.corner.y<0
          ? insets.copyWith(top:math.max(edge,bar.bottom-frame.top))
          : insets.copyWith(bottom:math.max(edge,frame.bottom-bar.top));
    }
    final audible=_audible(i);
    return Semantics(
      selected: v.active == i,
      label:_slotLabel(i),
      hint:retry==null?null:ClientWords.of(context,'长按重试'),
      value:id==null?null:ClientWords.of(context,audible?'正在出声':'已静音'),
      button: true,
      child: LayoutBuilder(builder:(_,bounds) => Listener(
        onPointerDown:(event)=>_slides[i].down(event.pointer,id,bounds.biggest,action:held),
        onPointerUp:(event)=>_slides[i].release(event.pointer),
        onPointerCancel:(event)=>_slides[i].release(event.pointer),
        onPointerPanZoomStart:(event)=>_slides[i].down(event.pointer,id,bounds.biggest),
        onPointerPanZoomEnd:(event)=>_slides[i].release(event.pointer),
        child:GestureDetector(
        excludeFromSemantics:true,
        dragStartBehavior:DragStartBehavior.down,
        onVerticalDragStart:widget.onSlide == null ? null :
            (d) => _slides[i].begin(context,d,id,bounds.biggest),
        onVerticalDragUpdate:widget.onSlide == null ? null : (d) {
          final slide=_slides[i];
          final delta=slide.move(d,id,bounds.biggest);
          if (delta!=null) widget.onSlide?.call(i,slide.left,delta);
        },
        onVerticalDragCancel:widget.onSlide == null ? null : _slides[i].clear,
        onVerticalDragEnd:widget.onSlide == null ? null : (_) => _slides[i].clear(),
        child: InkWell(
        key: ValueKey('slot-' + i.toString()),
        focusNode:tiles[i],
        autofocus:widget.television && i == _returnTile,
        onFocusChange:(has) {
          if (!mounted || (!has && hot != i)) return;
          if (has) _lastTile=i;
          setState(() => hot = has ? i : null);
          widget.onFocused?.call(hot);
        },
        onTap:() {
          if (widget.immersive) return;
          if (widget.television && widget.onSlotMenu != null) {
            widget.onSlotMenu!(i);
          } else {
            widget.onChange(v.select(i));
          }
        },
        onSecondaryTap: widget.onSlotMenu == null
            ? null
            : () => widget.onSlotMenu!(i),
        onLongPress: held==null?null:()=>_slides[i].hold(bounds.biggest,held),
        child: Container(
          margin: EdgeInsets.all(isAux?0:2),
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            border: Border.all(
              color: !widget.immersive && hot==i ? Colors.white
                  : !widget.immersive && v.active==i ? const Color(0xff68adff)
                  : style!=null && style.border>0?style.outline(context):Colors.transparent,
              width: !widget.immersive && hot==i ? (widget.television ? 2 : 3)
                  : !widget.immersive && v.active==i ? 2 : style?.border??0,
            ),
            borderRadius: corners,
          ),
          decoration: BoxDecoration(
            color: const Color(0xff101620),
            borderRadius: corners,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (id != null)
                IgnorePointer(child:WallOverlayInsets(padding:insets,child:widget.video(id,audible)))
              else
                const Center(
                  child: Icon(Icons.add_circle_outline, color: Colors.white),
                ),
              if (id!=null && widget.translationEnabled && widget.translationSlot==i &&
                  widget.captionOverlay!=null)
                LayoutBuilder(builder:(_,box) {
                  final geometry=appearance.captionFor(v.full).translationGeometry(
                    size:box.biggest,insets:insets,immersive:widget.immersive,
                    hidden:widget.captionHidden,showNames:!widget.obscureLabels,
                  );
                  return widget.captionOverlay!(id,i,geometry);
                }),
              Padding(
                padding:insets,
                child:LayoutBuilder(builder:(_,box)=>_tileLabels(i,id,audible,style,box)),
              ),
            ],
          ),
        ),
      )))),
    );
  }

  Widget _tileLabels(int i,String? id,bool audible,AuxLook? style,BoxConstraints bounds) {
    final captionStyle=appearance.captionFor(v.full);
    final topCaption=captionStyle.labelAtTop;
    final translating=id!=null && widget.translationSlot==i;
    final width=bounds.maxWidth;
    final height=bounds.maxHeight;
    final sound=audible && !widget.immersive && width>=31 && height>=30;
    // Fit the sound and translation indicators first. A slot number may
    // only use the remaining width. Its semantic label is always present.
    final available=width-10-(sound?24:0);
    final cc=translating && !widget.immersive && height>=32 && available>=24;
    final number=!widget.immersive && !widget.obscureLabels && style?.badge!=false &&
        height>=55 && width>=50 && available>=(cc?53:26);
    final badges=sound || cc || number;
    return IgnorePointer(child:Stack(fit:StackFit.expand,children:[
      if(badges)
        Positioned(left:5,right:5,top:topCaption?null:4,bottom:topCaption?4:null,
          child:Row(children:[
            if(number) DecoratedBox(
              decoration:BoxDecoration(color:v.active==i?const Color(0xff235bc6):Colors.black54,
                  borderRadius:BorderRadius.circular(5)),
              child:Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),
                child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:14,maxHeight:20),
                  child:FittedBox(fit:BoxFit.scaleDown,child:Text((i+1).toString(),
                    style:const TextStyle(fontSize:11,color:Colors.white)))))),
            if(number && cc) const SizedBox(width:3),
            if(cc) Tooltip(key:ValueKey('multiview-cc-lease-$i'),
              message:widget.translationBadgeLabel??'实时翻译',
              child:const DecoratedBox(decoration:BoxDecoration(color:Colors.black87,
                borderRadius:BorderRadius.all(Radius.circular(8))),
                child:Padding(padding:EdgeInsets.all(4),child:StudioTranslateIcon(
                  StudioTranslateGlyph.translateCaption,size:16,active:true,onVideo:true)))),
            if(sound) ...[
              const Spacer(),
              const DecoratedBox(
                key:const ValueKey('multiview-audio-badge'),
                decoration:BoxDecoration(color:Colors.black54,shape:BoxShape.circle),
                child:Padding(padding:EdgeInsets.all(3),
                  child:Icon(AstraIcons.soundActive,color:Colors.white,size:15))),
            ]
          ])),
      if(id!=null && width>=66 && height>=(badges?56:36) &&
          captionStyle.showLabel(immersive:widget.immersive,hidden:widget.captionHidden,
            showNames:!widget.obscureLabels,translating:translating,height:height))
        _caption(id,i,bounds,style!=null,badges),
    ]));
  }

  Widget _caption(String id,int index,BoxConstraints box,bool aux,bool badges) {
    final channel=catalogue[id];
    final captionStyle=appearance.captionFor(v.full);
    final text=[
      if(!widget.obscureLabels) channel?.host??_slotLabel(index),
      if(captionStyle.titles && channel!=null && channel.title.isNotEmpty &&
          (widget.obscureLabels || channel.host!=channel.title)) channel.title,
    ].where((part)=>part.isNotEmpty).join(' · ');
    if(text.isEmpty) return const SizedBox.shrink();
    final place=switch(captionStyle.place){
      LabelPlace.upperLeft=>Alignment.topLeft,LabelPlace.upperRight=>Alignment.topRight,
      LabelPlace.lowerLeft=>Alignment.bottomLeft,LabelPlace.lowerRight=>Alignment.bottomRight,
    };
    final circular=aux && appearance.look(index).shape==AuxShape.circle;
    final width=math.max(1.0,box.maxWidth*(aux ? 0.96 : 0.85)-8);
    return IgnorePointer(child:Align(alignment:circular?Alignment(0,place.y):place,
      child:Padding(padding:const EdgeInsets.all(4),child:ConstrainedBox(
        constraints:BoxConstraints(maxWidth:width,maxHeight:math.min(36.0,box.maxHeight-(badges?34:8))),
        child:DecoratedBox(decoration:BoxDecoration(color:Colors.black54,
          borderRadius:BorderRadius.circular(6)),child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              Flexible(child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Colors.white,fontSize:12))),
              if(widget.television && width>=180 && !widget.immersive)...[
                const SizedBox(width:5),
                Flexible(child:Text(ClientWords.of(context,_audible(index)?'出声':'已静音'),
                    maxLines:1,overflow:TextOverflow.ellipsis,
                    style:const TextStyle(color:Colors.white,fontSize:12,fontWeight:FontWeight.w600))),
              ],
            ])))))));
  }

  // Stacked video rectangles overlap. Spatial traversal alone cannot reach
  // every auxiliary pane, especially when one is centered on the main pane.
  KeyEventResult _navigate(FocusNode _,KeyEvent event) {
    if(widget.immersive || event is KeyUpEvent) return KeyEventResult.ignored;
    final index=tiles.indexWhere((tile)=>tile.hasFocus);
    if(index<0 || index>=v.count) return KeyEventResult.ignored;
    final key=event.logicalKey;
    final dx=key==LogicalKeyboardKey.arrowRight?1:key==LogicalKeyboardKey.arrowLeft?-1:0;
    final dy=key==LogicalKeyboardKey.arrowDown?1:key==LogicalKeyboardKey.arrowUp?-1:0;
    if(dx==0 && dy==0) return KeyEventResult.ignored;
    if(event.synthesized) return KeyEventResult.handled;
    widget.onNavigate?.call();
    final stacked=widget.vertical || v.layout==MatrixLayout.vertical || v.layout==MatrixLayout.stacked;
    final cols=stacked || v.count==1?1:2;
    var next=index;
    if(v.layout==MatrixLayout.focus) {
      next=appearance.focusNeighbour(_tileRects,index,dx,dy)??index;
    } else if(v.layout==MatrixLayout.overlay) {
      if(dx<0) next=0;
      if(dx>0) next=index==0?1:v.count;
      if(dy!=0) next=index+dy;
    } else if(dy!=0) {
      next=index+dy*cols;
    } else if(dx>0) {
      next=index%cols==cols-1?v.count:index+1;
    } else if(index%cols>0) {
      next=index-1;
    }
    if(next>=0 && next<v.count && next!=index) {
      tiles[next].requestFocus();
    } else if(dx>0 && !v.full) {
      widget.onTools?.call();
    }
    return KeyEventResult.handled;
  }

  Widget wall(bool portrait,{Rect? bar}) => Material(
    color: Colors.black,
    child: LayoutBuilder(
      builder: (_, c) {
        final frames=appearance.frames(c.biggest,v,vertical:widget.vertical);
        _tileRects=frames;
        return Stack(fit:StackFit.expand,children:[
          for(final frame in frames.entries)
            Positioned.fromRect(key:ValueKey(frame.key),rect:frame.value,
              child:v.layout==MatrixLayout.overlay && frame.key!=0
                  ?Opacity(opacity:appearance.look(frame.key).opacity,child:tile(frame.key,bar))
                  :tile(frame.key,bar)),
        ]);
      },
    ),
  );
  Widget get projection => GestureDetector(
    onSecondaryTap:widget.pickDisplay,onLongPress:widget.pickDisplay,
    child:button(widget.projecting?AstraIcons.displaysActive:AstraIcons.displays,
        widget.projecting?'结束多屏联动':'多屏联动 · 右键或长按选择屏幕',widget.onProjection!),
  );

  Widget _toolbar(double width) {
    // Reserve the selected room's recording action before secondary tools.
    // A narrow split window can be in landscape below the phone breakpoint.
    final recording=width>=152?widget.record:null;
    final showRecord=recording!=null;
    final showComments=widget.onComments!=null && width>=(showRecord?304:282);
    final showMode=widget.onMode!=null && width>=(showRecord?352:334);
    final showFull=width>=(showRecord?200:184);
    final showTranslate=widget.onTranslation!=null && width>=414;
    final titleFits=width>=48*(2+(showFull?1:0)+(showRecord?1:0)+
        (showComments?1:0)+(showMode?1:0)+(showTranslate?1:0)+(width>=450 && widget.onProjection!=null?1:0))+56;
    return Row(children:[
      button(Icons.arrow_back,'返回',widget.onBack),
      if(titleFits)
        const Expanded(child:AstraText('多画面',maxLines:1,overflow:TextOverflow.ellipsis))
      else const Spacer(),
      if(showMode) displayMode,
      if(showComments) comments,
      if(showTranslate) translationButton,
      ?recording,
      if(width>=450 && widget.onProjection!=null) projection,
      if(showFull) expand,
      button(Icons.more_vert,'多画面设置',widget.onSettings),
    ]);
  }

  Widget _fullBar(BoxConstraints c) => Material(
    key:_barKey,
    color:const Color(0xe61a1e27),borderRadius:BorderRadius.circular(12),
    child:IconTheme(
      data:const IconThemeData(color:Colors.white),
      child:Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,event) {
        if (event is! KeyUpEvent) widget.onNavigate?.call();
        return KeyEventResult.ignored;
      },child:Row(mainAxisSize:MainAxisSize.min,children:[
        Flexible(child:SingleChildScrollView(scrollDirection:Axis.horizontal,
        child:Row(mainAxisSize:MainAxisSize.min,children:[
          TextButton(
            onPressed:() => widget.onChange(v.copy(full:false)),
            style:TextButton.styleFrom(foregroundColor:Colors.white),
            child:ConstrainedBox(constraints:BoxConstraints(maxWidth:math.min(190.0,c.maxWidth*.36)),
              child:c.maxWidth<370?const AstraText('选台',maxLines:1,overflow:TextOverflow.ellipsis):
                  Text(ClientWords.of(context,'第 {index} 格换台',args:{'index':v.active+1}),
                    maxLines:1,overflow:TextOverflow.ellipsis))),
          if(widget.onTranslation!=null) translationButton,
          ?widget.record,
          if(widget.onMute!=null) muteToggle,
          if(widget.onMix!=null) mixToggle,
          soundPicker,
          if(c.maxWidth>=480) Text(sound,
              style:const TextStyle(color:Colors.white70,fontSize:12)),
          if(widget.onComments!=null) comments,
          if(widget.onMode!=null) displayMode,
          if(widget.onPlan!=null) button(Icons.layers_outlined,'主辅叠加与画面标题',widget.onPlan!),
          if(widget.onSlotMenu != null) button(Icons.more_horiz,'更多',widget.onSettings),
          if (widget.onProjection != null) projection,
          actions,
        ]))),
        // The exit remains reachable even when secondary tools have to scroll.
        expand,
      ])),
    ),
  );

  @override
  Widget build(BuildContext context) => Material(
    child:SafeArea(child:LayoutBuilder(builder:(_,c) {
      // The picker stays under the same Flex and SizedBox on both axes.
      // Never replace EditableText when IME insets reduce available height.
      if(widget.television && widget.televisionFrame!=null) {
        return widget.televisionFrame!(Focus(skipTraversal:true,canRequestFocus:false,
            onKeyEvent:_navigate,child:wall(false)));
      }
      final editing = field.hasFocus || MediaQuery.viewInsetsOf(context).bottom > 0;
      // A small landscape window can be narrower than 600. Keep the picker
      // beside the video there, without moving the editor to another subtree
      // when the keyboard reduces the body height.
      final portrait=c.maxWidth<600 && (c.maxWidth<420 || c.maxHeight>=c.maxWidth ||
          editing && MediaQuery.sizeOf(context).height>=c.maxWidth);
      if (v.full) {
        final pad = widget.autoHide ? 8.0 : 0.0;
        final reserve = widget.autoHide || c.maxHeight<110 ? 0.0 : 54.0;
        return Stack(fit:StackFit.expand,children:[
          Positioned.fill(
            top:widget.corner.y<0?reserve:0,bottom:widget.corner.y>0?reserve:0,
            child:AbsorbPointer(absorbing:widget.immersive,child:wall(portrait,
                bar:reserve==0 && !widget.immersive?_floatingBar(c.biggest,pad):null))),
          if (!widget.immersive)
            Align(alignment:widget.corner,child:Padding(padding:EdgeInsets.all(pad),child:MouseRegion(
              onEnter:(_) => widget.onHoverBar?.call(true),
              onExit:(_) => widget.onHoverBar?.call(false),
              child:_fullBar(c),
            ))),
        ]);
      }
      final compact = c.maxHeight < 190 || editing && c.maxHeight < 320;
      // Give layout selection its own row above the wall. Keep the slot
      // editor mounted when the keyboard takes back the audio row.
      final separate=portrait && !editing && c.maxHeight>=560 &&
          c.maxWidth>=44*MatrixLayout.values.where(v.supports).length;
      return Column(children:[
        Offstage(offstage:compact,child:_toolbar(c.maxWidth)),
        Offstage(offstage:compact || c.maxHeight<250,
            child:Row(children:[
              Expanded(child:modes(portrait,separate:separate)),
              if(!separate)..._audioTools(c.maxWidth),
            ])),
        Expanded(child:LayoutBuilder(builder:(_,body) {
          final double panelWidth = portrait ? body.maxWidth : body.maxWidth<600
              ? math.max(210.0,body.maxWidth*.43) :
              (body.maxWidth*.31).clamp(286.0,398.0).toDouble();
          final natural=body.maxWidth*(switch (v.layout) {
            MatrixLayout.vertical || MatrixLayout.stacked=>v.count*9/16,
            MatrixLayout.duo=>9/32,
            MatrixLayout.focus=>.85,
            _=>9/16,
          });
          final height = portrait && !compact
              ? math.min(natural,math.min(c.maxHeight*.5,math.max(body.maxHeight*.34,body.maxHeight-(separate?264:194))))
              : portrait ? 0.0 : body.maxHeight;
          final panelHeight = portrait ? body.maxHeight-height : body.maxHeight;
          final audioHeight=separate?48.0:0.0;
          return Flex(direction:portrait?Axis.vertical:Axis.horizontal,children:[
            SizedBox(width:portrait?body.maxWidth:body.maxWidth-panelWidth,height:height,
                child:height < 1 ? const SizedBox.shrink() : wall(portrait)),
            SizedBox(width:panelWidth,height:panelHeight,child:Column(children:[
              SizedBox(height:audioHeight,child:separate?Row(
                mainAxisAlignment:MainAxisAlignment.spaceEvenly,
                children:[
                  if(widget.onPlan!=null) _planButton,
                  ..._audioTools(c.maxWidth),
                ],
              ):null),
              Expanded(child:picker(panelHeight-audioHeight)),
            ])),
          ]);
        })),
      ]);
    })),
  );
}
