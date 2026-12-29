part of 'framework.dart';

// Preview feeds are keyed by identity, never by the visible grid position.
const _channelData = [
  ('fly_2', '风起雪山，等日照金山', '阿岚在路上', '18.6万', '户外'),
  ('eat_0', '深夜窑炉，第一份披萨', '小北的厨房', '8.5万', '美食'),
  ('sleep_8', '潮起时，远方的海湾', '林间的风', '6.7万', '自然'),
  ('fly_9', '今天开着小蓝去旅行', '日落放映社', '3.8万', '汽车'),
  ('eat_5', '周五的街角餐厅', '街角食堂', '2.9万', '探店'),
  ('fly_10', '晚霞与古城的钟声', '小鹿在路上', '2.3万', '人文'),
  ('fly_4', '在海上住一晚', '阿海漫游记', '1.9万', '度假'),
  ('sleep_2', '把城市放在身后', '风的方向', '1.6万', '徒步'),
  ('fly_0', '北方的冬日木屋', '雪松', '9840', '生活'),
  ('fly_1', '湖畔营地搭建日记', '阿新今天露营', '9783', '露营'),
  ('fly_11', '守望灯塔，等船归港', '一帧海岸', '8517', '航海'),
  ('fly_12', '清晨在泳池边', '海岛漫游', '7906', '运动'),
  ('fly_8', '漫步滨海湾花园', '夜游城市', '6573', '建筑'),
  ('sleep_7', '沿街的红砖老屋', '镜头故事', '5800', '街拍'),
  ('fly_6', '空中漫游历史街区', '阿飞航拍', '5026', '航拍'),
  ('eat_9', '一杯手冲的时间', '一粒咖啡豆', '3821', '咖啡'),
  ('sleep_11', '窗外的城市天际线', '风景收集员', '2733', '城市'),
  ('fly_5', '山谷村落里的清晨', '林间小筑', '1602', '乡村'),
];
const _platformTitles = ['哔哩哔哩', '斗鱼', '虎牙', '抖音', '快手'];

/// Transient navigation state for one visit. Never saved as a layout preference.
typedef ChannelPosition64 = ({
  String? section,
  int source,
  int sort,
  double offset,
  bool recovered,
});

extension _Channels on _Frame {
  String get areaTitle => widget.areaName ?? '户外';
  int get areaSource {
    final i = _channelData.indexWhere((r) => r.$5 == areaTitle);
    return i < 0 ? -1 : i % _sites.length;
  }

  void rememberChannel() {
    if (!isChannelPage) return;
    widget.onChannelPosition?.call((
      section: hasSections ? currentId : null,
      source: sourceIndex,
      sort: ordering,
      offset: subpageScroll.hasClients ? subpageScroll.offset : 0.0,
      recovered: values['recovered'] == true,
    ));
  }

  bool get isChannelPage => const {
    'route.Favorite',
    'route.Initial',
    'route.FavoriteAreas',
    'route.Areas',
    'route.AreaRooms',
    'route.Popular',
  }.contains(b.id);
  bool get following => isChannelPage && b.group == 'home';
  bool get channelAreas => b.kind == 'areas';
  bool get roomList => b.id == 'route.AreaRooms';
  bool get popular => b.id == 'route.Popular';
  bool get selecting => values['select'] ??= b.stage == 'batch';
  bool get unavailable =>
      ['error', 'loading', 'empty'].contains(b.stage) &&
      values['recovered'] != true;
  Set<int> get picks =>
      values['selection'] ??= b.stage == 'batch' ? <int>{0, 2} : <int>{};
  int get sourceIndex => values['source'] ?? -1;
  int get ordering => values['sort'] ?? 0;
  int countFor(int group) =>
      b.stage == 'empty' && unavailable ? 0 : const [12, 3, 8][group];
  int sourceFor(int i) => roomList && areaSource >= 0
      ? areaSource
      : popular
      ? tab
      : i % _sites.length;
  bool get savedTab => channelAreas && tab == 1;
  void toggleArea(String name) {
    update(() {
      if (!savedAreas.add(name)) savedAreas.remove(name);
    });
    widget.onFollowedAreas?.call(Set.unmodifiable(savedAreas));
  }

  List<int> get visibleChannels {
    final n = following
        ? countFor(tab)
        : channelAreas
        ? 16
        : _channelData.length;
    final offset = following
        ? [0, 12, 4][tab]
        : popular
        ? tab * 3
        : 0;
    final shown = [
      for (int j = 0; j < n; j++) (j + offset) % _channelData.length,
    ];
    if (savedTab)
      shown.removeWhere((i) => !savedAreas.contains(_channelData[i].$5));
    if (sourceIndex >= 0 && !popular)
      shown.removeWhere((i) => sourceFor(i) != sourceIndex);
    if (ordering == 1)
      channelAreas ? shown.sort((a, b) => b.compareTo(a)) : shown.sort();
    if (ordering == 2)
      shown.sort(
        (a, b) => channelAreas
            ? _channelData[a].$5.compareTo(_channelData[b].$5)
            : _channelData[a].$3.compareTo(_channelData[b].$3),
      );
    if (ordering == 3) {
      if (channelAreas) {
        shown.sort(
          (a, b) => (savedAreas.contains(_channelData[b].$5) ? 1 : 0).compareTo(
            savedAreas.contains(_channelData[a].$5) ? 1 : 0,
          ),
        );
      } else {
        shown.sort((a, b) => b.compareTo(a));
      }
    }
    return shown;
  }

  void changePick(int id) => update(() {
    if (!picks.add(id)) picks.remove(id);
  });
  void channelTool(BuildContext context, String id) {
    if (id == 'reload') {
      if (unavailable) {
        update(() => values['recovered'] = true);
        return;
      }
      if (b.id == 'route.Search') {
        runQuery(finder.text);
      } else {
        fire(id);
      }
      return;
    }
    if (id == 'sort') {
      choose(
        context,
        '排序方式',
        channelAreas
            ? const ['默认顺序', '直播间数量', '分区名称', '已关注优先']
            : const ['默认顺序', '人气优先', '主播名称', '最近添加'],
        ordering,
        (v) => update(() => values['sort'] = v),
      );
      return;
    }
    if (id == 'filter') {
      choosePlatform(context);
      return;
    }
    fire(id);
  }

  Future<void> choose(
    BuildContext context,
    String title,
    List<String> items,
    int current,
    ValueChanged<int> onSelect, {
    bool sites = false,
  }) async {
    final result = await shortChoice(
      context,
      title,
      items,
      current,
      sites: sites,
    );
    if (mounted && result != null) onSelect(result);
  }

  void choosePlatform(BuildContext ctx) =>
      choose(ctx, '直播平台', ['全部平台', ..._platformTitles], sourceIndex + 1, (v) {
        update(() {
          values['source'] = v - 1;
          if (channelAreas || searchHost) {
            values['recovered'] = true;
            values.remove('showFailure');
          }
        });
      }, sites: true);
  void setChannelTab(int i) {
    if (channelAreas && i == 2) {
      fire('route.Iptv');
      return;
    }
    if (tab == i) return;
    update(() {
      tab = i;
      values.remove('source');
      values.remove('showFailure');
      values['recovered'] = true;
      picks.clear();
      values['select'] = false;
    });
  }

  Widget channels(BuildContext context) {
    final items = visibleChannels;
    final feed = sampleResult(channelResults(context, items));
    return frame(
      context,
      b.title,
      Column(
        verticalDirection: pref("filter") == 1
            ? VerticalDirection.up
            : VerticalDirection.down,
        children: [
          if (selecting)
            selectionHeader(context, items)
          else
            zoneHost(1, channelFilters(context)),
          Expanded(
            child: widget.spec.miniPlayer ? miniFeed(context, feed) : feed,
          ),
        ],
      ),
      head: channelHeader(context),
      nav: roomNavigation,
    );
  }

  void returnToAreas() =>
      fire(widget.onChannelPosition == null ? 'route.Areas' : 'areaBack');

  Widget areaHeading() {
    final site = areaSource;
    // The back action and category identity stay anchored. Only real
    // shortcuts take part in the reorderable portion of this row.
    final search = individual(
      'button:search',
      '搜索',
      AstraIcons.search,
      () => fire('search'),
      IconButton(
        tooltip: '搜索',
        onPressed: () => fire('search'),
        icon: const Icon(AstraIcons.search, size: 21),
      ),
    );
    return Builder(
      builder: (ctx) {
        final tokens = PureLiveTokens64.of(ctx);
        final actions = rowKeys(0);
        final edited = actions.any(separated) || separated('button:search');
        final title = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            txt(areaTitle, size: 16, bold: true, color: tokens.ink),
            if (site >= 0)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  mark(site, 13),
                  const SizedBox(width: 5),
                  Flexible(
                    child: txt(
                      _platformTitles[site],
                      size: 11,
                      color: tokens.inkMuted,
                    ),
                  ),
                ],
              ),
          ],
        );
        return DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.canvas,
            border: Border(
              bottom: BorderSide(
                color: tokens.hairline.withValues(alpha: 0.55),
                width: 0.75,
              ),
            ),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回分区',
                  icon: const Icon(Icons.arrow_back_rounded, size: 21),
                  onPressed: returnToAreas,
                ),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      vertical: edited && actions.isNotEmpty
                          ? (b.desktop ? 1 : 5)
                          : 4,
                    ),
                    child: Row(
                      children: [
                        Expanded(child: title),
                        if (edited && actions.isNotEmpty)
                          Expanded(flex: 2, child: zoneRow(0, actions))
                        else if (!edited)
                          search,
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget channelHeader(BuildContext context) {
    if (roomList) return areaHeading();
    final tokens = PureLiveTokens64.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.canvas,
        border: Border(
          bottom: BorderSide(
            color: tokens.hairline.withValues(alpha: 0.5),
            width: 0.75,
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          textDirection: pref("head") == 1
              ? TextDirection.rtl
              : TextDirection.ltr,
          children: [
            individual(
              'button:menu',
              '主菜单',
              Icons.menu_rounded,
              () => homeMenu(context),
              SizedBox.square(
                dimension: 48,
                child: IconButton(
                  tooltip: '主菜单',
                  onPressed: () => homeMenu(context),
                  icon: const Icon(Icons.menu_rounded, size: 21),
                ),
              ),
            ),
            Expanded(
              child: headerSide
                  ? Center(child: txt(b.title, size: 17, bold: true, color: tokens.ink))
                  : topicRow(context),
            ),
            individual(
              'button:search',
              '搜索',
              AstraIcons.search,
              () => fire('search'),
              SizedBox.square(
                dimension: 48,
                child: IconButton(
                  tooltip: '搜索',
                  onPressed: () => fire('search'),
                  icon: const Icon(AstraIcons.search, size: 21),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The label depends on the available slot, including when the user drags
  // the same action back from the title row. The business action never changes.
  Widget areaFollowButton(BuildContext context, double space) {
    final tokens = PureLiveTokens64.of(context);
    final active = savedAreas.contains(areaTitle);
    final followLabel = active ? '已关注' : '关注分区';
    final scale = MediaQuery.textScalerOf(context).scale(13);
    final condensed = space < 52 + 4 * scale;
    final iconOnly = space < 44 + 3 * scale;
    return Semantics(
      toggled: active,
      label: '$followLabel · $areaTitle',
      excludeSemantics: true,
      onTap: () => toggleArea(areaTitle),
      child: Tooltip(
        message: '$followLabel · $areaTitle',
        child: TextButton(
          onPressed: () => toggleArea(areaTitle),
          style: TextButton.styleFrom(
            minimumSize: const Size(44, 36),
            padding: EdgeInsets.symmetric(horizontal: iconOnly ? 6 : 12),
            foregroundColor: active ? tokens.onAccentSoft : tokens.onAccent,
            backgroundColor: active ? tokens.accentSoft : tokens.accent,
            shape: SurfaceScale64.squircle(
              18,
              side: active
                  ? BorderSide(
                      color: tokens.accent.withValues(alpha: 0.32),
                      width: 0.8,
                    )
                  : BorderSide.none,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? AstraIcons.heartActive : AstraIcons.heart,
                size: 16,
              ),
              if (!iconOnly) ...[
                const SizedBox(width: 6),
                Text(
                  active
                      ? '已关注'
                      : condensed
                      ? '关注'
                      : followLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget channelFilters(BuildContext context) {
    final scrollActions =
        const {
          'ui.home.jump',
          'detail.safe',
          'detail.areaSafe',
        }.contains(widget.spec.id)
        ? widget.spec.id == 'detail.areaSafe'
              ? const ['回到顶部']
              : widget.spec.items
        : const <String>[];
    void move(int i) {
      if (!subpageScroll.hasClients) return;
      final where = i == 0 ? 0.0 : subpageScroll.position.maxScrollExtent;
      if (widget.reduce) {
        subpageScroll.jumpTo(where);
        return;
      }
      subpageScroll.animateTo(
        where,
        duration: const Duration(milliseconds: 210),
        curve: Curves.easeOutCubic,
      );
    }

    for (final (i, name) in scrollActions.indexed) {
      addBit(
        'tool:jump$i',
        name,
        i == 0
            ? Icons.vertical_align_top_rounded
            : Icons.vertical_align_bottom_rounded,
        () => move(i),
      );
    }
    if (!roomList && !popular)
      addBit(
        'button:filter',
        '直播平台',
        Icons.tune_rounded,
        () => choosePlatform(context),
      );
    if (channelAreas)
      addBit(
        'button:customArea',
        '抖音 · 补充分区',
        Icons.add_rounded,
        () => fire('ui.discover.custom-area'),
      );
    if (!channelAreas && !unavailable)
      addBit(
        'button:batch',
        following ? '多选直播间' : '批量关注',
        Icons.checklist_rounded,
        () {
          update(() {
            picks.clear();
            values['select'] = true;
          });
        },
      );
    addBit('button:tools', '编辑工具', AstraIcons.roomMenu, zoneSettings);
    final show = layout.items.isNotEmpty;
    final active = savedAreas.contains(areaTitle);
    final followLabel = active ? '已关注' : '关注分区';
    if (roomList)
      addBit(
        'button:areaFollow',
        followLabel,
        active ? AstraIcons.heartActive : AstraIcons.heart,
        () => toggleArea(areaTitle),
        active: active,
      );
    return Padding(
      padding: EdgeInsets.fromLTRB(inset, 2, 6, 1),
      child: LayoutBuilder(
        builder: (ctx, c) {
          final narrow = c.maxWidth < 305;
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: roomList
                      ? inlineBit(
                          'button:areaFollow',
                          LayoutBuilder(
                            builder: (ctx, limits) =>
                                areaFollowButton(ctx, limits.maxWidth),
                          ),
                        )
                      : popular
                      ? txt(
                          unavailable
                              ? b.stage == 'loading'
                                    ? '正在加载'
                                    : '热门直播'
                              : '正在热播',
                          bold: true,
                          size: 13,
                          color: colors.onSurfaceVariant,
                        )
                      : inlineBit(
                          'button:filter',
                          LayoutBuilder(
                            builder: (chipCtx, chipBox) {
                              final tokens = PureLiveTokens64.of(chipCtx);
                              final activeFilter = sourceIndex >= 0;
                              final tightChip = chipBox.maxWidth < 74;
                              final showLogo =
                                  sourceIndex >= 0 && chipBox.maxWidth >= 64;
                              final pillShape = SurfaceScale64.squircle(
                                11,
                                side: BorderSide(
                                  color: activeFilter
                                      ? tokens.accent.withValues(
                                          alpha: tokens.isDark ? 0.45 : 0.36,
                                        )
                                      : tokens.cardHairline,
                                  width: tokens.borderWidth,
                                ),
                              );
                              return InkWell(
                                customBorder: pillShape,
                                onTap: () => choosePlatform(chipCtx),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 44),
                                  child: Center(
                                    widthFactor: 1,
                                    child: DecoratedBox(
                                      decoration: ShapeDecoration(
                                        color: activeFilter
                                            ? tokens.accentSoft
                                            : tokens.surface,
                                        shape: pillShape,
                                      ),
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: tightChip ? 5 : 9,
                                          vertical: 5,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (showLogo) ...[
                                              mark(sourceIndex, 15),
                                              const SizedBox(width: 5),
                                            ],
                                            Flexible(
                                              child: txt(
                                                sourceIndex < 0
                                                    ? (narrow && !channelAreas
                                                          ? '全部'
                                                          : '全部平台')
                                                    : _platformTitles[sourceIndex],
                                                size: 12.5,
                                                bold: true,
                                                color: activeFilter
                                                    ? tokens.onAccentSoft
                                                    : tokens.ink,
                                              ),
                                            ),
                                            if (!tightChip)
                                              const SizedBox(width: 2),
                                            Icon(
                                              Icons.keyboard_arrow_down_rounded,
                                              size: tightChip ? 14 : 16,
                                              color: activeFilter
                                                  ? tokens.onAccentSoft
                                                  : tokens.inkMuted,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ),
              if (show)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.min(
                      scrollActions.isNotEmpty
                          ? math.max(
                              0.0,
                              c.maxWidth - 90 - (2 + scrollActions.length) * 48,
                            )
                          : c.maxWidth * .38,
                      math.max(88.0, c.maxWidth * .45),
                    ),
                  ),
                  child: tools(context),
                ),
              if (channelAreas)
                inlineBit(
                  'button:customArea',
                  IconButton(
                    tooltip: '抖音 · 补充分区',
                    icon: const Icon(Icons.add_rounded, size: 22),
                    onPressed: () => fire('ui.discover.custom-area'),
                  ),
                ),
              if (!channelAreas && !unavailable)
                inlineBit(
                  'button:batch',
                  IconButton(
                    tooltip: following ? '多选直播间' : '批量关注',
                    icon: const Icon(Icons.checklist_rounded, size: 21),
                    onPressed: () => update(() {
                      picks.clear();
                      values['select'] = true;
                    }),
                  ),
                ),
              for (final (i, name) in scrollActions.indexed)
                inlineBit(
                  'tool:jump$i',
                  IconButton(
                    tooltip: name,
                    icon: Icon(
                      i == 0
                          ? Icons.vertical_align_top_rounded
                          : Icons.vertical_align_bottom_rounded,
                      size: 20,
                    ),
                    onPressed: () => move(i),
                  ),
                ),
              inlineBit(
                'button:tools',
                IconButton(
                  tooltip: '编辑工具',
                  onPressed: zoneSettings,
                  icon: const Icon(AstraIcons.roomMenu, size: 19),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget selectionHeader(BuildContext context, List<int> items) {
    final tokens = PureLiveTokens64.of(context);
    final all = items.isNotEmpty && items.every(picks.contains);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.accentSoft,
        border: Border(
          bottom: BorderSide(
            color: tokens.accent.withValues(alpha: 0.22),
            width: 0.75,
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '取消多选',
            onPressed: () => update(() {
              picks.clear();
              values['select'] = false;
            }),
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
          Expanded(
            child: Text(
              '已选 ${picks.length}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: tokens.onAccentSoft,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          TextButton(
            onPressed: () => update(() {
              if (all) {
                picks.removeAll(items);
              } else {
                picks.addAll(items);
              }
            }),
            child: Text(all ? '取消全选' : '全选'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton.tonal(
              onPressed: picks.isEmpty ? null : () => fire('route.FollowBatch'),
              child: const Text('批量管理'),
            ),
          ),
        ],
      ),
    );
  }

  // Keep the column picker, its advanced counterpart and the grid in sync.
  // A category needs room for a count and two corner actions, not an avatar.
  double get cardGap => switch (pref('gap')) {
    1 => 6.0,
    2 => 18.0,
    _ => b.wide ? 14.0 : 10.0,
  };
  double gridEdge(double width) =>
      width < 360 && pref('margin') == 0 ? 9.0 : inset;
  bool listCards(double width, double scale) =>
      values['cover'] == false || density == 2 || scale > 1.36 || width < 300;
  int allowedCardColumns(double available, double scale) {
    final usable = available - 2 * gridEdge(available);
    final minWidth = listCards(available, scale)
        ? 245.0
        : channelAreas && scale <= 1.05
        ? 101.0
        : 133.0;
    return ((usable + cardGap) / (minWidth + cardGap)).floor().clamp(1, 6);
  }

  int get availableColumns {
    final rail = roomNavigation && sidePreferred
        ? (b.width < 550 ? 67 : 78)
        : 0;
    if (searchHost && authorMode) return profileColumns(b.width - rail);
    return allowedCardColumns(b.width - rail, widget.fontScale * b.scale);
  }

  Widget channelResults(BuildContext ctx, List<int> items) {
    final busy = unavailable && b.stage == 'loading',
        failed = unavailable && b.stage == 'error';
    if (failed ||
        (unavailable && !busy) ||
        (items.isEmpty && !(busy && searchHost))) {
      final named = roomList
          ? (widget.areaName ?? '户外')
          : following
          ? '关注列表'
          : channelAreas
          ? '分区'
          : popular
          ? sections[currentId]!
          : '热门直播';
      final title = failed
          ? '$named加载失败'
          : sourceIndex >= 0
          ? '此平台暂无内容'
          : following
          ? '还没有关注的主播'
          : roomList
          ? '这个分区暂无直播'
          : channelAreas
          ? (savedTab ? '还没有关注的分区' : '暂无可用分区')
          : '这个平台暂无热门直播';
      final help = failed
          ? roomList || channelAreas || popular
                ? '暂时未能获取列表，请稍后重试'
                : '请检查网络连接后重试'
          : sourceIndex >= 0
          ? '换个平台，或查看全部平台'
          : following
          ? '关注喜欢的主播，在这里看开播动态'
          : roomList
          ? '换个分区看看正在直播的房间'
          : channelAreas
          ? (savedTab ? '在全部分区点按爱心，即可添加到这里' : '可切换直播平台或重新刷新')
          : '切换平台看看其他直播';
      final action = failed
          ? '重试'
          : sourceIndex >= 0
          ? '全部平台'
          : following
          ? '搜索直播间'
          : roomList
          ? '返回分区'
          : savedTab
          ? '浏览全部分区'
          : '刷新';
      return LayoutBuilder(
        builder: (c, box) {
          final browse = roomList || channelAreas || popular;
          final withDetails = failed && browse;
          final short =
              box.maxHeight < 234 ||
              browse && box.maxHeight < 300 && box.maxWidth > 430;
          final tokens = PureLiveTokens64.of(c);
          final icon = DecoratedBox(
            decoration: ShapeDecoration(
              color: failed
                  ? tokens.danger.withValues(alpha: 0.12)
                  : tokens.accentSoft,
              shape: SurfaceScale64.squircle(
                short ? 16 : 20,
                side: BorderSide(
                  color: (failed ? tokens.danger : tokens.accent).withValues(
                    alpha: 0.24,
                  ),
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(short ? 12 : 17),
              child: Icon(
                failed
                    ? AstraIcons.loadError
                    : following
                    ? AstraIcons.heartActive
                    : popular
                    ? AstraIcons.hot
                    : roomList
                    ? AstraIcons.offline
                    : AstraIcons.area,
                size: short ? 28 : 33,
                color: failed ? tokens.danger : tokens.accent,
              ),
            ),
          );
          final message = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              txt(title, size: short ? 16 : 18, bold: true, lines: 2),
              const SizedBox(height: 6),
              Text(
                help,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              SizedBox(height: short ? 10 : 18),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () {
                      if (failed) {
                        channelTool(ctx, 'reload');
                      } else if (sourceIndex >= 0) {
                        update(() => values.remove('source'));
                      } else if (following) {
                        fire('search');
                      } else if (roomList) {
                        returnToAreas();
                      } else if (savedTab) {
                        setChannelTab(0);
                      } else {
                        channelTool(ctx, 'reload');
                      }
                    },
                    icon: Icon(
                      failed
                          ? AstraIcons.refresh
                          : following
                          ? AstraIcons.search
                          : roomList
                          ? AstraIcons.area
                          : AstraIcons.refresh,
                      size: 16,
                    ),
                    label: Text(action),
                  ),
                  if (withDetails)
                    TextButton(
                      onPressed: () => update(
                        () => values['showFailure'] =
                            values['showFailure'] != true,
                      ),
                      child: Text(
                        values['showFailure'] == true ? '收起详情' : '详情',
                      ),
                    ),
                ],
              ),
              if (withDetails && values['showFailure'] == true)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: Text(
                      roomList
                          ? '可返回分区，选择其他分类继续观看。'
                          : popular
                          ? '当前平台未返回热门列表，可切换平台重试。'
                          : '可切换平台或查看已关注的分区。',
                      key: const ValueKey('area-failure-detail'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        height: 1.48,
                        color: colors.onSurfaceVariant,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
            ],
          );
          return Center(
            child: SingleChildScrollView(
              primary: false,
              padding: EdgeInsets.symmetric(
                horizontal: 16,
                vertical: short ? 6 : 20,
              ),
              child: short && box.maxWidth > 430
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        icon,
                        const SizedBox(width: 22),
                        Flexible(child: message),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [icon, const SizedBox(height: 14), message],
                    ),
            ),
          );
        },
      );
    }
    return LayoutBuilder(
      builder: (ctx, c) {
        final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
        final slim = listCards(c.maxWidth, scale);
        final gap = cardGap;
        final edge = gridEdge(c.maxWidth);
        final width = c.maxWidth - edge * 2;
        final min = slim
            ? 415
            : density == 0
            ? 268
            : channelAreas
            ? (c.maxWidth < 500 && scale <= 1.05 ? 101 : 142)
            : c.maxWidth < 500
            ? 142
            : b.wide &&
                  b.height < 720 &&
                  scale <= 1.05 &&
                  width >= 760 &&
                  width < 810
            ? 178
            : 191;
        final auto = ((width + gap) / (min + gap)).floor().clamp(
          1,
          slim
              ? 3
              : channelAreas
              ? 7
              : 6,
        );
        final maxCount = allowedCardColumns(c.maxWidth, scale);
        final n = widget.spec.id == 'detail.foldHome'
            ? math.min(maxCount, 4)
            : pref('columns') == 0
            ? auto
            : pref('columns').clamp(1, maxCount);
        final tileWidth = (width - (n - 1) * gap) / n;
        final coverHeight = tileWidth * 9 / 16;
        final baseline = (channelAreas ? 37 : 40) * scale + 21;
        // If the next row misses by only a few pixels, trim the metadata
        // padding equally across all rows. Keep labels and 16:9 covers intact.
        final fullRows =
            ((c.maxHeight - 4 + gap) / (coverHeight + baseline + gap))
                .ceil()
                .clamp(1, 12);
        final fitting = (c.maxHeight - 8 + gap) / fullRows - gap - coverHeight;
        final lines = !slim && scale <= 1.05 && fitting >= baseline - 6
            ? math.min(baseline, fitting)
            : baseline;
        final height = slim ? (38.0 + 51 * scale) : tileWidth * 9 / 16 + lines;
        return GridView.builder(
          primary: false,
          controller: isChannelPage ? subpageScroll : null,
          key: ValueKey((b.id, tab, sourceIndex, ordering, slim)),
          padding: EdgeInsets.fromLTRB(edge, 4, edge, 18),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: n,
            crossAxisSpacing: gap,
            mainAxisSpacing: gap,
            mainAxisExtent: height,
          ),
          itemCount: busy
              ? searchHost
                    ? n * fullRows
                    : math.min(
                        items.isEmpty ? n * 4 : items.length,
                        n * fullRows,
                      )
              : items.length,
          itemBuilder: (c, i) =>
              channelCard(c, busy ? 0 : items[i], slim, busy, lines, tileWidth),
        );
      },
    );
  }

  Widget areaHeart(String name) => Builder(
    builder: (ctx) {
      final tokens = PureLiveTokens64.of(ctx);
      final liked = savedAreas.contains(name);
      final label = (liked ? '取消关注' : '关注') + '分区 · ' + name;
      return Semantics(
        toggled: liked,
        child: SizedBox.square(
          dimension: 44,
          child: IconButton(
            tooltip: label,
            padding: EdgeInsets.zero,
            icon: DecoratedBox(
              decoration: BoxDecoration(
                color: liked ? tokens.accentSoft : const Color(0xA810141D),
                shape: BoxShape.circle,
                border: Border.all(
                  color: liked
                      ? tokens.accent.withValues(alpha: 0.5)
                      : const Color(0x2EFFFFFF),
                  width: liked ? 0.8 : 0.5,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(5.5),
                child: Icon(
                  liked ? AstraIcons.heartActive : AstraIcons.heart,
                  size: 15.5,
                  color: liked ? tokens.onAccentSoft : Colors.white,
                ),
              ),
            ),
            onPressed: () => toggleArea(name),
          ),
        ),
      );
    },
  );

  Widget channelCard(
    BuildContext ctx,
    int i,
    bool slim,
    bool busy,
    double lines,
    double width, {
    _CardPreview64? preview,
  }) {
    final tokens = PureLiveTokens64.of(ctx);
    final (key, title, name, popularity, area) = _channelData[i];
    final chosen = selecting && picks.contains(i);
    final offline = following && tab == 2 || searchOffline(i),
        replay = preview?.replay ?? (following && tab == 1);
    final isLive = !channelAreas && !offline && !replay;
    // A layout toggle may change presentation but never a channel's identity.
    final longExample = widget.spec.id == 'detail.longName' && i == 0;
    final host = longExample
        ? widget.spec.items.first
        : b.stage == 'marquee' && i == 0
        ? '追着日落的阿澈和他的徒步伙伴'
        : name;
    final bool scrollNames =
        !channelAreas &&
        (preview?.marquee ??
            values['marquee'] ??
            (personal.containsKey(storageKey('marquee')) ||
                    personal.containsKey('marquee')
                ? pref('marquee') == 1
                : b.stage == 'marquee'));
    final caption = channelAreas ? area : title;
    final detail = channelAreas ? '${18 + i} 个直播间' : host;
    final double cardRadius =
        preview?.radius ??
        (values['radius'] == null
            ? (width < 166 ? 13.0 : 16.0)
            : (values['radius'] * 28.0));
    final skeletonTone = tokens.surfaceSecondary;
    Widget segment(double fraction) => FractionallySizedBox(
      widthFactor: fraction,
      child: Container(
        height: 9,
        decoration: BoxDecoration(
          color: skeletonTone,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
    final avatarVisible =
        (preview?.avatar ?? values['face'] ?? pref('avatar') == 0) &&
        !channelAreas &&
        (!slim || width > 280);
    final avatarRadius = width < 166 ? 9.0 : 10.0;
    final meta = Padding(
      padding: EdgeInsets.symmetric(horizontal: width < 166 ? 8 : 11),
      child: Column(
        verticalDirection: pref('cardHeader') == 1
            ? VerticalDirection.up
            : VerticalDirection.down,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          busy
              ? segment(.84)
              : txt(
                  caption,
                  size: width < 166 ? 13 : 14,
                  bold: true,
                  color: tokens.ink,
                ),
          SizedBox(height: busy && !avatarVisible ? 10 : 4),
          Row(
            textDirection: pref('cardInfo') == 1
                ? TextDirection.rtl
                : TextDirection.ltr,
            children: [
              if (avatarVisible) ...[
                if (busy)
                  CircleAvatar(
                    radius: avatarRadius,
                    backgroundColor: skeletonTone,
                  )
                else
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
                    child: ClipOval(child: face(i, radius: avatarRadius)),
                  ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: busy
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: segment(.55),
                      )
                    : preview?.anchor == false
                    ? const SizedBox.shrink()
                    : scrollNames
                    ? _OverflowName(
                        text: detail,
                        reduce:
                            widget.reduce ||
                            MediaQuery.disableAnimationsOf(ctx),
                        color: tokens.inkMuted,
                      )
                    : Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: tokens.inkMuted,
                          height: 1.4,
                          fontFeatures: channelAreas
                              ? const [FontFeature.tabularFigures()]
                              : null,
                        ),
                      ),
              ),
              if (!busy &&
                  (preview?.duration ??
                      values['time'] ??
                      (personal.containsKey(storageKey('cardTime')) ||
                              personal.containsKey('cardTime')
                          ? pref('cardTime') == 1
                          : b.stage == 'time' ||
                                (widget.spec.id == 'detail.longName' &&
                                    i == 0))) &&
                  !offline &&
                  !replay) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: longExample ? '已播 2 小时 15 分钟' : '已播 1 小时 28 分钟',
                  child: Text(
                    longExample ? '2:15' : '1:28',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 11,
                      color: tokens.inkSubtle,
                      height: 1.3,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
    Widget badge(String text, {IconData? icon}) => DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xA810141D),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: const Color(0x2EFFFFFF), width: 0.5),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11.5, color: Colors.white),
              const SizedBox(width: 3),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                  height: 1.2,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final cover = busy
        ? ColoredBox(color: skeletonTone)
        : Stack(
            fit: StackFit.expand,
            children: [
              if (widget.spec.id == 'detail.cardFallback' &&
                  i == 0 &&
                  values['reloaded'] != true)
                ColoredBox(
                  color: tokens.surfaceElevated,
                  child: Center(
                    child: TextButton.icon(
                      label: const Text('重新加载'),
                      icon: const Icon(Icons.broken_image_outlined),
                      onPressed: () => update(() => values['reloaded'] = true),
                    ),
                  ),
                )
              else
                Image(image: img('$key.jpg'), fit: BoxFit.cover),
              if (offline) const IgnorePointer(child: ColoredBox(color: Color(0x4D10141D))),
              // Smooth 36% bottom optical gradient scrim for clean pill legibility.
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
              if (!popular && !roomList && (preview?.platform ?? true))
                Positioned(
                  left: pref('cardBadge') == 0 || selecting ? 7 : null,
                  right: pref('cardBadge') == 1 && !selecting ? 7 : null,
                  top: 7,
                  child: Builder(
                    builder: (context) {
                      final platform = sourceFor(i);
                      final text = _platformTitles[platform];
                      final expanded =
                          !slim &&
                          width >= 166 &&
                          MediaQuery.textScalerOf(context).scale(10.5) <= 12;
                      return Semantics(
                        label: text,
                        excludeSemantics: true,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: expanded
                                ? const Color(0xA810141D)
                                : const Color(0xEB10141D),
                            borderRadius: BorderRadius.circular(
                              expanded ? 12 : 8,
                            ),
                            border: Border.all(
                              color: const Color(0x2EFFFFFF),
                              width: 0.5,
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              expanded && isLive ? 5.5 : 3,
                              2.5,
                              expanded ? 6.5 : 3,
                              2.5,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (expanded && isLive) ...[
                                  const ExcludeSemantics(
                                    child: SizedBox(
                                      width: 5.5,
                                      height: 5.5,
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
                                  const SizedBox(width: 4),
                                ],
                                mark(platform, 15),
                                if (expanded) ...[
                                  const SizedBox(width: 3.5),
                                  txt(
                                    text,
                                    size: 10.5,
                                    bold: true,
                                    color: Colors.white,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (!channelAreas && (preview?.badge ?? true))
                Positioned(
                  bottom: 6,
                  right: 7,
                  left: 6,
                  child: Align(
                    alignment: pref('cardState') == 1
                        ? Alignment.bottomLeft
                        : Alignment.bottomRight,
                    child: badge(
                      offline
                          ? '未开播'
                          : replay
                          ? '录播'
                          : popularity,
                      icon: offline
                          ? null
                          : replay
                          ? AstraIcons.rewind
                          : AstraIcons.hotActive,
                    ),
                  ),
                ),
              if (channelAreas && preview == null && !slim)
                Positioned(
                  top: 0,
                  left: pref('cardBadge') == 1 ? 0 : null,
                  right: pref('cardBadge') == 1 ? null : 0,
                  child: areaHeart(area),
                ),
              if (selecting)
                Positioned(
                  top: 5,
                  right: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: chosen ? tokens.accent : const Color(0x8A10141D),
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: SizedBox.square(
                      dimension: 20,
                      child: chosen
                          ? Icon(
                              Icons.check_rounded,
                              size: 15,
                              color: tokens.onAccent,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          );
    final cardShape = SurfaceScale64.squircle(
      cardRadius,
      side: BorderSide(
        color: chosen
            ? tokens.accent
            : tokens.cardHairline.withValues(alpha: tokens.isOled ? 0.92 : 0.86),
        width: chosen ? 1.8 : tokens.borderWidth,
      ),
    );
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    Widget cardSurface = Material(
      shape: cardShape,
      color: chosen ? tokens.accentSoft : tokens.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onLongPress: preview != null || busy || selecting || pageFrozen
            ? null
            : () => openItems('section:2'),
        onTap: preview != null || busy
            ? null
            : () {
                if (selecting) {
                  changePick(i);
                  return;
                }
                if (channelAreas) {
                  fire('area:$area');
                  return;
                }
                fire('route.LivePlay');
              },
        child: Stack(
          fit: StackFit.expand,
          children: [
            slim
                ? Row(
                    children: [
                      SizedBox(
                        width: values["cover"] == false
                            ? 0
                            : math.min(width * .34, 150),
                        height: double.infinity,
                        child: cover,
                      ),
                      Expanded(child: meta),
                      if (channelAreas && !busy && preview == null)
                        areaHeart(area),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: cover),
                      SizedBox(height: lines, child: meta),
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
          ],
        ),
      ),
    );
    if (!tokens.isDark && !chosen && tokens.softShadows.isNotEmpty) {
      cardSurface = DecoratedBox(
        decoration: ShapeDecoration(
          shape: SurfaceScale64.squircle(cardRadius),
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
    return Semantics(
      selected: selecting ? chosen : null,
      child: cardSurface,
    );
  }
}

/// Optional sample values, isolated from the actual feed and navigation.
typedef _CardPreview64 = ({
  bool avatar,
  bool anchor,
  bool duration,
  bool marquee,
  bool platform,
  bool badge,
  bool replay,
  double radius,
});

class _OverflowName extends StatefulWidget {
  const _OverflowName({
    required this.text,
    required this.reduce,
    required this.color,
  });
  final String text;
  final bool reduce;
  final Color color;
  @override
  State<_OverflowName> createState() => _NameScroll();
}

class _NameScroll extends State<_OverflowName>
    with SingleTickerProviderStateMixin {
  late final driver = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 5),
  );
  @override
  void dispose() {
    driver.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style.copyWith(
      color: widget.color,
      fontSize: 12,
      fontWeight: FontWeight.w400,
      height: 1.4,
    );
    final title = Text(
      widget.text,
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    return LayoutBuilder(
      builder: (ctx, c) {
        final probe = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(ctx),
        )..layout();
        final extra = probe.width - c.maxWidth;
        probe.dispose();
        if (extra <= 0 || widget.reduce) {
          driver.stop();
          return title;
        }
        if (!driver.isAnimating) driver.repeat(reverse: true);
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            maxWidth: double.infinity,
            fit: OverflowBoxFit.deferToChild,
            child: AnimatedBuilder(
              animation: driver,
              child: title,
              builder: (_, ch) => Transform.translate(
                offset: Offset(
                  -extra * const Interval(.2, .9).transform(driver.value),
                  0,
                ),
                child: ch,
              ),
            ),
          ),
        );
      },
    );
  }
}
