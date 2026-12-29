part of 'following.dart';

@immutable
class AstraCardStyle {
  const AstraCardStyle({this.compact=false,this.avatar=true,this.anchor=true,this.platform='auto',
      this.audience=true,this.replay=true,this.radius=16,this.duration=false,this.scroll='none'});
  final bool compact,avatar,anchor,audience,replay,duration;
  final double radius;
  final String platform,scroll;
  double caption(TextScaler scale,{bool? showTime}) {
    final rows=(anchor?1:0)+((showTime??duration)?1:0)+(compact?1:0);
    final height=scale.scale(14)*1.5+scale.scale(12)*1.55*rows;
    return (avatar && height<30?30.0:height)+(compact?18:16);
  }
}

/// A single bounded source label for the feed, favourites and history.
class RoomSourceLabel extends StatelessWidget {
  const RoomSourceLabel(this.text, {super.key, this.mark, this.live = false});
  final String text;
  final ImageProvider? mark;
  final bool live;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xA810141D),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0x2EFFFFFF), width: 0.5),
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(mark == null && !live ? 7 : 5.5, 2.5, 7, 2.5),
      child: LayoutBuilder(builder: (context, bounds) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (live && bounds.maxWidth >= 46) ...[
            const ExcludeSemantics(
              child: SizedBox(
                width: 6,
                height: 6,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFFF4D57),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: Color(0x99FF4D57),
                        blurRadius: 3.0,
                        spreadRadius: 0.5,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4.5),
          ],
          if (mark != null && bounds.maxWidth >= 52) ...[
            ExcludeSemantics(child: AstraSiteMark(mark!, size: 14)),
            const SizedBox(width: 4),
          ],
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 11,
                fontWeight: FontWeight.w600, height: 1.25))),
        ],
      )),
    ),
  );
}

class FollowRoomCard extends StatelessWidget {
  const FollowRoomCard({
    super.key,required this.room,required this.onTap,this.bulk=false,
    this.showPlatform=true,this.selected=false,this.showElapsed=false,this.scrollHost=false,
    this.style=const AstraCardStyle(),this.fallbackFollowers,this.group='',this.onGroup,this.followed=false,this.notice,
  });
  final FollowRoom room;
  final VoidCallback onTap;
  final VoidCallback? onGroup;
  final bool showPlatform,bulk,selected,showElapsed,scrollHost,followed;
  final AstraCardStyle style;
  final String group;
  final int? fallbackFollowers;
  final String? notice;
  static String elapsed(Duration value) {
    final d=value.isNegative?Duration.zero:value;
    String pair(int x)=>x.toString().padLeft(2,'0');
    return [d.inHours.toString(),pair(d.inMinutes%60),pair(d.inSeconds%60)].join(':');
  }

  @override
  Widget build(BuildContext context) {
    final c=Theme.of(context).colorScheme;
    final offline=room.statusKnown && room.lane==FollowLane.offline;
    final focused=AstraRoomFocus.of(context);
    final followers=fallbackFollowers;
    final audience=!style.audience?null:room.audience?.isNotEmpty==true?room.audience:
        followers==null?null:ClientWords.of(context,'粉丝 {count}',args:{'count':followers});
    final flag=room.statusLabel!=null?ClientWords.of(context,room.statusLabel!):
        !room.statusKnown?ClientWords.of(context,'状态未知'):switch(room.lane) {
      FollowLane.live=>audience,
      FollowLane.recorded=>[
        if (style.replay) ClientWords.of(context,room.channelRerun?'重播':'回放'),
        if (audience!=null) audience,
      ].join(' · '),
      FollowLane.offline=>[
        ClientWords.of(context,room.lane.title),
        if (followers!=null && audience!=null) audience,
      ].join(' · '),
    };
    final tokens = PureLiveTokens64.of(context);
    final time=room.statusKnown && (style.duration || showElapsed) && room.lane==FollowLane.live && room.elapsed!=null;
    final host=style.anchor && room.host.isNotEmpty;
    // A TV's virtual cursor only animates its own tile. An explicit field
    // selection takes priority over the default focused-title behavior.
    final active=focused!=false;
    final scrollName=style.scroll=='anchorName' || style.scroll=='none' && scrollHost;
    final scrollTitle=focused==true && style.scroll=='none' && !scrollHost;
    final primary=host?room.host:room.title.isEmpty?room.host:room.title;
    Widget badge(String label)=>DecoratedBox(decoration:BoxDecoration(
        color:const Color(0xA810141D),borderRadius:BorderRadius.circular(11),
        border:Border.all(color:const Color(0x2EFFFFFF),width:0.5)),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:7,vertical:2.5),
        child:Text(label,maxLines:1,overflow:TextOverflow.ellipsis,
          style:const TextStyle(
            color:Colors.white,
            fontSize:11,
            fontWeight:FontWeight.w600,
            height:1.2,
            fontFeatures:[FontFeature.tabularFigures()],
          ))));
    Widget check()=>Icon(selected?Icons.check_circle:Icons.radio_button_unchecked,
        color:selected?c.primary:style.compact?c.onSurface:Colors.white,
        size:22,shadows:style.compact?null:const [Shadow(blurRadius:6)]);
    Widget bell()=>Icon(Icons.notifications_active_outlined,size:16,
        semanticLabel:ClientWords.of(context,'单独开播提醒'),
        color:style.compact?c.primary:Colors.white);
    Widget fallback()=>ColoredBox(color:c.surfaceContainerHighest,
      child:Center(child:Icon(Icons.live_tv,color:c.onSurfaceVariant)));
    // Keep the follow mark out of the ellipsized metadata. Alerts and
    // bulk selection have separate semantics and do not replace it.
    Widget heart({bool compact=false}) {
      final icon=Icon(AstraIcons.heartActive,
          semanticLabel:ClientWords.of(context,'已关注'),size:compact?14:15,
          color:compact && c.brightness==Brightness.light
              ?const Color(0xffc2254e):const Color(0xffff728d));
      if (compact) return icon;
      return DecoratedBox(decoration:BoxDecoration(
          color:const Color(0xA810141D),borderRadius:BorderRadius.circular(7),
          border:Border.all(color:const Color(0x2EFFFFFF),width:0.5)),
          child:Padding(padding:const EdgeInsets.all(4),child:icon));
    }
    Widget cover(bool platform) {
      final media = room.visibleCover ??
          (room.cover == null
              ? fallback()
              : Image(
                  image: room.cover!,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => fallback(),
                ));
      return FeedCover64(
        cover: Stack(
          fit: StackFit.expand,
          children: [
            media,
            // Smooth 36% bottom optical gradient scrim for effortless pill contrast.
            const IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.46, 0.78, 1.0],
                    colors: [
                      Color(0x00000000),
                      Color(0x24000000),
                      Color(0x5C000000),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        fallback: fallback(),
        dimColor: offline ? Colors.black26 : null,
        showBottomScrim: false,
        inset: 7,
        topLeading: notice != null || platform
            ? RoomSourceLabel(
                notice ?? room.platform,
                mark: notice == null ? room.siteMark : null,
                live: notice == null && room.statusKnown && room.lane == FollowLane.live,
              )
            : null,
        topLeadingAccessory: followed ? heart() : null,
        topTrailing: bulk
            ? check()
            : room.liveAlert
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xA810141D),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0x2EFFFFFF), width: 0.5),
                    ),
                    child: Padding(padding: const EdgeInsets.all(4), child: bell()),
                  )
                : null,
        bottomTrailing: flag != null && flag.isNotEmpty ? badge(flag) : null,
      );
    }
    Widget caption(double width,bool platform)=>Padding(padding:const EdgeInsets.symmetric(horizontal:9),
      child:Row(children:[
        if (style.avatar && width>=120) ...[
          DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: tokens.isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : tokens.cardHairline,
                width: 0.8,
              ),
            ),
            child: ClipOval(
              child: SizedBox.square(
                dimension: 28,
                child: room.visibleAvatar ??
                    CircleAvatar(
                      radius: 14,
                      backgroundImage: room.avatar,
                      child: room.avatar == null
                          ? const Icon(Icons.person, size: 15)
                          : null,
                    ),
              ),
            ),
          ),
          const SizedBox(width:7),
        ],
        Expanded(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          _HostName(key:ValueKey((primary,focused)),text:primary,primary:true,
            scroll:host?active && scrollName:scrollTitle),
          if (style.anchor) Row(children:[
            Expanded(child:_HostName(key:ValueKey((room.title,focused)),
              text:room.title==primary?'':room.title,scroll:scrollTitle)),
            if (group.isNotEmpty && (width>=210 || onGroup!=null)) Flexible(child:InkWell(
              onTap:onGroup,child:Padding(padding:const EdgeInsets.only(left:5),
                child:Text(group,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(
                  fontSize:12,height:1.5,color:onGroup==null?c.onSurfaceVariant:c.primary))))),
          ]),
          if (time) _ElapsedLabel(start:room.startedAt,elapsed:room.elapsed!,scroll:active && style.scroll=='duration'),
          if (style.compact) Row(children:[
            if (followed) Padding(padding:const EdgeInsetsDirectional.only(end:4),
                child:heart(compact:true)),
            Expanded(child:_HostName(text:[
              if (notice!=null) notice!,
              if (platform) room.platform,
              if (flag!=null && flag.isNotEmpty) flag,
            ].join(' · '),scroll:false)),
          ]),
        ])),
        if (bulk && style.compact) check()
        else if (style.compact && room.liveAlert && width>=100)
          Padding(padding:const EdgeInsetsDirectional.only(start:4),child:bell()),
      ]));
    final cardShape = SurfaceScale64.squircle(
      style.radius,
      side: BorderSide(
        color: selected
            ? tokens.accent
            : tokens.cardHairline.withValues(alpha: tokens.isOled ? 0.92 : 0.86),
        width: selected ? 1.6 : tokens.borderWidth,
      ),
    );
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    Widget cardSurface = Material(
      color: selected ? tokens.accentSoft : tokens.surface,
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (_, box) {
            final platform = showPlatform &&
                room.platform.isNotEmpty &&
                (style.platform == 'always' ||
                    style.platform == 'auto' && box.maxWidth >= 150);
            return Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  children: [
                    if (!style.compact) cover(platform),
                    Expanded(child: caption(box.maxWidth, platform)),
                  ],
                ),
                if (showTopRim)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 1,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(gradient: tokens.topSpecularRim),
                      ),
                    ),
                  ),
                if (selected)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        shape: SurfaceScale64.squircle(
                          style.radius,
                          side: BorderSide(color: c.primary, width: 2),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
    if (!tokens.isDark && tokens.softShadows.isNotEmpty && !selected) {
      cardSurface = DecoratedBox(
        decoration: ShapeDecoration(
          shape: SurfaceScale64.squircle(style.radius),
          shadows: const [
            BoxShadow(
              color: Color(0x0A0D1117),
              blurRadius: 10,
              spreadRadius: -1,
              offset: Offset(0, 3),
            ),
            BoxShadow(
              color: Color(0x060D1117),
              blurRadius: 2,
              offset: Offset(0, 1),
            ),
          ],
        ),
        child: cardSurface,
      );
    }
    return Semantics(selected: selected, button: true, child: cardSurface);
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
        text:ClientWords.of(context,'已播')+' '+FollowRoomCard.elapsed(value),scroll:scroll,numeric:true);
    if (at==null || !TickerMode.valuesOf(context).enabled || ModalRoute.isCurrentOf(context)==false) return label(elapsed);
    return StreamBuilder<DateTime>(stream:_seconds,builder:(_,current)=>
        label((current.data??DateTime.now()).difference(at)));
  }
}

/// Carries the spatial focus of the tile, including a TV's virtual cursor.
class AstraRoomFocus extends InheritedWidget {
  const AstraRoomFocus(this.active,{super.key,required super.child});
  final bool active;
  static bool? of(BuildContext context)=>context.dependOnInheritedWidgetOfExactType<AstraRoomFocus>()?.active;
  @override bool updateShouldNotify(AstraRoomFocus old)=>active!=old.active;
}

class AstraFocusedTitle extends StatelessWidget {
  const AstraFocusedTitle(this.text,{super.key,required this.focused,required this.style});
  final String text;
  final bool focused;
  final TextStyle style;
  @override Widget build(BuildContext context)=>_HostName(
    key:ValueKey((text,focused)),text:text,scroll:focused,style:style);
}

class _HostName extends StatefulWidget {
  const _HostName({super.key,required this.text, required this.scroll,this.primary=false,this.numeric=false,this.style});
  final TextStyle? style;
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
    final style = widget.style?.copyWith(
          height: 1.4,
          fontFeatures: widget.numeric
              ? const [FontFeature.tabularFigures()]
              : widget.style?.fontFeatures,
        ) ??
        DefaultTextStyle.of(context).style.copyWith(
          color: widget.primary
              ? Theme.of(context).colorScheme.onSurface
              : Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: widget.primary ? 14 : 12,
          fontWeight: widget.primary ? FontWeight.w600 : FontWeight.normal,
          fontFeatures:
              widget.numeric ? const [FontFeature.tabularFigures()] : null,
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
