part of 'framework.dart';

extension _BitPanel64 on _Frame {
  Future<void> openItems([String? id]) async {
    final ctx = viewport.currentContext;
    if (ctx == null || !ctx.mounted || opened || !itemEnabled) return;
    final native = (widget.roomKey ?? _roomKey).currentState;
    if (nativeRoom && native != null) {
      native.edit(1);
      return;
    }
    final original = captureItems();
    final past = [...previousItems], future = [...nextItems];
    final ok = await surface<Object>(
      ctx,
      PanelMode64.tools,
      '区域布局',
      (_) => _ElementPanel(this, id),
      width: 390,
    );
    if (!mounted) return;
    if (ok == true || ok == 'advanced') {
      if (ok == 'advanced' && ctx.mounted) customize(ctx);
      flushItems();
      return;
    }
    update(() {
      applyItems(original);
      previousItems
        ..clear()
        ..addAll(past);
      nextItems
        ..clear()
        ..addAll(future);
    });
  }
}

class _ElementPanel extends StatefulWidget {
  const _ElementPanel(this.frame, this.first);
  final _Frame frame;
  final String? first;
  @override
  State<_ElementPanel> createState() => _ElementPanelState();
}

class _ElementPanelState extends State<_ElementPanel> {
  _Frame get m => widget.frame;
  late int? zone = widget.first == null
      ? null
      : widget.first!.startsWith('section:')
      ? int.tryParse(widget.first!.split(':').last)
      : m.zoneOf(widget.first!);
  late String? chosen = widget.first;
  bool picking = false;
  String filterText = '';
  void closePicker() {
    picking = false;
    filterText = '';
  }

  bool bundle = false;
  ColorScheme get c => m.colors;
  void act(VoidCallback f) {
    f();
    setState(() {});
  }

  Widget header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 15, 2, 7),
    child: m.txt(text, size: 13, bold: true, color: c.primary, lines: 2),
  );
  Widget choice(List<String> titles, int v, ValueChanged<int> select) =>
      RoomSegments(titles, v, select);
  void selectZone(int? i) => setState(() {
    closePicker();
    zone = i;
    chosen = null;
    bundle = false;
  });
  List<String> members(int z) =>
      m.bits.keys.where((id) => m.zoneOf(id) == z).toList();
  bool get cards => (m.feedZones || m.searchHost) && zone == 2;
  bool fixedDescription(int z) =>
      z == 0 && m.b.id.startsWith('tv.shell.') && members(z).isEmpty ||
      z == 2 &&
          (m.b.id == 'route.Toolbox' || m.b.kind == 'replay') &&
          members(z).isEmpty;

  Widget overview(int z, {required bool short}) {
    final tokens = PureLiveTokens64.of(context);
    final readOnly = fixedDescription(z);
    final ks = m.rowKeys(z);
    final isCards =
        z == 2 &&
        (m.feedZones ||
            m.searchHost ||
            m.isRecordingShelf ||
            m.isWall ||
            m.followImport);
    final icons = [
      Icons.view_day_outlined,
      Icons.tune_rounded,
      Icons.grid_view_rounded,
      Icons.space_dashboard_outlined,
    ];
    final cardShape = SurfaceScale64.squircle(
      17,
      side: BorderSide(
        color: tokens.cardHairline.withValues(alpha: tokens.isOled ? 0.92 : 0.85),
        width: tokens.borderWidth,
      ),
    );
    final showTopRim = tokens.isDark &&
        !tokens.highContrast &&
        tokens.materiality != MaterialityTier64.solidContrast;
    return Padding(
      key: ValueKey('area-row-$z'),
      padding: EdgeInsets.only(bottom: short ? 6 : 10),
      child: Material(
        shape: cardShape,
        color: tokens.surface,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: cardShape,
          onTap: readOnly ? null : () => selectZone(z),
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: short ? 13 : 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        DecoratedBox(
                          decoration: ShapeDecoration(
                            color: readOnly
                                ? tokens.surfaceSecondary
                                : tokens.accentSoft,
                            shape: SurfaceScale64.squircle(10),
                          ),
                          child: SizedBox.square(
                            dimension: 32,
                            child: Icon(
                              icons[z],
                              size: 18,
                              color: readOnly ? tokens.inkMuted : tokens.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '0' + (z + 1).toString() + '  ' + m.zoneTitle(z),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: tokens.ink,
                              height: 1.35,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        if (!isCards)
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tokens.surfaceSecondary,
                              shape: SurfaceScale64.squircle(8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              child: Text(
                                readOnly ? '固定' : ks.length.toString() + ' 项',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.inkMuted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 4),
                        Icon(
                          readOnly
                              ? Icons.lock_outline_rounded
                              : Icons.chevron_right_rounded,
                          color: tokens.inkSubtle,
                          size: 19,
                        ),
                      ],
                    ),
                    if (!short) ...[
                      const SizedBox(height: 8),
                      m.txt(
                        isCards
                            ? m.searchHost
                                  ? '最近搜索、直播间卡片与主播列表'
                                  : m.isWall
                                  ? '画面间距、排列方向与选台栏位置'
                                  : m.isRecordingShelf
                                  ? '封面、行高和任务操作位置'
                                  : m.followImport
                                  ? '平台图标、行高与勾选位置'
                                  : m.channelAreas
                                  ? '封面、平台、关注标记与分区名称'
                                  : '封面、角标、标题、头像与卡片密度'
                            : readOnly
                            ? m.b.id == 'route.Toolbox'
                                  ? '输入框、识别结果和预览入口保持在一起'
                                  : '标题与说明跟随当前设置分组'
                            : ks.isEmpty &&
                                    m.b.id == 'ui.remote.receiver' &&
                                    z == 2
                            ? '开启接收后可调整配对操作'
                            : ks.isEmpty && z == 2
                            ? '此区保留内容和固定操作'
                            : ks.isEmpty
                            ? '选择其他区域的操作移入'
                            : ks
                                .map((k) => m.bits[k]!.label)
                                .take(5)
                                .join(' · '),
                        lines: 1,
                        size: 12,
                        color: tokens.inkMuted,
                      ),
                    ],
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
                      decoration: BoxDecoration(gradient: tokens.topSpecularRim),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget pageLock() => SwitchListTile.adaptive(
    contentPadding: const EdgeInsets.symmetric(horizontal: 2),
    value: m.pageFrozen,
    title: m.txt('锁定本页布局', bold: true),
    subtitle: m.txt(
      '锁定后仍可正常点击和浏览',
      size: 12,
      lines: 2,
      color: c.onSurfaceVariant,
    ),
    onChanged: (v) => act(
      () => m.mutateItem(() => m.personal['frozen'] = v ? 1 : 0, save: false),
    ),
  );
  Widget cardOptions() {
    final locked = m.pref('cardFreeze') == 1;
    final profiles = m.searchHost && m.authorMode;
    void set(String k, int v) => act(
      () => m.mutateItem(() => m.personal[m.storageKey(k)] = v, save: false),
    );
    Widget pick(String key, List<String> names, [int initial = 0]) =>
        choice(names, m.pref(key, initial), (i) => set(key, i));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: locked,
          onChanged: m.pageFrozen ? null : (v) => set('cardFreeze', v ? 1 : 0),
          title: m.txt('锁定卡片布局'),
        ),
        if (!locked && !m.pageFrozen) ...[
          if (m.searchHost) ...[
            header('最近搜索'),
            pick('history', ['标签', '列表']),
            header(profiles ? '主播列表' : '直播间卡片'),
          ],
          header('每行卡片'),
          choice(
            ['自动', for (int i = 1; i <= m.availableColumns; i++) '$i'],
            m.pref('columns').clamp(0, m.availableColumns),
            (i) => set('columns', i),
          ),
          if (m.pref('columns') > m.availableColumns)
            m.txt(
              '当前宽度暂用 ${m.availableColumns} 列，空间足够时恢复原设置',
              size: 12,
              lines: 2,
              color: c.onSurfaceVariant,
            ),
          header('信息密度'),
          pick('density', ['宽松', '均衡', '紧凑'], m.widget.density),
          header('卡片间距'),
          pick('gap', ['自动', '紧密', '宽松']),
          if (!m.popular && !m.roomList && !profiles) ...[
            header(m.channelAreas ? '平台徽标 · 关注标记跟随对侧' : '平台徽标'),
            pick('cardBadge', ['左上角', '右上角']),
          ],
          if (!m.channelAreas) ...[
            if (!profiles) ...[
              header('直播状态'),
              pick('cardState', ['右下角', '左下角']),
            ],
            header('头像'),
            pick('avatar', ['显示', '隐藏']),
            if (m.pref('avatar') == 0) pick('cardInfo', ['昵称左侧', '昵称右侧']),
          ],
          if (!profiles) ...[
            header('信息顺序'),
            pick(
              'cardHeader',
              m.channelAreas ? ['分区名称在上', '数量在上'] : ['标题在上', '标题在下'],
            ),
          ],
          if (m.following) ...[
            header('已播时长'),
            pick('cardTime', ['隐藏', '显示']),
            header('长昵称'),
            pick('marquee', ['静止', '滚动']),
          ],
          TextButton(
            onPressed: () => act(
              () => m.mutateItem(() {
                for (final k in [
                  if (m.searchHost) 'history',
                  'columns',
                  'density',
                  'gap',
                  'cardBadge',
                  'cardState',
                  'avatar',
                  'cardInfo',
                  'cardHeader',
                  'cardTime',
                  'marquee',
                ])
                  m.personal.remove(m.storageKey(k));
              }, save: false),
            ),
            child: const Text('恢复卡片默认布局'),
          ),
        ],
      ],
    );
  }

  List<String> get listPreferences => m.followImport
      ? const ['batchBadge', 'batchDensity', 'batchCheck']
      : const ['recordCover', 'recordDensity', 'recordButton'];

  void resetList() {
    for (final key in listPreferences) {
      m.personal.remove(key);
    }
  }

  Widget itemListLayout() {
    Widget field(String title, String id, List<String> names) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(title),
        choice(
          names,
          m.pref(id),
          (value) => act(
            () => m.mutateItem(() => m.personal[id] = value, save: false),
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        m.txt(
          m.followImport ? '勾选位置可以左右调整。提交前仍需确认所选房间。' : '暂停、播放和故障详情始终跟随各自的任务。',
          size: 13,
          lines: 3,
          color: c.onSurfaceVariant,
        ),
        if (!m.pageFrozen) ...[
          field(m.followImport ? '平台图标' : '任务封面', listPreferences[0], [
            '显示',
            '隐藏',
          ]),
          field('清单密度', listPreferences[1], ['标准', '紧凑']),
          field(m.followImport ? '勾选位置' : '操作按钮', listPreferences[2], [
            '右侧',
            '左侧',
          ]),
          TextButton(
            onPressed: () => act(() => m.mutateItem(resetList, save: false)),
            child: const Text('恢复清单默认'),
          ),
        ] else
          pageLock(),
      ],
    );
  }

  // Show the actions belonging to this surface only. Moving always vacates
  // the prior owner. Content, confirmation and locked items are never targets.
  Widget incoming(int z) {
    final candidates = m.bits.keys
        .where(
          (id) =>
              m.canPut(id, z) &&
              (m.zoneOf(id) != z ||
                  id.startsWith('menu:') && !m.separated(id)) &&
              !id.startsWith('room:'),
        )
        .toList();
    if (candidates.isEmpty || z == 2 || m.pageFrozen)
      return const SizedBox.shrink();
    final tokens = PureLiveTokens64.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: tokens.surface,
        shape: SurfaceScale64.squircle(
          16,
          side: BorderSide(
            color: tokens.cardHairline,
            width: tokens.borderWidth,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: ValueKey('incoming-$z'),
          shape: const Border(),
          collapsedShape: const Border(),
          leading: Icon(Icons.add_rounded, color: tokens.accent),
          title: m.txt('从其他区域移入', bold: true, size: 14, color: tokens.ink),
          children: [
            for (final key in candidates)
              ListTile(
                key: ValueKey('move-in-$key'),
                leading: Icon(m.bits[key]!.icon, size: 19),
                title: m.txt(m.bits[key]!.label, lines: 2),
                subtitle: m.txt(
                  key.startsWith('menu:') && !m.separated(key)
                      ? '主菜单'
                      : m.zoneTitle(m.zoneOf(key)),
                  size: 12,
                  color: c.onSurfaceVariant,
                ),
                trailing: const Icon(
                  Icons.add_circle_outline_rounded,
                  size: 19,
                ),
                onTap: () {
                  act(
                    () => m.moveOne(
                      key,
                      z,
                      z == 3 ? 1 : m.alignOf(key),
                      save: false,
                    ),
                  );
                  closePicker();
                  chosen = key;
                  bundle = false;
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget wallOptions() {
    Widget pick(String label, String key, List<String> names) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header(label),
        choice(
          names,
          m.pref(key),
          (i) => act(
            () => m.mutateItem(
              () => m.personal[m.storageKey(key)] = i,
              save: false,
            ),
          ),
        ),
      ],
    );
    final side = m.b.width >= 620 && m.b.width > m.b.height * .95;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        m.txt(
          '长按画面编号拖动换位。蓝框标记正在操作的画面，喇叭标记唯一出声的画面。',
          lines: 4,
          size: 13,
          color: c.onSurfaceVariant,
        ),
        if (!m.pageFrozen) ...[
          pick('画面间距', 'wallGap', ['标准', '无缝', '宽松']),
          pick('双画面排列', 'wallAxis', ['自动', '上下', '左右']),
          pick('主辅画面比例', 'size', ['标准', '较小', '较大']),
          pick('小窗初始位置', 'subCorner', ['右下', '左下', '右上', '左上']),
          if (side) ...[
            pick('选台栏', 'chatSide', ['随手偏好', '左侧', '右侧']),
            pick('栏宽', 'chatWidth', ['自动', '280', '340', '400']),
          ] else
            pick('选台区域', 'controls', ['下方', '上方']),
        ],
      ],
    );
  }

  Widget details(int z) {
    if (m.isWall && z == 2) return wallOptions();
    if ((m.isRecordingShelf || m.followImport) && z == 2)
      return itemListLayout();
    if (cards) return cardOptions();
    final membersHere = m.rowKeys(z);
    if (chosen != null &&
        chosen!.startsWith('menu:') &&
        m.bits.containsKey(chosen) &&
        !m.separated(chosen!))
      membersHere.add(chosen!);
    if (!membersHere.contains(chosen)) {
      final selectedCategory = m.b.id == 'route.Settings' && z == 2
          ? membersHere
                .where((k) => k.startsWith('category:') && m.bits[k]!.active)
                .firstOrNull
          : null;
      chosen = selectedCategory ?? membersHere.firstOrNull;
    }
    final id = chosen;
    if (id == null)
      return Padding(
        padding: const EdgeInsets.all(12),
        child: m.txt(
          m.b.id == 'ui.remote.receiver' && z == 2
              ? '接收已关闭。开启接收后可调整配对操作，设备授权和撤销固定在原位置。'
              : z == 2
              ? '此区用于显示内容和固定操作，其他操作可移到页头或工具区。'
              : '本区暂无可移动的操作。可从其他区域移入。',
          lines: 4,
        ),
      );
    final info = m.bits[id]!;
    final p = m.placeOf(id);
    final locked = m.fixedHere(id);
    final groupKeys = m.bits.keys
        .where(
          (k) =>
              p.group > 0 && m.placeOf(k).group == p.group && !m.fixedHere(k),
        )
        .toList();
    final canBundle = groupKeys.length > 1;
    final options = [-1, 0, 1, if (m.hasLastLane) 3];
    final destination = p.edge < 0 ? -1 : z;
    int autoZone() => z == 2 ? 1 : z;
    void setItem(_Placement data) =>
        act(() => m.mutateItem(() => m.writeItem(id, data), save: false));
    void setAll(_Placement Function(_Placement) modify) => act(
      () => m.mutateItem(() {
        for (final k in bundle && canBundle ? groupKeys : [id])
          if (!m.fixedHere(k)) m.writeItem(k, modify(m.placeOf(k)));
      }, save: false),
    );
    void move(int v) {
      final dest = options[v];
      act(
        () => m.moveOne(
          id,
          dest,
          m.alignOf(id),
          group: bundle && canBundle,
          save: false,
        ),
      );
      closePicker();
      zone = m.zoneOf(id);
    }

    // Keep lock and position in view even when a search yields many actions.
    // Only the selector expands. Its local filter never edits the page query.
    final large = membersHere.length > 8;
    final visible = membersHere
        .where((key) => m.bits[key]!.label.toLowerCase().contains(filterText))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (large) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('area-switch-item'),
              icon: Icon(
                picking ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                size: 19,
              ),
              label: Text(picking ? '收起选项' : '切换项目 · ${membersHere.length}'),
              onPressed: () => setState(() {
                if (picking) {
                  closePicker();
                } else {
                  picking = true;
                }
              }),
            ),
          ),
          if (picking) ...[
            TextField(
              key: ValueKey('area-filter-$z'),
              decoration: InputDecoration(
                hintText: '筛选本区项目',
                prefixIcon: const Icon(AstraIcons.search, size: 18),
                filled: true,
                fillColor: c.surfaceContainer,
                isDense: true,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.outlineVariant),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.primary, width: 1.5),
                ),
              ),
              onChanged: (q) =>
                  setState(() => filterText = q.trim().toLowerCase()),
            ),
            const SizedBox(height: 8),
            if (visible.isEmpty)
              m.txt('没有匹配的项目', size: 13, color: c.onSurfaceVariant),
          ],
        ],
        if (!large || picking)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final k in visible)
                ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(m.bits[k]!.icon, size: 16),
                  label: Text(
                    m.bits[k]!.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: k == id,
                  onSelected: (_) => setState(() {
                    chosen = k;
                    closePicker();
                    bundle = false;
                  }),
                ),
            ],
          ),
        SizedBox(height: large && !picking ? 3 : 16),
        Builder(
          builder: (cardCtx) {
            final tokens = PureLiveTokens64.of(cardCtx);
            final showTopRim = tokens.isDark &&
                !tokens.highContrast &&
                tokens.materiality != MaterialityTier64.solidContrast;
            return Material(
              color: tokens.surface,
              shape: SurfaceScale64.squircle(
                16,
                side: BorderSide(
                  color: tokens.cardHairline,
                  width: tokens.borderWidth,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  ListTile(
                    leading: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: tokens.accentSoft,
                        shape: SurfaceScale64.squircle(10),
                      ),
                      child: SizedBox.square(
                        dimension: 34,
                        child: Icon(info.icon, color: tokens.accent, size: 19),
                      ),
                    ),
                    title: m.txt(
                      info.label,
                      bold: true,
                      size: 15,
                      lines: 2,
                      color: tokens.ink,
                    ),
                    subtitle: m.txt(
                      m.zoneTitle(z) +
                          (p.group > 0 ? ' · ' + _bands[p.group] + ' 组' : ''),
                      color: tokens.inkMuted,
                      size: 12,
                    ),
                    trailing: IconButton(
                      tooltip: p.lock ? '解锁此项' : '锁定此项',
                      onPressed: m.pageFrozen || info.fixed
                          ? null
                          : () => setItem(p.withChanges(lock: !p.lock)),
                      icon: Icon(
                        p.lock || info.fixed
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                        size: 20,
                        color: p.lock || info.fixed
                            ? tokens.accent
                            : tokens.inkMuted,
                      ),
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
        if (locked)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: m.txt('已锁定，点击仍执行原有操作。', lines: 2, color: c.onSurfaceVariant),
          )
        else ...[
          header('移动到'),
          choice(
            m.isWall
                ? ['原位', '页头', '模式栏', '选台栏']
                : [
                    '原位',
                    for (final i in options.skip(1))
                      if (m.isRecordingShelf && i == 1 && m.b.width < 375)
                        '管理筛选'
                      else
                        m.zoneTitle(i),
                  ],
            options.indexOf(destination),
            move,
          ),
          if (z != 2) ...[
            header('对齐'),
            choice(
              ['靠左', '居中', '靠右'],
              m.alignOf(id),
              (v) => setAll((a) => a.withChanges(edge: autoZone(), align: v)),
            ),
            header('间距'),
            choice(
              [for (final n in _spacing) n.toString()],
              p.gap,
              (v) => setAll((a) => a.withChanges(edge: autoZone(), gap: v)),
            ),
            header('分组'),
            choice(_bands, p.group, (v) {
              bundle = false;
              setItem(
                p.withChanges(group: v, align: m.alignOf(id), edge: autoZone()),
              );
            }),
            if (canBundle)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: m.txt('一起调整 ' + _bands[p.group] + ' 组'),
                value: bundle,
                onChanged: (v) => setState(() => bundle = v),
              ),
          ],
          TextButton(
            onPressed: () {
              act(() => m.mutateItem(() => m.writeItem(id, null), save: false));
              closePicker();
              zone = m.zoneOf(id);
            },
            child: Text(
              p.edge >= 0 && m.nativeZone(id) != z
                  ? '移回' + m.zoneTitle(m.nativeZone(id))
                  : id.startsWith('menu:') && m.separated(id)
                  ? '移回主菜单'
                  : '恢复此项默认',
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final z = zone;
    final short = m.b.height < 520 && !m.b.tv;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              if (z == null)
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消'),
                )
              else
                IconButton(
                  tooltip: '返回区域',
                  onPressed: () => selectZone(null),
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                ),
              Expanded(
                child: Center(
                  child: m.txt(
                    z == null ? '区域布局' : m.zoneTitle(z),
                    bold: true,
                    size: 17,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('完成'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            primary: false,
            key: ValueKey('area-panel-$z'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 18),
            children: [
              if (z == null) ...[
                if (!short)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: m.txt(
                      m.b.tv ? '选择一个区域，按确定键调整其中的操作。' : '选择一个区域，或在页面上长按单个控件。',
                      color: c.onSurfaceVariant,
                      lines: 2,
                      size: 13,
                    ),
                  ),
                for (int i = 0; i < (m.roomNavigation ? 4 : 3); i++)
                  if (m.searchHost ||
                      m.isWall ||
                      m.feedZones ||
                      m.isRecordingShelf ||
                      m.inlineSettings ||
                      m.journalPage ||
                      fixedDescription(i) ||
                      members(i).isNotEmpty)
                    overview(i, short: short),
                if (m.bits.isEmpty) m.txt('此页面保留固定操作。', lines: 2),
                pageLock(),
                if (!m.pageFrozen)
                  TextButton(
                    onPressed: () => Navigator.pop(context, 'advanced'),
                    child: const Text('更多布局设置'),
                  ),
              ] else ...[
                details(z),
                if (!m.nativeRoom && !(m.isWall && z == 2)) incoming(z),
              ],
            ],
          ),
        ),
        Divider(height: 1, color: c.outlineVariant),
        Row(
          children: [
            IconButton(
              tooltip: '撤销',
              onPressed: m.previousItems.isEmpty
                  ? null
                  : () => act(() => m.rewindItem(false)),
              icon: const Icon(Icons.undo_rounded, size: 20),
            ),
            IconButton(
              tooltip: '重做',
              onPressed: m.nextItems.isEmpty
                  ? null
                  : () => act(() => m.rewindItem(true)),
              icon: const Icon(Icons.redo_rounded, size: 20),
            ),
            const Spacer(),
            if (z != null)
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
            if (z == null)
              TextButton(
                onPressed: m.pageFrozen
                    ? null
                    : () => act(
                        () => m.mutateItem(() {
                          if (m.isRecordingShelf || m.followImport) resetList();
                          for (final k in m.bits.keys)
                            if (!m.fixedHere(k)) m.writeItem(k, null);
                        }, save: false),
                      ),
                child: const Text('复原未锁定项'),
              ),
          ],
        ),
      ],
    );
  }
}
