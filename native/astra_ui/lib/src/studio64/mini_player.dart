part of 'framework.dart';

// Mount only inside the feed viewport. Moving the navigation or filters
// changes these constraints without any per-platform inset constants.
extension _MiniFeed on _Frame {
  Widget miniFeed(BuildContext ctx, Widget feed) => LayoutBuilder(
    builder: (context, bounds) {
      final maxWidth = math.min(
        560.0,
        math.min(bounds.maxWidth - 24, (bounds.maxHeight - 24) * 16 / 9),
      );
      if (maxWidth < 152) {
        return Stack(
          children: [
            Positioned.fill(child: feed),
            Align(
              alignment: Alignment.bottomRight,
              child: IconButton.filled(
                tooltip: '返回直播间',
                onPressed: () => fire('stage:main'),
                icon: const Icon(AstraIcons.full),
              ),
            ),
          ],
        );
      }
      final minWidth = math.min(maxWidth, 188.0);
      final preferred = b.wide ? 360.0 : b.width * .56;
      final width = ((values['pipWidth'] as double?) ?? preferred).clamp(
        minWidth,
        maxWidth,
      );
      final height = width * 9 / 16;
      final limit = Offset(
        bounds.maxWidth - width - 12,
        bounds.maxHeight - height - 12,
      );
      final wanted =
          (values['float'] as Offset?) ??
          Offset(widget.hand ? 12 : limit.dx, limit.dy);
      final pos = Offset(
        wanted.dx.clamp(12, limit.dx),
        wanted.dy.clamp(12, limit.dy),
      );
      final expanded = width >= 292;
      final mute = values['miniMute'] == true;
      void resize(double delta) {
        final w = (width + delta).clamp(minWidth, maxWidth);
        update(() {
          values['pipWidth'] = w;
          values['float'] = Offset(
            math.min(pos.dx, bounds.maxWidth - w - 12),
            math.min(pos.dy, bounds.maxHeight - w * 9 / 16 - 12),
          );
        });
      }

      final tokens = tokens64;
      Widget control(
        IconData icon,
        String title,
        VoidCallback invoke, {
        bool primary = false,
      }) => IconButton(
        tooltip: title,
        onPressed: invoke,
        padding: EdgeInsets.all(primary ? 4 : 7),
        constraints: const BoxConstraints.tightFor(width: 46, height: 46),
        icon: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xB40C1018),
            border: Border.all(
              color: Colors.white.withValues(alpha: primary ? 0.30 : 0.22),
              width: .75,
            ),
          ),
          child: Center(
            child: Icon(icon, size: primary ? 22 : 17, color: Colors.white),
          ),
        ),
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          feed,
          Positioned(
            left: pos.dx,
            top: pos.dy,
            width: width,
            height: height,
            child: Material(
              key: const ValueKey('feed-pip'),
              elevation: 8,
              shadowColor: const Color(0x70060910),
              shape: SurfaceScale64.squircle(
                16,
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.22),
                  width: 0.8,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: GestureDetector(
                onPanUpdate: (d) =>
                    update(() => values['float'] = pos + d.delta),
                onTap: () => fire('stage:main'),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    sampleFilm(),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x9E080B12),
                            Color(0x1E080B12),
                            Colors.transparent,
                            Color(0x8E080B12),
                          ],
                          stops: [0.0, 0.24, 0.55, 1.0],
                        ),
                      ),
                    ),
                    if (dan) _danOverlay(mini: true),
                    Align(
                      alignment: Alignment.topCenter,
                      child: Row(
                        children: [
                          control(
                            AstraIcons.full,
                            '返回直播间',
                            () => fire('stage:main'),
                          ),
                          Expanded(
                            child: expanded
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        margin: const EdgeInsets.only(right: 6),
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: tokens.liveDot,
                                          boxShadow: [
                                            BoxShadow(
                                              color: tokens.liveDot.withValues(
                                                alpha: 0.55,
                                              ),
                                              blurRadius: 3,
                                              spreadRadius: 0.8,
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: txt(
                                          _stories[currentRoom ?? 0].$3,
                                          color: Colors.white,
                                          bold: true,
                                          size: 13,
                                        ),
                                      ),
                                    ],
                                  )
                                : const SizedBox(),
                          ),
                          control(
                            Icons.close_rounded,
                            '关闭小窗',
                            () => fire('route.Favorite'),
                          ),
                        ],
                      ),
                    ),
                    Center(
                      child: control(
                        paused ? AstraIcons.play : Icons.pause_rounded,
                        paused ? '继续播放' : '暂停',
                        () => action(ctx, 'play'),
                        primary: true,
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          control(
                            mute
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            mute ? '取消静音' : '静音',
                            () {
                              update(() => values['miniMute'] = !mute);
                              fire(mute ? 'unmute' : 'mute');
                            },
                          ),
                          if (expanded)
                            control(
                              dan ? AstraIcons.danActive : AstraIcons.dan,
                              dan ? '关闭小窗弹幕' : '开启小窗弹幕',
                              () => action(ctx, 'dan'),
                            ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Semantics(
                        label: '调整小窗大小',
                        onIncrease: () => resize(24),
                        onDecrease: () => resize(-24),
                        child: MouseRegion(
                          cursor: SystemMouseCursors.resizeDownRight,
                          child: GestureDetector(
                            key: const ValueKey('feed-pip-resize'),
                            behavior: HitTestBehavior.opaque,
                            onPanUpdate: (d) => resize(
                              d.delta.dx.abs() >= d.delta.dy.abs()
                                  ? d.delta.dx
                                  : d.delta.dy * 16 / 9,
                            ),
                            onDoubleTap: () => resize(preferred - width),
                            child: const SizedBox.square(
                              dimension: 46,
                              child: Center(
                                child: Icon(
                                  Icons.south_east_rounded,
                                  size: 19,
                                  color: Colors.white,
                                  shadows: [Shadow(blurRadius: 4)],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
