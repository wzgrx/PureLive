part of 'framework.dart';

extension _TaskPages64 on _Frame {
  /// A narrow display keeps the same reading order and a single scroll position.
  /// Split layouts keep controls available as the results scroll.
  Widget taskPage(
    BuildContext ctx,
    String title,
    List<Widget> controls,
    List<Widget> body, {
    bool fixed = false,
    bool nav = false,
  }) {
    final t64 = PureLiveTokens64.of(ctx);
    final wide = b.width >= 780 && widget.fontScale * b.scale <= 1.4;
    Widget list(List<Widget> nodes, {bool main = false}) => ListView(
      primary: false,
      controller: main ? subpageScroll : null,
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 28),
      children: nodes,
    );
    final scoped = controls.isNotEmpty && !fixed;
    final groups = scoped
        ? [
            zoneHost(
              1,
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: controls,
              ),
            ),
          ]
        : controls;
    return frame(
      ctx,
      title,
      wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: math.min(414, b.width * .397),
                  child: list(groups),
                ),
                _ru64VDivider(t64),
                Expanded(child: list(body, main: true)),
              ],
            )
          : list([...groups, ...body], main: true),
      dock: !fixed,
      hasToolRegion: scoped,
      nav: nav,
    );
  }

  Widget taskSearch(
    String name, {
    TextEditingController? input,
    IconData glyph = AstraIcons.search,
  }) {
    final t64 = _ru64Tokens();
    final ctrl = input ?? historySearch;
    void refresh() {
      if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
      update(() {});
    }

    return TextField(
      controller: ctrl,
      onChanged: (_) => refresh(),
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 14, color: t64.ink),
      decoration: _ru64InputDecoration(
        t64,
        hintText: name,
        radius: SurfaceScale64.control,
        fillColor: t64.surface,
        prefixIcon: Icon(glyph, size: 19, color: t64.inkMuted),
        suffixIcon: ctrl.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空输入',
                icon: Icon(Icons.close_rounded, size: 18, color: t64.inkMuted),
                onPressed: () {
                  ctrl.clear();
                  refresh();
                },
              ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 11,
        ),
      ),
    );
  }

  Widget qrExample(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final parsed = _directRoom(importField.text.trim());
    return taskPage(
      context,
      '二维码扫描',
      [
        AspectRatio(
          aspectRatio: b.height < 490 ? 2.6 : 1.48,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF0E131D), Color(0xFF161E2E)],
              ),
              shape: SurfaceScale64.squircle(
                SurfaceScale64.card,
                side: BorderSide(
                  color: t64.isDark
                      ? Colors.white.withValues(alpha: 0.14)
                      : t64.cardHairline,
                  width: t64.borderWidth,
                ),
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Icon(
                            Icons.qr_code_scanner_rounded,
                            size: 102,
                            color: Colors.white.withValues(alpha: 0.92),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    _ru64VideoGlass(
                      t64,
                      radius: 10,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      child: txt(
                        '取景示意 · 相机未开启',
                        size: 12,
                        bold: true,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 1,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.transparent,
                            Colors.white.withValues(alpha: 0.18),
                            Colors.transparent,
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _ru64SectionTitle(t64, '扫描预览'),
        _ru64Group(
          context,
          children: [
            ListTile(
              leading: _ru64IconWell(
                t64,
                Icons.qr_code_2_rounded,
                size: 34,
                iconSize: 18,
                radius: 9,
              ),
              title: txt('使用示例二维码', bold: true, color: t64.ink),
              subtitle: txt('在本机预览房间识别结果', size: 12, color: t64.inkMuted),
              trailing: Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: t64.inkSubtle,
              ),
              onTap: () => update(
                () => importField.text = 'https://live.bilibili.com/12345',
              ),
            ),
          ],
        ),
      ],
      [
        _ru64SectionTitle(t64, '手动输入'),
        taskSearch('输入直播间链接', input: importField, glyph: Icons.link_rounded),
        if (importField.text.isNotEmpty) ...[
          _ru64SectionTitle(t64, '识别结果'),
          if (parsed == null)
            _ru64Card(
              t64,
              radius: SurfaceScale64.control,
              color: Color.alphaBlend(
                t64.danger.withValues(alpha: t64.isDark ? 0.14 : 0.08),
                t64.surface,
              ),
              borderColor: t64.danger.withValues(
                alpha: t64.isDark ? 0.36 : 0.25,
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: t64.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: txt(
                        '未识别直播间，请检查平台和房间号',
                        lines: 2,
                        color: t64.danger,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            _ru64Group(
              context,
              borderColor: t64.accent.withValues(
                alpha: t64.isDark ? 0.40 : 0.28,
              ),
              children: [
                ListTile(
                  leading: mark(parsed.$1, 26),
                  title: txt(_platformTitles[parsed.$1], bold: true, color: t64.ink),
                  subtitle: _ru64TabularTxt(
                    '房间号 · ' + parsed.$2,
                    size: 12.5,
                    color: t64.inkMuted,
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: t64.accent,
                  ),
                  onTap: () => fire('route.LivePlay'),
                ),
              ],
            ),
        ],
      ],
      fixed: true,
    );
  }

  Widget onlineRooms(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final word = historySearch.text.trim().toLowerCase();
    final parsed = _directRoom(word);
    final matches = [
      for (final (i, s) in _channelData.indexed)
        if (word.isEmpty || (s.$2 + s.$3 + s.$5).toLowerCase().contains(word))
          i,
    ];
    return taskPage(
      context,
      '网页搜索',
      [
        taskSearch('输入主播、房间名或直播链接'),
        _ru64SectionTitle(t64, '常用搜索'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final term in ['雪山', '海湾', '日落', '美食'])
              individual(
                'web:' + term,
                term,
                AstraIcons.search,
                () => update(() => historySearch.text = term),
                ActionChip(
                  backgroundColor: t64.surface,
                  side: BorderSide(
                    color: t64.cardHairline,
                    width: t64.borderWidth,
                  ),
                  shape: _ru64ChipShape(t64),
                  label: Text(term, style: TextStyle(color: t64.ink)),
                  onPressed: () => update(() => historySearch.text = term),
                ),
                words: true,
              ),
          ],
        ),
        _ru64SectionTitle(t64, '离线预览 · 仅搜索示例内容'),
        _ru64Group(
          context,
          children: [
            setting('链接解析', icon: Icons.link_rounded, to: 'route.Toolbox'),
          ],
        ),
      ],
      [
        _ru64SectionTitle(
          t64,
          parsed != null
              ? '直播间'
              : word.isEmpty
              ? '房间示例'
              : '匹配结果 · ' + matches.length.toString(),
        ),
        if (parsed != null)
          _ru64Group(
            context,
            borderColor: t64.accent.withValues(alpha: t64.isDark ? 0.40 : 0.28),
            children: [
              ListTile(
                leading: mark(parsed.$1, 26),
                title: txt(_platformTitles[parsed.$1], bold: true, color: t64.ink),
                subtitle: _ru64TabularTxt(parsed.$2, color: t64.inkMuted),
                trailing: Icon(Icons.chevron_right_rounded, color: t64.accent),
                onTap: () => fire('route.LivePlay'),
              ),
            ],
          )
        else if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _ru64Card(
              t64,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                child: _ru64EmptyState(
                  t64,
                  icon: AstraIcons.emptySearch,
                  title: '没有找到相关房间',
                  action: TextButton(
                    onPressed: () => update(historySearch.clear),
                    child: const Text('清除关键词'),
                  ),
                ),
              ),
            ),
          )
        else
          for (final i in matches.take(8))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: LayoutBuilder(
                builder: (ctx, box) => SizedBox(
                  height: 98,
                  child: channelCard(ctx, i, true, false, 60, box.maxWidth),
                ),
              ),
            ),
      ],
    );
  }

  Widget groupEditor(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final names = List<String>.from(
      values['tagRows'] ??
          ['游戏', '音乐', '户外', '体育', '美食', '旅行', '影视', '闲聊', '常看'],
    );
    final editing = values['editTag'] as String?;
    void save() {
      final next = importField.text.trim();
      if (next.isEmpty ||
          next.length > 24 ||
          names.any(
            (n) => n != editing && n.toLowerCase() == next.toLowerCase(),
          )) {
        update(() => values['tagError'] = '请使用 1 到 24 个字符，名称请勿重复');
        return;
      }
      update(() {
        if (editing != null) {
          names[names.indexOf(editing)] = next;
        } else {
          names.insert(0, next);
        }
        values['tagRows'] = names;
        values.remove('tagError');
        values.remove('editTag');
        importField.clear();
      });
      if (subpageScroll.hasClients) subpageScroll.jumpTo(0);
    }

    return taskPage(
      context,
      '关注分组',
      [
        _ru64SectionTitle(t64, editing == null ? '新建分组' : '编辑分组'),
        TextField(
          controller: importField,
          maxLength: 24,
          onSubmitted: (_) => save(),
          style: TextStyle(fontSize: 14.5, color: t64.ink),
          decoration: _ru64InputDecoration(
            t64,
            counterText: '',
            labelText: '分组名称',
            errorText: values['tagError'],
            errorMaxLines: 2,
            fillColor: t64.surface,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            if (editing != null)
              TextButton(
                style: TextButton.styleFrom(
                  shape: SurfaceScale64.squircle(SurfaceScale64.control),
                ),
                onPressed: () => update(() {
                  importField.clear();
                  values.remove('editTag');
                  values.remove('tagError');
                }),
                child: const Text('取消'),
              ),
            const Spacer(),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
              onPressed: save,
              icon: Icon(editing == null ? Icons.add : Icons.check, size: 18),
              label: Text(editing == null ? '添加分组' : '保存'),
            ),
          ],
        ),
        _ru64SectionTitle(t64, '调整顺序'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final byName in [false, true])
              Builder(
                builder: (ctx) {
                  final label = byName ? '名称排序' : '反转顺序';
                  void apply() => update(() {
                    if (byName) names.sort();
                    values['tagRows'] = byName
                        ? names
                        : names.reversed.toList();
                  });
                  return individual(
                    'tagOrder:' + label,
                    label,
                    Icons.sort_rounded,
                    apply,
                    ActionChip(
                      backgroundColor: t64.surface,
                      side: BorderSide(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                      shape: _ru64ChipShape(t64),
                      onPressed: apply,
                      label: Text(label, style: TextStyle(color: t64.ink)),
                    ),
                    words: true,
                  );
                },
              ),
          ],
        ),
      ],
      [
        _ru64SectionTitle(t64, '分组 · ' + names.length.toString()),
        if (names.isEmpty)
          _ru64Card(
            t64,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
              child: Center(child: txt('还没有分组', color: t64.inkMuted)),
            ),
          )
        else
          _ru64Group(
            context,
            children: [
              ReorderableListView.builder(
                primary: false,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: names.length,
                onReorderItem: (i, j) => update(() {
                  names.insert(j, names.removeAt(i));
                  values['tagRows'] = names;
                }),
                itemBuilder: (ctx, i) {
                  final name = names[i];
                  final isEditing = editing == name;
                  return DecoratedBox(
                    key: ValueKey(name),
                    decoration: BoxDecoration(
                      color: isEditing ? t64.accentSoft : Colors.transparent,
                      border: i < names.length - 1
                          ? Border(
                              bottom: BorderSide(
                                color: t64.hairline.withValues(
                                  alpha: t64.isDark ? 0.72 : 0.85,
                                ),
                                width: 0.75,
                              ),
                            )
                          : null,
                    ),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: SizedBox.square(
                            dimension: 46,
                            child: Icon(
                              Icons.drag_indicator_rounded,
                              size: 20,
                              color: isEditing ? t64.accent : t64.inkSubtle,
                            ),
                          ),
                        ),
                        Expanded(
                          child: txt(
                            name,
                            bold: isEditing,
                            color: isEditing ? t64.onAccentSoft : t64.ink,
                            lines: 2,
                          ),
                        ),
                        IconButton(
                          tooltip: '编辑' + name,
                          icon: Icon(
                            Icons.edit_outlined,
                            size: 19,
                            color: isEditing ? t64.accent : t64.inkMuted,
                          ),
                          onPressed: () {
                            update(() {
                              values['editTag'] = name;
                              importField.text = name;
                              values.remove('tagError');
                            });
                            if (subpageScroll.hasClients)
                              subpageScroll.jumpTo(0);
                          },
                        ),
                        IconButton(
                          tooltip: '删除' + name,
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: t64.inkMuted,
                          ),
                          onPressed: () => previewAction(
                            context,
                            '删除分组',
                            '删除「' + name + '」分组？已关注的主播会保留。',
                            '删除',
                            () {
                              names.remove(name);
                              values['tagRows'] = names;
                              if (editing == name) {
                                values.remove('editTag');
                                importField.clear();
                                values.remove('tagError');
                              }
                            },
                            destructive: true,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
      ],
    );
  }
}
