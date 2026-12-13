part of 'following.dart';

@immutable
class AstraCardStyle {
  const AstraCardStyle({this.compact=false,this.avatar=true,this.anchor=true,this.platform='auto',
      this.audience=true,this.replay=true,this.radius=12,this.duration=false,this.scroll='none'});
  final bool compact,avatar,anchor,audience,replay,duration;
  final double radius;
  final String platform,scroll;
  double caption(TextScaler scale,{bool? showTime}) {
    final rows=(anchor?1:0)+((showTime??duration)?1:0)+(compact?1:0);
    final height=scale.scale(14)*1.5+scale.scale(12)*1.55*rows;
    return (avatar && height<30?30.0:height)+(compact?18:16);
  }
}

class FollowRoomCard extends StatelessWidget {
  const FollowRoomCard({
    super.key,required this.room,required this.onTap,this.bulk=false,
    this.showPlatform=true,this.selected=false,this.showElapsed=false,this.scrollHost=false,
    this.style=const AstraCardStyle(),this.group='',this.onGroup,this.followed=false,this.notice,
  });
  final FollowRoom room;
  final VoidCallback onTap;
  final VoidCallback? onGroup;
  final bool showPlatform,bulk,selected,showElapsed,scrollHost,followed;
  final AstraCardStyle style;
  final String group;
  final String? notice;
  static String elapsed(Duration value) {
    final d=value.isNegative?Duration.zero:value;
    String pair(int x)=>x.toString().padLeft(2,'0');
    return [d.inHours.toString(),pair(d.inMinutes%60),pair(d.inSeconds%60)].join(':');
  }

  @override
  Widget build(BuildContext context) {
    final c=Theme.of(context).colorScheme;
    final offline=room.lane==FollowLane.offline;
    final flag=switch(room.lane) {
      FollowLane.live=>style.audience?room.audience:null,
      FollowLane.recorded=>style.replay?room.lane.title:null,
      FollowLane.offline=>room.lane.title,
    };
    final radius=BorderRadius.circular(style.radius);
    final time=(style.duration || showElapsed) && room.lane==FollowLane.live && room.elapsed!=null;
    final host=style.anchor && room.host.isNotEmpty;
    final primary=host?room.host:room.title.isEmpty?room.host:room.title;
    Widget badge(String label)=>DecoratedBox(decoration:BoxDecoration(
        color:Colors.black.withValues(alpha:.73),borderRadius:BorderRadius.circular(7)),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:6,vertical:3),
        child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis,
          style:const TextStyle(color:Colors.white,fontSize:11))));
    Widget check()=>Icon(selected?Icons.check_circle:Icons.radio_button_unchecked,
        color:selected?c.primary:style.compact?c.onSurface:Colors.white,
        size:22,shadows:style.compact?null:const [Shadow(blurRadius:6)]);
    Widget fallback()=>ColoredBox(color:c.surfaceContainerHighest,
      child:Center(child:Icon(Icons.live_tv,color:c.onSurfaceVariant)));
    Widget cover(bool platform)=>AspectRatio(aspectRatio:16/9,child:Stack(fit:StackFit.expand,children:[
      room.visibleCover??(room.cover==null?fallback():Image(image:room.cover!,fit:BoxFit.cover,
          errorBuilder:(_,_,_)=>fallback())),
      if (offline) const ColoredBox(color:Colors.black26),
      Positioned(left:5,top:5,right:5,child:Row(children:[
        Expanded(child:Align(alignment:Alignment.centerLeft,
            child:notice!=null || platform?badge(notice??room.platform):const SizedBox.shrink())),
        if (bulk) check() else if (followed) const Icon(Icons.favorite,
            semanticLabel:'已关注',color:Colors.white,size:18,shadows:[Shadow(blurRadius:6)]),
      ])),
      if (flag!=null && flag.isNotEmpty) Positioned(left:5,right:5,bottom:5,
          child:Align(alignment:Alignment.centerRight,child:badge(flag))),
    ]));
    Widget caption(double width,bool platform)=>Padding(padding:const EdgeInsets.symmetric(horizontal:9),
      child:Row(children:[
        if (style.avatar && width>=120) ...[
          SizedBox.square(dimension:28,child:room.visibleAvatar??CircleAvatar(
            radius:14,backgroundImage:room.avatar,child:room.avatar==null?const Icon(Icons.person,size:15):null)),
          const SizedBox(width:7),
        ],
        Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          _HostName(text:primary,primary:true,scroll:host && (style.scroll=='anchorName' || scrollHost)),
          if (style.anchor) Row(children:[
            Expanded(child:_HostName(text:room.title==primary?'':room.title,scroll:false)),
            if (group.isNotEmpty && (width>=210 || onGroup!=null)) Flexible(child:InkWell(
              onTap:onGroup,child:Padding(padding:const EdgeInsets.only(left:5),
                child:Text(group,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(
                  fontSize:12,height:1.5,color:onGroup==null?c.onSurfaceVariant:c.primary))))),
          ]),
          if (time) _ElapsedLabel(start:room.startedAt,elapsed:room.elapsed!,scroll:style.scroll=='duration'),
          if (style.compact) _HostName(text:[
            if (notice!=null) notice!,
            if (platform) room.platform,
            if (flag!=null && flag.isNotEmpty) flag,
            if (followed) '已关注',
          ].join(' · '),scroll:false),
        ])),
        if (bulk && style.compact) check(),
      ]));
    return Semantics(selected:selected,button:true,child:Material(
      color:selected?c.primaryContainer:c.surfaceContainerLow,
      clipBehavior:Clip.antiAlias,borderRadius:radius,child:InkWell(onTap:onTap,
        child:LayoutBuilder(builder:(_,box){
          final platform=showPlatform && room.platform.isNotEmpty && (style.platform=='always' ||
              style.platform=='auto' && box.maxWidth>=150);
          return Stack(fit:StackFit.expand,children:[
            Column(children:[
              if (!style.compact) cover(platform),
              Expanded(child:caption(box.maxWidth,platform)),
            ]),
            if (selected) IgnorePointer(child:DecoratedBox(decoration:BoxDecoration(
              borderRadius:radius,border:Border.all(color:c.primary,width:2)))),
          ]);
        }))));
  }
}

/// The optional duration field is the only element rebuilt each second.
/// No timers run when no visible card requests this field.
class _ElapsedLabel extends StatelessWidget {
  const _ElapsedLabel({required this.start,required this.elapsed,required this.scroll});
  final DateTime? start;
  final Duration elapsed;
  final bool scroll;
  static final _seconds=Stream<DateTime>.periodic(
    const Duration(seconds:1),(_)=>DateTime.now(),
  ).asBroadcastStream(onCancel:(s)=>s.pause(),onListen:(s){if(s.isPaused) s.resume();});

  @override
  Widget build(BuildContext context) {
    final at=start;
    Widget label(Duration value)=>_HostName(
        text:'已播 '+FollowRoomCard.elapsed(value),scroll:scroll,numeric:true);
    if (at==null || !TickerMode.of(context) || ModalRoute.isCurrentOf(context)==false) return label(elapsed);
    return StreamBuilder<DateTime>(stream:_seconds,builder:(_,current)=>
        label((current.data??DateTime.now()).difference(at)));
  }
}

class _HostName extends StatefulWidget {
  const _HostName({required this.text, required this.scroll,this.primary=false,this.numeric=false});
  final bool primary,numeric;
  final String text;
  final bool scroll;
  @override
  State<_HostName> createState() => _HostNameState();
}

class _HostNameState extends State<_HostName>
    with SingleTickerProviderStateMixin {
  AnimationController? _motion;
  AnimationController get controller=>_motion??=AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  @override
  void dispose() {
    _motion?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      color: widget.primary?Theme.of(context).colorScheme.onSurface:Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: widget.primary?14:12,
      fontWeight:widget.primary?FontWeight.w600:FontWeight.normal,
      fontFeatures:widget.numeric?const [FontFeature.tabularFigures()]:null,
      height: 1.5,
    );
    final direction = Directionality.of(context);
    final moving = widget.scroll && !MediaQuery.disableAnimationsOf(context);
    if (!moving) {
      _motion?.stop();
      return Text(widget.text,style:style,maxLines:1,overflow:TextOverflow.ellipsis);
    }
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: direction,
          maxLines: 1,
        )..layout();
        final overflow = painter.width - c.maxWidth;
        painter.dispose();
        if (overflow <= 0) {
          _motion?.stop();
          return Text(
            widget.text,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
        }
        if (!controller.isAnimating) controller.repeat(reverse: true);
        return ClipRect(
          child: AnimatedBuilder(
            animation: controller,
            child: Text(
              widget.text,
              style: style,
              softWrap: false,
              maxLines: 1,
            ),
            builder: (context, child) => Transform.translate(
              offset: Offset(
                -overflow *
                    Curves.easeInOut.transform(controller.value) *
                    (direction == TextDirection.ltr ? 1 : -1),
                0,
              ),
              child: SizedBox(
                height:
                    style.height! * MediaQuery.textScalerOf(context).scale(style.fontSize!),
                child: OverflowBox(
                  alignment: AlignmentDirectional.centerStart,
                  maxWidth: double.infinity,
                  child: child,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _RoomSkeleton extends StatelessWidget {
  const _RoomSkeleton({this.compact=false});
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Column(
      children: [
        if (!compact) AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(color: color),
        ),
        Expanded(
          child: Row(
            children: [
              const SizedBox(width: 9),
              CircleAvatar(radius: 14, backgroundColor: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 10,
                      child: ColoredBox(
                        color: color,
                        child: const SizedBox.expand(),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: .65,
                        child: SizedBox(
                          height: 9,
                          child: ColoredBox(
                            color: color,
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
