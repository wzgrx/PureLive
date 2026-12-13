import 'words.dart';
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
    required this.onBack,
    required this.onSettings,
    this.immersive = false,
    this.mixed = false,
    this.onLink,
    this.onSource,
    this.onSlotMenu,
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
    this.corner = Alignment.topLeft,
    this.autoHide = false,
    this.onFocused,
    this.onHoverBar,
    this.onSlide,
    this.onProjection,
    this.pickDisplay,
    this.projecting = false,
  });
  final bool television,autoHide,projecting;
  final Widget Function(Widget)? televisionFrame;
  final int focusRevision;
  final VoidCallback? onTools;
  final WallPlan? plan;
  final VoidCallback? onPlan,onMode,onComments,onEditSearch;
  final bool chatActive;
  final Widget? record;
  final ValueChanged<int?>? onFocused;
  final ValueChanged<bool>? onHoverBar;
  final void Function(int,bool,double)? onSlide;
  final Alignment corner;
  final VoidCallback? onProjection,pickDisplay;
  final ViewingSelection value;
  final ValueChanged<ViewingSelection> onChange;
  final Widget Function(String id, bool audible) video;
  final List<Channel> catalogue;
  final Map<String, List<String>> sources;
  final VoidCallback onBack, onSettings;
  final bool immersive, mixed, obscureLabels, vertical;
  final ValueChanged<String>? onLink, onSource;
  final ValueChanged<int>? onSlotMenu;
  @override
  State<MultiRoomPanel> createState() => _MultiRoomPanelState();
}

class _MultiRoomPanelState extends State<MultiRoomPanel> {
  ViewingSelection get v => widget.value;
  final input = TextEditingController();
  final field = FocusNode(debugLabel:'多画面搜索');
  final tiles = List.generate(9,(i) => FocusNode(debugLabel:'多画面第 $i 格'));
  int? hot;
  bool leftSlide = false;
  String? source;
  String get sound => v.sound < 0
      ? '已静音'
      : widget.mixed
      ? '多路声音'
      : '声音 · ' + (v.sound + 1).toString() + ' 号';
  String get caption =>
      (v.slots[v.active] == null ? '添加到第 ' : '更换第 ') +
      (v.active + 1).toString() +
      ' 格';
  late Map<String,Channel> catalogue=_indexChannels();
  Map<String,Channel> _indexChannels()=>{for(final item in widget.catalogue) item.id:item};
  @override
  void didUpdateWidget(MultiRoomPanel old) {
    super.didUpdateWidget(old);
    if(!identical(old.catalogue,widget.catalogue)) catalogue=_indexChannels();
    if(widget.television && (widget.focusRevision!=old.focusRevision ||
        v.full!=old.value.full || v.layout!=old.value.layout || v.count!=old.value.count ||
        old.immersive && !widget.immersive)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if(mounted && !widget.immersive && ModalRoute.of(context)?.isCurrent==true) {
          tiles[v.active].requestFocus();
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
      IconButton(tooltip: tip, icon: Icon(i), onPressed: action);
  Widget modes(bool portrait) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        if(widget.onPlan!=null)
          button(Icons.layers_outlined,'主辅叠加与画面标题',widget.onPlan!),
        for (final layout in MatrixLayout.values.where(v.supports))
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: v.layout == layout
                  ? Theme.of(context).colorScheme.secondaryContainer
                  : null,
              minimumSize: const Size(40, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: () => widget.onChange(v.changeLayout(layout)),
            child: Text(
              [
                '单画面',
                portrait ? '左右' : '左右双画面',
                portrait ? '四格' : '四宫格',
                portrait ? '叠加' : '主辅叠加',
                portrait ? '上下' : '上下双画面',
                '主次分栏',
                '纵向四格',
              ][layout.index],
            ),
          ),
      ],
    ),
  );
  Widget get soundPicker => PopupMenuButton<int>(
    tooltip: '声音来源',
    icon: Icon(v.sound < 0 ? Icons.volume_off : Icons.volume_up),
    onSelected: (slot) => widget.onChange(v.copy(sound: slot)),
    itemBuilder: (_) => [
      for (int i = 0; i < v.count; i++)
        if (v.slots[i] != null)
          PopupMenuItem(
            value: i,
            child: Text(
              (i + 1).toString() +
                  ' 号 · ' +
                  (catalogue[v.slots[i]]?.host ?? '直播间'),
            ),
          ),
      const PopupMenuItem(value: -1, child: AstraText('全部静音')),
    ],
  );
  Widget get actions => PopupMenuButton<int>(
    tooltip: '当前画面设置',
    icon: const Icon(Icons.tune),
    onSelected: (i) {
      if(i==-2) { widget.onSettings(); return; }
      widget.onChange(i<0?v.replace(null):v.swap(i));
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value:-2,child:Text('当前画面设置')),
      for (int i = 0; i < v.count; i++)
        if (i != v.active)
          PopupMenuItem(
            value: i,
            child: Text('和第 ' + (i + 1).toString() + ' 格交换'),
          ),
      if (v.slots[v.active] != null)
        const PopupMenuItem(value: -1, child: Text('移除当前画面')),
    ],
  );
  Widget get comments => button(widget.chatActive?Icons.subtitles:Icons.subtitles_off,
      '多画面弹幕',widget.onComments!);
  Widget get displayMode => button(Icons.view_quilt_outlined,'显示模式',widget.onMode!);
  Widget get expand => button(
    v.full ? Icons.fullscreen_exit : Icons.fullscreen,
    v.full ? '退出全屏' : '全屏',
    () => widget.onChange(v.copy(full: !v.full)),
  );
  Widget picker(double available) {
    final group = widget.sources.containsKey(source)
        ? source
        : widget.sources.keys.firstOrNull;
    final candidates = widget.sources[group]?.toSet() ?? <String>{};
    final query = input.text.trim().toLowerCase();
    final items = candidates.map((key)=>catalogue[key]).whereType<Channel>()
        .where(
          (c) =>
              [
                c.host,
                c.title,
                c.id,
              ].any((s) => s.toLowerCase().contains(query)),
        )
        .toList();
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
                Expanded(
                  child: Text(
                    caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                if(v.slots[v.active]!=null)
                  Flexible(child:Text(catalogue[v.slots[v.active]]?.host??'',maxLines:1,
                      overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:13))),
                if(widget.onSlotMenu!=null)
                  button(Icons.swap_horiz,'换台',()=>widget.onSlotMenu!(v.active)),
                actions,
              ],
            ),
          )),
          SizedBox(
            height:available.clamp(0,54).toDouble(),
            child:Center(child:TextField(
            focusNode:field,
            textInputAction:TextInputAction.search,
            maxLines:1,
            controller: input,
            onSubmitted: widget.onLink,
            onChanged: (_) { widget.onEditSearch?.call(); setState(() {}); },
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.search),
              hintText: '主播、标题、房间号或链接',
            ),
          ))),
          Offstage(offstage:available < 150, child:SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final name in widget.sources.keys)
                  TextButton(
                    onPressed: () {
                      setState(() {
                        source = name;
                        input.clear();
                      });
                      widget.onSource?.call(name);
                    },
                    child: Text(
                      name,
                      style: TextStyle(
                        fontWeight: group == name
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
              ],
            ),
          )),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: TextButton(
                      onPressed: () => setState(input.clear),
                      child: Text(query.isEmpty ? '暂无直播间' : '清除搜索'),
                    ),
                  )
                : ListView.builder(
                    key: ValueKey((group, query)),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final room = items[i],
                          slot = v.slots
                              .take(v.count)
                              .toList()
                              .indexOf(room.id);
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
                          input.clear();
                          widget.onChange(v.replace(room.id));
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
  WallPlan get appearance=>widget.plan??_fallbackPlan;

  Widget tile(int i) {
    final id = v.slots[i];
    final isAux = v.layout==MatrixLayout.overlay && i>0;
    final style=isAux?appearance.look(i):null;
    final corners=isAux?appearance.corners(i):BorderRadius.circular(6);
    final showCaption=!widget.immersive || appearance.keepCaption;
    return Semantics(
      selected: v.active == i,
      label: '第 ' + (i + 1).toString() + ' 格',
      button: true,
      child: LayoutBuilder(builder:(_,bounds) => GestureDetector(
        excludeFromSemantics:true,
        onVerticalDragStart:widget.onSlide == null ? null :
            (d) => leftSlide = d.localPosition.dx < bounds.maxWidth / 2,
        onVerticalDragUpdate:widget.onSlide == null ? null :
            (d) => widget.onSlide!(i,leftSlide,-d.delta.dy / bounds.maxHeight.clamp(100,900)),
        child: InkWell(
        key: ValueKey('slot-' + i.toString()),
        focusNode:tiles[i],
        autofocus:widget.television && i == v.active,
        onFocusChange:(has) {
          if (!mounted || (!has && hot != i)) return;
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
        onLongPress: widget.onSlotMenu == null
            ? null
            : () => widget.onSlotMenu!(i),
        child: Container(
          margin: EdgeInsets.all(isAux?0:2),
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            border: Border.all(
              color: !widget.immersive && hot==i ? Colors.white
                  : !widget.immersive && v.active==i ? const Color(0xff68adff)
                  : style!=null && style.border>0?style.outline(context):Colors.transparent,
              width: !widget.immersive && hot==i ? 3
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
                IgnorePointer(child: widget.video(id, v.sound == i))
              else
                const Center(
                  child: Icon(Icons.add_circle_outline, color: Colors.white),
                ),
              if (!widget.immersive && !widget.obscureLabels && style?.badge!=false &&
                  bounds.maxHeight >= 55 && bounds.maxWidth >= 50)
                Positioned(
                  top: appearance.place==LabelPlace.upperLeft ? null : 4,
                  bottom: appearance.place==LabelPlace.upperLeft ? 4 : null,
                  left: 5,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: v.active == i
                          ? const Color(0xff235bc6)
                          : Colors.black54,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        (i + 1).toString(),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              if (id!=null && showCaption && (!widget.obscureLabels || appearance.titles) &&
                  bounds.maxHeight>=36 && bounds.maxWidth>=66)
                _caption(id,i,bounds,isAux),
            ],
          ),
        ),
      ))),
    );
  }

  Widget _caption(String id,int index,BoxConstraints box,bool aux) {
    final channel=catalogue[id];
    final text=[
      if(!widget.obscureLabels) channel?.host??'第 '+(index+1).toString()+' 格',
      if(appearance.titles && channel!=null && channel.title.isNotEmpty &&
          (widget.obscureLabels || channel.host!=channel.title)) channel.title,
    ].where((part)=>part.isNotEmpty).join(' · ');
    if(text.isEmpty) return const SizedBox.shrink();
    final place=switch(appearance.place){
      LabelPlace.upperLeft=>Alignment.topLeft,LabelPlace.upperRight=>Alignment.topRight,
      LabelPlace.lowerLeft=>Alignment.bottomLeft,LabelPlace.lowerRight=>Alignment.bottomRight,
    };
    final circular=aux && appearance.look(index).shape==AuxShape.circle;
    final width=math.max(1.0,box.maxWidth*(circular ? 0.70 : aux ? 0.96 : 0.85)-8);
    return IgnorePointer(child:Align(alignment:circular?Alignment(0,place.y*.58):place,
      child:Padding(padding:const EdgeInsets.all(4),child:ConstrainedBox(
        constraints:BoxConstraints(maxWidth:width,maxHeight:math.min(36.0,box.maxHeight*.55)),
        child:DecoratedBox(decoration:BoxDecoration(color:Colors.black54,
          borderRadius:BorderRadius.circular(6)),child:Padding(
            padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
            child:Row(mainAxisSize:MainAxisSize.min,children:[
              Flexible(child:Text(text,maxLines:1,overflow:TextOverflow.ellipsis,
                style:const TextStyle(color:Colors.white,fontSize:12))),
              if(width>=86 && !widget.immersive)...[
                const SizedBox(width:5),
                Icon(v.sound==index || (widget.mixed && v.sound>=0)
                  ?Icons.volume_up:Icons.volume_off,color:Colors.white,size:15),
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
    final stacked=v.layout==MatrixLayout.vertical || v.layout==MatrixLayout.stacked;
    final split=v.layout==MatrixLayout.focus || v.layout==MatrixLayout.overlay;
    final cols=stacked || v.count==1?1:2;
    var next=index;
    if(split) {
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

  Widget wall(bool portrait) => Material(
    color: Colors.black,
    child: LayoutBuilder(
      builder: (_, c) {
        final frames=appearance.frames(c.biggest,v,vertical:widget.vertical);
        return Stack(fit:StackFit.expand,children:[
          for(final frame in frames.entries)
            Positioned.fromRect(key:ValueKey(frame.key),rect:frame.value,
              child:v.layout==MatrixLayout.overlay && frame.key!=0
                  ?Opacity(opacity:appearance.look(frame.key).opacity,child:tile(frame.key))
                  :tile(frame.key)),
        ]);
      },
    ),
  );
  Widget get projection => GestureDetector(
    onSecondaryTap:widget.pickDisplay,onLongPress:widget.pickDisplay,
    child:button(widget.projecting?Icons.stop_screen_share:Icons.connected_tv,
        widget.projecting?'结束多屏联动':'多屏联动 · 右键或长按选择屏幕',widget.onProjection!),
  );

  Widget _toolbar(double width) {
    // Keep back, title, fullscreen and settings visible. Secondary actions
    // are still available in the settings sheet below their breakpoints.
    final showComments=widget.onComments!=null && width>=282;
    final showMode=widget.onMode!=null && width>=334;
    return Row(children:[
      button(Icons.arrow_back,'返回',widget.onBack),
      const Expanded(child:AstraText('多画面',maxLines:1,overflow:TextOverflow.ellipsis)),
      if(showMode) displayMode,
      if(showComments) comments,
      if(width>=390 && widget.record!=null) widget.record!,
      if(width>=450 && widget.onProjection!=null) projection,
      if(width>=184) expand,
      button(Icons.more_vert,'多画面设置',widget.onSettings),
    ]);
  }

  Widget _fullBar(BoxConstraints c) => Material(
    color:const Color(0xe61a1e27),borderRadius:BorderRadius.circular(12),
    child:IconTheme(
      data:const IconThemeData(color:Colors.white),
      child:SingleChildScrollView(scrollDirection:Axis.horizontal,
        child:Row(mainAxisSize:MainAxisSize.min,children:[
          TextButton(
            onPressed:() => widget.onChange(v.copy(full:false)),
            style:TextButton.styleFrom(foregroundColor:Colors.white),
            child:Text(c.maxWidth < 370 ? '选台' : '第 ${v.active+1} 格选台')),
          if(c.maxWidth>=480) Text(sound,style:const TextStyle(color:Colors.white70,fontSize:12)),
          soundPicker,
          ?widget.record,
          if(widget.onComments!=null) comments,
          if(widget.onMode!=null) displayMode,
          if(widget.onPlan!=null) button(Icons.layers_outlined,'主辅叠加与画面标题',widget.onPlan!),
          if(widget.onSlotMenu != null) button(Icons.more_horiz,'更多',widget.onSettings),
          if (widget.onProjection != null) projection,
          actions,expand,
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
      final portrait = c.maxWidth < 600;
      if (v.full) {
        final pad = widget.autoHide ? 8.0 : 0.0;
        final reserve = widget.autoHide || c.maxHeight<110 ? 0.0 : 54.0;
        return Stack(fit:StackFit.expand,children:[
          Positioned.fill(
            top:widget.corner.y<0?reserve:0,bottom:widget.corner.y>0?reserve:0,
            child:AbsorbPointer(absorbing:widget.immersive,child:wall(portrait))),
          if (!widget.immersive)
            Align(alignment:widget.corner,child:Padding(padding:EdgeInsets.all(pad),child:MouseRegion(
              onEnter:(_) => widget.onHoverBar?.call(true),
              onExit:(_) => widget.onHoverBar?.call(false),
              child:_fullBar(c),
            ))),
        ]);
      }
      final editing = field.hasFocus || MediaQuery.viewInsetsOf(context).bottom > 0;
      final compact = c.maxHeight < 190 || editing && c.maxHeight < 320;
      return Column(children:[
        Offstage(offstage:compact,child:_toolbar(c.maxWidth)),
        Offstage(offstage:compact || c.maxHeight<250,
            child:Row(children:[Expanded(child:modes(portrait)),soundPicker])),
        Expanded(child:LayoutBuilder(builder:(_,body) {
          final double panelWidth = portrait ? body.maxWidth :
              (body.maxWidth*.31).clamp(286.0,398.0).toDouble();
          final height = portrait && !compact
              ? (body.maxWidth*.65).clamp(0.0,(body.maxHeight-194).clamp(0.0,body.maxHeight*.48)).toDouble()
              : portrait ? 0.0 : body.maxHeight;
          final panelHeight = portrait ? body.maxHeight-height : body.maxHeight;
          return Flex(direction:portrait?Axis.vertical:Axis.horizontal,children:[
            SizedBox(width:portrait?body.maxWidth:body.maxWidth-panelWidth,height:height,
                child:height < 1 ? const SizedBox.shrink() : wall(portrait)),
            SizedBox(width:panelWidth,height:panelHeight,child:picker(panelHeight)),
          ]);
        })),
      ]);
    })),
  );
}
