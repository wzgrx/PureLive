part of 'framework.dart';

/// Single set of presentation policies. Registry ids are stable across board profiles.
const tools64 = <String, (String, String, String)>{
  'platform': ('平台与排序', 'Favorite', 'channels'),
  'dock': ('区域布局', 'Recorder', 'element_panel'),
  'chat': ('弹幕设置', 'LivePlay', 'playback'),
  'layout': ('直播间布局', 'LivePlay', 'surface'),
  'cards': ('卡片样式', 'Favorite', 'card_style'),
  'connect': ('弹幕连接', 'LivePlay', 'connection_controls'),
  'local': ('本地互动', 'LivePlay', 'interaction'),
  'gift': ('本地礼物', 'LivePlay', 'interaction'),
  'localStyle': ('消息样式', 'LivePlay', 'local_style'),
  'mark': ('标记用户', 'LivePlay', 'marks'),
  'marks': ('标记管理', 'LivePlay', 'marks'),
  'pipStyle': ('小窗外观', 'LivePlay', 'pip_appearance'),
  'roomRecord': ('本房间录制', 'LivePlay', 'record'),
  'recordPrefs': ('录制设置', 'RecordPage', 'record'),
  'rewind': ('直播回看', 'LivePlay', 'rewind'),
  'episodes': ('回放选集', 'ArchivePlayer', 'room'),
  'cast': ('选择投屏设备', 'LivePlay', 'room'),
  'insights': ('统计与历史', 'LivePlay', 'room'),
  'composer': ('发送本地弹幕', 'LivePlay', 'room'),
  'more': ('更多操作', 'LivePlay', 'room'),
  'message': ('消息操作', 'LivePlay', 'room'),
  'info': ('房间信息', 'LivePlay', 'room_details'),
  'blocks': ('屏蔽管理', 'LivePlay', 'shield'),
  'sleep': ('定时关闭', 'LivePlay', 'sleep'),
  'rooms': ('选择直播间', 'Multiview', 'stored_rooms'),
  'rate': ('回放速度', 'ArchivePlayer', 'timeline'),
  'translate': ('实时字幕与翻译', 'LivePlay', 'translation_bridge'),
  'version': ('版本与下载', 'VersionHistory', 'versions'),
  'captions': ('视频字幕', 'ArchivePlayer', 'video_captions'),
  'transcript': ('字幕记录', 'Multiview', 'wall'),
  'cell': ('单格操作', 'Multiview', 'wall'),
  'scenes': ('回放章节', 'ArchivePlayer', 'archives'),
  'archiveMenu': ('回放选项', 'ArchivePlayer', 'archives'),
  'inspect': ('弹幕详情', 'LivePlay', 'theater'),
  'cellRecord': ('单格录制', 'Multiview', 'theater'),
  'vpn': ('代理节点', 'LivePlay', 'proxy'),
};
const _speed64 = [
  '0.5×',
  '0.75×',
  '1.0×',
  '1.25×',
  '1.5×',
  '1.75×',
  '2.0×',
  '2.5×',
  '3.0×',
  '4.0×',
];
const _quality64 = ['原画 1080P60', '蓝光 1080P', '超清 720P', '高清 480P', '流畅 360P'];
const _routes64 = ['线路 1', '线路 2', '线路 3'];

extension _Panels on _Frame {
  bool get splitRoom =>
      (b.id == 'route.LivePlay' || b.id == 'translation.live' || providerRoom && !b.tv) &&
      (b.wide || b.width >= 680 && b.width > b.height) &&
      !['full', 'vertical', 'lock', 'clean', 'pip'].contains(b.stage);
  Size get canvasSize => Size(b.width, b.height);
  bool get _inLiveRoom =>
      exampleRoom || b.id == 'route.ArchivePlayer' || b.id == 'translation.live';
  double? get _panelSide =>
      splitRoom || isWall && b.width >= 620 ? chatSize : null;

  double? _liveVideoEnd(BuildContext context) {
    if (b.tv || b.wide || b.width >= 600 || b.width > b.height) return null;
    final plan = (widget.roomKey ?? _roomKey).currentState?.plan ?? widget.roomPlan;
    final headH = LiveRoomHeading.toolbarHeight(context) +
        (plan?.flag('audience') == true ? 26.0 : 0.0) +
        (plan?.rows[1].any((t) => t != 'follow') == true ? 48.0 : 0.0);
    return headH +
        math.min(math.max(0.0, b.height - headH - 144.0), b.width * 9 / 16);
  }

  Future<T?> surface<T>(
    BuildContext context,
    PanelMode64 mode,
    String label,
    WidgetBuilder body, {
    Offset? anchor,
    double? width,
    double? height,
    bool? left,
  }) async {
    if (opened || !mounted) return null;
    opened = true;
    try {
      return await PanelHost64.open<T>(
        context,
        mode: mode,
        origin: anchor ?? origin,
        label: '关闭' + label,
        builder: body,
        width: width,
        height: height,
        videoEnd: mode == PanelMode64.conversation ? _liveVideoEnd(context) : null,
        reduce: widget.reduce || MediaQuery.disableAnimationsOf(context),
        tv: b.tv,
        left: left ?? ((splitRoom || isWall) ? !rightHandPanel : widget.hand),
      );
    } finally {
      opened = false;
    }
  }

  Future<int?> shortChoice(
    BuildContext context,
    String title,
    List<String> items,
    int current, {
    bool sites = false,
  }) async {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final dense = items.length > 7;
    final live = _inLiveRoom && !isWall;
    final itemHeight = (b.tv ? 64.0 : 46.0) * math.max(1.0, scale * .83);
    return surface<int>(
      context,
      live ? PanelMode64.conversation : PanelMode64.choice,
      title,
      (c) {
        final headerTokens = PureLiveTokens64.of(c);
        return Column(
          children: [
            PanelTitle64(title, close: () => Navigator.pop(c)),
            Divider(
              height: 1,
              thickness: headerTokens.borderWidth,
              color: headerTokens.hairline,
            ),
            Expanded(
              child: GridView.builder(
                primary: false,
                padding: const EdgeInsets.all(6),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: dense ? 2 : 1,
                  mainAxisExtent: itemHeight,
                ),
                itemCount: items.length,
                itemBuilder: (cc, i) {
                  final tokens = PureLiveTokens64.of(cc);
                  final selected = i == current;
                  if (b.tv)
                    return _tvKeys(
                      _TvTarget(
                        first: selected || current < 0 && i == 0,
                        invoke: () => Navigator.pop(c, i),
                        child: DecoratedBox(
                          decoration: ShapeDecoration(
                            shape: SurfaceScale64.squircle(
                              SurfaceScale64.control,
                              side: selected
                                  ? BorderSide(
                                      color: tokens.accent.withValues(
                                        alpha: 0.45,
                                      ),
                                      width: 1.0,
                                    )
                                  : BorderSide.none,
                            ),
                            color: selected
                                ? tokens.accentSoft
                                : Colors.transparent,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: Row(
                              children: [
                                if (sites && i > 0) ...[
                                  mark(i - 1, 22),
                                  const SizedBox(width: 10),
                                ],
                                Expanded(
                                  child: Text(
                                    items[i],
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 19,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? tokens.onAccentSoft
                                          : tokens.ink,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                if (selected)
                                  Icon(
                                    Icons.check_rounded,
                                    color: tokens.accent,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  final rowShape = SurfaceScale64.squircle(
                    12,
                    side: selected
                        ? BorderSide(
                            color: tokens.accent.withValues(
                              alpha: tokens.isDark ? 0.36 : 0.28,
                            ),
                            width: 0.8,
                          )
                        : BorderSide.none,
                  );
                  return Semantics(
                    selected: selected,
                    child: Material(
                      shape: rowShape,
                      color: selected ? tokens.accentSoft : Colors.transparent,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        autofocus: selected || current < 0 && i == 0,
                        customBorder: rowShape,
                        onTap: () => Navigator.pop(c, i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              if (sites) ...[
                                if (i == 0)
                                  const Icon(AstraIcons.grid, size: 18)
                                else
                                  mark(i - 1, 19),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Text(
                                  items[i],
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: b.tv ? 21 : 14,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: selected
                                        ? tokens.onAccentSoft
                                        : tokens.ink,
                                    height: 1.4,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              if (selected)
                                Icon(
                                  Icons.check_rounded,
                                  color: tokens.accent,
                                  size: 19,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
      width: live ? _panelSide : (b.tv ? 430 : dense ? 292 : 230),
      height: live ? null : math.min(
        b.tv ? b.height * .8 : b.height,
        (dense ? (items.length / 2).ceil() : items.length) * itemHeight +
            (b.tv ? 72 : 62) +
            20 * scale,
      ),
    );
  }

  Future<void> launchTool(BuildContext context, String id) async {
    if (!mounted || opened) return;
    final rk = widget.roomKey ?? _roomKey;
    switch (id) {
      case 'zones':
      case 'items':
        await openItems();
        return;
      case 'arrange':
        await customize(context);
        return;
      case 'nav':
        await customize(context, section: 2);
        return;
      case 'menuEdit':
        await customize(context, section: 1);
        return;
      case 'home':
        await homeMenu(context);
        return;
      case 'dock':
        zoneSettings();
        return;
      case 'platform':
        choosePlatform(context);
        return;
      case 'sort':
        channelTool(context, 'sort');
        return;
      case 'layout':
        if (rk.currentState != null) rk.currentState!.edit(3);
        return;
      case 'mode':
        final portrait = portraitFitScene;
        final choice = await shortChoice(
          context,
          portrait ? '竖屏全屏画面模式' : '画面比例',
          portrait
              ? StudioVideoModes64.portrait.values.toList()
              : StudioVideoModes64.labels,
          portrait
              ? StudioVideoModes64.portrait.keys.toList().indexOf(
                  samplePortraitMode,
                )
              : sampleFitIndex,
        );
        if (!mounted || choice == null) return;
        if (portrait) {
          setU(
            'portraitFullscreenDisplayMode',
            StudioVideoModes64.portrait.keys.elementAt(choice),
          );
        } else {
          setU('videoFitIndex', choice);
        }
        return;
      case 'quality':
      case 'line':
      case 'rate':
        if (isWall && (id == 'quality' || id == 'line')) {
          await chooseStream(context, id);
          return;
        }
        final data = switch (id) {
          'quality' => ('画质', _quality64, 0),
          'line' => ('线路', _routes64, 0),
          _ => ('回放速度', _speed64, 2),
        };
        final result = await shortChoice(
          context,
          data.$1,
          data.$2,
          values[id] ?? data.$3,
        );
        if (mounted && result != null) update(() => values[id] = result);
        return;
    }
    if (!tools64.containsKey(id)) return;
    // Outside live rooms only discussion tools share the conversation area.
    const discussion = {
      'chat', 'connect', 'local', 'localStyle', 'mark', 'marks',
      'translate', 'blocks', 'captions', 'transcript', 'cellRecord', 'rooms',
    };
    final mode =
        isWall &&
            const {'cell', 'rooms', 'transcript', 'cellRecord'}.contains(id)
        ? PanelMode64.tools
        : id == 'composer'
        ? PanelMode64.input
        : ['message', 'inspect', 'cell', 'gift'].contains(id)
        ? PanelMode64.choice
        : (_inLiveRoom && !isWall) || discussion.contains(id)
        ? PanelMode64.conversation
        : PanelMode64.tools;
    final res = await surface<String>(
      context,
      mode,
      tools64[id]!.$1,
      (c) => _ToolContents(model: this, entry: id),
      width: mode == PanelMode64.choice ? 292 : _panelSide,
      height: id == 'composer'
          ? 305
          : id == 'gift'
          ? 276
          : mode == PanelMode64.choice
          ? 369
          : null,
    );
    if (!mounted || !context.mounted || res == null) return;
    if (res.startsWith('route.') || res.startsWith('proxy.') ||
        res.startsWith('translation.')) {
      fire(res);
    } else if (res == 'layout' ||
        res == 'rate' ||
        res == 'mode' ||
        res == 'quality' ||
        res == 'line' ||
        res == 'vpn') {
      launchTool(context, res);
    }
  }
}

/// One shell owns the page stack, selection, scrolling and keyboard dismissal.
class _ToolContents extends StatefulWidget {
  const _ToolContents({required this.model, required this.entry});
  final _Frame model;
  final String entry;
  @override
  State<_ToolContents> createState() => _ToolContentsState();
}

class _ToolContentsState extends State<_ToolContents> {
  _Frame get m => widget.model;
  ColorScheme get c => m.colors;
  Map<String, dynamic> get data => m.values;
  final stack = <String>[];
  late String id = widget.entry;
  final inputs = <String, TextEditingController>{};
  final pages = PageStorageBucket();
  final selected = <int>{};
  String query = '', hint = '';
  // Each nested tool restores its own section when returning to it.
  // In particular the third chat tab has no counterpart in Insights.
  final _sections = <String, int>{};
  int get section => _sections[id] ?? 0;
  set section(int value) => _sections[id] = value;
  TextEditingController get field => inputs.putIfAbsent(
    id,
    () => TextEditingController(text: id == 'mark' ? (data['note'] ?? '') : ''),
  );
  @override
  void initState() {
    super.initState();
    if (data['toolSection'] is int) section = data.remove('toolSection') as int;
  }

  @override
  void dispose() {
    for (final input in inputs.values) input.dispose();
    super.dispose();
  }

  void sync(VoidCallback fn) {
    m.update(fn);
    if (mounted) setState(() {});
  }

  void close([String? result]) => Navigator.pop(context, result);
  void go(String key) {
    if (!tools64.containsKey(key) || key == 'layout' || key == 'rate') {
      close(key);
      return;
    }
    setState(() {
      stack.add(id);
      id = key;
      hint = '';
    });
  }

  void back() {
    if (stack.isEmpty) {
      close();
      return;
    }
    setState(() {
      id = stack.removeLast();
      hint = '';
    });
  }

  Widget group(String name) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 15, 6, 7),
    child: m.txt(name, size: m.b.tv ? 17 : 12, bold: true, color: c.primary),
  );
  Widget item(
    String text,
    IconData icon,
    VoidCallback tap, {
    Key? key,
    String? subtitle,
    bool active = false,
    bool next = false,
    bool focus = false,
    bool tabular = false,
  }) {
    final tokens = PureLiveTokens64.of(context);
    final tileShape = SurfaceScale64.squircle(
      14,
      side: BorderSide(
        color: active
            ? tokens.accent.withValues(alpha: tokens.isDark ? 0.38 : 0.30)
            : tokens.cardHairline.withValues(alpha: 0.72),
        width: tokens.borderWidth,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Material(
        color: active ? tokens.accentSoft : tokens.surface,
        shape: tileShape,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: key,
          autofocus: focus && m.b.tv,
          minTileHeight: m.b.tv ? 65 : 52,
          shape: tileShape,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          minLeadingWidth: 23,
          horizontalTitleGap: 10,
          leading: Icon(
            icon,
            color: active ? tokens.accent : tokens.inkMuted,
            size: m.b.tv ? 25 : 20,
          ),
          title: tabular
              ? Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: m.b.tv ? 20 : 14,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? tokens.onAccentSoft : tokens.ink,
                    height: 1.4,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                )
              : m.txt(
                  text,
                  size: m.b.tv ? 20 : 14,
                  bold: active,
                  lines: 2,
                  color: active ? tokens.onAccentSoft : tokens.ink,
                ),
          subtitle: subtitle == null
              ? null
              : tabular
              ? Text(
                  subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: m.b.tv ? 15 : 12,
                    color: tokens.inkMuted,
                    height: 1.35,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                )
              : m.txt(
                  subtitle,
                  size: m.b.tv ? 15 : 12,
                  color: tokens.inkMuted,
                  lines: 2,
                ),
          trailing: next
              ? Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.inkSubtle,
                )
              : active
              ? Icon(Icons.check_rounded, color: tokens.accent, size: 19)
              : null,
          onTap: tap,
        ),
      ),
    );
  }

  Widget link(
    String key,
    IconData icon, {
    String? subtitle,
    bool tabular = false,
  }) => item(
    tools64[key]!.$1,
    icon,
    () => go(key),
    next: true,
    subtitle: subtitle,
    tabular: tabular,
  );
  Widget flag(String key, String label, bool initial) {
    return SwitchListTile.adaptive(
      value: key == 'dan' ? m.dan : data[key] ?? initial,
      contentPadding: const EdgeInsets.symmetric(horizontal: 9),
      title: m.txt(label, size: m.b.tv ? 20 : 14, lines: 2),
      onChanged: (v) => sync(() {
        data[key] = v;
        if (key == 'dan') m.dan = v;
      }),
    );
  }

  Widget range(String key, String name, double def) {
    final v = (data[key] ?? def) as double;
    final tokens = PureLiveTokens64.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              Expanded(child: m.txt(name, bold: true, color: tokens.ink)),
              Text(
                '${(v * 100).round()}%',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        Slider(
          value: v,
          divisions: 20,
          onChanged: (n) => sync(() => data[key] = n),
        ),
      ],
    );
  }

  Widget options(String key, List<String> labels, {int initial = 0}) => Wrap(
    spacing: 7,
    runSpacing: 5,
    children: [
      for (final (i, name) in labels.indexed)
        ChoiceChip(
          label: Text(name),
          showCheckmark: false,
          selected: (data[key] ?? initial) == i,
          onSelected: (_) => sync(() => data[key] = i),
        ),
    ],
  );
  Widget input(
    String label, {
    bool autofocus = false,
    ValueChanged<String>? onChanged,
  }) {
    return TextField(
      controller: field,
      autofocus: autofocus,
      onChanged: onChanged,
      decoration: InputDecoration(
        filled: true,
        fillColor: c.surfaceContainerLow,
        hintText: label,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: c.primary, width: 1.5),
        ),
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  Widget done(String label, VoidCallback run) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 4),
    child: FilledButton(onPressed: run, child: Text(label)),
  );
  Widget get sample => Container(
    height: 92,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(borderRadius: BorderRadius.circular(15)),
    child: Stack(
      fit: StackFit.expand,
      children: [
        m.photo(0),
        ColoredBox(
          color: id == 'localStyle' && data['localTone'] == 2
              ? Colors.white54
              : Colors.black38,
        ),
        Align(
          alignment: id == 'localStyle'
              ? Alignment.center
              : switch (data['flow']) {
                  1 => const Alignment(0, -.78),
                  2 => const Alignment(0, .78),
                  _ => Alignment.center,
                },
          child: Text(
            id == 'localStyle'
                ? '今天的云好漂亮'
                : m.dan
                ? '好清楚的雪山！'
                : '画面弹幕已关闭',
            style: TextStyle(
              color: id == 'localStyle'
                  ? switch (data['localTone']) {
                      2 => Colors.black,
                      1 => Colors.white,
                      _ => const Color(0xFFDCE8FF),
                    }
                  : Colors.white.withValues(
                      alpha: m.dan ? data['alpha'] ?? 1.0 : 1.0,
                    ),
              fontWeight: FontWeight.w600,
              fontSize: 12.0 + 6.0 * (data['font'] ?? .5),
              shadows: id == 'localStyle' && data['outline'] == false
                  ? null
                  : const [Shadow(blurRadius: 6)],
            ),
          ),
        ),
      ],
    ),
  );
  void confirmSelection() {
    sync(() {
      data['rooms'] = selected.toList();
      if (m.b.id == 'route.Multiview' && selected.isNotEmpty) {
        final slots = selected.length == 1
            ? [m.multiCell]
            : List<int>.generate(selected.length, (i) => i);
        if (slots.length > m.cellCount) data['wallMode'] = 0;
        for (final (i, room) in selected.indexed) {
          m.setCell(slots[i], room);
        }
      } else if (selected.isNotEmpty) {
        data['activeRoom'] = selected.first;
      }
    });
    close();
  }

  List<Widget> contents() {
    switch (id) {
      case 'more':
        return [
          item(
            '布局与操作',
            Icons.dashboard_customize_outlined,
            () => go('layout'),
            subtitle: '移动工具、分组与锁定',
            next: true,
            focus: true,
          ),
          if (m.pendingLive) ...[
            group('当前直播间'),
            item(
              '切换直播间',
              AstraIcons.switchRoom,
              () => close('route.Favorite'),
              next: true,
            ),
            link('chat', AstraIcons.dan),
            link('local', AstraIcons.localTools),
          ] else ...[
            group('播放与画面'),
            item(
              '画质',
              AstraIcons.quality,
              () => close('quality'),
              subtitle: _quality64[data['quality'] ?? 0],
              next: true,
            ),
            item(
              '线路',
              AstraIcons.line,
              () => close('line'),
              subtitle: _routes64[data['line'] ?? 0],
              next: true,
            ),
            link(
              'vpn',
              Icons.vpn_lock_rounded,
              subtitle: m.liveVpnLabel,
              tabular: true,
            ),
            item('画面模式', AstraIcons.fit, () => close('mode'), next: true),
            link('cast', AstraIcons.cast),
            link('pipStyle', AstraIcons.pip),
            link('sleep', Icons.timer_outlined),
            link('roomRecord', AstraIcons.rec),
            link('rewind', AstraIcons.rewind),
            group('互动与内容'),
            link('chat', AstraIcons.dan),
            link('local', AstraIcons.localTools),
            link('translate', AstraIcons.captions),
            link('insights', AstraIcons.rows),
            link('info', Icons.info_outline_rounded),
          ],
        ];
      case 'chat':
        return [
          RoomSegments(
            ['外观', '屏蔽', '更多'],
            section,
            (v) => setState(() => section = v),
          ),
          const SizedBox(height: 12),
          if (section == 0) ...[
            flag('dan', '画面弹幕', true),
            if (m.b.id != 'route.ArchivePlayer')
              flag('showChat', '显示消息列表', true),
            sample,
            const SizedBox(height: 12),
            range('font', '字号', .5),
            range('alpha', '不透明度', 1.0),
            options('flow', ['滚动', '顶部固定', '底部固定']),
          ] else if (section == 1) ...[
            link('blocks', Icons.shield_outlined),
            link('marks', Icons.bookmark_outline),
            flag('blockRepeats', '过滤重复内容', true),
            flag('gifts', '显示礼物', true),
          ] else ...[
            if (!m.pendingLive && !m.localChatOnly)
              link('connect', AstraIcons.refresh),
            link('local', AstraIcons.localTools),
            flag('stamp', '消息时间', false),
            if (!m.pendingLive) link('insights', AstraIcons.rows),
          ],
        ];
      case 'cards':
        final cardPreviewRadius = (data['radius'] ?? .5) * 28.0;
        final previewTokens = PureLiveTokens64.of(context);
        return [
          Material(
            color: previewTokens.surface,
            shape: SurfaceScale64.squircle(
              cardPreviewRadius,
              side: BorderSide(
                color: previewTokens.cardHairline,
                width: previewTokens.borderWidth,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (data['cover'] != false)
                  SizedBox(
                    height: 128,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        m.photo(0),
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
                  ),
                Padding(
                  padding: const EdgeInsets.all(11),
                  child: Row(
                    children: [
                      if (data['face'] != false) ...[
                        DecoratedBox(
                          position: DecorationPosition.foreground,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: previewTokens.isDark
                                  ? Colors.white.withValues(alpha: 0.16)
                                  : previewTokens.cardHairline,
                              width: 0.8,
                            ),
                          ),
                          child: ClipOval(child: m.face(1)),
                        ),
                        const SizedBox(width: 9),
                      ],
                      Expanded(
                        child: m.txt(
                          '阿岚在路上',
                          bold: true,
                          color: previewTokens.ink,
                        ),
                      ),
                      if (data['time'] == true)
                        Text(
                          '1:28',
                          style: TextStyle(
                            fontSize: 12,
                            color: previewTokens.inkMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          group('房间卡片'),
          range('radius', '圆角', .5),
          flag('cover', '显示封面', true),
          flag('face', '显示主播头像', true),
          flag('time', '显示已播时长', false),
          flag('marquee', '长昵称滚动', false),
        ];
      case 'connect':
        return [
          item(
            data['connected'] == true || m.b.stage != 'lost'
                ? '弹幕已连接'
                : '弹幕已断开',
            Icons.wifi_rounded,
            () => sync(() => data['connected'] = true),
            subtitle: '当前直播间 · 仅预览',
          ),
          flag('reconnect', '掉线自动重连', true),
          done(
            '重新连接',
            () => sync(() {
              data['connected'] = true;
              hint = '已恢复示例消息';
            }),
          ),
        ];
      case 'local':
        return [
          group('仅自己可见'),
          link('composer', AstraIcons.send),
          link('localStyle', Icons.palette_outlined),
          link('gift', Icons.card_giftcard_rounded),
          link('marks', Icons.bookmark_outline),
        ];
      case 'gift':
        final n = [1, 5, 10, 99][data['gift'] ?? 0];
        return [
          m.txt('星光  ×  $n', size: 19, bold: true),
          group('模拟礼物 · 不涉及支付'),
          options('gift', ['1', '5', '10', '99']),
          done('添加到本地', () {
            sync(
              () => m.local.add(
                '送出 星光 × ' + [1, 5, 10, 99][data['gift'] ?? 0].toString(),
              ),
            );
            close();
          }),
        ];
      case 'localStyle':
        return [
          sample,
          group('本地消息'),
          range('font', '字号', .5),
          options('localTone', ['主题色', '浅色', '深色']),
          flag('outline', '显示描边', true),
        ];
      case 'mark':
        return [
          group('山野来信'),
          input('填写备注'),
          const SizedBox(height: 12),
          options('tag', ['蓝色', '暖色', '紫色']),
          done('保存标记', () {
            sync(() => data['note'] = field.text.trim());
            back();
          }),
        ];
      case 'marks':
        return [
          input('搜索昵称或备注', onChanged: (s) => setState(() => query = s)),
          const SizedBox(height: 10),
          if (('山野来信 ' + (data['note'] ?? '')).contains(query))
            item(
              '山野来信',
              Icons.bookmark_rounded,
              () => go('mark'),
              subtitle: data['note'] ?? '编辑备注',
              next: true,
            )
          else
            m.txt('没有匹配的标记'),
        ];
      case 'pipStyle':
        return _buildPipStyleSheet();
      case 'roomRecord':
      case 'recordPrefs':
      case 'cellRecord':
        final recordingKey = id == 'cellRecord' && m.isWall
            ? m.wallKey('record')
            : id;
        return [
          group(
            id == 'recordPrefs'
                ? '所有新任务'
                : id == 'cellRecord'
                ? '仅当前画面 · ${m.multiCell + 1}'
                : '仅阿岚在路上',
          ),
          options('$recordingKey.format', ['跟随来源', 'MP4', 'MKV']),
          flag('$recordingKey.chat', '同时保存弹幕', true),
          flag('$recordingKey.auto', '开播时自动录制', false),
          if (id == 'recordPrefs') ...[
            group('最大并行任务'),
            options('tasks', ['1', '2', '3', '4']),
          ] else
            link('recordPrefs', AstraIcons.prefs, subtitle: '查看全局录制参数'),
        ];
      case 'rewind':
        final offset = ((1 - (data['rewind'] ?? .75)) * 300).round();
        return [
          group(offset == 0 ? '正在直播' : '距直播 $offset 秒'),
          Slider(
            value: data['rewind'] ?? .75,
            onChanged: (v) => sync(() => data['rewind'] = v),
          ),
          done('回到直播', () {
            sync(() => data['rewind'] = 1.0);
            close();
          }),
        ];
      case 'episodes':
      case 'scenes':
        return [
          group(
            id == 'episodes' ? '第 ${(data['episodes'] ?? 2) + 1} 集' : '按时间跳转',
          ),
          for (final (i, name)
              in (id == 'episodes'
                      ? ['清晨出发', '穿过云海', '日照金山', '下山路上']
                      : [
                          for (final (i, title) in const [
                            '序幕',
                            '登山',
                            '日出',
                            '返程',
                          ].indexed)
                            _stamp64(m.recordingMarks[i]).substring(3) +
                                '   ' +
                                title,
                        ])
                  .indexed)
            item(
              name,
              id == 'episodes' ? AstraIcons.episodes : AstraIcons.play,
              () => sync(() {
                data[id] = i;
                if (id == 'scenes')
                  data['seek'] = m.recordingMarks[i] / m.recordingLength;
                if (id == 'episodes') {
                  data['seek'] = 0.0;
                  data['scenes'] = 0;
                }
              }),
              active: (data[id] ?? 2) == i,
            ),
        ];
      case 'cast':
        return [
          group('同一网络 · 示例设备'),
          for (final device in ['客厅电视', '卧室投影'])
            item(
              device,
              AstraIcons.cast,
              () => sync(
                () =>
                    data['casting'] = data['casting'] == device ? null : device,
              ),
              active: data['casting'] == device,
              subtitle: data['casting'] == device ? '已选择 · 点击断开' : '点按选择',
            ),
        ];
      case 'insights':
        final insTokens = PureLiveTokens64.of(context);
        return [
          RoomSegments(
            ['本场数据', '留言历史'],
            section,
            (i) => setState(() => section = i),
          ),
          if (section == 0) ...[
            group('阿岚在路上'),
            Text(
              '18.6 万人气',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w700,
                color: insTokens.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '本场已播 1 小时 32 分钟',
              style: TextStyle(
                fontSize: 13.5,
                color: insTokens.inkMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ] else
            for (final row in _dialogue)
              ListTile(title: Text(row.$2), subtitle: Text(row.$1)),
        ];
      case 'composer':
        void send(String text) {
          if (text.isEmpty) return;
          sync(() => m.local.add(text));
          close();
        }
        return [
          input('仅在本地显示', autofocus: true),
          Wrap(
            spacing: 6,
            children: [
              for (final phrase in const ['666', '这风景绝了！', '感谢分享', '来晚了'])
                ActionChip(label: Text(phrase), onPressed: () => send(phrase)),
            ],
          ),
          done('发送到本地', () => send(field.text.trim())),
        ];
      case 'message':
      case 'inspect':
        final (String author, String content) =
            data['pickedMessage'] ?? _dialogue[1];
        return [
          m.txt(author, color: c.primary, bold: true),
          m.txt(content, lines: 2),
          const SizedBox(height: 9),
          item('跟发到本机', AstraIcons.send, () {
            sync(() => m.local.add(content));
            close();
          }),
          link('mark', Icons.bookmark_outline),
          link('blocks', Icons.shield_outlined),
        ];
      case 'info':
        return [
          Row(
            children: [
              m.face(7, radius: 22),
              const SizedBox(width: 10),
              Expanded(child: m.txt('阿岚在路上', size: 16, bold: true)),
            ],
          ),
          group('户外直播'),
          m.txt(_stories.first.$2, lines: 2),
          done(
            m.followed ? '取消关注' : '关注主播',
            () => sync(() => m.followed = !m.followed),
          ),
          link('insights', AstraIcons.rows),
        ];
      case 'blocks':
        final List<String> terms = data['terms'] ??= <String>[];
        return [
          input('添加屏蔽关键词'),
          done('添加关键词', () {
            final word = field.text.trim();
            if (word.isEmpty || terms.contains(word)) return;
            sync(() {
              terms.add(word);
              field.clear();
            });
          }),
          group('已屏蔽'),
          if (terms.isEmpty) m.txt('尚未添加关键词', color: c.onSurfaceVariant),
          for (final word in terms)
            item(
              word,
              Icons.remove_circle_outline,
              () => sync(() => terms.remove(word)),
            ),
        ];
      case 'sleep':
        return [
          options('timer', ['15 分钟', '30 分钟', '60 分钟', '关闭定时'], initial: 3),
          group('仅暂停播放，录制不受影响'),
          done('完成', () => close()),
        ];
      case 'rooms':
        final isMultiview = m.b.id == 'route.Multiview';
        return [
          input('查找房间', onChanged: (s) => setState(() => query = s)),
          if (!m.isWall)
            group(isMultiview ? '已选 ${selected.length} / 4' : '点选切换当前直播间'),
          for (final (i, row) in _stories.indexed)
            if (row.$3.contains(query) || row.$2.contains(query))
              item(
                row.$3,
                AstraIcons.grid,
                () {
                  if (isMultiview) {
                    setState(() {
                      if (!selected.remove(i) && selected.length < 4) {
                        selected.add(i);
                      }
                    });
                  } else {
                    setState(() {
                      selected
                        ..clear()
                        ..add(i);
                    });
                    sync(() => data['activeRoom'] = i);
                  }
                },
                active: isMultiview
                    ? selected.contains(i)
                    : (data['activeRoom'] ?? 0) == i,
              ),
          if (!m.isWall) done(isMultiview ? '确认选择' : '完成切换', confirmSelection),
          if (query.isNotEmpty &&
              !_stories.any(
                (r) => r.$2.contains(query) || r.$3.contains(query),
              ))
            Padding(
              padding: const EdgeInsets.all(16),
              child: m.txt('没有匹配的房间', color: c.onSurfaceVariant),
            ),
        ];
      case 'translate':
      case 'captions':
        return _buildRoomSubtitleDesigner();
      case 'version':
        return [
          group('选择客户端 · 预览模式'),
          for (final label in [
            'Android 手机',
            'Android TV',
            'Windows',
            'macOS',
            'Linux',
            'iOS / iPadOS',
          ])
            item(
              label,
              Icons.devices_rounded,
              () => sync(() => data['package'] = label),
              active: data['package'] == label,
            ),
          if (data['package'] != null)
            group('已选 ' + data['package'] + '，预览不下载'),
        ];
      case 'transcript':
        return [
          group(
            m.b.id == 'route.Multiview'
                ? '画面 ${m.multiCell + 1} · 当前会话'
                : '当前直播间 · 本场字幕',
          ),
          for (final e in [
            '09:40   Look at the sky.',
            '09:40   看那片天空。',
            '09:41   The sun is rising.',
            '09:41   太阳要出来了。',
          ])
            ListTile(title: Text(e)),
          flag('scrollToLast', '跟随最新字幕', true),
        ];
      case 'cell':
        return [
          group(
            '画面 ${m.multiCell + 1} · ' +
                (m.sources[m.multiCell] < 0
                    ? '空位'
                    : _stories[m.sources[m.multiCell]].$3),
          ),
          SwitchListTile(
            title: const Text('使用此画面声音'),
            value: m.multiAudio == m.multiCell,
            onChanged: m.sources[m.multiCell] < 0
                ? null
                : (v) => sync(() => data['audioCell'] = v ? m.multiCell : -1),
          ),
          if (m.isWall && m.sources[m.multiCell] >= 0) ...[
            Row(
              children: [
                Icon(
                  Icons.volume_up_rounded,
                  color: c.onSurfaceVariant,
                  size: 18,
                ),
                Expanded(
                  child: Slider(
                    semanticFormatterCallback: (v) =>
                        '单格音量 ${(v * 100).round()}%',
                    value: m.wallVolume,
                    onChanged: (v) => sync(() => data[m.wallKey('volume')] = v),
                  ),
                ),
                Text(
                  '${(100 * m.wallVolume).round()}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: PureLiveTokens64.of(context).accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            item(
              '画质',
              AstraIcons.quality,
              () => close('quality'),
              subtitle: _quality64[m.wallQuality],
              next: true,
            ),
            item(
              '线路',
              Icons.alt_route_rounded,
              () => close('line'),
              subtitle: _routes64[m.wallLine],
              next: true,
            ),
          ],
          link('cellRecord', AstraIcons.rec),
          link('transcript', AstraIcons.captions),
          link('rooms', AstraIcons.switchRoom),
          if (m.isWall && m.sources[m.multiCell] >= 0)
            item('移除当前画面', Icons.remove_circle_outline_rounded, () {
              sync(() {
                if (m.multiAudio == m.multiCell) data['audioCell'] = -1;
                m.sources[m.multiCell] = -1;
              });
              close();
            }),
        ];
      case 'vpn':
        final currentOpt = m._liveVpnOption ?? _liveVpnOptions64.first;
        void selectVpn((String, String, String, String, bool) opt) {
          sync(() {
            data['vpnNode'] = opt.$1;
            data['vpnLabel'] = opt.$3;
            data['vpnActive'] = opt.$5;
            m.writeSetting64('proxy.roomNode', opt.$1);
            m.writeSetting64('proxy.active', opt.$5);
          });
          if (stack.isEmpty) close();
        }

        final tokens = PureLiveTokens64.of(context);
        final nodes = _liveVpnOptions64.where((o) => o.$5).toList();
        final next = (nodes.indexOf(currentOpt) + 1) % nodes.length;
        return [
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: ShapeDecoration(
              color: tokens.surface,
              shape: SurfaceScale64.squircle(
                14,
                side: BorderSide(
                  color: tokens.cardHairline.withValues(alpha: 0.72),
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Row(children: [
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  m.txt(currentOpt.$2.split(' · ').first, bold: true, color: tokens.ink),
                  m.txt(currentOpt.$4, size: 12, color: tokens.inkMuted),
                ],
              )),
              Material(
                shape: SurfaceScale64.squircle(10),
                color: tokens.accentSoft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  child: m.txt(currentOpt.$3, bold: true, color: tokens.onAccentSoft),
                ),
              ),
            ]),
          ),
          item(
            '断流秒切最优节点',
            Icons.flash_on_rounded,
            () => selectVpn(nodes[next]),
            key: const ValueKey('room64-vpn-failover'),
            subtitle: '当前 ${currentOpt.$2}',
            focus: true,
            tabular: true,
          ),
          group('快捷节点'),
          for (final opt in _liveVpnOptions64)
            item(
              opt.$2,
              opt.$5 ? Icons.vpn_lock_rounded : Icons.bolt_rounded,
              () => selectVpn(opt),
              key: ValueKey('room64-vpn-opt-${opt.$1}'),
              subtitle: opt.$4,
              active: currentOpt == opt,
              tabular: true,
            ),
          item(
            '完整代理中心与分流规则',
            Icons.tune_rounded,
            () => close('proxy.hub'),
            key: const ValueKey('room64-vpn-open-hub'),
            next: true,
          ),
        ];
      case 'archiveMenu':
        return [
          link('episodes', AstraIcons.episodes),
          link('scenes', AstraIcons.rows),
          item(
            '播放速度',
            AstraIcons.seekAhead,
            () => close('rate'),
            subtitle: _speed64[data['rate'] ?? 2],
            next: true,
          ),
          link('captions', AstraIcons.captions),
        ];
      default:
        return const [SizedBox.shrink()];
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = PureLiveTokens64.of(context);
    return PopScope(
      canPop: stack.isEmpty,
      onPopInvokedWithResult: (ok, result) {
        if (!ok) back();
      },
      child: Column(
        children: [
          PanelTitle64(
            tools64[id]!.$1,
            back: stack.isEmpty ? null : back,
            close: () => close(),
          ),
          Divider(
            height: 1,
            thickness: tokens.borderWidth,
            color: tokens.hairline,
          ),
          if (hint.isNotEmpty) Text(hint),
          if (id == 'translate' || id == 'captions')
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: _subtitlePreview(),
            ),
          Expanded(
            child: PageStorage(
              bucket: pages,
              child: ListView(
                key: PageStorageKey(id),
                primary: false,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 22),
                children: contents(),
              ),
            ),
          ),
          if (m.isWall && id == 'rooms') ...[
            Divider(height: 1, color: c.outlineVariant),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: m.txt(
                      '已选 ${selected.length} / 4',
                      size: 13,
                      color: c.onSurfaceVariant,
                    ),
                  ),
                  FilledButton(
                    onPressed: selected.isEmpty ? null : confirmSelection,
                    child: const Text('确认选择'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
