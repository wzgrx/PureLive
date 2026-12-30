part of 'framework.dart';

const _wallRegions = ['多画面页头', '画面模式', '画面与声源', '单格与选台'];
const _wallModes = ['四宫格', '双画面', '主辅', '单画面', '一主三辅', '四联'];

extension _Multi64 on _Frame {
  int get multiMode =>
      values['wallMode'] ??
      switch (b.stage) {
        'duo' => 1,
        'overlay' => 2,
        _ => 0,
      };
  int get multiCell => values['cell'] ??= b.stage == 'add' ? 3 : 0;
  int get multiAudio => values['audioCell'] ?? 0;
  List<int> get sources =>
      values['sources'] ??= <int>[0, 1, 2, b.stage == 'add' ? -1 : 3];
  bool get multiFull => values['immersive'] ?? b.stage == 'full';
  int get cellCount => switch (multiMode) {
    1 || 2 => 2,
    3 => 1,
    _ => 4,
  };
  String wallKey(String type) => 'wall:$type:${sources[multiCell]}';
  bool held(int source) => readSetting64('wall:paused:$source') == true;
  int get wallQuality => values[wallKey('quality')] ?? 0;
  int get wallLine => values[wallKey('line')] ?? 0;
  double get wallVolume => values[wallKey('volume')] ?? readSetting64(wallKey('volume'), .5);

  void selectMode(int mode) {
    update(() {
      final current = multiCell;
      final playing = multiAudio;
      values['wallMode'] = mode;
      if (current >= cellCount) {
        if (sources[current] >= 0) swapCells(current, 0);
        values['cell'] = 0;
      }
      if (multiAudio >= cellCount) {
        values['audioCell'] = sources[multiCell] >= 0 && playing >= 0
            ? multiCell
            : -1;
      }
    });
  }

  void swapCells(int from, int to) {
    if (from == to) return;
    final room = sources[from];
    sources[from] = sources[to];
    sources[to] = room;
    if (multiAudio == from) {
      values['audioCell'] = to;
    } else if (multiAudio == to) {
      values['audioCell'] = from;
    }
  }

  void setCell(int at, int source) {
    final other = sources.indexOf(source);
    if (other >= 0) {
      swapCells(other, at);
      if (multiAudio >= cellCount) values['audioCell'] = at;
    } else {
      sources[at] = source;
    }
  }

  void tune(int room) => update(() => setCell(multiCell, room));

  Future<void> chooseStream(BuildContext ctx, String type) async {
    if (sources[multiCell] < 0) {
      await launchTool(ctx, 'rooms');
      return;
    }
    final key = wallKey(type);
    final quality = type == 'quality';
    final result = await shortChoice(
      ctx,
      quality ? '画质' : '线路',
      quality ? _quality64 : _routes64,
      values[key] ?? 0,
    );
    if (mounted && result != null) update(() => values[key] = result);
  }

  Widget numberBadge(int i, bool selected) {
    final tokens = tokens64;
    final badge = Material(
      color: selected ? tokens.accent : const Color(0xB40C1018),
      shape: SurfaceScale64.squircle(
        7,
        side: BorderSide(
          color: selected
              ? Colors.white.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.22),
          width: 0.6,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text(
          '${i + 1}',
          style: TextStyle(
            color: selected ? tokens.onAccent : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            height: 1.2,
            fontFeatures: const [ui.FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
    if (!isWall || pageFrozen || cellCount < 2 || sources[i] < 0) return badge;
    return LongPressDraggable<int>(
      data: i,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      hitTestBehavior: HitTestBehavior.opaque,
      key: ValueKey('wall-grip-$i'),
      feedback: Material(
        color: Colors.transparent,
        child: Chip(
          avatar: const Icon(Icons.swap_horiz_rounded),
          label: Text(_stories[sources[i]].$3),
        ),
      ),
      child: SizedBox(
        width: 38,
        height: 38,
        child: Align(alignment: Alignment.topLeft, child: badge),
      ),
    );
  }

  Widget cell(BuildContext ctx, int i) {
    final tile = wallTile(ctx, i);
    if (!isWall || cellCount == 1 || pageFrozen) return tile;
    return DragTarget<int>(
      key: ValueKey('wall-cell-$i'),
      onWillAcceptWithDetails: (d) =>
          d.data >= 0 && d.data < cellCount && d.data != i,
      onAcceptWithDetails: (d) => update(() {
        swapCells(d.data, i);
        values['cell'] = i;
      }),
      builder: (context, hover, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: hover.isEmpty
              ? null
              : Border.all(color: colors.primary, width: 3),
        ),
        child: tile,
      ),
    );
  }

  Widget wallTile(BuildContext ctx, int i) {
    final tokens = PureLiveTokens64.of(ctx);
    final slot = sources[i], active = i == multiCell;
    final speaking = multiAudio == i && slot >= 0;
    final gap = [3.0, 0.0, 7.0][pref('wallGap')];
    final squareSub = multiMode == 2 && i == 1 && values['square'] == true;
    final tileRadius = (gap == 0 && multiMode != 2) || squareSub ? 0.0 : 10.0;
    final tileShape = tileRadius > 0
        ? SurfaceScale64.squircle(tileRadius)
        : const RoundedRectangleBorder();
    final focusColor = (values['border'] as Color?) ?? tokens.accent;
    void inspect() {
      update(() => values['cell'] = i);
      launchTool(ctx, slot < 0 ? 'rooms' : 'cell');
    }

    return Semantics(
      selected: active,
      label: '画面 ${i + 1}',
      child: Material(
        color: const Color(0xff121620),
        shape: tileShape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            update(() => values['cell'] = i);
            if (slot < 0 || multiFull) inspect();
          },
          onLongPress: inspect,
          child: LayoutBuilder(
            builder: (context, bounds) {
              final tiny = bounds.maxWidth < 150 || bounds.maxHeight < 85;
              final ultraTiny = bounds.maxWidth < 76 || bounds.maxHeight < 48;
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (slot >= 0) ...[
                    if (b.id == 'ui.multi.aspect')
                      ColoredBox(
                        color: Colors.black,
                        child: photo(
                          slot,
                          fit:
                              StudioVideoModes64
                                  .fits[StudioVideoModes64.fitIndex(
                                values['wall:videoFit:$i'] ??
                                    values['videoFitIndex'],
                              )],
                        ),
                      )
                    else
                      photo(slot),
                    if (isWall ? held(slot) : active && paused)
                      const Center(
                        child: Icon(
                          Icons.pause_circle_filled,
                          shadows: [
                            Shadow(blurRadius: 8, color: Colors.black87),
                          ],
                          size: 36,
                          color: Colors.white,
                        ),
                      ),
                    if ((unit == 'area' || unit == 'danmaku') &&
                        ((values['multiOption'] ?? 0) == 1 ||
                            i == (unit == 'area' ? multiCell : 0)))
                      Align(
                        alignment: Alignment.center,
                        child: Text(
                          _dialogue[i].$2,
                          style: const TextStyle(
                            color: Colors.white,
                            shadows: [Shadow(blurRadius: 3)],
                          ),
                        ),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.0, 0.48, 1.0],
                          colors: [
                            Color(0x52060910),
                            Colors.transparent,
                            Color(0xC4060910),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: ultraTiny ? 4 : 7,
                      right: ultraTiny ? 4 : 7,
                      bottom: ultraTiny ? 4 : 6,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: ultraTiny
                            ? (speaking
                                  ? const Icon(
                                      Icons.volume_up_rounded,
                                      key: ValueKey('wall-audible'),
                                      size: 13,
                                      color: Color(0xFFB4D4FF),
                                    )
                                  : const SizedBox.shrink())
                            : DecoratedBox(
                                decoration: speaking
                                    ? ShapeDecoration(
                                        color: const Color(0xBC0C111C),
                                        shape: SurfaceScale64.squircle(
                                          8,
                                          side: BorderSide(
                                            color: focusColor.withValues(
                                              alpha: 0.65,
                                            ),
                                            width: 0.75,
                                          ),
                                        ),
                                      )
                                    : const BoxDecoration(),
                                child: Padding(
                                  padding: speaking
                                      ? const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 3,
                                        )
                                      : EdgeInsets.zero,
                                  child: Row(
                                    mainAxisSize: speaking
                                        ? MainAxisSize.min
                                        : MainAxisSize.max,
                                    children: [
                                      if (speaking) ...[
                                        Icon(
                                          Icons.volume_up_rounded,
                                          key: const ValueKey('wall-audible'),
                                          size: tiny ? 14 : 16,
                                          color: const Color(0xFFB4D4FF),
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Flexible(
                                        child: txt(
                                          _stories[slot].$3,
                                          size: tiny ? 11 : 12.5,
                                          color: Colors.white,
                                          bold: true,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ] else
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: Colors.white.withValues(alpha: 0.08),
                              shape: SurfaceScale64.squircle(
                                12,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  width: 0.75,
                                ),
                              ),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(
                                Icons.add_rounded,
                                color: Colors.white,
                                size: 22,
                              ),
                            ),
                          ),
                          if (!tiny) ...[
                            const SizedBox(height: 6),
                            txt('点按选台', size: 12.5, color: Colors.white70),
                          ],
                        ],
                      ),
                    ),
                  Positioned(top: 7, left: 7, child: numberBadge(i, active)),
                  if (!tiny)
                    Positioned(
                      top: 2,
                      right: 2,
                      child: IconButton(
                        tooltip: '画面 ${i + 1} 操作',
                        icon: const Icon(
                          Icons.more_horiz_rounded,
                          color: Colors.white,
                          size: 19,
                        ),
                        onPressed: inspect,
                      ),
                    ),
                  if (active || speaking)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: ShapeDecoration(
                          shape: tileRadius > 0
                              ? SurfaceScale64.squircle(
                                  tileRadius,
                                  side: BorderSide(
                                    color: active
                                        ? focusColor
                                        : focusColor.withValues(alpha: 0.55),
                                    width: active ? 2.0 : 1.1,
                                  ),
                                )
                              : RoundedRectangleBorder(
                                  side: BorderSide(
                                    color: active
                                        ? focusColor
                                        : focusColor.withValues(alpha: 0.55),
                                    width: active ? 2.0 : 1.1,
                                  ),
                                ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget wall(BuildContext ctx, bool wide) => ColoredBox(
    color: Colors.black,
    child: LayoutBuilder(
      builder: (ctx, size) {
        final two = multiMode == 1, overlay = multiMode == 2;
        final vertical =
            two &&
            (pref('wallAxis') == 1 ||
                pref('wallAxis') == 0 && size.maxHeight > size.maxWidth * .87);
        if (overlay) {
          final width = math.min(
            size.maxWidth *
                (values.containsKey('percent')
                    ? (values['percent'] as int) / 100
                    : [.39, .27, .5][pref('size')]),
            size.maxHeight * .85,
          );
          final h = width * 9 / 16;
          final maxX = math.max(4.0, size.maxWidth - width - 10),
              maxY = math.max(4.0, size.maxHeight - h - 12);
          final pos =
              (values['subPosition'] ??
                      (unit == 'style'
                          ? Offset(
                              ((values['corner'] ?? 0) as int).isOdd ? 4 : maxX,
                              (values['corner'] ?? 0) < 2 ? 4 : maxY,
                            )
                          : unit == 'presets'
                          ? [
                              Offset(maxX, 4),
                              Offset(maxX / 2, maxY),
                              Offset(4, 4),
                            ][values['preset'] ?? 0]
                          : null) ??
                      Offset(
                        personal.containsKey('subCorner')
                            ? (pref('subCorner').isOdd ? 4 : maxX)
                            : (widget.hand ? 4 : maxX),
                        pref('subCorner') >= 2 ? 4 : maxY,
                      ))
                  as Offset;
          final current = Offset(
            pos.dx.clamp(4.0, maxX),
            pos.dy.clamp(4.0, maxY),
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              cell(ctx, 0),
              Positioned(
                left: current.dx,
                top: current.dy,
                width: width,
                height: h,
                child: GestureDetector(
                  onPanUpdate: pageFrozen
                      ? null
                      : (e) => update(
                          () => values['subPosition'] = current + e.delta,
                        ),
                  child: Material(
                    elevation: 8,
                    clipBehavior: Clip.antiAlias,
                    shape: values['square'] == true
                        ? const RoundedRectangleBorder()
                        : SurfaceScale64.squircle(
                            12,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 0.75,
                            ),
                          ),
                    child: cell(ctx, 1),
                  ),
                ),
              ),
            ],
          );
        }
        final gap = [3.0, 0.0, 7.0][pref('wallGap')];
        final spacer = SizedBox(width: gap, height: gap);
        if (multiMode == 3) return cell(ctx, 0);
        if (multiMode == 4 || multiMode == 5) {
          final horizontal = multiMode == 5
              ? size.maxWidth >= 440 && size.maxWidth > size.maxHeight
              : size.maxWidth > size.maxHeight;
          if (multiMode == 5)
            return Flex(
              direction: horizontal ? Axis.horizontal : Axis.vertical,
              children: [
                for (int n = 0; n < 4; n++) ...[
                  if (n != 0) spacer,
                  Expanded(child: cell(ctx, n)),
                ],
              ],
            );
          final strip = Flex(
            direction: horizontal ? Axis.vertical : Axis.horizontal,
            children: [
              for (int n = 1; n < 4; n++) ...[
                if (n != 1) spacer,
                Expanded(child: cell(ctx, n)),
              ],
            ],
          );
          return Flex(
            direction: horizontal ? Axis.horizontal : Axis.vertical,
            children: [
              Expanded(flex: 3, child: cell(ctx, 0)),
              spacer,
              Expanded(child: strip),
            ],
          );
        }
        Widget pair(int offset, Axis axis) => Flex(
          direction: axis,
          children: [
            Expanded(child: cell(ctx, offset)),
            spacer,
            Expanded(child: cell(ctx, offset + 1)),
          ],
        );
        if (two) return pair(0, vertical ? Axis.vertical : Axis.horizontal);
        return Column(
          children: [
            Expanded(child: pair(0, Axis.horizontal)),
            spacer,
            Expanded(child: pair(2, Axis.horizontal)),
          ],
        );
      },
    ),
  );
  Widget wallModes() {
    final tokens = tokens64;
    final children = <Widget>[];
    final gutter = ((b.width - 24 - 221 * widget.fontScale) / 12).clamp(
      6.0,
      12.0,
    );
    for (final (i, label) in _wallModes.indexed) {
      final on = multiMode == i;
      void choose() => selectMode(i);
      children.add(
        individual(
          'choice:四宫格:$i',
          label,
          Icons.grid_view_rounded,
          choose,
          Semantics(
            selected: on,
            button: true,
            child: Material(
              color: on ? tokens.accentSoft : Colors.transparent,
              shape: SurfaceScale64.squircle(
                10,
                side: on
                    ? BorderSide(
                        color: tokens.accent.withValues(alpha: 0.32),
                        width: tokens.borderWidth,
                      )
                    : BorderSide.none,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: choose,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: gutter,
                    vertical: 9,
                  ),
                  child: txt(
                    label,
                    bold: on,
                    size: 13,
                    color: on ? tokens.onAccentSoft : tokens.inkMuted,
                  ),
                ),
              ),
            ),
          ),
          active: on,
          words: true,
        ),
      );
    }
    return zoneHost(
      1,
      Material(
        color: tokens.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            primary: false,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Row(children: children),
          ),
        ),
      ),
    );
  }

  Widget wallHeader(BuildContext context, bool wide) {
    final tokens = PureLiveTokens64.of(context);
    final tools = zoneHost(
      0,
      Align(
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            bitIcon(
              'rooms',
              '选择直播间',
              IconButton(
                tooltip: '选择直播间',
                onPressed: () => launchTool(context, 'rooms'),
                icon: const Icon(AstraIcons.switchRoom, size: 20),
              ),
            ),
            bitIcon(
              'transcript',
              '字幕记录',
              IconButton(
                tooltip: '字幕记录',
                onPressed: () => launchTool(context, 'transcript'),
                icon: const Icon(AstraIcons.captions, size: 20),
              ),
            ),
            bitIcon(
              'full',
              '全屏',
              IconButton(
                tooltip: '全屏',
                onPressed: () => update(() => values['immersive'] = true),
                icon: const Icon(AstraIcons.full, size: 19),
              ),
            ),
          ],
        ),
      ),
    );
    final inline = wide && b.width >= 735 && widget.fontScale <= 1.14;
    final modes = wallModes();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          bottom: BorderSide(color: tokens.hairline, width: tokens.borderWidth),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '返回',
                onPressed: () => fire('back'),
                icon: const Icon(Icons.arrow_back_rounded),
              ),
              SizedBox(
                width: b.width < 350 ? 60 : 86,
                child: txt(
                  '多画面',
                  bold: true,
                  size: b.width < 350 ? 14 : 16,
                  color: tokens.ink,
                ),
              ),
              if (inline) Expanded(flex: 2, child: modes),
              Expanded(child: tools),
              IconButton(
                tooltip: '编辑工具栏',
                onPressed: openItems,
                icon: const Icon(AstraIcons.roomMenu, size: 20),
              ),
            ],
          ),
          if (!inline) SizedBox(width: double.infinity, child: modes),
        ],
      ),
    );
  }

  Widget selectedControls(BuildContext context) {
    final source = sources[multiCell];
    final occupied = source >= 0;
    final audible = multiAudio == multiCell && occupied;
    void room() => launchTool(context, 'rooms');
    final controlRow = zoneHost(
      3,
      !occupied
          ? const SizedBox(height: 44)
          : Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                bitIcon(
                  'wallPlay',
                  held(source) ? '继续单格播放' : '暂停单格播放',
                  IconButton(
                    tooltip: held(source) ? '继续单格播放' : '暂停单格播放',
                    onPressed: toggleWallPause,
                    icon: Icon(
                      held(source) ? AstraIcons.play : Icons.pause_rounded,
                      size: 20,
                    ),
                  ),
                ),
                bitIcon(
                  'audio',
                  '使用当前声音',
                  IconButton(
                    tooltip: '使用当前声音',
                    onPressed: () => update(
                      () => values['audioCell'] = audible ? -1 : multiCell,
                    ),
                    icon: Icon(
                      audible
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      color: audible ? colors.primary : colors.onSurfaceVariant,
                      size: 20,
                    ),
                  ),
                ),
                bitIcon(
                  'cell',
                  '单格操作',
                  IconButton(
                    tooltip: '单格操作',
                    onPressed: () => launchTool(context, 'cell'),
                    icon: const Icon(AstraIcons.adjust, size: 19),
                  ),
                ),
              ],
            ),
    );
    Widget stream(String key, String label) => TextButton(
      key: ValueKey('wall-$key'),
      onPressed: () => chooseStream(context, key),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        minimumSize: const Size(44, 40),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          txt(label, color: colors.primary, size: 12),
          const Icon(Icons.expand_more_rounded, size: 15),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 5),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 72,
                child: txt('第 ${multiCell + 1} 格', bold: true, size: 14),
              ),
              Expanded(child: controlRow),
            ],
          ),
          if (occupied) ...[
            Row(
              children: [
                Expanded(child: txt(_stories[source].$3, bold: true, size: 13)),
                stream('quality', _quality64[wallQuality].split(' ').first),
                stream('line', _routes64[wallLine]),
              ],
            ),
            wallSound(context),
          ] else
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: room,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('为此空位选台'),
              ),
            ),
        ],
      ),
    );
  }

  Widget chooser(BuildContext ctx) {
    final filter = (values['roomQuery'] ?? '').toString().toLowerCase();
    final int group = values['switchAt'] ?? switch (b.stage) {
      'scroll1' => 1,
      'scroll2' => 2,
      _ => b.kind == 'multiPick' ? 0 : 2,
    };
    final visible = [
      for (var i = 0; i < _stories.length; i++)
        if ((group == 2 ||
                group == 0 && (i < 4 || _subscribed.contains(i)) ||
                group == 1 && _recent.contains(i) && i.isEven) &&
            (_stories[i].$3 + _stories[i].$2).toLowerCase().contains(filter))
          i,
    ];
    final tokens = PureLiveTokens64.of(ctx);
    return Material(
      color: tokens.canvas,
      child: Column(
        children: [
          selectedControls(ctx),
          Expanded(
            child: ListView(
              key: const ValueKey('wall-stations'),
              primary: false,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              children: [
                looseSegments(const ['关注', '历史记录', '全部'], group,
                    (i) => setU('switchAt', i)),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                  child: TextField(
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(
                        AstraIcons.search,
                        size: 17,
                        color: tokens.inkMuted,
                      ),
                      hintText: '筛选主播或房间',
                      hintStyle: TextStyle(fontSize: 13, color: tokens.inkSubtle),
                      filled: true,
                      fillColor: tokens.surfaceSecondary,
                      enabledBorder: OutlineInputBorder(
                        borderSide: BorderSide(
                          color: tokens.cardHairline,
                          width: tokens.borderWidth,
                        ),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderSide: BorderSide(color: tokens.accent, width: 1.3),
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (v) => update(() => values['roomQuery'] = v),
                  ),
                ),
                if (visible.isEmpty) Center(child: txt('没有匹配的房间')),
                for (final i in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: ListTile(
                      key: ValueKey('station-$i'),
                      leading: ClipPath(
                        clipper: ShapeBorderClipper(
                          shape: SurfaceScale64.squircle(8),
                        ),
                        child: SizedBox(width: 58, height: 38, child: photo(i)),
                      ),
                      selected: i == sources[multiCell],
                      selectedTileColor: tokens.accentSoft,
                      shape: SurfaceScale64.squircle(
                        12,
                        side: i == sources[multiCell]
                            ? BorderSide(
                                color: tokens.accent.withValues(alpha: 0.32),
                                width: tokens.borderWidth,
                              )
                            : BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                      title: txt(_stories[i].$3, bold: true, color: tokens.ink),
                      subtitle: txt(
                        _stories[i].$2,
                        size: 12,
                        color: tokens.inkMuted,
                      ),
                      trailing: sources.take(cellCount).contains(i)
                          ? DecoratedBox(
                              decoration: ShapeDecoration(
                                color: tokens.accentSoft,
                                shape: SurfaceScale64.squircle(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                child: Text(
                                  '第 ${sources.indexOf(i) + 1} 格',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.onAccentSoft,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : Icon(Icons.add, size: 18, color: tokens.inkMuted),
                      onTap: () => tune(i),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Keep the full-screen toolbar in the safe area. Portrait grids retain
  // four landscape frames instead of cutting each video into a tall strip.
  Widget fullWall(BuildContext context, bool wide) {
    final room = sources[multiCell];
    final audible = multiAudio >= 0;
    final surface = wall(context, wide);
    final wideVideo = multiMode == 0 || multiMode == 3 || multiMode == 2;
    final inline = wide && b.width >= 640 && (multiMode == 0 || multiMode == 3);
    final letterbox =
        !wide && wideVideo && (b.height - b.width * 9 / 16) >= 132;
    final media = letterbox
        ? Center(
            child: AspectRatio(aspectRatio: 16 / 9, child: surface),
          )
        : inline
        ? surface
        : Padding(padding: const EdgeInsets.only(top: 62), child: surface);
    Widget tool(String label, IconData glyph, VoidCallback invoke) =>
        IconButton(
          tooltip: label,
          onPressed: invoke,
          icon: Icon(glyph, size: 19, color: Colors.white),
        );
    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            media,
            Align(
              alignment: inline ? Alignment.topLeft : Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.only(top: 9, left: inline ? 56 : 0),
                child: Material(
                  color: const Color(0xCC0E121B),
                  shape: StadiumBorder(
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.22),
                      width: .75,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      tool(
                        '退出全屏',
                        AstraIcons.fullActive,
                        () => update(() => values['immersive'] = false),
                      ),
                      tool(
                        audible ? '全部静音' : '恢复声音',
                        audible
                            ? Icons.volume_up_rounded
                            : Icons.volume_off_rounded,
                        () {
                          if (!audible && room < 0) {
                            launchTool(context, 'rooms');
                            return;
                          }
                          update(
                            () =>
                                values['audioCell'] = audible ? -1 : multiCell,
                          );
                        },
                      ),
                      tool(
                        '单格操作',
                        AstraIcons.adjust,
                        () => launchTool(context, room < 0 ? 'rooms' : 'cell'),
                      ),
                      tool(
                        '选择直播间',
                        AstraIcons.switchRoom,
                        () => launchTool(context, 'rooms'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget roomWall(BuildContext context) {
    final wide = b.width >= 620 && b.width > b.height * .95;
    if (multiFull) return fullWall(context, wide);
    values['hasFrame'] = true;
    final panelWidth = chatSize;
    final stations = chooser(context);
    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: Column(
          children: [
            wallHeader(context, wide),
            Expanded(
              child: LayoutBuilder(
                builder: (c, bounds) {
                  if (wide) {
                    final rail = SizedBox(width: panelWidth, child: stations);
                    return Row(
                      children: [
                        if (!rightHandPanel) rail,
                        Expanded(child: wall(context, true)),
                        if (rightHandPanel) rail,
                      ],
                    );
                  }
                  return Column(
                    verticalDirection: pref('controls') == 0
                        ? VerticalDirection.down
                        : VerticalDirection.up,
                    children: [
                      SizedBox(
                        height: math.min(
                          math.max(
                            82.0,
                            math.min(
                              bounds.maxHeight * .52,
                              bounds.maxHeight - 205.0,
                            ),
                          ),
                          bounds.maxWidth *
                              (multiMode == 1 || multiMode == 5
                                  ? 1.125
                                  : 9 / 16),
                        ),
                        child: wall(context, false),
                      ),
                      Expanded(child: stations),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
