part of 'framework.dart';

(String, String)? _roomLink(String input) {
  final text = input.trim();
  final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
  if (uri == null || !{'http', 'https'}.contains(uri.scheme) ||
      uri.userInfo.isNotEmpty) return null;
  final pattern = switch (uri.host) {
    'live.bilibili.com' => (0, r'^/(?:blanc/)?([1-9]\d*)/?$'),
    'douyu.com' || 'www.douyu.com' || 'm.douyu.com' => (1, r'^/([1-9]\d*)/?$'),
    'huya.com' || 'www.huya.com' || 'm.huya.com' => (2, r'^/([a-zA-Z0-9_]+?)/?$'),
    'live.douyin.com' => (3, r'^/([1-9]\d*)/?$'),
    'live.kuaishou.com' || 'www.kuaishou.com' || 'kuaishou.com' =>
      (4, r'^/(?:u|live)/([\w-]+)/?$'),
    _ => null,
  };
  if (pattern == null) return null;
  final id = RegExp(pattern.$2).firstMatch(uri.path)?.group(1);
  return id == null ? null : (_platformTitles[pattern.$1], id);
}

extension _Find on _Frame {
  bool get searchHost => b.id == 'route.Search';
  bool get searchRail => b.width >= 800 && b.height > 460;
  bool get searchInline => searchRail || (b.width >= 700 && b.height <= 460);
  int profileColumns(double width) =>
      ((width - 2 * inset + cardGap) /
              (245 * widget.fontScale * b.scale + cardGap))
          .floor()
          .clamp(1, 4);
  bool get authorMode => values['people'] ?? b.stage == 'people';
  bool searchOffline(int i) => searchHost && i >= 12;
  void switchSearch(String key, Object value) => update(() {
    values[key] = value;
    values['recovered'] = true;
  });

  void runQuery(String raw) {
    final word = raw.trim();
    final link = _roomLink(word);
    if (link != null) {
      writeSetting64('live.targetRoom', {
        'platform': link.$1,
        'roomId': link.$2,
        'raw': word,
      });
      fire('route.LivePlay');
      return;
    }
    update(() {
      finder.text = word;
      values['query'] = word;
      values.remove('pasteHint');
      values['recovered'] = true;
      if (word.isNotEmpty) {
        values.remove('erasedSearchTerms');
        final recent = historyTerms;
        recent.remove(word);
        recent.insert(0, word);
        if (recent.length > 10) recent.removeLast();
      }
    });
  }

  List<String> get historyTerms => values['recent'] ??= b.stage == 'recent'
      ? <String>['雪山', '美食', '阿岚', '海']
      : <String>[];

  Future<void> pasteSearch() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    } on Exception {
      text = null;
    }
    if (!mounted || finder.text.isNotEmpty) return;
    if (text == null || text.isEmpty) {
      update(() => values['pasteHint'] = '未读到文字，请在输入框内粘贴');
      return;
    }
    runQuery(text);
  }

  void removeSearchTerm([String? word]) => update(() {
    values['erasedSearchTerms'] = List.of(historyTerms);
    if (word == null) {
      historyTerms.clear();
    } else {
      historyTerms.remove(word);
    }
  });

  Widget searchPage(BuildContext context) {
    final uiTokens = PureLiveTokens64.of(context);
    final author = authorMode;
    final include = values['include'] ?? true;
    final phrase = values['query'] ?? finder.text;
    final start = phrase.isEmpty;
    final terms = pref('history') == 1;
    final wide = searchInline;
    final actual = visibleChannels.where((i) {
      final row = _channelData[i];
      final haystack = author ? row.$3 : row.$2 + row.$3 + row.$5;
      final matches = haystack.toLowerCase().contains(
        phrase.toString().trim().toLowerCase(),
      );
      return (include || !searchOffline(i)) && matches;
    }).toList();
    final ids = actual;
    final configured = pref('columns');
    final dense = density == 2;
    Widget tokens(List<Widget> children) => SingleChildScrollView(
      primary: false,
      scrollDirection: Axis.horizontal,
      child: Row(children: children),
    );
    final movedTools = [
      ...entries64('button:search').keys,
      ...entries64('nav:search').keys,
    ].any((k) => placeOf(k).edge == 1);
    final compactTools =
        !wide &&
        (b.width < (movedTools ? 455 : 387) || widget.fontScale > 1.05);
    Widget facet(
      String label,
      bool selected,
      VoidCallback onTap, {
      Widget? leading,
      bool platform = false,
    }) {

      final condensed = !platform && compactTools;
      final title = condensed && label == '包含未开播'
          ? (movedTools && b.width < 350 ? '含未播' : '含未开播')
          : label;
      final content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null && !condensed) ...[
            leading,
            const SizedBox(width: 5),
          ],
          txt(
            platform && label == '哔哩哔哩' ? '哔哩' : title,
            bold: selected,
            size: condensed ? 12 : 13,
            color: selected ? uiTokens.onAccentSoft : uiTokens.inkMuted,
          ),
        ],
      );
      final chipShape = SurfaceScale64.squircle(
        11,
        side: BorderSide(
          color: selected
              ? uiTokens.accent.withValues(alpha: uiTokens.isDark ? 0.45 : 0.36)
              : uiTokens.cardHairline,
          width: uiTokens.borderWidth,
        ),
      );
      return individual(
        label == '搜索范围' ? 'button:scope'
            : const ['综合排序', '人气优先', '主播名称', '最近添加'].contains(label)
            ? 'button:order' : 'search:' + label,
        label,
        platform ? AstraIcons.grid : Icons.filter_list_rounded,
        onTap,
        Semantics(
          selected: selected,
          button: true,
          label: label,
          excludeSemantics: true,
          onTap: onTap,
          child: Tooltip(
            message: label,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                customBorder: chipShape,
                child: Container(
                  height: math.max(44.0, 28 * widget.fontScale + 12),
                  padding: EdgeInsets.symmetric(
                    horizontal: condensed ? 1.5 : 3,
                    vertical: 5,
                  ),
                  child: Material(
                    shape: chipShape,
                    color: selected ? uiTokens.accentSoft : uiTokens.surface,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: condensed ? 5 : 10,
                      ),
                      child: Center(child: content),
                    ),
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

    final sources = tokens([
      for (int i = -1; i < _sites.length; i++)
        facet(
          i < 0 ? '全部' : _platformTitles[i],
          sourceIndex == i,
          () => switchSearch('source', i),
          leading: i < 0
              ? const Icon(AstraIcons.grid, size: 15)
              : mark(i, 15),
          platform: true,
        ),
    ]);
    final barShape = SurfaceScale64.squircle(
      22,
      side: BorderSide(
        color: uiTokens.accent.withValues(alpha: uiTokens.isDark ? 0.48 : 0.40),
        width: 1.0,
      ),
    );
    final searchBar = DecoratedBox(
      decoration: ShapeDecoration(
        shape: SurfaceScale64.squircle(22),
        shadows: uiTokens.isDark ? const [] : uiTokens.softShadows,
      ),
      child: Material(
        color: uiTokens.surface,
        shape: barShape,
        clipBehavior: Clip.antiAlias,
        child: Row(
          children: [
            IconButton(
              onPressed: () => fire('back'),
              tooltip: '返回',
              icon: const Icon(Icons.arrow_back_rounded, size: 19),
            ),
            Expanded(
              child: TextField(
                controller: finder,
                textInputAction: TextInputAction.search,
                onSubmitted: runQuery,
                onChanged: (word) => update(() {
                  values.remove('pasteHint');
                  values['query'] = word;
                  values['recovered'] = true;
                }),
                style: TextStyle(fontSize: 14, color: uiTokens.ink),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  hintStyle: TextStyle(color: uiTokens.inkSubtle),
                  hintText: b.width < 375 || wide || widget.fontScale > 1.05
                      ? '搜索或粘贴链接'
                      : '搜索直播间、主播或粘贴链接',
                ),
              ),
            ),
            if (finder.text.isEmpty)
              IconButton(
                tooltip: '粘贴并搜索',
                icon: const Icon(Icons.content_paste_rounded, size: 18),
                onPressed: pasteSearch,
              )
            else
              IconButton(
                onPressed: () => runQuery(''),
                tooltip: '清空',
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            bitIcon(
              'search',
              '搜索',
              IconButton(
                onPressed: () => runQuery(finder.text),
                tooltip: '搜索',
                icon: Icon(AstraIcons.search, size: 20, color: uiTokens.accent),
              ),
            ),
          ],
        ),
      ),
    );
    final scope = sourceIndex < 0
        ? '${_sites.length} 个平台'
        : _platformTitles[sourceIndex];
    // Centre in the usable results viewport, even when the user moves tools.
    // A short landscape canvas keeps the symbol and message side by side.
    Widget feedback({bool idle = false}) {
      final failure = b.stage == 'error' && unavailable;
      final title = idle
          ? (sourceIndex < 0 ? '搜索全平台直播' : '搜索' + _platformTitles[sourceIndex])
          : failure
          ? '搜索暂时失败'
          : '没有找到相关' + (author ? '主播' : '直播间');
      final detail = idle
          ? (author ? '输入主播昵称，或粘贴直播间链接' : '输入关键词，或粘贴直播间链接')
          : failure
          ? '$scope暂未响应，已保留搜索条件'
          : sourceIndex < 0 && values['recovered'] == true
          ? '搜索全平台直播'
          : '试试其他关键词，或放宽平台限制';
      return LayoutBuilder(
        builder: (ctx, box) {
          final horizontal = box.maxHeight < 300 && box.maxWidth >= 525;
          final mark = Container(
            width: horizontal ? 58 : 70,
            height: horizontal ? 58 : 70,
            decoration: ShapeDecoration(
              shape: SurfaceScale64.squircle(
                horizontal ? 16 : 20,
                side: BorderSide(
                  color: (failure ? uiTokens.danger : uiTokens.accent)
                      .withValues(alpha: 0.24),
                  width: uiTokens.borderWidth,
                ),
              ),
              color: failure
                  ? uiTokens.danger.withValues(alpha: 0.12)
                  : uiTokens.accentSoft,
            ),
            child: Icon(
              idle
                  ? Icons.explore_outlined
                  : failure
                  ? AstraIcons.loadError
                  : AstraIcons.emptySearch,
              color: failure ? uiTokens.danger : uiTokens.accent,
              size: horizontal ? 28 : 34,
            ),
          );
          final align = horizontal ? TextAlign.start : TextAlign.center;
          final copy = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: horizontal
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: align,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                detail,
                textAlign: align,
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              if (failure && sourceIndex < 0)
                Text(
                  _platformTitles.join('、'),
                  textAlign: align,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              if (!idle) ...[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: () {
                    if (failure) {
                      runQuery(finder.text);
                    } else {
                      update(() {
                        values.remove('source');
                        values.remove('include');
                        values.remove('sort');
                        values['people'] = false;
                        values['recovered'] = true;
                      });
                    }
                  },
                  icon: Icon(
                    failure
                        ? Icons.refresh_rounded
                        : Icons.filter_alt_off_rounded,
                    size: 17,
                  ),
                  label: Text(failure ? '重新搜索' : '清空条件'),
                ),
              ],
            ],
          );
          return Center(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.all(14),
              child: horizontal
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        mark,
                        const SizedBox(width: 18),
                        Flexible(child: copy),
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [mark, const SizedBox(height: 14), copy],
                    ),
            ),
          );
        },
      );
    }

    Widget results() {
      if (unavailable && b.stage == 'loading') {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 6, inset, 0),
              child: Semantics(
                liveRegion: true,
                child: txt(
                  '正在搜索 $scope…',
                  color: colors.onSurfaceVariant,
                  size: 13,
                ),
              ),
            ),
            Expanded(child: channelResults(context, const [])),
          ],
        );
      }
      if (unavailable || ids.isEmpty) return feedback();
      if (start) {
        if (historyTerms.isEmpty &&
            !values.containsKey('erasedSearchTerms') &&
            !values.containsKey('pasteHint')) {
          return feedback(idle: true);
        }
        return ListView(
          primary: false,
          padding: EdgeInsets.fromLTRB(inset, 10, inset, 20),
          children: [
            if (values['pasteHint'] case final String hint)
              Semantics(
                liveRegion: true,
                child: txt(hint, size: 13, color: colors.primary),
              ),
            if (values['erasedSearchTerms'] case final List<String> previous)
              Row(
                children: [
                  Expanded(
                    child: txt(
                      historyTerms.isEmpty ? '最近搜索已清空' : '已删除一条记录',
                      size: 14,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  TextButton(
                    onPressed: () => update(() {
                      historyTerms
                        ..clear()
                        ..addAll(previous);
                      values.remove('erasedSearchTerms');
                    }),
                    child: const Text('撤销'),
                  ),
                ],
              ),
            if (historyTerms.isNotEmpty) ...[
              Row(
                children: [
                  Icon(
                    AstraIcons.recent,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(width: 7),
                  Expanded(child: txt('最近搜索', bold: true, size: 15)),
                  TextButton(
                    onPressed: () => removeSearchTerm(),
                    child: const Text('清空'),
                  ),
                ],
              ),
              if (terms) ...[
                for (final s in historyTerms)
                  ListTile(
                    dense: b.height < 480,
                    leading: const Icon(AstraIcons.recent, size: 19),
                    title: Text(s),
                    trailing: IconButton(
                      tooltip: '删除$s',
                      icon: const Icon(Icons.close_rounded, size: 17),
                      onPressed: () => removeSearchTerm(s),
                    ),
                    onTap: () => runQuery(s),
                  ),
              ] else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final s in historyTerms)
                      InputChip(
                        label: Text(
                          s,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () => runQuery(s),
                        onDeleted: () => removeSearchTerm(s),
                        deleteButtonTooltipMessage: '删除$s',
                        backgroundColor: uiTokens.surface,
                        side: BorderSide(
                          color: uiTokens.cardHairline,
                          width: uiTokens.borderWidth,
                        ),
                        shape: SurfaceScale64.squircle(11),
                        deleteIcon: const Icon(Icons.close_rounded, size: 16),
                      ),
                  ],
                ),
            ],
          ],
        );
      }
      if (!author) return channelResults(context, ids);
      return LayoutBuilder(
        builder: (ctx, box) => GridView.builder(
          primary: false,
          padding: EdgeInsets.fromLTRB(inset, 8, inset, 18),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount:
                (configured == 0 ? (box.maxWidth / 366).floor() : configured)
                    .clamp(1, profileColumns(box.maxWidth)),
            crossAxisSpacing: cardGap,
            mainAxisSpacing: cardGap,
            mainAxisExtent:
                [84.0, 72.0, 64.0][density] *
                MediaQuery.textScalerOf(ctx).scale(14) /
                14,
          ),
          itemCount: ids.length,
          itemBuilder: (ctx, i) {
            final n = ids[i];
            final key = 'follow-$n';
            final checked = values[key] == true;
            final isOffline = searchOffline(n);
            final cardShape = SurfaceScale64.squircle(
              16,
              side: BorderSide(
                color: uiTokens.cardHairline,
                width: uiTokens.borderWidth,
              ),
            );
            final showTopRim = uiTokens.isDark &&
                !uiTokens.highContrast &&
                uiTokens.materiality != MaterialityTier64.solidContrast;
            Widget avatarBadge() => DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: uiTokens.isDark
                      ? Colors.white.withValues(alpha: 0.16)
                      : uiTokens.cardHairline,
                  width: 0.8,
                ),
              ),
              child: ClipOval(child: face(n, radius: dense ? 16 : 20)),
            );
            return Material(
              color: uiTokens.surface,
              shape: cardShape,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: cardShape,
                onTap: () => fire('route.LivePlay'),
                onLongPress: pageFrozen ? null : () => openItems('section:2'),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          if (pref('avatar') == 0 && pref('cardInfo') == 0) ...[
                            avatarBadge(),
                            const SizedBox(width: 11),
                          ],
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                txt(_channelData[n].$3, bold: true, color: uiTokens.ink),
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    mark(sourceFor(n), 13),
                                    const SizedBox(width: 5),
                                    if (!isOffline) ...[
                                      const SizedBox(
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
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: txt(
                                        _platformTitles[sourceFor(n)] +
                                            (isOffline ? ' · 未开播' : ' · 直播中'),
                                        size: 12,
                                        color: uiTokens.inkMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          if (pref('avatar') == 0 && pref('cardInfo') == 1)
                            avatarBadge(),
                          IconButton(
                            onPressed: () =>
                                update(() => values[key] = !checked),
                            tooltip: checked ? '已关注' : '关注主播',
                            icon: Icon(
                              checked ? AstraIcons.heartActive : AstraIcons.heart,
                              color: uiTokens.accent,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (showTopRim)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        height: 1,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: uiTokens.topSpecularRim,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    // Insert moved controls into the real filter strip. Keep the input
    // usable and never allocate a new row just for one shortcut.
    Widget searchControls(List<Widget> filters, List<Widget> actions) {
      return Builder(
        builder: (ctx) {
          final moved = rowKeys(1).where(separated).toList();
          if (moved.isEmpty) {
            return Padding(
              padding: EdgeInsets.only(left: inset, right: 6),
              child: Row(
                children: [
                  Expanded(child: tokens(filters)),
                  ...actions,
                ],
              ),
            );
          }
          List<Widget> at(int side) => [
            for (final k in moved)
              if (alignOf(k) == side) rowButton(k, 1, false),
          ];
          return LayoutBuilder(
            builder: (ctx, box) {
              final tiny = box.maxWidth < 354;
              final pad = tiny ? 0.0 : 6.0;
              return IconButtonTheme(
                data: IconButtonThemeData(
                  style: IconButton.styleFrom(
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: const Size.square(44),
                  ),
                ),
                child: SingleChildScrollView(
                  primary: false,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: math.max(0, box.maxWidth - 2 * pad),
                    ),
                    child: IntrinsicWidth(
                      child: Row(
                        children: [
                          ...at(0),
                          ...filters,
                          const Spacer(),
                          ...at(1),
                          const Spacer(),
                          ...actions,
                          ...at(2),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
    }

    return frame(
      context,
      '跨平台搜索',
      Column(
        verticalDirection: pref('controls') == 1
            ? VerticalDirection.up
            : VerticalDirection.down,
        children: [
          zoneHost(
            1,
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!wide)
                  Padding(
                    padding: EdgeInsets.fromLTRB(inset, 0, 4, 5),
                    child: Row(
                      children: [
                        Expanded(child: sources),
                        bitIcon(
                          'platform',
                          '搜索平台',
                          IconButton(
                            tooltip: '搜索平台',
                            onPressed: () => choosePlatform(context),
                            icon: const Icon(
                              Icons.expand_more_rounded,
                              size: 19,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                searchControls(
                  [
                    facet('直播间', !author, () => switchSearch('people', false)),
                    facet('主播', author, () => switchSearch('people', true)),
                    facet(
                      '包含未开播',
                      include,
                      () => switchSearch('include', !include),
                      leading: include
                          ? const Icon(Icons.check_rounded, size: 14)
                          : null,
                    ),
                    facet(
                      const ['综合排序', '人气优先', '主播名称', '最近添加'][ordering],
                      ordering != 0,
                      () => channelTool(context, 'sort'),
                    ),
                    facet('搜索范围', sourceIndex >= 0, () => fire('ui.search.scope')),
                  ],
                  [
                    if (wide)
                      bitIcon(
                        'platform',
                        '搜索平台',
                        IconButton(
                          tooltip: '搜索平台',
                          onPressed: () => choosePlatform(context),
                          icon: const Icon(Icons.tune_rounded, size: 19),
                        ),
                      ),
                    if (movedTools)
                      ...toolbarButtons(context)
                    else if (layout.items.isNotEmpty)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.max(96.0, b.width * .29),
                        ),
                        child: tools(context),
                      ),
                    bitIcon(
                      'tools',
                      '编辑工具栏',
                      IconButton(
                        tooltip: '编辑工具栏',
                        onPressed: zoneSettings,
                        icon: const Icon(AstraIcons.roomMenu, size: 18),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            embedded: true,
          ),
          Expanded(child: sampleResult(results())),
        ],
      ),
      nav: searchRail,
      hasToolRegion: true,
      head: Padding(
        padding: EdgeInsets.fromLTRB(inset, 9, inset, 8),
        child: wide
            ? Row(
                children: [
                  SizedBox(
                    width: math.min(420, math.max(320, b.width * .40)),
                    child: searchBar,
                  ),
                  const SizedBox(width: 16),
                  Expanded(child: sources),
                ],
              )
            : searchBar,
      ),
    );
  }
}
