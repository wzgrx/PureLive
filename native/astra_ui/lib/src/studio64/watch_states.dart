part of 'framework.dart';

extension _WatchFeedback64 on _Frame {
  Widget playbackReadout(List<String> items) => Material(
    color: const Color(0xBD0C1018),
    shape: SurfaceScale64.squircle(
      10,
      side: BorderSide(
        color: Colors.white.withValues(alpha: 0.2),
        width: 0.65,
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, str) in items.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            if (str.contains('音量'))
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.volume_up_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              )
            else if (str.contains('亮度'))
              const Padding(
                padding: EdgeInsets.only(right: 4),
                child: Icon(
                  Icons.brightness_6_rounded,
                  size: 14,
                  color: Colors.white,
                ),
              )
            else if (str.endsWith('%'))
              const Padding(
                padding: EdgeInsets.only(right: 2),
                child: RotatedBox(
                  quarterTurns: 1,
                  child: Icon(
                    Icons.battery_full_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
            Text(
              str,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: Colors.white,
                fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget chatDivider(BuildContext ctx) {
    final maxChat = math.max(180.0, b.width * .54);
    final minChat = math.min(266.0, maxChat);
    final double chat = (values['width'] ?? b.width * .32).clamp(
      minChat,
      maxChat,
    );
    final grip = Semantics(
      label: '调节弹幕区宽度',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: () => setU('width', b.width * .32),
        onHorizontalDragUpdate: (d) =>
            setU('width', chat + (widget.hand ? 1 : -1) * d.delta.dx),
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeColumn,
          child: SizedBox(
            width: 14,
            child: Center(
              child: Container(
                width: 4,
                height: 48,
                decoration: BoxDecoration(
                  color: colors.outline,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final panel = SizedBox(width: chat, child: conversation(ctx));
    return Row(
      children: [
        if (widget.hand) ...[panel, grip],
        Expanded(child: film(controls: true)),
        if (!widget.hand) ...[grip, panel],
      ],
    );
  }

  Widget portraitPanel(BuildContext ctx) {
    final double portion =
        values['height'] ?? (unit == 'verticalChat' ? .37 : .56);
    void resize(double v) => setU('height', v.clamp(.1, .75).toDouble());
    final hidden = portion <= .12;
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onVerticalDragEnd: (event) {
            if ((event.primaryVelocity ?? 0) < 0) resize(.45);
          },
          child: film(),
        ),
        Positioned(
          top: 10,
          left: 10,
          right: 10,
          child: Row(
            children: [
              IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black45),
                onPressed: () => fire('back'),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
              const Spacer(),
              IconButton(
                style: IconButton.styleFrom(backgroundColor: Colors.black45),
                onPressed: () => resize(hidden ? .5 : .1),
                icon: Icon(
                  hidden ? AstraIcons.discussion : AstraIcons.full,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            heightFactor: portion,
            child: Builder(
              builder: (sheetCtx) {
                final tokens = PureLiveTokens64.of(sheetCtx);
                final overVideo = unit == 'verticalChat';
                final surfaceColor = overVideo
                    ? const Color(0xEC0D1119)
                    : tokens.surface;
                final borderColor = overVideo
                    ? Colors.white.withValues(alpha: 0.14)
                    : tokens.cardHairline;
                return Material(
                  color: surfaceColor,
                  clipBehavior: Clip.antiAlias,
                  shape: SurfaceScale64.squircleCorners(
                    const BorderRadius.vertical(top: Radius.circular(22)),
                    side: BorderSide(
                      color: borderColor,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          Semantics(
                            label: '调整讨论区高度',
                            onIncrease: () => resize(portion + .15),
                            onDecrease: () => resize(portion - .15),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => resize(hidden ? .54 : .1),
                              onVerticalDragUpdate: (e) => resize(
                                (values['height'] ?? portion) -
                                    e.delta.dy / b.height,
                              ),
                              child: SizedBox(
                                height: 28,
                                width: double.infinity,
                                child: Center(
                                  child: Container(
                                    width: 39,
                                    height: 4,
                                    decoration: BoxDecoration(
                                      color: tokens.hairline,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (portion * b.height >= 215)
                            Expanded(child: conversation(ctx))
                          else
                            Expanded(
                              child: Center(
                                child: TextButton(
                                  onPressed: () => resize(.54),
                                  child: const Text('展开弹幕列表'),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (tokens.isDark && !tokens.highContrast)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: 1,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: tokens.topSpecularRim,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget videoState(BuildContext ctx) {
    final kind = b.kind;
    if (unit == 'media-notice') return mediaExample(ctx);
    final buffering = kind == 'buffer' || unit == 'playback-status';
    final offline = kind == 'offline' || kind == 'failure' || unit == 'failure';
    final voice = kind == 'voice' || kind == 'audio';
    final vertical =
        kind == 'vertical' || kind == 'diagnosis' || kind == 'entry';
    final gift = kind == 'rocket' || kind == 'gift';
    final bool ready = values['ready'] ?? false;
    final double zoom = values['zoom'] ?? (kind == 'zoom' ? 1.5 : 1.0);
    final double seek = values['watchSeek'] ?? (unit == 'catch-up' ? .32 : .78);
    final double gain = values['gain'] ?? 0.0;
    if (unit == 'unreadOff') return film(controls: true);
    if (ready) return sampleWatchRoom(ctx);
    void resume() => fire('route.LivePlay');
    Widget control(String text, IconData icon, VoidCallback run) =>
        FilledButton.tonalIcon(
          onPressed: run,
          icon: Icon(icon, size: 18),
          label: Text(text),
        );
    Widget status(
      String text, {
      IconData? icon,
      List<Widget> actions = const [],
    }) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Material(
          color: const Color(0xDC0E121B),
          shape: SurfaceScale64.squircle(
            22,
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.16),
              width: 0.85,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (voice)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 1.0,
                      ),
                    ),
                    child: face(0, radius: 40),
                  )
                else if (buffering)
                  const CircularProgressIndicator(
                    value: .68,
                    color: Colors.white,
                    strokeWidth: 2,
                  )
                else
                  Icon(
                    icon ?? Icons.signal_wifi_connected_no_internet_4_rounded,
                    size: 31,
                    color: Colors.white,
                  ),
                const SizedBox(height: 12),
                txt(text, bold: true, size: 16, lines: 3, color: Colors.white),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 15),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 9,
                    runSpacing: 7,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    final Color tint = const Color(0xff0d111b);
    final double offset = values['swipe'] ?? 0.0;
    return Material(
      color: tint,
      child: GestureDetector(
        onTap: buffering ? resume : null,
        onScaleStart: kind == 'zoom' ? (_) => values['zoom0'] = zoom : null,
        onScaleUpdate: kind == 'zoom'
            ? (d) => setU(
                'zoom',
                ((values['zoom0'] ?? 1.0) * d.scale).clamp(1.0, 3.0),
              )
            : null,
        onVerticalDragEnd: kind == 'entry'
            ? (e) {
                if ((e.primaryVelocity ?? 0) < -120) fire('ui.room.portrait');
              }
            : null,
        onHorizontalDragUpdate: kind == 'swipe'
            ? (d) => setU(
                'swipe',
                ((values['swipe'] ?? 0.0) + d.delta.dx).clamp(
                  -b.width * .6,
                  b.width * .6,
                ),
              )
            : null,
        onHorizontalDragEnd: kind == 'swipe'
            ? (_) {
                if ((values['swipe'] ?? 0.0).abs() > b.width * .22)
                  fire('ui.room.switch');
                else
                  setU('swipe', 0.0);
              }
            : null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (vertical) ...[
              Opacity(opacity: .24, child: photo(0)),
              Center(
                child: AspectRatio(aspectRatio: 9 / 16, child: photo(0)),
              ),
            ] else if (kind != 'offline')
              Transform.translate(
                offset: Offset(offset, 0),
                child: Transform.scale(scale: zoom, child: photo(0)),
              ),
            if (offline || voice)
              ColoredBox(color: tint.withValues(alpha: .79)),
            if (kind == 'hud')
              Align(
                alignment: Alignment.topLeft,
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: playbackReadout(b.items),
                  ),
                ),
              )
            else if (kind != 'locked')
              Positioned(
                left: 8,
                top: 9,
                child: IconButton(
                  style: IconButton.styleFrom(backgroundColor: Colors.black45),
                  tooltip: '返回',
                  onPressed: () => fire('back'),
                  icon: const Icon(
                    Icons.arrow_back_rounded,
                    color: Colors.white,
                  ),
                ),
              ),
            if (offline)
              status(
                kind == 'offline'
                    ? '主播已下播'
                    : unit == 'network'
                    ? '网络中断，等待恢复'
                    : '当前线路无法播放',
                icon: kind == 'offline' ? Icons.bedtime_outlined : null,
                actions: [
                  control(
                    b.items.first,
                    kind == 'offline'
                        ? Icons.history_rounded
                        : AstraIcons.refresh,
                    () => fire(
                      kind == 'offline'
                          ? 'route.ReplayArchives'
                          : 'route.LivePlay',
                    ),
                  ),
                  control(
                    b.items.last,
                    AstraIcons.switchRoom,
                    () => fire(
                      kind == 'offline'
                          ? 'ui.room.switch'
                          : 'ui.room.line-menu',
                    ),
                  ),
                ],
              )
            else if (buffering)
              status(kind == 'buffer' ? '缓冲中' : '正在载入画面')
            else if (voice)
              status(
                unit == 'voice' ? '阿岚在路上 · 正在收听' : '仅音频 · 雪山直播',
                actions: [control('恢复视频', AstraIcons.play, resume)],
              )
            else if (kind == 'locked')
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: control('解锁', Icons.lock_open_rounded, resume),
                ),
              )
            else if (kind == 'fly')
              for (final (i, x) in _dialogue.take(4).indexed)
                Align(
                  alignment: Alignment([-.38, .54, -.7, .3][i], -.72 + i * .14),
                  child: Text(
                    x.$2,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      shadows: [Shadow(blurRadius: 5)],
                    ),
                  ),
                )
            else if (gift)
              Align(
                alignment: kind == 'rocket'
                    ? Alignment.center
                    : const Alignment(-.75, .57),
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xEB221C3E), Color(0xEB151828)],
                    ),
                    shape: SurfaceScale64.squircle(
                      24,
                      side: const BorderSide(
                        color: Color(0x55FFCD82),
                        width: 0.9,
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 17,
                      vertical: 12,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          kind == 'rocket'
                              ? Icons.rocket_launch_rounded
                              : Icons.card_giftcard_rounded,
                          color: const Color(0xffffcd82),
                          size: 25,
                        ),
                        const SizedBox(width: 9),
                        Flexible(
                          child: txt(
                            kind == 'rocket' ? '本地礼物 · 小火箭' : '小梨送出小电视 ×36',
                            bold: true,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (kind == 'rewind' || kind == 'rail')
              Positioned(
                left: 12,
                right: 12,
                bottom: 14,
                child: Material(
                  color: const Color(0xDC0C1018),
                  shape: SurfaceScale64.squircle(
                    16,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.18),
                      width: 0.75,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Slider(
                        value: kind == 'rail' ? gain : seek,
                        min: kind == 'rail' ? -12 : 0,
                        max: kind == 'rail' ? 12 : 1,
                        onChanged: (v) =>
                            setU(kind == 'rail' ? 'gain' : 'watchSeek', v),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 0, 12, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                kind == 'rail'
                                    ? '增益 ${gain.toStringAsFixed(1)} dB'
                                    : '回看  −${_stamp64(((1 - seek) * 1800).round())}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            if (unit == 'catch-up')
                              individual(
                                'button:program',
                                '节目单',
                                Icons.list,
                                () => fire('ui.iptv.epg-wide'),
                                TextButton(
                                  onPressed: () => fire('ui.iptv.epg-wide'),
                                  child: const Text('节目单'),
                                ),
                              ),
                            if (kind == 'rail')
                              TextButton(
                                onPressed: () => setU('gain', 0.0),
                                child: const Text('恢复默认'),
                              )
                            else
                              individual(
                                'button:resume',
                                '返回直播',
                                AstraIcons.play,
                                resume,
                                TextButton(
                                  onPressed: resume,
                                  child: const Text('返回直播'),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (kind == 'zoom' ||
                kind == 'entry' ||
                kind == 'diagnosis' ||
                kind == 'swipe' ||
                kind == 'full' ||
                kind == 'window')
              Align(
                alignment: const Alignment(0, .7),
                child: control(
                  switch (kind) {
                    'zoom' => '${zoom.toStringAsFixed(1)}× · 还原画面',
                    'entry' => '上滑恢复弹幕栏',
                    'diagnosis' => '1080 × 1920 · 竖屏 · 9:16',
                    'swipe' => '左右滑动切换直播间',
                    'window' => '小北的厨房 · 独立窗口',
                    _ => '已取消换台，继续观看',
                  },
                  kind == 'zoom'
                      ? Icons.zoom_out_map_rounded
                      : Icons.open_in_new,
                  kind == 'zoom'
                      ? () => setU('zoom', 1.0)
                      : kind == 'entry'
                      ? () => fire('ui.room.portrait')
                      : resume,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
