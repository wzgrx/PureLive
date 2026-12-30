part of 'framework.dart';

const _replaySites = ['huya', 'douyu', 'bilibili', 'soop', 'chzzk'];
const _publicSources = ['bilibili', 'douyu', 'huya', 'kuaishou'];
const _windows64 = ['全部日期', '今天', '近 7 天', '近 30 天', '近 90 天', '近一年', '自定范围'];
const _maxAge64 = [730, 0, 6, 29, 89, 364];

extension _Recordings64 on _Frame {
  Widget recordings(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final general = b.id == 'route.ReplayArchives',
        videos = b.id == 'route.VideoCatalog',
        huya = b.id == 'route.HuyaArchives',
        fixed = !general && !videos;
    final platforms = videos ? _publicSources : _replaySites;
    final douyu = fixed && !huya;
    final scenario = widget.spec.id;
    final creator = scenario == 'ui.replay.creator';
    final result = widget.initial['archiveResult'];
    final preview = result is _ArchiveResult64 ? result : null;
    if (preview != null && values['seeded'] != true) {
      values['seeded'] = true;
      historySearch.text = preview.query ?? '';
    }
    final period = values.containsKey('range') ? null : preview?.period;
    final bool categories =
        values['categories'] ?? scenario == 'ui.media.platforms';
    final String genre = values['genre'] ?? '全部';
    final int mode =
        values['douyuMode'] ??
        (scenario == 'ui.replay.douyu' || b.stage == 'history' ? 1 : 0);
    final bool history = douyu ? mode == 1 : general && tab == 1;
    final cleared = history && preview?.cleared == true;
    final bool videoPosts = douyu && mode == 2;
    final bool shelfEnd =
        scenario == 'detail.archiveEnd' || scenario == 'detail.archiveMore';
    final int rotation = values['rotation'] ?? 0;
    const genres = ['全部', '旅行', '生活', '美食', '户外'];
    final String source = fixed
        ? (huya ? 'huya' : 'douyu')
        : values['originSite'] ??
              (scenario == 'detail.videoBrowser' ? 'huya' : platforms.first);
    final darkText = t64.inkMuted;
    final bool reverse = values['archiveReverse'] ?? false;
    final int range = values['range'] ?? (videos ? 0 : 3);
    final needle = historySearch.text.trim().toLowerCase();
    final RangeValues bounds = values['bounds'] ?? const RangeValues(0, 29);
    bool inPeriod(int days) =>
        videos ||
        (period != null && preview?.days != null
            ? days >= preview!.days!.start && days <= preview.days!.end
            : range == 6
            ? days >= bounds.start && days <= bounds.end
            : days <= _maxAge64[range]);
    final ready = values['archiveReady'] == true;
    final stopped = !ready && values['archiveStopped'] == true;
    final loading = !ready && !stopped && b.stage == 'loading',
        error = !ready && b.stage == 'error',
        empty = !ready && b.stage == 'empty';
    final initialIndex = platforms.indexOf(source) * 3;
    int slot(int i) => (i + initialIndex + rotation) % _channelData.length;
    String author(int i) =>
        _channelData[creator || huya ? initialIndex : slot(i)].$3;
    String title(int i) {
      final base = _channelData[slot(i)].$2;
      final volume = i ~/ _channelData.length + 1;
      return volume <= 1 ? base : '第 $volume 期 · $base';
    }

    int videoSeconds(int i) => (5 + i % 12) * 60 + (12 + i * 3) % 50 + 10;
    final entries = [
      for (
        int i = 0;
        i <
            (shelfEnd
                ? (b.wide ? 5 : 4) + (values['more'] == true ? 2 : 0)
                : 72);
        i++
      )
        if (!cleared &&
            (values['noCollection'] == true ||
                preview?.accepts(slot(i)) != false) &&
            (!history || i % 3 == 0) &&
            (!videoPosts || i.isOdd) &&
            (!videos || genre == '全部' || genres[1 + slot(i) % 4] == genre) &&
            inPeriod(i) &&
            (needle.isEmpty ||
                (title(i) + author(i) + ' ${10000 + i}').toLowerCase().contains(
                  needle,
                )))
          i,
    ];
    preview?.arrange(entries, author, videoSeconds);
    void clear() {
      update(() {
        historySearch.clear();
        if (preview != null) values['noCollection'] = true;
        values['range'] = 0;
        values['archiveReady'] = true;
        values['archiveReverse'] = false;
        values['genre'] = '全部';
        values['douyuMode'] = 0;
      });
    }

    Future<void> days() async {
      final pick = await shortChoice(context, '回放日期', _windows64, range);
      if (!mounted || !context.mounted || pick == null) return;
      if (pick == 6) {
        RangeValues draft = bounds;
        final base = DateTime.now();
        String day(double v) {
          final d = DateTime(base.year, base.month, base.day - v.round());
          return '${d.year}/${d.month}/${d.day}';
        }

        final selection = await surface<RangeValues>(
          context,
          PanelMode64.confirm,
          '自定日期',
          (c) => StatefulBuilder(
            builder: (c, refresh) {
              final dt64 = PureLiveTokens64.of(c);
              return Column(
                children: [
                  const PanelTitle64('自定日期'),
                  _ru64Divider(dt64),
                  Expanded(
                    child: ListView(
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      children: [
                        _ru64Card(
                          dt64,
                          radius: SurfaceScale64.control,
                          color: dt64.surfaceSecondary,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: _ru64TabularTxt(
                              '${day(draft.end)} – ${day(draft.start)}',
                              size: 14.5,
                              bold: true,
                              color: dt64.ink,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        RangeSlider(
                          values: RangeValues(71 - draft.end, 71 - draft.start),
                          min: 0,
                          max: 71,
                          divisions: 71,
                          labels: RangeLabels(day(draft.end), day(draft.start)),
                          semanticFormatterCallback: (v) => day(71 - v),
                          onChanged: (v) => refresh(
                            () =>
                                draft = RangeValues(71 - v.end, 71 - v.start),
                          ),
                        ),
                        Text(
                          '拖动两端选择日期。样例覆盖最近 72 天。',
                          style: TextStyle(fontSize: 13, color: dt64.inkMuted),
                        ),
                      ],
                    ),
                  ),
                  _ru64Divider(dt64),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              shape: SurfaceScale64.squircle(
                                SurfaceScale64.control,
                              ),
                            ),
                            onPressed: () => Navigator.pop(c),
                            child: const Text('取消'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              shape: SurfaceScale64.squircle(
                                SurfaceScale64.control,
                              ),
                            ),
                            onPressed: () => Navigator.pop(c, draft),
                            child: const Text('应用'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
        if (selection == null || !mounted) return;
        values['bounds'] = selection;
      }
      update(() => values['range'] = pick);
    }

    void order() => update(() => values['archiveReverse'] = !reverse);
    final rangeActive = period != null || range != 0;
    final tools = Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (ctx, field) {
              final textWidth = field.maxWidth - 54 - (loading ? 48 : 0);
              final compactHint =
                  textWidth < MediaQuery.textScalerOf(ctx).scale(14) * 10.4;
              return TextField(
                controller: historySearch,
                onChanged: (_) => update(() {}),
                style: TextStyle(fontSize: 14, color: t64.ink),
                decoration: _ru64InputDecoration(
                  t64,
                  hintText: creator
                      ? '搜索回放标题'
                      : b.width < 380 || b.height < 460 || compactHint
                      ? (videos ? '视频或作者' : '主播或房间号')
                      : videos
                      ? '搜索视频或作者'
                      : '房间号、主播或关键词',
                  prefixIconConstraints: const BoxConstraints(minWidth: 34),
                  prefixIcon: Icon(
                    AstraIcons.search,
                    size: 18,
                    color: t64.inkMuted,
                  ),
                  suffixIcon: loading
                      ? IconButton(
                          tooltip: '停止加载',
                          onPressed: () =>
                              update(() => values['archiveStopped'] = true),
                          icon: Icon(
                            Icons.stop_circle_outlined,
                            size: 20,
                            color: t64.danger,
                          ),
                        )
                      : needle.isEmpty
                      ? null
                      : IconButton(
                          tooltip: '清空搜索',
                          onPressed: () => update(historySearch.clear),
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: t64.inkMuted,
                          ),
                        ),
                  fillColor: t64.surface,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 10,
                  ),
                ),
              );
            },
          ),
        ),
        if (!videos) ...[
          const SizedBox(width: 4),
          individual(
            'command:range',
            '回放日期',
            Icons.date_range_outlined,
            days,
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                backgroundColor: rangeActive
                    ? t64.accentSoft
                    : Colors.transparent,
                foregroundColor: rangeActive ? t64.onAccentSoft : t64.inkMuted,
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
              onPressed: days,
              child: Text(
                period ?? _windows64[range],
                style: const TextStyle(
                  fontSize: 13,
                  fontFeatures: _Ru64Optical._ru64Tabular,
                ),
              ),
            ),
          ),
        ],
        bitIcon(
          'direction',
          '切换顺序',
          IconButton(
            onPressed: order,
            tooltip: reverse ? '从新到旧' : '从旧到新',
            icon: Icon(
              reverse ? Icons.arrow_upward_rounded : Icons.sort_rounded,
              size: 20,
              color: reverse ? t64.accent : t64.inkMuted,
            ),
          ),
        ),
      ],
    );
    final short = b.height < 460;
    final single = b.width < 345;
    void choose(String id) => update(() {
      values['originSite'] = id;
      values['archiveReady'] = true;
      values['genre'] = '全部';
    });
    Widget platform(String id, bool dense) {
      final selected = source == id;
      final foreground = selected ? t64.onAccentSoft : darkText;
      return individual(
        'command:origin-$id',
        _sources64[id]!,
        Icons.layers_outlined,
        () => choose(id),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Material(
            color: selected ? t64.accentSoft : t64.surface,
            surfaceTintColor: Colors.transparent,
            shape: SurfaceScale64.squircle(
              SurfaceScale64.control,
              side: BorderSide(
                color: selected
                    ? t64.accent.withValues(alpha: t64.isDark ? 0.50 : 0.38)
                    : t64.cardHairline,
                width: selected
                    ? math.max(1.0, t64.borderWidth)
                    : t64.borderWidth,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => choose(id),
              child: Semantics(
                selected: selected,
                button: true,
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: dense ? 6 : 10),
                  constraints: const BoxConstraints(minHeight: 38),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: Image(
                          image: img('$id.webp'),
                          width: 16,
                          height: 16,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _sources64[id]!,
                        style: TextStyle(
                          fontSize: dense ? 12 : 13,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        active: selected,
        words: true,
      );
    }

    final filter = Wrap(
      spacing: 6,
      runSpacing: 0,
      children: [for (final id in platforms) platform(id, b.width < 395)],
    );
    void setMode(int v) => update(() {
      values['douyuMode'] = v;
      values['archiveReady'] = true;
    });
    final sources = douyu
        ? Row(
            children: [
              for (final (i, label) in ['回放推荐', '回看记录', '视频投稿'].indexed)
                Flexible(
                  child: individual(
                    'command:vod-$i',
                    label,
                    AstraIcons.rows,
                    () => setMode(i),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: i == mode ? t64.onAccentSoft : darkText,
                        backgroundColor: i == mode
                            ? t64.accentSoft
                            : Colors.transparent,
                        shape: SurfaceScale64.squircle(10),
                      ),
                      onPressed: () => setMode(i),
                      child: Text(label),
                    ),
                    active: i == mode,
                    words: true,
                  ),
                ),
            ],
          )
        : filter;
    final heading = Padding(
      padding: EdgeInsets.fromLTRB(inset, 4, inset, 8),
      child: LayoutBuilder(
        builder: (ctx, box) {
          final wide =
              box.maxWidth >= 740 &&
              MediaQuery.textScalerOf(ctx).scale(13) <= 15;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (wide)
                Row(
                  children: [
                    if (!huya && !creator)
                      Expanded(child: sources)
                    else
                      Expanded(
                        child: _ru64TabularTxt(
                          creator
                              ? '公开回放 · ${entries.length} 场'
                              : author(0) + ' · 公开回放',
                          size: 14.5,
                          bold: true,
                          color: t64.ink,
                        ),
                      ),
                    SizedBox(
                      width: box.maxWidth.clamp(740, 1040) * .44,
                      child: tools,
                    ),
                  ],
                )
              else ...[
                if (!huya && !creator) ...[sources, const SizedBox(height: 5)],
                tools,
              ],
              if (videos && categories)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final g in genres)
                        ChoiceChip(
                          label: Text(g, style: const TextStyle(fontSize: 13)),
                          selected: genre == g,
                          selectedColor: t64.accentSoft,
                          backgroundColor: t64.surface,
                          shape: _ru64ChipShape(t64, selected: genre == g),
                          labelPadding: const EdgeInsets.symmetric(
                            horizontal: 5,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          showCheckmark: false,
                          onSelected: (_) => update(() => values['genre'] = g),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
    Widget status() {
      if (cleared) {
        return Center(
          child: _ru64Card(
            t64,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: TextButton.icon(
                icon: Icon(Icons.history_rounded, color: t64.accent),
                label: const Text('回看记录已清空 · 查看推荐'),
                onPressed: () => setMode(0),
              ),
            ),
          ),
        );
      }
      final none = entries.isEmpty;
      return Center(
        child: SingleChildScrollView(
          primary: false,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: _ru64Card(
              t64,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: short ? 12 : 24,
                ),
                child: _ru64EmptyState(
                  t64,
                  compact: short,
                  icon: stopped
                      ? Icons.pause_circle_outline_rounded
                      : error
                      ? AstraIcons.loadError
                      : Icons.manage_search_rounded,
                  tone: error
                      ? t64.danger
                      : stopped
                      ? t64.warning
                      : t64.accent,
                  title: stopped
                      ? '已停止加载'
                      : error
                      ? (videos ? '视频列表读取失败' : '回放目录读取失败')
                      : none
                      ? '没有匹配的内容'
                      : videos
                      ? '暂无公开视频'
                      : '尚未找到公开回放',
                  subtitle: stopped
                      ? '筛选条件已保留，随时可以重新加载。'
                      : error
                      ? '保留平台和筛选条件，稍后可重试。'
                      : videos
                      ? '尝试其他关键词或平台。'
                      : '试试其他房间号、主播名或日期。',
                  action: TextButton(
                    onPressed: error || stopped
                        ? () => update(() => values['archiveReady'] = true)
                        : none
                        ? clear
                        : () => update(() {
                            values['archiveReady'] = true;
                            if (videos) {
                              values['rotation'] =
                                  (rotation + 1) % _channelData.length;
                            } else {
                              values['range'] = 0;
                            }
                          }),
                    child: Text(
                      stopped
                          ? '重新加载'
                          : error
                          ? '重试'
                          : none
                          ? '清空筛选'
                          : videos
                          ? '换一批视频'
                          : '查看全部日期',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget tiles() => LayoutBuilder(
      builder: (ctx, c) {
        final max = (c.maxWidth / 158).floor().clamp(1, 6);
        final cols =
            (single
                    ? 1
                    : pref('columns') > 0
                    ? pref('columns').clamp(1, max)
                    : (c.maxWidth / 209).round().clamp(math.min(2, max), max))
                .toInt();
        final cellWidth = (c.maxWidth - 2 * inset - (cols - 1) * 10) / cols;
        final scale = MediaQuery.textScalerOf(ctx).scale(14) / 14;
        // Leave ten full-width characters plus tracking on a two-column phone.
        final side = !single && cellWidth < 170 ? 8.0 : 10.0;
        final wrapTitle = single || cellWidth - 2 * side < 144 * scale;
        final height = single
            ? math.max(94.0, 81.0 * scale)
            : cellWidth * 9 / 16 + (wrapTitle ? 81 : 61) * scale;
        return GridView.builder(
          shrinkWrap: shelfEnd,
          primary: false,
          padding: EdgeInsets.fromLTRB(inset, 4, inset, 18),
          key: ValueKey((source, tab, range, bounds, needle, reverse, loading)),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisExtent: height,
            crossAxisSpacing: 10,
            mainAxisSpacing: 12,
          ),
          itemCount: loading ? cols * 4 : entries.length,
          itemBuilder: (ctx, pos) {
            final i = loading
                ? pos
                : entries[reverse ? entries.length - pos - 1 : pos];
            final index = slot(i);
            final story = _channelData[index];
            final since = i == 0
                ? '今天'
                : i == 1
                ? '昨天'
                : '$i 天前';
            final seconds = videos || videoPosts
                ? videoSeconds(i)
                : (1 + i % 2) * 3600 +
                      (12 + i % 41) * 60 +
                      (19 + i * 2) % 47 +
                      10;
            final videoId = '${videos || videoPosts ? 'video' : 'replay'}-$i';
            final cleared = _preferences.watch['replayProgressCleared'] == true;
            final double resume = replayProgress[(source, videoId)] ??
                (cleared
                    ? 0.0
                    : (i % 3 == 0 ? (15 + (i % 7) * 10) / 100 : 0.0));
            final time = videos || videoPosts
                ? _stamp64(seconds).substring(3).replaceFirst(RegExp(r'^0'), '')
                : _stamp64(seconds);
            final picture = Stack(
              fit: StackFit.expand,
              children: [
                if (!loading) ...[
                  Image(image: img(story.$1 + '.jpg'), fit: BoxFit.cover),
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0.48, 0.80, 1.0],
                          colors: [
                            Color(0x00000000),
                            Color(0x28000000),
                            Color(0x66000000),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 7,
                    bottom: 7,
                    child: _ru64VideoGlass(
                      t64,
                      radius: 6,
                      padding: const EdgeInsets.symmetric(
                        vertical: 2,
                        horizontal: 6,
                      ),
                      child: _ru64TabularTxt(
                        time,
                        size: 11,
                        color: Colors.white,
                        bold: true,
                      ),
                    ),
                  ),
                  if (i % 3 == 0)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: LinearProgressIndicator(
                        value: resume,
                        minHeight: 3,
                        color: t64.accent,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                ] else
                  ColoredBox(color: t64.surfaceSecondary),
              ],
            );
            final info = Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (loading) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: t64.surfaceElevated,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: const SizedBox(height: 10, width: double.infinity),
                    ),
                    const SizedBox(height: 8),
                    FractionallySizedBox(
                      widthFactor: .62,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: t64.surfaceElevated,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const SizedBox(
                          height: 8,
                          width: double.infinity,
                        ),
                      ),
                    ),
                  ] else ...[
                    txt(
                      title(i),
                      size: 14,
                      bold: true,
                      color: t64.ink,
                      lines: wrapTitle ? 2 : 1,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            key: ValueKey('archive-author-$pos'),
                            onTap: () => update(() {
                              historySearch.text = author(i);
                              values['range'] = 0;
                            }),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: txt(author(i), size: 12, color: darkText),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        _ru64TabularTxt(since, size: 11, color: t64.inkSubtle),
                      ],
                    ),
                  ],
                ],
              ),
            );
            return _ru64Card(
              t64,
              radius: SurfaceScale64.card,
              elevated: !loading,
              child: InkWell(
                key: ValueKey('archive-card-$pos'),
                onTap: loading
                    ? null
                    : () => fire(
                        'route.ArchivePlayer/$index:$seconds:${(resume * 100).round()}:$source:$videoId',
                      ),
                child: single
                    ? Row(
                        children: [
                          SizedBox(width: 112, child: picture),
                          Expanded(child: info),
                        ],
                      )
                    : Column(
                        children: [
                          Expanded(child: picture),
                          SizedBox(
                            height: height - cellWidth * 9 / 16,
                            child: info,
                          ),
                        ],
                      ),
              ),
            );
          },
        );
      },
    );
    return frame(
      context,
      videos
          ? '公开视频'
          : huya
          ? '虎牙回放'
          : '斗鱼视频与回放',
      Column(
        children: [
          zoneHost(1, heading),
          Flexible(
            fit: shelfEnd ? FlexFit.loose : FlexFit.tight,
            child: zoneHost(
              2,
              (stopped || error || empty || !loading && entries.isEmpty)
                  ? status()
                  : tiles(),
            ),
          ),
          if (entries.isNotEmpty &&
              widget.spec.id == 'detail.archiveMore' &&
              values['more'] != true)
            TextButton.icon(
              onPressed: () => setU('more', true),
              icon: const Icon(AstraIcons.refresh),
              label: const Text('追加失败，重新加载'),
            ),
          if (entries.isNotEmpty &&
              (widget.spec.id == 'detail.archiveEnd' || values['more'] == true))
            Padding(
              padding: const EdgeInsets.all(12),
              child: txt('已显示全部回放', color: t64.inkSubtle, size: 12.5),
            ),
        ],
      ),
      hasToolRegion: true,
      nav: general && !short && !creator,
      head: DecoratedBox(
        decoration: BoxDecoration(
          color: t64.surface,
          border: Border(
            bottom: BorderSide(color: t64.hairline, width: 0.75),
          ),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: () => fire('back'),
              icon: Icon(Icons.arrow_back_rounded, size: 20, color: t64.ink),
            ),
            Expanded(
              child: general && !creator
                  ? topicRow(context)
                  : txt(
                      creator
                          ? author(0) + ' · 回放'
                          : videos
                          ? '公开视频'
                          : huya
                          ? '虎牙回放'
                          : '斗鱼视频与回放',
                      bold: true,
                      size: 16,
                      color: t64.ink,
                    ),
            ),
            if (videos)
              bitIcon(
                'genres',
                '视频分类',
                IconButton(
                  tooltip: '视频分类',
                  onPressed: () =>
                      update(() => values['categories'] = !categories),
                  icon: Icon(
                    Icons.tune_rounded,
                    size: 20,
                    color: categories || genre != '全部'
                        ? t64.accent
                        : t64.inkMuted,
                  ),
                ),
              ),
            if (!general)
              bitIcon(
                'catalogRefresh',
                '刷新目录',
                IconButton(
                  tooltip: '刷新目录',
                  onPressed: () => update(() {
                    values['archiveReady'] = true;
                    values['rotation'] = (rotation + 1) % _channelData.length;
                  }),
                  icon: Icon(AstraIcons.refresh, size: 20, color: t64.inkMuted),
                ),
              ),
            bitIcon(
              'tools',
              '区域布局',
              IconButton(
                tooltip: '区域布局',
                onPressed: () => openItems(),
                icon: Icon(AstraIcons.roomMenu, size: 20, color: t64.inkMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// The Studio route contains only the sample identifier and the two playback
// values needed to reproduce the card. Links and queries never leave this page.
typedef _RecordingSelection64 = ({
  int index, int seconds, double resume, (String, String)? identity,
});
_RecordingSelection64? _parseSelection64(String? code) {
  final fields = code?.split(':');
  if (fields == null || (fields.length != 3 && fields.length != 5)) return null;
  final index = int.tryParse(fields[0]),
      duration = int.tryParse(fields[1]),
      percentage = int.tryParse(fields[2]);
  if (index == null ||
      index < 0 ||
      index >= _channelData.length ||
      duration == null ||
      duration <= 0 ||
      percentage == null ||
      percentage < 0 ||
      percentage > 100)
    return null;
  return (
    index: index, seconds: duration, resume: percentage / 100,
    identity: fields.length == 5 ? (fields[3], fields[4]) : null,
  );
}

String _stamp64(int sec) {
  String pair(int n) => n.toString().padLeft(2, '0');
  return '${pair(sec ~/ 3600)}:${pair(sec ~/ 60 % 60)}:${pair(sec % 60)}';
}

extension _RecordingPlayer64 on _Frame {
  Map<(String, String), double> get replayProgress =>
      _preferences.watch['replayProgress'] ??= <(String, String), double>{};

  _RecordingSelection64? get clip64 => _parseSelection64(widget.entrySection);
  int get recordingLength => clip64?.seconds ?? 5812;
  List<int> get recordingMarks => recordingLength > 2882
      ? const [0, 765, 1930, 2882]
      : [for (var i = 0; i < 4; i++) recordingLength * i ~/ 4];

  bool get recordingFull =>
      values['expanded'] ?? (b.stage == 'full' || b.stage == 'clean');

  static const _chapterNames = ['序幕', '登山', '日出', '返程'];

  Widget recordingPlayer(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final full = recordingFull;
    final split = b.width >= 700 && b.width > b.height;
    final loading = b.stage == 'loading' && values['replayReady'] != true;
    final failed = b.stage == 'error' && values['replayReady'] != true;
    final busy = loading || failed;
    final clean = b.stage == 'clean' && values['wake'] != true;
    final clip = clip64;
    final story = _channelData[clip?.index ?? 0];
    final bool audio = values['audioOnly'] ?? false;
    final override = widget.initial['archiveResult'];
    final previewResult = override is _ArchiveResult64 ? override : null;
    final int episode = values['episodes'] ?? previewResult?.episode ?? 2;
    final duration = recordingLength;
    final seed = switch (widget.spec.id) {
      'ui.replay.seek' => 1112,
      'detail.seek' => 1458,
      _ => 4000,
    };
    final identity = clip?.identity;
    final double progress =
        values['seek'] ??
        replayProgress[identity] ??
        (b.stage == 'seek'
            ? math.min(1.0, seed / duration)
            : clip?.resume ?? 1938 / duration);
    if (identity != null && values['seek'] != null && values['seeking'] != true) {
      replayProgress[identity] = progress;
    }
    final position = (progress * duration).round();
    final chapter = recordingMarks.lastIndexWhere((s) => s <= position);
    values['scenes'] = chapter;
    final stamp = _stamp64(position);
    final bool dragging = values['seeking'] == true;
    final sample =
        b.stage == 'seek' &&
        values['seek'] == null &&
        values['seeking'] == null;
    final preview = !busy && (dragging || sample);
    final pending = sample && !dragging && widget.spec.id == 'detail.seek';
    final speed = values['rate'] == null && previewResult?.speed != null
        ? '${previewResult!.speed!.toStringAsFixed(2)}×'
        : _speed64[values['rate'] ?? 2];
    void toggle() => update(() {
      if (clean) {
        values['wake'] = true;
        show = true;
      } else if (sample) {
        values['seeking'] = false;
      } else {
        show = !show;
      }
    });
    void back() {
      if (full) {
        update(() {
          values['expanded'] = false;
          values['wake'] = true;
          show = true;
        });
      } else {
        fire('back');
      }
    }

    void playAction(String id) {
      if (sample) values['seeking'] = false;
      action(ctx, id);
    }

    // Live history is the only Studio source with a matching room identity.
    // Never route an unrelated saved clip to the default channel.
    final source = clip?.index ?? 0;
    final canReturn =
        source.isEven &&
        source < _watchMinutes.length &&
        source < _stories.length &&
        _stories[source].$3 == story.$3;
    Widget returnLive() => TextButton.icon(
      key: const ValueKey('player-live'),
      onPressed: () => fire('route.LivePlay/history:$source'),
      style: TextButton.styleFrom(
        foregroundColor: full ? Colors.white : t64.accent,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
      ),
      icon: const Icon(AstraIcons.liveEdge, size: 17),
      label: const Text('返回直播'),
    );

    // Reserve the actual space needed by the clocks, both 10-second
    // buttons, the speed action and the inset either side of the thumb.
    final rulerWidth = b.width - (full ? 38 : inset * 2);
    final clockWidth = MediaQuery.textScalerOf(ctx).scale(12) * 9;
    final stacked =
        !busy && rulerWidth - clockWidth - 96 - 20 - (full ? 68 : 0) < 144;
    Widget timeline(bool onFilm) {
      final ink = onFilm ? Colors.white : t64.ink;
      final clock = TextStyle(
        color: ink,
        fontWeight: FontWeight.w600,
        fontSize: 12,
        fontFeatures: _Ru64Optical._ru64Tabular,
      );
      final elapsed = Text(
        stamp,
        key: const ValueKey('player-elapsed'),
        style: clock,
      );
      final total = Text(
        _stamp64(duration),
        style: clock.copyWith(
          color: onFilm ? Colors.white70 : t64.inkMuted,
          fontWeight: FontWeight.w400,
        ),
      );
      Widget skip(int by) => IconButton(
        key: ValueKey(by < 0 ? 'player-rewind' : 'player-forward'),
        tooltip: by < 0 ? '后退 10 秒' : '快进 10 秒',
        color: ink,
        onPressed: () => update(() {
          values['seeking'] = false;
          values['seek'] = (position + by).clamp(0, duration) / duration;
        }),
        icon: Icon(by < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded),
      );
      final track = Expanded(
        child: Slider(
          key: const ValueKey('player-timeline'),
          value: progress,
          padding: EdgeInsets.symmetric(
            horizontal: !stacked && !busy && b.width < 460 ? 8 : 14,
            vertical: 14,
          ),
          activeColor: onFilm ? const Color(0xFF9AC5FF) : t64.accent,
          inactiveColor: onFilm ? Colors.white30 : t64.surfaceElevated,
          semanticFormatterCallback: (v) => _stamp64((v * duration).round()),
          onChangeStart: busy
              ? null
              : (_) => update(() => values['seeking'] = true),
          onChanged: busy ? null : (v) => update(() => values['seek'] = v),
          onChangeEnd: busy
              ? null
              : (v) => update(() {
                  values['seek'] = v;
                  values['seeking'] = false;
                }),
        ),
      );
      Widget rate() => TextButton(
        key: const ValueKey('player-rate'),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          shape: SurfaceScale64.squircle(10),
        ),
        onPressed: () => launchTool(ctx, 'rate'),
        child: Text(
          speed,
          style: const TextStyle(fontFeatures: _Ru64Optical._ru64Tabular),
        ),
      );
      if (stacked) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                elapsed,
                if (!onFilm) const Spacer() else Text('  /  ', style: clock),
                total,
                if (onFilm) ...[const Spacer(), rate()],
              ],
            ),
            Row(children: [skip(-10), track, skip(10)]),
          ],
        );
      }
      return Row(
        children: [
          elapsed,
          if (!busy) skip(-10),
          track,
          if (!busy) skip(10),
          total,
          if (onFilm) rate(),
        ],
      );
    }

    // Only Studio's static poster has a prescribed frame. A supplied media
    // renderer remains responsible for its own size and fit, including PiP.
    Widget poster() {
      final image = img(story.$1 + '.jpg');
      return Stack(
        fit: StackFit.expand,
        children: [
          if (full || split) ...[
            Image(image: image, fit: BoxFit.cover),
            const ColoredBox(color: Color(0xE0000000)),
          ],
          Center(
            child: AspectRatio(
              key: const ValueKey('player-picture'),
              aspectRatio: 16 / 9,
              child: Image(image: image, fit: BoxFit.cover),
            ),
          ),
        ],
      );
    }

    Widget indicator() => Center(
      child: _ru64VideoGlass(
        t64,
        radius: SurfaceScale64.card,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              failed
                  ? AstraIcons.loadError
                  : audio
                  ? AstraIcons.listen
                  : Icons.hourglass_top_rounded,
              size: 26,
              color: failed ? const Color(0xFFFF8A90) : Colors.white,
            ),
            const SizedBox(height: 6),
            txt(
              failed
                  ? '回放暂时不可用'
                  : loading
                  ? '正在加载回放'
                  : '仅播放声音',
              color: Colors.white,
              bold: true,
            ),
            if (failed) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('player-retry'),
                style: FilledButton.styleFrom(
                  shape: SurfaceScale64.squircle(SurfaceScale64.control),
                ),
                onPressed: () => update(() {
                  values['replayReady'] = true;
                  show = true;
                }),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('重新加载'),
              ),
            ],
          ],
        ),
      ),
    );

    Widget seekPreview() => Center(
      child: IgnorePointer(
        child: _ru64VideoGlass(
          t64,
          key: const ValueKey('player-preview'),
          radius: SurfaceScale64.control,
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ru64TabularTxt(
                pending ? '正在跳转到 $stamp' : '预览 $stamp',
                size: 14,
                color: Colors.white,
                bold: true,
              ),
              const SizedBox(height: 2),
              txt(
                pending ? '正在同步播放进度' : '${_chapterNames[chapter]} · 松开跳转',
                color: Colors.white70,
                size: 12,
              ),
            ],
          ),
        ),
      ),
    );

    final photoArea = GestureDetector(
      key: const ValueKey('player-picture-touch'),
      behavior: HitTestBehavior.opaque,
      onTap: busy ? null : toggle,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!audio) widget.media ?? poster(),
          if (busy || paused || audio) const ColoredBox(color: Colors.black45),
          if (preview)
            seekPreview()
          else if (busy || audio)
            indicator()
          else if (paused && !clean)
            Center(
              child: IconButton.filled(
                tooltip: '继续播放',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xCC0D1119),
                  foregroundColor: Colors.white,
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.22),
                    width: 0.9,
                  ),
                ),
                onPressed: () => playAction('play'),
                icon: const Icon(AstraIcons.play, size: 28),
              ),
            ),
          if (!busy && !preview && !clean && !audio && values['cc'] == true)
            Positioned(
              bottom: show
                  ? (full && stacked
                        ? 158
                        : full
                        ? 110
                        : 52)
                  : 16,
              left: 10,
              right: 10,
              child: Center(
                child: _ru64VideoGlass(
                  t64,
                  radius: 8,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  child: const Text(
                    '日光越过了山顶',
                    style: TextStyle(color: Colors.white, fontSize: 15),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    if (clean) return ColoredBox(color: Colors.black, child: photoArea);
    if (!busy) offerRoom(ctx);
    final player = busy
        ? ColoredBox(
            color: Colors.black,
            child: Stack(
              fit: StackFit.expand,
              children: [
                photoArea,
                Positioned(
                  top: 4,
                  left: 4,
                  child: IconButton(
                    tooltip: '返回',
                    onPressed: back,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          )
        : PortraitRoom64(
            key: widget.roomKey ?? _roomKey,
            videoOnly: true,
            archiveFullscreen: full,
            playbackReadout: full && canReturn ? returnLive() : null,
            title: story.$2,
            host: story.$3,
            discussion: const SizedBox(),
            onBack: back,
            onMore: () => launchTool(ctx, 'archiveMenu'),
            menuInVideo: true,
            panelLeft: !rightHandPanel,
            quality: _quality64[values['quality'] ?? 0],
            line: _routes64[values['line'] ?? 0],
            initial: archiveTools64(widget.roomPlan),
            onSave: (plan) {
              widget.onRoomSave?.call(plan);
              update(() {});
            },
            visible: show,
            paused: paused,
            dan: dan,
            audio: audio,
            video: photoArea,
            ruler: full
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                    child: _ru64VideoGlass(
                      t64,
                      radius: SurfaceScale64.control,
                      padding: const EdgeInsets.only(left: 12, right: 6),
                      child: timeline(true),
                    ),
                  )
                : null,
            actions: {
              for (final id in RoomPlan.allowed.keys) id: () => playAction(id),
            },
          );
    if (full) return player;

    Widget item(String action, String label, IconData icon, String value) =>
        ListTile(
          key: ValueKey('player-$action'),
          enabled: !busy,
          leading: Icon(
            icon,
            size: 20,
            color: busy ? t64.inkSubtle.withValues(alpha: 0.45) : t64.accent,
          ),
          title: txt(
            label,
            bold: true,
            color: busy ? t64.ink.withValues(alpha: .38) : t64.ink,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ru64TabularTxt(
                value,
                color: busy ? t64.ink.withValues(alpha: .38) : t64.accent,
                size: 13,
                bold: !busy,
              ),
              if (!busy)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 17,
                  color: t64.inkSubtle,
                ),
            ],
          ),
          onTap: busy ? null : () => launchTool(ctx, action),
        );

    final compactDetails = b.height < 470;
    final details = SingleChildScrollView(
      primary: false,
      padding: EdgeInsets.fromLTRB(
        inset,
        compactDetails ? 2 : 8,
        inset,
        compactDetails ? 10 : 18,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            dense: compactDetails ? true : null,
            contentPadding: EdgeInsets.zero,
            title: txt(
              story.$2,
              bold: true,
              lines: 2,
              size: compactDetails ? 15.5 : 17,
              color: t64.ink,
            ),
            subtitle: _ru64TabularTxt(
              story.$3 + ' · 第 ${episode + 1} 集',
              color: t64.inkMuted,
              size: 12.5,
            ),
            trailing: busy
                ? null
                : IconButton(
                    key: const ValueKey('player-options'),
                    tooltip: '回放选项',
                    onPressed: () => launchTool(ctx, 'archiveMenu'),
                    icon: Icon(AstraIcons.roomMenu, color: t64.inkMuted),
                  ),
          ),
          _ru64SectionTitle(
            t64,
            '回放控制',
            compact: compactDetails,
            trailing: !busy && canReturn ? returnLive() : null,
          ),
          _ru64Group(
            ctx,
            compact: compactDetails,
            children: [
              item('rate', '播放速度', AstraIcons.seekAhead, speed),
              item('episodes', '选集', AstraIcons.episodes, '第 ${episode + 1} 集'),
              item('scenes', '章节', AstraIcons.rows, _chapterNames[chapter]),
              item(
                'captions',
                '字幕',
                AstraIcons.captions,
                values['cc'] == true ? '已开启' : '已关闭',
              ),
            ],
          ),
          if (!busy)
            Padding(
              padding: EdgeInsets.only(top: compactDetails ? 2 : 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('player-edit'),
                  style: TextButton.styleFrom(
                    shape: SurfaceScale64.squircle(SurfaceScale64.control),
                  ),
                  onPressed: () =>
                      (widget.roomKey ?? _roomKey).currentState?.edit(3),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('编辑播放工具'),
                ),
              ),
            ),
        ],
      ),
    );
    Widget bar() => DecoratedBox(
      decoration: BoxDecoration(
        color: t64.surface,
        border: Border(
          bottom: BorderSide(color: t64.hairline, width: 0.75),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: timeline(false),
      ),
    );
    return frame(
      ctx,
      '直播回放',
      split
          ? Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: player),
                      bar(),
                    ],
                  ),
                ),
                _ru64VDivider(t64),
                SizedBox(
                  width: (b.width * .32).clamp(272, 372).toDouble(),
                  child: details,
                ),
              ],
            )
          : Column(
              children: [
                SizedBox(
                  height: math.min(b.width * 9 / 16, b.height * .5),
                  child: player,
                ),
                bar(),
                Expanded(child: details),
              ],
            ),
      head: const SizedBox.shrink(),
      dock: false,
    );
  }
}
