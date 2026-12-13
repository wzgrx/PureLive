part of 'following.dart';

class FollowRoomCard extends StatelessWidget {
  const FollowRoomCard({
    super.key,
    required this.room,
    required this.onTap,
    this.bulk = false,
    this.showPlatform = true,
    this.selected = false,
    this.showElapsed = false,
    this.scrollHost = false,
  });
  final FollowRoom room;
  final VoidCallback onTap;
  final bool showPlatform, bulk, selected, showElapsed, scrollHost;
  static String elapsed(Duration value) {
    final d = value.isNegative ? Duration.zero : value;
    String pair(int x) => x.toString().padLeft(2, '0');
    return [
      d.inHours.toString(),
      pair(d.inMinutes % 60),
      pair(d.inSeconds % 60),
    ].join(':');
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final offline = room.lane == FollowLane.offline;
    final flag = room.lane == FollowLane.live ? room.audience : room.lane.title;
    Widget badge(String word) => DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black87,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          word,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white, fontSize: 11),
        ),
      ),
    );
    Widget fallback() => ColoredBox(
      color: c.surfaceContainerHighest,
      child: Center(child: Icon(Icons.live_tv, color: c.onSurfaceVariant)),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? c.primaryContainer : c.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          child: Stack(
            children: [
              Column(
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (room.visibleCover != null)
                          room.visibleCover!
                        else if (room.cover != null)
                          Image(
                            image: room.cover!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => fallback(),
                          )
                        else
                          fallback(),
                        if (offline) const ColoredBox(color: Colors.black26),
                        if (showPlatform)
                          Positioned(
                            top: 5,
                            left: 5,
                            right: 34,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: badge(room.platform),
                            ),
                          ),
                        if (flag != null)
                          Positioned(
                            bottom: 5,
                            right: 5,
                            left: 5,
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: badge(flag),
                            ),
                          ),
                        if (bulk)
                          Positioned(
                            top: 4,
                            right: 5,
                            child: Icon(
                              selected
                                  ? Icons.check_circle
                                  : Icons.radio_button_unchecked,
                              color: selected ? c.primary : Colors.white,
                              shadows: const [Shadow(blurRadius: 6)],
                            ),
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Row(
                        children: [
                          room.visibleAvatar??CircleAvatar(
                            radius: 14,
                            backgroundImage: room.avatar,
                            child: room.avatar == null
                                ? const Icon(Icons.person, size: 15)
                                : null,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  room.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    height: 1.4,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                _HostName(text: room.host, scroll: scrollHost),
                                if (showElapsed &&
                                    room.elapsed != null &&
                                    room.lane == FollowLane.live)
                                  Text(
                                    '已播 ' + elapsed(room.elapsed!),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      height: 1.4,
                                      fontSize: 12,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (selected)
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: c.primary, width: 2),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HostName extends StatefulWidget {
  const _HostName({required this.text, required this.scroll});
  final String text;
  final bool scroll;
  @override
  State<_HostName> createState() => _HostNameState();
}

class _HostNameState extends State<_HostName>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 12,
      height: 1.5,
    );
    final direction = Directionality.of(context);
    final moving = widget.scroll && !MediaQuery.disableAnimationsOf(context);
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
        if (!moving || overflow <= 0) {
          controller.stop();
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
                    style.height! * MediaQuery.textScalerOf(context).scale(12),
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
  const _RoomSkeleton();
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Column(
      children: [
        AspectRatio(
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
