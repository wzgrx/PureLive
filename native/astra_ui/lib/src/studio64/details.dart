part of 'framework.dart';

/// Child states retain their own route identity while using the same film,
/// discussion, slots, roster, and overlay containers as the open room.
extension _WatchSamples on SurfaceSpec64 {
  bool get watchSample =>
      (id.startsWith('ui.') &&
          const {'chat', 'media', 'room', 'multi', 'replay'}.contains(group)) ||
      const {
        'detail.toast',
        'detail.foldRoom',
        'detail.switchIme',
        'detail.switchEmpty',
        'detail.switchEdge',
        'detail.qualityTight',
        'detail.portraitInfo',
        'detail.voice',
        'detail.portraitStream',
        'detail.buffer',
        'detail.offline',
        'detail.network',
        'detail.gainRail',
        'detail.hudLeft',
        'detail.hudStyle',
        'detail.verticalChat',
        'detail.guest',
        'detail.chatMixed',
        'detail.giftCombo',
        'detail.superUnread',
        'detail.superEmpty',
        'detail.chatBackoff',
        'detail.messagePlus',
        'detail.localSend',
        'detail.emote',
        'detail.miniColor',
        'detail.unreadOff',
        'detail.grab',
        'detail.floating',
        'detail.shot',
        'detail.archiveFind',
        'detail.archiveEmpty',
        'detail.archiveMore',
        'detail.archiveEnd',
        'detail.seek',
        'detail.videoBrowser',
        'detail.multiMute',
        'detail.multiSwap',
        'detail.wallDetach',
        'detail.handOff',
        'detail.desktopNew',
      }.contains(id);
  bool get watchCanMove =>
      const {
        'room',
        'menu',
        'list',
        'detailRoom',
        'multiMenu',
        'multiStyle',
        'multiPick',
        'overlay',
        'wallStyle',
        'focus',
        'multi',
        'rotation',
        'switchRoom',
        'roomMany',
        'roomPick',
        'rotAction',
        'chatPrefs',
        'chat',
        'chatFull',
        'portraitChat',
        'composer',
        'localStyle',
        'message',
        'guest',
        'combo',
        'mixed',
        'unread',
        'emote',
        'backoff',
        'local',
        'localLog',
        'diag',
        'reconnect',
        'marks',
        'blocks',
        'episodes',
        'portrait',
        'divider',
        'full',
        'mini',
        'floating',
        'rewind',
        'swap',
        'paid',
        'shot',
        'stream',
        'streams',
      }.contains(kind) &&
      id != 'detail.switchEdge' &&
      id != 'detail.superEmpty' &&
      id != 'detail.miniColor' &&
      id != 'ui.chat.mini-chat';
  List<String> get watchZones {
    if (group == 'multi') return ['布局栏', '选中画面控制', '观看与选台', '返回'];
    if (const {
      'roomMany',
      'roomPick',
      'switchRoom',
      'rotAction',
    }.contains(kind))
      return ['切换来源', '查询与筛选', '房间列表', '完成'];
    if (kind == 'chatPrefs') return ['弹幕分类', '常用工具', '设置与预览', '返回'];
    if (kind == 'mini' || kind == 'floating')
      return ['小窗上沿', '小窗控制', '播放画面', '恢复'];
    if (group == 'chat') return ['消息栏目', '消息操作', '本场消息', '本地输入'];
    if (group == 'replay') return ['回放栏目', '日期与筛选', '回放目录', '返回'];
    return ['播放标题', '播放工具', '画面与详情', '退出'];
  }
}

extension _WatchExamples on _Frame {
  Widget watchExample(BuildContext ctx) {
    final k = b.kind;
    if (b.id.startsWith('ui.replay.') || b.id.startsWith('ui.media.')) {
      return archiveOverlay64(ctx);
    }
    if (b.group == 'multi') return wallTools(ctx);
    if (k == 'room') return live(ctx);
    if (k == 'portrait' || k == 'portraitChat') return portraitPanel(ctx);
    if (k == 'divider') return chatDivider(ctx);
    if (const {
          'status',
          'audio',
          'voice',
          'rewind',
          'locked',
          'entry',
          'diagnosis',
          'swipe',
          'zoom',
          'hud',
          'fly',
          'rocket',
          'gift',
          'full',
          'vertical',
          'buffer',
          'offline',
          'failure',
          'rail',
          'window',
        }.contains(k) ||
        unit == 'media-notice')
      return videoState(ctx);
    if (k == 'floating' || k == 'mini') return mediaExample(ctx);
    if ({'prompt', 'confirm', 'floatHelp'}.contains(k))
      return watchConfirm(ctx);
    if ({
          'stream',
          'streams',
          'mode',
          'quality',
          'line',
          'external',
          'direct',
          'message',
          'markStyle',
          'menu',
          'coins',
          'quantity',
          'timer',
          'gain',
          'volume',
          'rotation',
          'prefer',
          'edit',
          'filter',
          'time',
          'retry',
        }.contains(k) &&
        b.id != 'ui.chat.filter')
      return cornerOptions(ctx);
    return detail(ctx);
  }

  Widget watchConfirm(BuildContext ctx) {
    final items = b.kind == 'floatHelp' ? b.items.reversed.toList() : b.items;
    final size = canvasSize,
        rect = PanelGeometry64.bounds(
          size,
          PanelMode64.confirm,
          preferredWidth: 385,
          preferredHeight: math.min(338, 195 + advice.length * .93),
        );
    return Stack(
      fit: StackFit.expand,
      children: [
        film(),
        GestureDetector(
          onTap: () => fire('back'),
          child: const ColoredBox(color: Colors.black45),
        ),
        Positioned.fromRect(
          rect: rect,
          child: SurfacePanel64(
            bounds: rect,
            available: size,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  txt(utilityTitle, bold: true, size: 17, lines: 2),
                  Expanded(
                    child: SingleChildScrollView(
                      child: helpU(advice.isEmpty ? '取消后保留当前状态。' : advice),
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 7,
                    children: [
                      TextButton(
                        onPressed: () => unit == 'handOff'
                            ? fire('ui.room.external')
                            : fire('back'),
                        child: Text(items.first),
                      ),
                      FilledButton(
                        onPressed: () => fire(
                          unit == 'clipboard-room'
                              ? 'route.LivePlay'
                              : unit == 'handOff'
                              ? 'route.LivePlay'
                              : 'route.Settings',
                        ),
                        child: Text(items.last),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget cornerOptions(BuildContext ctx) {
    final kind = b.kind;
    final choices = {
      'stream',
      'streams',
      'mode',
      'quality',
      'line',
      'direct',
      'external',
    }.contains(kind);
    final landscape = b.width > b.height;
    final compact =
        choices ||
        {'message', 'menu', 'markStyle', 'coins', 'quantity'}.contains(kind);
    final merged = kind == 'stream' || kind == 'streams';
    final height = switch (kind) {
      'stream' || 'streams' =>
        (values['pickerTab'] ?? (b.stage == 'detail' ? 1 : 0)) == 1
            ? ((values['linkDetail'] ?? b.stage == 'detail') ? 408.0 : 350.0)
            : 318.0,
      'timer' => 420.0,
      'edit' || 'filter' => unit == 'keyword' ? 295.0 : 246.0,
      'rotation' || 'time' => 322.0,
      'retry' || 'prefer' => 378.0,
      'menu' when b.id == 'ui.room.menu' => 162 + 48.0 * b.items.length,
      'volume' || 'gain' => 262.0,
      'message' => 414.0,
      'quantity' || 'coins' => 360.0,
      _ =>
        96 +
            48.0 * b.items.length +
            (merged ? 113 : 0) +
            (advice.isNotEmpty ? 31 : 0),
    };
    final width = compact && !merged
        ? 268.0
        : merged
        ? 304.0
        : 356.0;
    final bounds = PanelGeometry64.bounds(
      canvasSize,
      PanelMode64.choice,
      origin: Offset(
        widget.hand ? 52 : b.width - 64,
        b.id == 'ui.room.menu'
            ? 30
            : landscape
            ? b.height - 30
            : math.min(b.width * 9 / 16 + 28, b.height * .36),
      ),
      preferredWidth: width,
      preferredHeight: height,
    );
    final panel = SurfacePanel64(
      bounds: bounds,
      available: canvasSize,
      compact: true,
      child: Column(
        children: [
          PanelTitle64(switch (kind) {
            'volume' => '房间音量',
            'gain' => '本房间增益',
            'timer' => '定时关闭',
            'message' => '消息操作',
            'menu' when b.id == 'ui.room.menu' => '直播间',
            'edit' => b.title,
            _ => utilityTitle,
          }, close: () => fire('back')),
          Divider(
            height: 1,
            thickness: PureLiveTokens64.of(ctx).borderWidth,
            color: PureLiveTokens64.of(ctx).hairline,
          ),
          Expanded(child: choices ? watchPicker(ctx) : watchSheet(ctx)),
          if (values['hint'] != null || values['problem'] != null)
            feedbackLine(),
        ],
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (!landscape && !b.wide)
          sampleWatchRoom(ctx)
        else
          film(controls: false),
        GestureDetector(
          onTap: () => fire('back'),
          behavior: HitTestBehavior.opaque,
          child: const ColoredBox(color: Color(0x40040c14)),
        ),
        Positioned.fromRect(rect: bounds, child: panel),
      ],
    );
  }

  Widget sampleWatchRoom(BuildContext ctx) => IgnorePointer(
    child: ExcludeFocus(
      child: ExcludeSemantics(
        child: SurfaceFrame64(
          spec: b.asTask(
            'LivePlay',
            'live',
            b.id == 'ui.room.portrait-fit' ? 'vertical' : 'main',
          ),
          media: b.id == 'ui.room.fit' || b.id == 'ui.room.portrait-fit'
              ? sampleFilm()
              : null,
          onAction: (_) {},
          image: widget.image,
          chrome: widget.chrome,
          theme: widget.theme,
          density: widget.density,
          fontFamily: widget.fontFamily,
          fontScale: widget.fontScale,
          // Keep the portrait preview in the host's accessibility mode;
          // forcing a reduced scene here suppresses the ambient background.
          reduce: b.id != 'ui.room.portrait-fit' || widget.reduce,
          hand: widget.hand,
        ),
      ),
    ),
  );

  Widget detail(BuildContext ctx) {
    final k = b.kind;
    final side = PanelGeometry64.side(canvasSize);
    final header = switch (k) {
      'chatPrefs' => '弹幕设置',
      'composer' => '本地弹幕',
      'switchRoom' => '切换直播间',
      'roomMany' => '批量选台',
      'chatFull' => '全屏弹幕',
      'chat' ||
      'guest' ||
      'mixed' ||
      'unread' ||
      'emote' ||
      'combo' ||
      'paid' ||
      'backoff' => '直播互动',
      'rotAction' => '轮播队列',
      'edit' => b.title,
      'localStyle' => b.title,
      _ => utilityTitle,
    };
    final body = switch (k) {
      'chatPrefs' => chatInspector(ctx),
      'switchRoom' || 'roomMany' || 'roomPick' => watchRoster(ctx),
      'guest' ||
      'mixed' ||
      'combo' ||
      'unread' ||
      'backoff' ||
      'chat' ||
      'chatFull' ||
      'paid' ||
      'emote' => chatSample(ctx),
      _ => watchSheet(ctx),
    };
    final limit =
        b.height -
        (unit == 'switchIme' && !b.wide
            ? math.min(237.0, b.height * .28)
            : 0.0);
    final safe = Size(b.width, limit);
    final rect = PanelGeometry64.bounds(
      safe,
      side ? PanelMode64.tools : PanelMode64.conversation,
      left: widget.hand,
      videoEnd: math.min(limit * .47, b.width * 9 / 16 + 56),
      preferredWidth: PanelGeometry64.chatWidth(safe),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: b.width,
            height: side ? b.height : rect.top + 18,
            child: film(),
          ),
        ),
        Positioned.fromRect(
          rect: rect,
          child: SurfacePanel64(
            bounds: rect,
            available: safe,
            grouped: true,
            child: Column(
              children: [
                PanelTitle64(header, close: () => fire('back')),
                Divider(
                  height: 1,
                  thickness: PureLiveTokens64.of(ctx).borderWidth,
                  color: PureLiveTokens64.of(ctx).hairline,
                ),
                Expanded(child: body),
                if (values['hint'] != null || values['problem'] != null)
                  feedbackLine(),
              ],
            ),
          ),
        ),
        if (limit < b.height)
          Positioned(
            top: limit,
            bottom: 0,
            left: 0,
            right: 0,
            child: ColoredBox(
              color: colors.surfaceContainerHighest,
              child: Center(
                child: capsule('输入法占位 · 安全区', icon: Icons.keyboard_outlined),
              ),
            ),
          ),
      ],
    );
  }

  Widget watchPicker(BuildContext ctx) {
    final merged = b.kind == 'stream' || b.kind == 'streams';
    final int category = values['pickerTab'] ?? (b.stage == 'detail' ? 1 : 0);
    final lines = b.kind == 'line' || merged && category == 1;
    final detailed = values['linkDetail'] ?? b.stage == 'detail';
    final routes = const ['低延迟', '稳定', '兼容'];
    final options = merged && lines ? _routes64 : b.items;
    final key = switch (b.id) {
      'ui.room.fit' => 'videoFitIndex',
      'ui.room.portrait-fit' => 'portraitFullscreenDisplayMode',
      'ui.room.orientation' => 'orientation',
      _ => lines ? 'activeLine' : 'activeQuality',
    };
    final int selected = switch (key) {
      'videoFitIndex' => sampleFitIndex,
      'portraitFullscreenDisplayMode' =>
        StudioVideoModes64.portrait.keys.toList().indexOf(samplePortraitMode),
      _ => values[key] ?? 0,
    };
    final tokens = PureLiveTokens64.of(ctx);
    return scroll([
      if (merged)
        looseSegments(['画质', '线路'], category, (i) => setU('pickerTab', i)),
      if (merged) const SizedBox(height: 9),
      if (lines)
        SwitchListTile(
          value: detailed,
          title: txt('显示线路详情', size: 14, color: tokens.ink),
          onChanged: (v) => setU('linkDetail', v),
        ),
      for (final (i, name) in options.indexed)
        if (name.endsWith('+') || name.endsWith('-'))
          optionU(name, i)
        else if (name.startsWith('恢复'))
          actionU(name, Icons.restore_rounded, onTap: () => setU(key, 0))
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              minTileHeight: 45,
              selected: i == selected,
              shape: SurfaceScale64.squircle(
                12,
                side: i == selected
                    ? BorderSide(
                        color: tokens.accent.withValues(alpha: 0.34),
                        width: tokens.borderWidth,
                      )
                    : BorderSide.none,
              ),
              selectedTileColor: tokens.accentSoft,
              selectedColor: tokens.onAccentSoft,
              title: Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: i == selected ? tokens.onAccentSoft : tokens.ink,
                  fontWeight: i == selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 14,
                  fontFeatures: const [ui.FontFeature.tabularFigures()],
                ),
              ),
              subtitle: lines && detailed && i < 3
                  ? Text(
                      routes[i],
                      style: TextStyle(color: tokens.inkMuted, fontSize: 12),
                    )
                  : null,
              trailing: i == selected
                  ? Icon(Icons.check_rounded, size: 19, color: tokens.accent)
                  : null,
              onTap: () {
                if (key == 'portraitFullscreenDisplayMode') {
                  setU(key, StudioVideoModes64.portrait.keys.elementAt(i));
                } else {
                  setU(key, i);
                }
                if (b.kind == 'direct')
                  taskHint('已选 ' + name + ' · 不请求真实播放地址');
              },
            ),
          ),
    ], padding: 10);
  }

  Widget watchRoster(BuildContext ctx) {
    final many = b.kind == 'roomMany';
    final list = b.items;
    final int index =
        values['sourceTab'] ??
        (b.stage == 'history'
            ? 2
            : b.stage == 'scroll1'
            ? 1
            : 0);
    final q = historySearch.text.trim();
    final hits =
        [for (int i = 0; i < 12; i++) (i + index * 3) % _channelData.length]
            .where((i) => (_channelData[i].$2 + _channelData[i].$3).contains(q))
            .toList();
    final Set<int> checked = values['stations'] ??= <int>{};
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          primary: false,
          child: Row(
            children: [
              for (final (i, name) in list.indexed)
                individual(
                  'choice:roster:' + name,
                  name,
                  AstraIcons.switchRoom,
                  () => setU('sourceTab', i),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: ChoiceChip(
                      selected: i == index,
                      label: Text(name),
                      showCheckmark: false,
                      onSelected: (_) => setU('sourceTab', i),
                    ),
                  ),
                  words: true,
                  active: i == index,
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
          child: taskSearch('搜索主播或房间'),
        ),
        Expanded(
          child: hits.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.search_off_outlined),
                        helpU('没有匹配的房间'),
                        TextButton(
                          onPressed: () => update(historySearch.clear),
                          child: const Text('清除筛选'),
                        ),
                      ],
                    ),
                  ),
                )
              : LayoutBuilder(
                  builder: (context, box) {
                    final cols = box.maxWidth >= 337 && box.maxHeight > 225
                        ? 2
                        : 1;
                    return GridView.builder(
                      primary: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        mainAxisExtent: cols == 2
                            ? (box.maxWidth - 28) * 9 / 32 + 57
                            : 88,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: hits.length,
                      itemBuilder: (context, n) {
                        final tokens = tokens64;
                        final i = hits[n],
                            s = _channelData[i],
                            pick = checked.contains(i);
                        final image = Stack(
                          fit: StackFit.expand,
                          children: [
                            photo(i),
                            const Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 36,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      Color(0x99060910),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(top: 5, left: 5, child: mark(i)),
                            if (many)
                              Positioned(
                                right: 4,
                                top: 4,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: pick
                                        ? tokens.accent
                                        : const Color(0x88080B12),
                                  ),
                                  child: Icon(
                                    pick
                                        ? Icons.check_circle_rounded
                                        : Icons.radio_button_unchecked_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                              ),
                          ],
                        );
                        final meta = Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 6,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              txt(
                                s.$3,
                                bold: true,
                                size: 13.5,
                                color: pick ? tokens.onAccentSoft : tokens.ink,
                              ),
                              txt(
                                s.$2,
                                size: 12,
                                color: tokens.inkMuted,
                              ),
                            ],
                          ),
                        );
                        return Material(
                          color: pick ? tokens.accentSoft : tokens.surface,
                          clipBehavior: Clip.antiAlias,
                          shape: SurfaceScale64.squircle(
                            14,
                            side: BorderSide(
                              color: pick
                                  ? tokens.accent
                                  : tokens.cardHairline,
                              width: pick ? 1.4 : tokens.borderWidth,
                            ),
                          ),
                          child: InkWell(
                            onTap: () {
                              if (many)
                                update(() {
                                  if (!checked.remove(i)) checked.add(i);
                                });
                              else
                                fire('route.LivePlay');
                            },
                            child: cols == 2
                                ? Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(child: image),
                                      meta,
                                    ],
                                  )
                                : Row(
                                    children: [
                                      SizedBox(width: 102, child: image),
                                      Expanded(child: meta),
                                    ],
                                  ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
        if (many)
          Padding(
            padding: const EdgeInsets.all(8),
            child: FilledButton(
              onPressed: checked.isEmpty
                  ? null
                  : () => taskHint('已选 ${checked.length} 间 · 本地演示'),
              child: Text('加入 ${checked.length} 间'),
            ),
          ),
      ],
    );
  }
}
