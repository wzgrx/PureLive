part of 'framework.dart';

const _stories = [
  ('fly_2', '风起雪山，等日照金山', '阿岚在路上', '18.6万'),
  ('eat_0', '深夜窑炉，第一份披萨', '小北的厨房', '8.5万'),
  ('sleep_8', '潮起时，远方的灯塔', '林间的风', '6.7万'),
  ('fly_9', '今天开着小蓝去旅行', '日落放映社', '3.8万'),
  ('eat_5', '周五屋顶音乐会', '耳朵电台', '2.9万'),
  ('fly_10', '晚霞与古城的钟声', '小鹿在路上', '2.3万'),
  ('fly_4', '沿海公路的下一站', '阿海漫游记', '1.9万'),
  ('sleep_2', '把城市放在身后', '风的方向', '1.6万'),
];
const _sites = ['bilibili', 'douyu', 'huya', 'douyin', 'kuaishou'];

extension _Shelves on _Frame {
  Widget mark(int i, [double d = 17]) => ClipRRect(
    borderRadius: BorderRadius.circular(d * .26),
    child: Image(
      image: img(_sites[i % 5] + '.webp'),
      width: d,
      height: d,
      fit: BoxFit.contain,
    ),
  );
  Widget findBar(String label, {String? content}) => Builder(
    builder: (ctx) {
      final tokens = PureLiveTokens64.of(ctx);
      final shape = SurfaceScale64.squircle(
        20,
        side: BorderSide(color: tokens.cardHairline, width: tokens.borderWidth),
      );
      return Material(
        color: tokens.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: shape,
          onTap: () => fire('search'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              children: [
                Icon(AstraIcons.search, size: 18, color: tokens.inkMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: txt(
                    content ?? label,
                    color: content == null ? tokens.inkMuted : tokens.ink,
                  ),
                ),
                Icon(
                  AstraIcons.frameScan,
                  size: 18,
                  color: tokens.inkMuted,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget stateView({String? detail}) => Builder(
    builder: (ctx) {
      final tokens = PureLiveTokens64.of(ctx);
      final loading = b.stage == 'loading',
          empty = b.stage == 'empty' || b.kind == 'empty';
      if (loading) {
        return scroll([
          for (int i = 0; i < 6; i++)
            Container(
              margin: const EdgeInsets.only(top: 12),
              height: 86,
              padding: const EdgeInsets.all(8),
              decoration: ShapeDecoration(
                shape: SurfaceScale64.squircle(
                  15,
                  side: BorderSide(
                    color: tokens.cardHairline,
                    width: tokens.borderWidth,
                  ),
                ),
                color: tokens.surface,
              ),
              child: const Row(
                children: [
                  InkSkeleton64(width: 100, height: 70, radius: 11),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FractionallySizedBox(
                          widthFactor: 0.78,
                          child: InkSkeleton64(
                            width: double.infinity,
                            height: 12,
                            radius: 6,
                          ),
                        ),
                        SizedBox(height: 10),
                        FractionallySizedBox(
                          widthFactor: 0.44,
                          child: InkSkeleton64(
                            width: double.infinity,
                            height: 10,
                            radius: 5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ]);
      }
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: empty
                      ? tokens.accentSoft
                      : tokens.danger.withValues(alpha: 0.12),
                  shape: SurfaceScale64.squircle(
                    20,
                    side: BorderSide(
                      color: (empty ? tokens.accent : tokens.danger).withValues(
                        alpha: 0.24,
                      ),
                      width: tokens.borderWidth,
                    ),
                  ),
                ),
                child: SizedBox.square(
                  dimension: 68,
                  child: Icon(
                    empty ? AstraIcons.emptyFollowing : AstraIcons.loadError,
                    size: 34,
                    color: empty ? tokens.accent : tokens.danger,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              txt(
                detail ?? (empty ? '还没有内容' : '加载失败'),
                size: 17,
                bold: true,
                lines: 2,
                color: tokens.ink,
              ),
              const SizedBox(height: 7),
              txt(
                empty ? '发现更多正在直播的房间' : '检查连接后再试一次',
                color: tokens.inkMuted,
                lines: 2,
              ),
              const SizedBox(height: 18),
              FilledButton.tonal(
                onPressed: () => fire(empty ? 'search' : 'reload'),
                child: AstraText(empty ? '搜索直播间' : '重试'),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget tile(
    int i, {
    bool small = false,
    bool selected = false,
    int? tvMode,
    bool tvArea = false,
  }) => Builder(
    builder: (ctx) {
      final tokens = PureLiveTokens64.of(ctx);
      final page = tvMode != null
          ? 0
          : b.id == 'tv.route.Initial'
          ? _tvOrder64.indexOf(tvCurrent)
          : tab;
    final row = _stories[(i + page * 2) % _stories.length];
    final offline =
        tvMode == 2 ||
        b.stage == 'offline' ||
        tab == 2 && b.kind == 'feed' && b.group == 'home';
    final area =
            tvArea ||
            b.kind == 'areas' ||
            b.id == 'tv.route.Initial' && tvCurrent == 'Areas',
        archive = tvMode == 1 || b.kind == 'replay',
        record = b.kind == 'record';
    final subtitle = b.stage == 'marquee' && i == 0 ? '追着日落的阿澈和他的徒步伙伴' : row.$3;
    final picture = Stack(
      fit: StackFit.expand,
      children: [
        photo(i + page * 2),
        if (offline)
          const IgnorePointer(child: ColoredBox(color: Color(0x4D10141D))),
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
        Positioned(
          left: 7,
          bottom: 7,
          child: DecoratedBox(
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
                  if (!offline && !archive && !area) ...[
                    const SizedBox(
                      width: 6,
                      height: 6,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFFFF4D57),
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
                    const SizedBox(width: 4.5),
                  ],
                  Text(
                    area
                        ? '热门分区'
                        : archive
                        ? '01:36:52'
                        : offline
                        ? '未开播'
                        : row.$4,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (archive || record)
          Align(
            alignment: Alignment.bottomCenter,
            child: LinearProgressIndicator(
              value: record ? .55 : .26,
              minHeight: 3,
              color: tokens.accent,
              backgroundColor: Colors.white24,
            ),
          ),
        if (b.stage == 'batch')
          Positioned(
            right: 6,
            top: 5,
            child: Icon(
              i.isEven ? Icons.check_circle : Icons.circle_outlined,
              color: Colors.white,
            ),
          ),
      ],
    );
    final meta = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        txt(
          b.id == 'detail.tvLong' && i == 0
              ? '风起雪山，等日照金山 · 徒步穿越海拔四千米的山间步道，沿途记录晨光与云海'
              : area
              ? ['户外', '音乐', '美食', '游戏', '生活', '旅行', '数码', '电影'][i % 8]
              : row.$2,
          bold: true,
          size: b.tv ? 19 : 14,
          color: tokens.ink,
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            if (!area) ...[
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
                child: ClipOval(child: face(i, radius: 9)),
              ),
              const SizedBox(width: 5),
            ],
            Expanded(
              child: Text(
                area ? '${18 + i} 个直播间' : subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: b.tv ? 15 : 12,
                  color: tokens.inkMuted,
                  height: 1.4,
                  fontFeatures: area
                      ? const [FontFeature.tabularFigures()]
                      : null,
                ),
              ),
            ),
            if (b.stage == 'time')
              Text(
                '1:28',
                style: TextStyle(
                  fontSize: 11,
                  color: tokens.inkSubtle,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            if (b.stage != 'time') mark(i, 15),
          ],
        ),
      ],
    );
    final compact = density == 2 && !b.tv;
    final tileRadius = b.tv ? SurfaceScale64.card : 15.0;
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    return Material(
      clipBehavior: Clip.antiAlias,
      shape: SurfaceScale64.squircle(
        tileRadius,
        side: BorderSide(
          color: selected
              ? Colors.white
              : tokens.cardHairline.withValues(alpha: tokens.isOled ? 0.92 : 0.84),
          width: selected ? 2 : tokens.borderWidth,
        ),
      ),
      color: tokens.surface,
      child: InkWell(
        onTap: () => fire(
          b.tv
              ? (area ? 'tv.route.AreaRooms' : 'tv.route.LivePlay')
              : 'route.LivePlay',
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            small
                ? Row(
                    children: [
                      if (!compact)
                        SizedBox(
                          width: math.min(146, b.width * .28),
                          height: double.infinity,
                          child: picture,
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: face(i),
                        ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: meta,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: picture),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 9),
                        child: meta,
                      ),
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
    },
  );

  Widget libraryGrid() {
    if (['empty', 'loading', 'error'].contains(b.stage))
      return stateView(
        detail: b.stage == 'empty' && b.group == 'home' ? '还没有关注的主播' : null,
      );
    return LayoutBuilder(
      builder: (context, c) {
        final s = MediaQuery.textScalerOf(context).scale(14) / 14;
        final small =
            density == 2 || ['record', 'history'].contains(b.kind) || s > 1.45;
        final cols = small
            ? (c.maxWidth / 490).floor().clamp(1, 3)
            : b.tv
            ? 4
            : density == 0
            ? (c.maxWidth / 275).floor().clamp(1, 5)
            : c.maxWidth >= 340
            ? (c.maxWidth / 215).floor().clamp(2, 5)
            : 1;
        final cell = (c.maxWidth - 2 * inset - (cols - 1) * 10) / cols;
        final h = small
            ? 32.0 + 54 * s
            : cell * 9 / 16 + 27 + 43 * s + (b.tv ? 17 : 0);
        return GridView.builder(
          primary: false,
          padding: EdgeInsets.fromLTRB(inset, 6, inset, 16),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 10,
            mainAxisExtent: h,
          ),
          itemCount: b.tv ? 12 : 16,
          itemBuilder: (c, i) =>
              tile(i, small: small, selected: b.tv && i == 0),
        );
      },
    );
  }

  Widget centerTabs(BuildContext context, List<String> tabs) {
    final tokens = PureLiveTokens64.of(context);
    for (final (i, label) in tabs.indexed)
      addBit(
        'browse:' + label,
        label,
        Icons.list_alt_rounded,
        () => update(() => tab = i),
        active: tab == i,
        words: true,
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
      child: Row(
        children: [
          bitIcon(
            'menu',
            '主菜单',
            IconButton(
              onPressed: () => homeMenu(context),
              icon: const Icon(Icons.menu_rounded, size: 22),
              tooltip: '主菜单',
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (ctx, c) {
                final normal =
                    MediaQuery.textScalerOf(ctx).scale(14) <= 16 &&
                    c.maxWidth >= 248;
                final body = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, s) in tabs.indexed)
                      inlineBit(
                        'browse:' + s,
                        InkWell(
                          customBorder: SurfaceScale64.squircle(10),
                          onTap: () => update(() => tab = i),
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: normal ? 10 : 6,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  width: 2.8,
                                  color: tab == i
                                      ? tokens.accent
                                      : Colors.transparent,
                                ),
                              ),
                            ),
                            child: Text(
                              s +
                                  (normal && b.group == 'home'
                                      ? ' ' + ['12', '3', '8'][i]
                                      : ''),
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: normal ? 14 : 13,
                                fontWeight: tab == i
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: i == tab
                                    ? tokens.accent
                                    : tokens.inkMuted,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
                return Center(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: body,
                  ),
                );
              },
            ),
          ),
          bitIcon(
            'search',
            '搜索',
            IconButton(
              tooltip: '搜索',
              onPressed: () => fire('search'),
              icon: const Icon(AstraIcons.search, size: 21),
            ),
          ),
        ],
      ),
    );
  }

  Widget browse(BuildContext context) {
    final f = b.group == 'home',
        hot = b.id == 'route.Popular',
        rec = b.kind == 'record',
        archive = b.kind == 'replay',
        search = b.kind == 'search';
    final tabs = f
        ? ['已开播', '录播', '未开播']
        : hot
        ? ['哔哩哔哩', '斗鱼', '虎牙']
        : rec
        ? ['正在录制', '已保存']
        : archive
        ? ['全部回放', '最近观看']
        : ['全部', '关注分区', '常用'];
    final header = f || hot || rec || archive || b.kind == 'areas';
    final body = Column(
      children: [
        if (search &&
            ['people', 'recent', 'history', 'results'].contains(b.stage))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 5, 16, 0),
            child: Align(alignment: Alignment.centerLeft, child: note(b.label)),
          ),
        if (b.id == 'detail.areaSafe')
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: looseSegments(
              const ['热门', '游戏', '娱乐', '户外'],
              tab,
              (v) => update(() => tab = v),
            ),
          ),
        if (search || archive)
          Padding(
            padding: EdgeInsets.fromLTRB(inset, 10, inset, 10),
            child: findBar(
              archive ? '搜索回放标题' : '搜索直播间、主播或粘贴链接',
              content: b.stage == 'results' ? '雪山' : null,
            ),
          ),
        if (header)
          Padding(
            padding: EdgeInsets.only(left: inset, right: 6, top: 3),
            child: Row(
              children: [
                if (!hot) mark(tab),
                if (!hot) const SizedBox(width: 6),
                Expanded(
                  child: txt(
                    rec
                        ? '全部任务'
                        : archive
                        ? b.id == 'route.ReplayArchives'
                              ? '最近 30 天'
                              : b.title
                        : hot
                        ? '正在热播'
                        : f
                        ? '全部平台'
                        : b.id == 'route.FavoriteAreas'
                        ? '关注分区'
                        : '所有分类',
                    size: 13,
                    bold: true,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (layout.items.isNotEmpty)
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: b.width * .42),
                    child: tools(context),
                  ),
                bitIcon(
                  'tools',
                  '编辑工具栏',
                  IconButton(
                    onPressed: zoneSettings,
                    tooltip: '编辑工具栏',
                    icon: const Icon(AstraIcons.roomMenu, size: 19),
                  ),
                ),
              ],
            ),
          ),
        if (search && b.stage != 'results')
          Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                note('最近搜索'),
                Wrap(
                  spacing: 8,
                  runSpacing: 7,
                  children: [
                    for (final t in ['户外', '游戏', '雪山', '音乐'])
                      capsule(t, active: false),
                  ],
                ),
                note('正在热播'),
              ],
            ),
          ),
        Expanded(child: libraryGrid()),
      ],
    );
    return frame(
      context,
      b.title,
      body,
      nav: !search || b.wide,
      head: header
          ? hasSections
                ? channelHeader(context)
                : centerTabs(context, tabs)
          : null,
    );
  }
}
