part of 'surface.dart';

class _Editor extends StatefulWidget {
  const _Editor({required this.owner, required this.zone});
  final PortraitRoom64State owner;
  final int zone;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  PortraitRoom64State get owner => widget.owner;
  RoomPlan get plan => owner.plan;
  bool get archive => owner.widget.archiveFullscreen != null;
  late int z = widget.zone;
  String? picked;
  String error = '';
  final _scroll = ScrollController();
  final _selected = GlobalKey();

  void revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final item = _selected.currentContext?.findRenderObject();
      if (item != null && item.attached) {
        _scroll.position.ensureVisible(
          item,
          alignment: .08,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 180),
        );
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void update(RoomPlan? p) {
    if (!mounted || !owner.mounted) return;
    setState(() {
      error = p == null ? '此位置已锁定、已满或不支持该操作' : '';
      if (p != null) owner.apply(p, save: false);
    });
  }

  void option(String k, int v) => update(plan.clone()..options[k] = v);
  void toggle(String k) => option(k, plan.flag(k) ? 0 : 1);
  void save() {
    if (!owner.mounted) {
      Navigator.pop(context);
      return;
    }
    try {
      owner.widget.onSave?.call(plan.clone());
      Navigator.pop(context, true);
    } catch (_) {
      setState(() => error = '保存失败，请检查存储后重试');
    }
  }

  Widget choices(String key, String title, List<String> labels) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 6),
          child: AstraText(
            title,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
        RoomSegments(labels, plan.getValue(key), (i) => option(key, i)),
      ],
    );
  }

  Widget switcher(
    String k,
    String text, {
    String? subtitle,
    bool enabled = true,
  }) => SwitchListTile.adaptive(
    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
    title: AstraText(text),
    subtitle: subtitle == null ? null : AstraText(subtitle),
    value: enabled && plan.flag(k),
    onChanged: enabled ? (_) => toggle(k) : null,
  );
  Widget action(String id) {
    final (label, icon) = _tools[id]!;
    final pin = plan.pins.contains(id), inRow = plan.zone(id) == z;
    final i = plan.rows[z].indexOf(id);
    void shift(int d) =>
        update(plan.move(id, z, target: plan.rows[z][i + d], side: d));
    final scheme = Theme.of(context).colorScheme;
    final tokens = PureLiveTokens64.of(context);
    return Material(
      key: ValueKey('room64-edit-$id'),
      color: scheme.surfaceContainerLow,
      shape: SurfaceScale64.squircle(
        14,
        side: BorderSide(
          color: picked == id
              ? tokens.accent.withValues(alpha: 0.4)
              : tokens.cardHairline,
          width: tokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            leading: Icon(icon, size: 21, color: scheme.primary),
            title: AstraText(label),
            trailing: Icon(
              picked == id
                  ? Icons.expand_less
                  : pin
                  ? Icons.lock_outline
                  : Icons.expand_more,
            ),
            onTap: () => setState(() => picked = picked == id ? null : id),
          ),
          if (picked == id)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 3,
                    children: [
                      IconButton(
                        tooltip: '左移',
                        onPressed: !pin && inRow && i > 0
                            ? () => shift(-1)
                            : null,
                        icon: const Icon(Icons.arrow_back),
                      ),
                      IconButton(
                        tooltip: '右移',
                        onPressed:
                            !pin &&
                                inRow &&
                                i >= 0 &&
                                i < plan.rows[z].length - 1
                            ? () => shift(1)
                            : null,
                        icon: const Icon(Icons.arrow_forward),
                      ),
                      TextButton(
                        onPressed: () {
                          final p = plan.clone();
                          pin ? p.pins.remove(id) : p.pins.add(id);
                          update(p);
                        },
                        child: AstraText(pin ? '解锁位置' : '锁定位置'),
                      ),
                      if (!RoomPlan.required.contains(id))
                        TextButton(
                          onPressed: pin
                              ? null
                              : () => update(plan.move(id, 0)),
                          child: const AstraText('移除'),
                        ),
                    ],
                  ),
                  if (!pin)
                    Wrap(
                      spacing: 5,
                      children: [
                        for (final dst in archive ? [2, 3] : [1, 2, 3, 4, 6])
                          if (dst != z && plan.accepts(id, dst))
                            ActionChip(
                              label: AstraText('移至${RoomPlan.zones[dst]}'),
                              onPressed: () {
                                final next = plan.move(id, dst);
                                update(next);
                                if (next != null) {
                                  setState(() => z = dst);
                                  revealSelection();
                                }
                              },
                            ),
                      ],
                    ),
                  if (!pin && (z == 2 || z == 3))
                    Wrap(
                      spacing: 5,
                      children: [
                        for (final (g, label) in ['左组', '中组', '右组'].indexed)
                          ChoiceChip(
                            label: AstraText(label),
                            selected:
                                plan.getValue(plan.alignKey(z)) == 4 &&
                                plan.anchor(id) == g,
                            onSelected: (_) => update(
                              plan.clone()
                                ..groups[id] = g
                                ..options[plan.alignKey(z)] = 4,
                            ),
                          ),
                      ],
                    ),
                  if (RoomPlan.required.contains(id))
                    const AstraText('可移动，始终保留入口'),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tokens = PureLiveTokens64.of(context);
    final free = (archive ? _archiveTools : RoomPlan.allowed.keys).where(
      (id) => plan.accepts(id, z) && plan.zone(id) != z,
    );
    final limit = RoomPlan.limits[z];
    final atLimit = limit > 0 && plan.rows[z].length >= limit;
    final showHighlights = plan.flag('highlights');
    final segments = Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
      child: RoomSegments(
        archive
            ? const ['画面上沿', '画面下沿']
            : const ['主播', '上沿', '下沿', '标签', '消息', '输入'],
        z - (archive ? 2 : 1),
        (i) {
          setState(() {
            z = i + (archive ? 2 : 1);
            picked = null;
            error = '';
          });
          if (_scroll.hasClients) _scroll.jumpTo(0);
        },
        keyPrefix: archive ? 'player-zone-' : 'room64-zone-',
      ),
    );
    return SafeArea(
      top: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final pinSegments = box.maxHeight >= 260;
          return Column(
            children: [
              PanelTitle64(
                '布局与操作',
                closable: false,
                action: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const AstraText('取消'),
                    ),
                    FilledButton.tonal(
                      key: const ValueKey('room64-save'),
                      onPressed: save,
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        shape: SurfaceScale64.squircle(10),
                      ),
                      child: const AstraText('保存'),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
              Divider(
                height: 1,
                thickness: tokens.borderWidth,
                color: tokens.hairline,
              ),
              if (pinSegments) segments,
              if (error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(error, style: TextStyle(color: colors.error)),
                ),
              Expanded(
                child: ListView(
                  key: const ValueKey('room64-options'),
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                  children: [
                    if (!pinSegments)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: segments,
                      ),
                  Row(
                    children: [
                      Expanded(
                        child: AstraText(
                          RoomPlan.zones[z],
                          key: ValueKey('room64-content-$z'),
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      for (final redo in [false, true])
                        IconButton(
                          icon: Icon(
                            redo ? Icons.redo_rounded : Icons.undo_rounded,
                            size: 20,
                          ),
                          tooltip: redo ? '重做' : '撤销',
                          onPressed:
                              (redo ? owner._future : owner._past).isEmpty
                              ? null
                              : () => setState(() => owner.undo(redo)),
                        ),
                    ],
                  ),
                  if (z == 2 || z == 3) ...[
                    FilledButton.tonalIcon(
                      key: const ValueKey('room64-swap'),
                      onPressed: () => update(plan.exchange()),
                      icon: const Icon(Icons.swap_vert_rounded),
                      label: const AstraText('上下整排互换'),
                    ),
                    choices(plan.alignKey(z), '工具对齐', RoomPlan.alignments),
                    choices('quality', '画质与线路', ['摘要', '图标', '全称']),
                    const SizedBox(height: 10),
                    RoomSettingGroup(
                      children: [switcher('extra', '空间足够时允许双排')],
                    ),
                  ],
                  if (z == 1) ...[
                    const SizedBox(height: 4),
                    RoomSettingGroup(
                      children: [
                        switcher('avatar', '显示主播头像'),
                        switcher('audience', '显示热度与已播信息'),
                        switcher('hostFirst', '主播名优先'),
                        switcher('followLeft', '关注放在左侧'),
                        switcher('compactFollow', '关注只显示图标'),
                      ],
                    ),
                  ],
                  if (z == 4) ...[
                    _zone4Preview(context),
                    RoomSettingGroup(
                      children: [
                        switcher('highlights', '显示醒目留言入口'),
                        switcher(
                          'reverse',
                          '醒目留言在前',
                          enabled: showHighlights,
                          subtitle: showHighlights ? null : '需先开启醒目留言入口',
                        ),
                        switcher('centerTabs', '标签居中'),
                        switcher(
                          'scTicker',
                          '置顶醒目留言倒计时条',
                          enabled: showHighlights,
                          subtitle: showHighlights
                              ? '轻点倒计时胶囊直达醒目留言'
                              : '需先开启醒目留言入口',
                        ),
                        switcher(
                          'filterBar',
                          '弹幕快捷筛选条',
                          subtitle: '按全部 / 醒目留言 / 礼物 / 译文快速筛选',
                        ),
                      ],
                    ),
                  ],
                  if (z == 5) ...[
                    _zone5Preview(context),
                    choices('density', '消息密度', ['舒展', '均衡', '紧凑']),
                    choices('tint', '昵称颜色', ['主题色', '分色']),
                    const SizedBox(height: 10),
                    RoomSettingGroup(
                      children: [
                        switcher('stamp', '显示消息时间'),
                        switcher('badge', '显示等级与徽章'),
                        switcher('nameFirst', '昵称在徽章前'),
                        switcher('breakLine', '正文另起一行'),
                        switcher('gifts', '显示礼物消息'),
                        switcher('giftMerge', '礼物连击合并'),
                      ],
                    ),
                  ],
                  if (z == 6) ...[
                    const SizedBox(height: 4),
                    RoomSettingGroup(
                      children: [
                        switcher('left', '发送放在左侧'),
                        switcher('toolsRight', '快捷工具靠右'),
                        switcher('sendCompact', '简洁发送按钮'),
                      ],
                    ),
                  ],
                  if (z != 5) ...[
                    if (plan.rows[z].isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: AstraText(
                          '当前工具 (${plan.rows[z].length}/$limit) · 轻点调整位置',
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(color: tokens.inkMuted),
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final id in plan.rows[z])
                            Padding(
                              key: picked == id ? _selected : ValueKey(id),
                              padding: const EdgeInsets.only(bottom: 6),
                              child: action(id),
                            ),
                        ],
                      ),
                    ],
                    if (free.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 8),
                        child: AstraText(
                          atLimit
                              ? '可用工具 · 已达上限 $limit 个（移除后再添）'
                              : '可用工具 (${plan.rows[z].length}/$limit)',
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(color: tokens.inkMuted),
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final id in free)
                            ActionChip(
                              avatar: Icon(_tools[id]!.$2, size: 17),
                              label: AstraText(
                                _tools[id]!.$1 +
                                    (plan.zone(id) > 0
                                        ? ' · 从${RoomPlan.zones[plan.zone(id)]}移来'
                                        : ' ＋'),
                              ),
                              onPressed: atLimit
                                  ? null
                                  : () {
                                      final next = plan.move(id, z);
                                      update(next);
                                      if (next != null) {
                                        setState(() => picked = id);
                                        revealSelection();
                                      }
                                    },
                            ),
                        ],
                      ),
                    ],
                  ],
                  const Divider(height: 28),
                  if (!archive) ...[
                  const AstraText('应用整页预设，可撤销'),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (i, label) in ['经典', '观赛', '读聊', '左手'].indexed)
                        ActionChip(
                          label: AstraText(label),
                          onPressed: () =>
                              update(plan.pins.isEmpty ? plan.preset(i) : null),
                        ),
                    ],
                  ),
                  ],
                  TextButton(
                    onPressed: () => update(archive ? archiveTools64() : RoomPlan.standard()),
                    child: const AstraText('恢复本页默认布局'),
                  ),
                ],
              ),
            ),
          ],
          );
        },
      ),
    );
  }
}
