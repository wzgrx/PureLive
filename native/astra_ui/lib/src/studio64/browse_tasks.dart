part of 'framework.dart';

const _browseDestinations = {
  '按标签刷新': 'ui.home.refresh-tag',
  '新建刷新计划': 'ui.home.refresh-job-editor',
  '编辑刷新计划': 'ui.home.refresh-job-editor',
  '编辑': 'ui.home.refresh-view-editor',
  '删除计划': 'ui.home.refresh-delete',
  '删除': 'ui.home.refresh-delete',
  '保留数量': 'ui.home.history-limit',
  '清空历史': 'ui.home.clear-history',
  '编辑标签': 'ui.home.tag-editor',
  '新建标签': 'ui.home.tag-editor',
  '选择本页房间': 'route.FollowBatch',
  '导入关注列表': 'detail.batchFile',
  '导出关注列表': 'ui.home.export',
  '新建特别关注标签': 'ui.home.create-special',
  '调整所选房间顺序': 'ui.home.manual-order',
  '添加标签': 'ui.home.batch-tags',
  '移除标签': 'ui.home.batch-tags',
  '已关联直播间': 'ui.home.edit-targets',
  '关联房间': 'ui.home.related',
  '关联房间轮播': 'ui.home.queue',
  '解除关联': 'ui.home.relate-remove',
  '编辑分类页': 'ui.home.refresh-view-editor',

  '设置标签': 'ui.home.card-tags',
  '分享': 'detail.shareSelect',
  '取消关注': 'ui.home.unfollow',
  '加入播放队列': 'ui.home.queue',
  '单独开播提醒': 'ui.home.alert-limit',
  '从关注选择': 'ui.home.edit-targets',
  '从历史选择': 'route.History',
  '修改本地名称': 'ui.discover.custom-name',
  '平台显示': 'route.SettingsHotAreas',
  '刷新范围': 'ui.home.refresh-range',
  '按标签预设': 'ui.home.preset-by-tag',
  '批量操作': 'ui.home.edit-targets',
  '添加直播间': 'ui.home.add-queue',
  '修改目标房间': 'ui.home.edit-targets',
  '插播规则': 'ui.home.live-policy',
  '删除预设': 'ui.home.preset-delete',
  '批量选择': 'ui.home.edit-targets',
  '优先标签': 'ui.home.choose-tags',
  '浏览平台分区': 'ui.home.fallback-platform',
  '已关注分区': 'ui.home.fallback-followed',
  '修改时间': 'ui.home.appointment-time',
  '取消定时': 'ui.home.appointment-remove',
  '搜索范围': 'ui.search.scope',
  '继续网页搜索': 'route.WebSearch',
  '调整范围': 'ui.search.scope',
  '进入房间': 'route.LivePlay',
  '打开直播间': 'route.LivePlay',
  '添加直播源': 'route.Iptv',
  '导入节目单': 'route.Iptv',
  '使用浏览器打开': 'route.WebSearch',
  '前往登录': 'route.SettingsAccount',
  '搜索全部平台': 'route.Search',
  '手动排序': 'ui.home.manual-order',
  '标签顺序': 'ui.home.room-tags',
  '重新设置时间': 'ui.home.refresh-time',
  '指定日期和时间': 'ui.home.refresh-date',
  '继续加载': 'ui.search.rooms',
};

IconData _commandIcon(String s) {
  if (RegExp('删除|清空|移除|移出|取消关注').hasMatch(s))
    return Icons.delete_outline_rounded;
  if (RegExp('时间|定时|间隔|计划|倒计时').hasMatch(s)) return Icons.schedule_rounded;
  if (RegExp('刷新|重试|加载').hasMatch(s)) return AstraIcons.refresh;
  if (RegExp('分享|导出').hasMatch(s)) return Icons.ios_share_rounded;
  if (RegExp('关注|提醒').hasMatch(s)) return AstraIcons.heart;
  if (RegExp('标签|绑定').hasMatch(s)) return Icons.label_outline_rounded;
  if (RegExp('修改|编辑|备注').hasMatch(s)) return Icons.edit_outlined;
  if (RegExp('关联|链接|解析').hasMatch(s)) return Icons.link_rounded;
  if (RegExp('暂停').hasMatch(s)) return Icons.pause_rounded;
  if (RegExp('房间|播放|插播|进入').hasMatch(s)) return AstraIcons.play;
  if (RegExp('平台|分区').hasMatch(s)) return AstraIcons.grid;
  if (RegExp('导入|添加|新建').hasMatch(s)) return Icons.add_rounded;
  if (RegExp('搜索|查找').hasMatch(s)) return AstraIcons.search;
  return utilityOptionIcon64(s);
}

extension _BrowseTasks on _Frame {
  DateTime get refreshDate {
    final now = DateTime.now();
    return values['date'] ?? DateTime(now.year, now.month, now.day + 1);
  }

  void finishTask(String status) => update(() => values['complete'] = status);
  void taskHint(String status) => update(() => values['hint'] = status);
  Widget taskSheet(BuildContext ctx, VoidCallback close) {
    final action = b.kind;
    final hint = b.meta['note'] ?? '';
    final multi = {'tags', 'check', 'export', 'import'}.contains(action);
    final manual = action == 'move' || action == 'fallbackOrder';
    final bool editingFields = const {
      'form',
      'areaForm',
      'schedule',
      'clock',
      'calendar',
    }.contains(action);
    final bool sticky = editingFields || manual || multi || action == 'size';
    final Set<String> checks = values['checked'] ??= <String>{
      if (b.id == 'ui.search.scope') '全部平台',
      if (b.id == 'ui.home.card-tags' && b.stage == 'scroll1') '户外旅行',
    };
    final int value = values['index'] ??
        (action == 'size' ? (2 - density) * 2 : action == 'limit' ? 2 : 0);
    final clear = action == 'limit' && value == 4;
    final card = b.id == 'ui.home.card-menu';
    final schedule =
        action == 'clock' || action == 'schedule' || action == 'calendar';
    final picking = const {
      'order',
      'choice',
      'filter',
      'limit',
      'platforms',
    }.contains(action);
    final sources = action == 'fallbackOrder';
    final extra =
        b.id == 'ui.home.refresh' ||
        b.id == 'ui.home.presets' ||
        b.id == 'ui.home.fallback-area';
    final int segment = values['segment'] ?? 0;
    final preview = b.kind == 'import';
    final batch = b.kind == 'export' || preview;
    final fields = <String, String>{
      if (editingFields)
        for (final line in b.items)
          if (line.contains('=')) line.split('=').first: line.split('=').last,
    };
    final saveLabel = batch
        ? b.items.last
        : multi
        ? '应用'
        : schedule
        ? '确定'
        : '保存';
    void submit() {
      if (b.id == 'ui.search.scope' && checks.isEmpty) {
        taskHint('至少选择一个平台');
        return;
      }
      if (action == 'schedule' &&
          values['clockMode'] == 1 &&
          values['delay'] == 0) {
        taskHint('倒计时至少 1 分钟');
        return;
      }
      if (batch && checks.isEmpty) {
        taskHint('请至少选择一间房');
        return;
      }
      if (b.id == 'ui.home.refresh-job-editor') {
        final mode = values['planMode'] ?? 2;
        final duration =
            (mode == 0
                    ? values['input:倒计时分钟'] ?? '10'
                    : values['input:刷新间隔时间'] ?? '30')
                .toString();
        if (mode != 1 &&
            (int.tryParse(duration.replaceAll('分钟', '').trim()) ?? 0) < 1) {
          taskHint('请填写正整数分钟');
          return;
        }
      }
      for (final e in fields.entries) {
        if (e.key == '刷新间隔时间' && (values['planMode'] ?? 2) != 2) continue;
        final String v = (values['input:' + e.key] ?? e.value)
            .toString()
            .trim();
        if (v.isEmpty && !e.key.contains('说明') && !e.key.contains('备注')) {
          taskHint('请填写' + e.key);
          return;
        }
        if (e.key.contains('秒') && (int.tryParse(v) ?? 0) < 1) {
          taskHint('请输入大于零的秒数');
          return;
        }
      }
      if (clear && (int.tryParse(values['count'] ?? '') ?? 0) < 1) {
        taskHint('请输入正整数');
        return;
      }
      if (b.id == 'ui.home.queue') {
        fire('ui.home.queue-confirm');
        return;
      }
      if (action == 'areaForm') {
        fire('ui.discover.custom-follow');
        return;
      }
      if (action == 'size') {
        personal[storageKey('density')] = 2 - value ~/ 2;
        persist();
      }
      finishTask(
        batch
            ? '$saveLabel · 已选 ${checks.length} 间'
            : multi
            ? '已应用 ${checks.length} 项选择'
            : clear
            ? '已选择自定义条数'
            : '已更新' + b.artwork,
      );
    }

    void toggle(String name) {
      update(() {
        if (name == '清空选择') {
          checks.clear();
          return;
        }
        if (name == '全部平台') {
          final prior = checks.contains(name);
          checks.clear();
          if (prior) return;
        } else
          checks.remove('全部平台');
        if (!checks.remove(name)) checks.add(name);
      });
    }

    Widget field(String name, String value) {
      final tokens = PureLiveTokens64.of(ctx);
      return TextFormField(
        key: ValueKey((name, values['reset'])),
        initialValue: values['input:' + name] ?? value,
        decoration: InputDecoration(
          labelText: name,
          filled: true,
          fillColor: tokens.surface,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(SurfaceScale64.control),
            borderSide: BorderSide(
              color: tokens.cardHairline,
              width: tokens.borderWidth,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(SurfaceScale64.control),
            borderSide: BorderSide(color: tokens.accent, width: 1.4),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(SurfaceScale64.control),
          ),
        ),
        onChanged: (v) => values['input:' + name] = v,
      );
    }

    Widget taskRow(int i, String raw) {
      final text = raw.split(RegExp('[=>]')).first;
      final name = text.replaceFirst(RegExp(r'[+-]$'), '');
      final v = raw.length == text.length ? '' : raw.substring(text.length + 1);
      final tool = name == '重试'
          ? switch (b.id) {
              'ui.search.web-error' => 'route.WebSearch',
              'ui.home.login-required' => 'route.Favorite',
              _ => 'reload',
            }
          : _browseDestinations[name];
      final risk = RegExp('删除|清空|移除|移出|取消关注|取消定时|取消任务').hasMatch(name);
      final String? source = _sources64.entries
          .where(
            (e) =>
                e.value.replaceAll(' ', '') == name.replaceAll(' ', '') ||
                e.key == name.toLowerCase(),
          )
          .firstOrNull
          ?.key;
      final bool flip = text != name;
      final checked = multi && !['清空选择', '新建标签', '平台显示'].contains(name);
      final chosen = checked
          ? checks.contains(name)
          : picking && tool == null && value == i;
      final glyph = _commandIcon(name);
      if (fields.containsKey(name))
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
          child: field(name, v),
        );
      final bool running = values['flip:' + name] ?? text.endsWith('+');
      void run() {
        if (flip) {
          update(() => values['flip:' + name] = !running);
          return;
        }
        if (checked || name == '清空选择') {
          toggle(name);
          return;
        }
        if (name == '清空备注') {
          update(() {
            values['input:备注内容'] = '';
            values['reset'] = (values['reset'] ?? 0) + 1;
          });
          return;
        }
        if (name == '暂停' ||
            name == '暂停预设' ||
            name == '暂停任务' ||
            name == '启用计划') {
          update(
            () => values['state:' + name] = !(values['state:' + name] ?? false),
          );
          return;
        }
        if (tool != null) {
          fire(tool);
          return;
        }
        if (name == '关闭' || name == '取消') {
          close();
          return;
        }
        if (name == '自定义') {
          update(() => values['index'] = i);
          return;
        }
        if (b.id == 'ui.home.refresh' && segment == 1) {
          fire('ui.home.refresh-view');
          return;
        }
        if (b.id == 'ui.home.refresh' && segment == 2) {
          fire('ui.home.refresh-job');
          return;
        }
        if (b.id == 'ui.home.presets') {
          fire('ui.home.preset-actions');
          return;
        }
        if (b.id == 'ui.home.appointment-type') {
          fire('ui.home.appointment-time');
          return;
        }
        if (b.id == 'ui.home.fallback-platform') {
          fire('ui.home.fallback-area');
          return;
        }
        if (name == '解析链接') {
          final key = fields.keys.firstWhere((k) => k.contains('链接'));
          final room = _roomLink(values['input:$key'] ?? fields[key]!);
          taskHint(room == null ? '请输入有效的直播间链接' : '${room.$1}房间 ${room.$2}');
          return;
        }
        if (name == '取消关注分区') {
          confirmAreaRemoval(ctx);
          return;
        }
        if (picking || extra) {
          update(() => values['index'] = i);
          taskHint('已选 · ' + name);
          return;
        }
        if (risk) {
          taskHint('本地演示已保留原数据');
          return;
        }
        taskHint(name + ' · 预览');
      }

      final iconColor = risk ? colors.error : colors.primary;
      final icon = source != null
          ? siteMark(source)
          : Icon(
              checked
                  ? (chosen
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded)
                  : picking && tool == null
                  ? (chosen
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded)
                  : glyph,
              color: chosen || !picking ? iconColor : colors.onSurfaceVariant,
              size: 21,
            );
      final row = ListTile(
        key: ValueKey((b.id, name)),
        onTap: run,
        leading: icon,
        minLeadingWidth: 20,
        horizontalTitleGap: 11,
        selected: chosen,
        title: txt(
          values['state:' + name] == true
              ? (name == '启用计划' ? '暂停计划' : name.replaceFirst('暂停', '恢复'))
              : name,
          lines: 2,
          size: 15,
          bold: chosen,
          color: risk
              ? colors.error
              : chosen
              ? colors.primary
              : colors.onSurface,
        ),
        trailing: checked && source != null
            ? Icon(
                chosen
                    ? Icons.check_box_rounded
                    : Icons.check_box_outline_blank_rounded,
                size: 21,
                color: chosen ? colors.primary : colors.onSurfaceVariant,
              )
            : flip
            ? Switch.adaptive(value: running, onChanged: (_) => run())
            : v.isNotEmpty
            ? ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 106),
                child: txt(
                  v,
                  size: 13,
                  color: colors.onSurfaceVariant,
                  lines: 2,
                ),
              )
            : tool != null
            ? Icon(
                Icons.chevron_right_rounded,
                color: colors.onSurfaceVariant,
                size: 19,
              )
            : source != null && chosen
            ? Icon(Icons.check_rounded, color: colors.primary, size: 19)
            : null,
      );
      if (risk ||
          flip ||
          checked ||
          picking ||
          name == '关闭' ||
          name.contains('登录') ||
          name.contains('导出') ||
          name.contains('已识别'))
        return row;
      return individual('option:' + name, name, glyph, run, row, words: true);
    }

    List<String> tasks = b.items;
    if (b.id == 'ui.home.refresh' && segment > 0)
      tasks = segment == 1 ? ['户外旅行=8 间', '编辑分类页'] : ['晚间刷新=已中断', '新建刷新计划'];
    if (b.id == 'ui.home.presets' && segment == 1)
      tasks = ['晚间插播=已启用', '添加直播间', '按标签预设', '批量操作'];
    if (b.id == 'ui.home.fallback-area' && segment > 0)
      tasks = segment == 1 ? ['民谣现场', '乐器演奏', '原创音乐'] : ['日常生活', '宠物', '美食'];
    final job = b.id == 'ui.home.refresh-job-editor';
    final planMode = values['planMode'] ?? 2;
    final rows = <Widget>[
      if (b.kind == 'link')
        Padding(
          padding: const EdgeInsets.only(bottom: 9),
          child: Row(
            children: [
              siteMark(b.id == 'ui.search.link' ? 'bilibili' : 'douyu'),
              const SizedBox(width: 8),
              Expanded(
                child: txt(
                  b.id == 'ui.search.link' ? '直播链接' : '网页识别结果',
                  bold: true,
                ),
              ),
            ],
          ),
        ),

      if (card)
        Padding(
          padding: const EdgeInsets.only(bottom: 10, left: 5),
          child: Row(
            children: [
              face(1),
              const SizedBox(width: 9),
              Expanded(
                child: txt(
                  '雪山之巅，徒步大本营',
                  color: colors.onSurfaceVariant,
                  size: 13,
                ),
              ),
            ],
          ),
        ),
      if (extra)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: looseSegments(
            hint.toString().split(' '),
            segment,
            (i) => update(() => values['segment'] = i),
          ),
        ),
      if (hint.isNotEmpty && !extra && !schedule)
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 2, 5, 12),
          child: txt(hint, color: colors.onSurfaceVariant, lines: 5, size: 13),
        ),
      if (schedule)
        taskDate(ctx)
      else if (manual)
        taskOrder(sources)
      else if (batch)
        taskBatch(checks, preview)
      else if (action == 'size')
        taskCardSize(value)
      else if (b.id == 'detail.picarto')
        creatorCard()
      else
        RoomSettingGroup(
          children: [
            for (final (i, s) in tasks.indexed)
              if (!job || i < 2)
                taskRow(i, s)
              else if (i == 2) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                  child: looseSegments(
                    ['倒计时', '指定时间', '间隔重复'],
                    planMode,
                    (current) => update(() => values['planMode'] = current),
                  ),
                ),
                if (planMode == 0)
                  field('倒计时分钟', '10')
                else if (planMode == 1) ...[
                  ListTile(
                    leading: const Icon(Icons.calendar_today_rounded),
                    title: const Text('刷新日期'),
                    trailing: Text(
                      '${refreshDate.month} 月 ${refreshDate.day} 日',
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () => fire('ui.home.refresh-date'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.schedule_rounded),
                    title: const Text('刷新时间'),
                    trailing: const Text(
                      '19:30',
                      style: TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    onTap: () => fire('ui.home.refresh-time'),
                  ),
                ] else
                  taskRow(5, tasks.last),
                SwitchListTile(
                  value: values['enabled'] ?? true,
                  onChanged: (v) => update(() => values['enabled'] = v),
                  title: const Text('启用刷新计划'),
                ),
              ],
          ],
        ),
      if (clear)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextField(
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '保留条数',
              border: OutlineInputBorder(),
            ),
            onChanged: (v) => values['count'] = v,
          ),
        ),
      if (values['hint'] != null)
        Padding(
          padding: const EdgeInsets.all(9),
          child: txt(values['hint'], color: colors.primary, lines: 3, size: 13),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelTitle64(b.artwork, close: close),
        Divider(
          height: 1,
          thickness: PureLiveTokens64.of(ctx).borderWidth,
          color: PureLiveTokens64.of(ctx).hairline,
        ),
        Expanded(
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 14),
            children: rows,
          ),
        ),
        if (sticky || clear) ...[
          Divider(
            height: 1,
            color: PureLiveTokens64.of(ctx).hairline.withValues(alpha: 0.7),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 8, 15, 13),
            child: Row(
              children: [
                if (multi)
                  Expanded(
                    child: Text(
                      '已选 ${checks.length} 项',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: PureLiveTokens64.of(ctx).inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  )
                else
                  const Spacer(),
                TextButton(onPressed: close, child: const Text('取消')),
                const SizedBox(width: 8),
                FilledButton(onPressed: submit, child: Text(saveLabel)),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> confirmAreaRemoval(BuildContext ctx) async {
    final choice = await surface<bool>(
      ctx,
      PanelMode64.confirm,
      '取消关注分区',
      (c) {
        final t64 = PureLiveTokens64.of(c);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PanelTitle64('取消关注当前分区？', closable: false),
            Divider(
              height: 1,
              thickness: t64.borderWidth,
              color: t64.hairline,
            ),
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Text(
                  '关注的主播不受影响。',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.5,
                    color: t64.inkMuted,
                  ),
                ),
              ),
            ),
            Divider(
              height: 1,
              thickness: t64.borderWidth,
              color: t64.hairline,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 14, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    autofocus: true,
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('保留'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: t64.danger,
                      foregroundColor:
                          contrastRatio64(Colors.white, t64.danger) >= 4.5
                          ? Colors.white
                          : const Color(0xFF0A0D14),
                      shape: SurfaceScale64.squircle(SurfaceScale64.control),
                    ),
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('取消关注'),
                  ),
                ],
              ),
            ),
          ],
        );
      },
      height: 214,
    );
    if (choice == true && mounted) {
      final name = widget.areaName ?? b.artwork.split('·').last.trim();
      update(() {
        savedAreas.remove(name);
        values['complete'] = '已更新分区';
      });
      widget.onFollowedAreas?.call(Set.unmodifiable(savedAreas));
    }
  }

  Widget taskDate(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final date = b.kind == 'calendar', schedule = b.kind == 'schedule';
    final DateTime selected = refreshDate;
    final DateTime month =
        values['month'] ?? DateTime(selected.year, selected.month);
    final int h = values['hours'] ?? (schedule ? 20 : 19),
        min = values['minutes'] ?? (schedule ? 0 : 30);
    final int mode = values['clockMode'] ?? 0;
    String digits(int n) => n.toString().padLeft(2, '0');
    if (date) {
      final first = month.weekday - 1;
      final length = DateTime(month.year, month.month + 1, 0).day;
      return Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '上个月',
                onPressed: () => update(
                  () => values['month'] = DateTime(month.year, month.month - 1),
                ),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    '${month.year} 年 ${month.month} 月',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: tokens.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: '下个月',
                onPressed: () => update(
                  () => values['month'] = DateTime(month.year, month.month + 1),
                ),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Row(
            children: [
              for (final label in '一二三四五六日'.split(''))
                Expanded(
                  child: Center(
                    child: txt(label, color: tokens.inkMuted, size: 12),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 7,
            childAspectRatio: .93,
            children: [
              for (int i = 0; i < first; i++) const SizedBox(),
              for (int i = 1; i <= length; i++)
                Builder(
                  builder: (_) {
                    final day = DateTime(month.year, month.month, i);
                    final chosen = day == selected;
                    final dayShape = SurfaceScale64.squircle(
                      SurfaceScale64.control,
                    );
                    return Semantics(
                      selected: chosen,
                      button: true,
                      child: Material(
                        color: chosen ? tokens.accent : Colors.transparent,
                        shape: dayShape,
                        child: InkWell(
                          customBorder: dayShape,
                          onTap: () => update(() => values['date'] = day),
                          child: Center(
                            child: Text(
                              i.toString(),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: chosen
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: chosen ? tokens.onAccent : tokens.ink,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            '已选 ${selected.year} 年 ${selected.month} 月 ${selected.day} 日',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: tokens.accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      );
    }
    Widget counter(String key, int num, int cap, String label) {
      void adjust(int n) => update(() => values[key] = (num + n + cap) % cap);
      return Expanded(
        child: Material(
          color: tokens.surface,
          shape: SurfaceScale64.squircle(
            SurfaceScale64.card,
            side: BorderSide(
              color: tokens.cardHairline,
              width: tokens.borderWidth,
            ),
          ),
          child: Column(
            children: [
              IconButton(
                tooltip: '增加' + label,
                onPressed: () => adjust(1),
                icon: const Icon(Icons.expand_less_rounded),
              ),
              Text(
                digits(num),
                style: TextStyle(
                  fontSize: 29,
                  fontWeight: FontWeight.w700,
                  color: tokens.accent,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              txt(label, size: 13, color: tokens.inkMuted),
              IconButton(
                tooltip: '减少' + label,
                onPressed: () => adjust(-1),
                icon: const Icon(Icons.expand_more_rounded),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (schedule) ...[
          looseSegments(
            ['每天', '倒计时'],
            mode,
            (i) => update(() => values['clockMode'] = i),
          ),
          const SizedBox(height: 20),
        ],
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (mode == 0) ...[
              counter('hours', h, 24, '小时'),
              const SizedBox(width: 10),
              counter('minutes', min, 60, '分钟'),
            ] else
              counter('delay', values['delay'] ?? 10, 1440, '分钟后'),
          ],
        ),
        const SizedBox(height: 13),
        Center(
          child: Text(
            mode == 0 ? '按设备本地时间  ${digits(h)}:${digits(min)}' : '仅在应用运行时触发',
            style: TextStyle(
              color: tokens.inkMuted,
              fontSize: 13,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  Widget taskBatch(Set<String> selection, bool preview) {
    final keys = [for (int i = 0; i < (preview ? 4 : 8); i++) _stories[i].$3];
    void flip(String key) {
      if (!selection.remove(key)) selection.add(key);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            TextButton(
              onPressed: () => update(() => selection.addAll(keys)),
              child: const Text('全选'),
            ),
            TextButton(
              onPressed: () => update(() => keys.forEach(flip)),
              child: const Text('反选'),
            ),
          ],
        ),
        RoomSettingGroup(
          children: [
            for (final (i, key) in keys.indexed)
              CheckboxListTile(
                value: selection.contains(key),
                onChanged: (_) => update(() => flip(key)),
                controlAffinity: ListTileControlAffinity.leading,
                title: txt(key),
                secondary: mark(i, 21),
              ),
          ],
        ),
        if (preview) ...[
          note('异常条目'),
          RoomSettingGroup(
            children: [
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: txt('重复房间'),
                trailing: txt('已跳过', size: 13, color: colors.onSurfaceVariant),
              ),
              ListTile(
                leading: Icon(Icons.link_off_rounded, color: colors.error),
                title: txt('来源链接无效'),
                onTap: () => fire('route.Toolbox'),
                trailing: txt('检查链接', size: 13, color: colors.primary),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget taskOrder(bool sources) {
    final entries = List<String>.from(
      values['sorted'] ??
          (sources ? b.items : _stories.take(6).map((s) => s.$3).toList()),
    );
    void move(int old, int next) => update(() {
      entries.insert(next, entries.removeAt(old));
      values['sorted'] = entries;
    });
    return ReorderableListView.builder(
      shrinkWrap: true,
      primary: false,
      buildDefaultDragHandles: false,
      itemCount: entries.length,
      physics: const NeverScrollableScrollPhysics(),
      onReorderItem: move,
      itemBuilder: (ctx, i) {
        final tokens = PureLiveTokens64.of(ctx);
        final entry = entries[i];
        return Padding(
          key: ValueKey(entry),
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: tokens.surface,
            shape: SurfaceScale64.squircle(
              SurfaceScale64.control,
              side: BorderSide(
                color: tokens.cardHairline,
                width: tokens.borderWidth,
              ),
            ),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 19,
                      color: tokens.inkMuted,
                    ),
                  ),
                ),
                Expanded(child: txt(entry, lines: 2, color: tokens.ink)),
                if (sources)
                  Switch(
                    value: values['use:' + entry] ?? b.items.indexOf(entry) < 2,
                    onChanged: (v) => update(() => values['use:' + entry] = v),
                  ),
                IconButton(
                  tooltip: '上移',
                  icon: const Icon(Icons.expand_less_rounded),
                  onPressed: i == 0 ? null : () => move(i, i - 1),
                ),
                IconButton(
                  tooltip: '下移',
                  icon: const Icon(Icons.expand_more_rounded),
                  onPressed: i + 1 >= entries.length
                      ? null
                      : () => move(i, i + 1),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget taskCardSize(int choice) => Builder(
    builder: (sizeCtx) {
      final tokens = PureLiveTokens64.of(sizeCtx);
      final count = [3, 3, 2, 2, 1, 1][choice];
      return Column(
        children: [
          Row(
            children: [
              for (final (i, label) in b.items.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Builder(
                      builder: (_) {
                        final active = i == choice;
                        final pillShape = SurfaceScale64.squircle(
                          SurfaceScale64.control,
                          side: BorderSide(
                            color: active
                                ? tokens.accent.withValues(alpha: 0.4)
                                : tokens.cardHairline,
                            width: tokens.borderWidth,
                          ),
                        );
                        return Material(
                          color: active ? tokens.accentSoft : tokens.surface,
                          shape: pillShape,
                          child: InkWell(
                            customBorder: pillShape,
                            onTap: () => update(() => values['index'] = i),
                            child: Semantics(
                              selected: active,
                              button: true,
                              child: SizedBox(
                                height: 46,
                                child: Center(
                                  child: txt(
                                    label,
                                    bold: active,
                                    size: 13,
                                    color: active
                                        ? tokens.onAccentSoft
                                        : tokens.ink,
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
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (ctx, box) {
              final gap = choice.isEven ? 8.0 : 14.0;
              final width = (box.maxWidth - gap * (count - 1)) / count;
              final lines =
                  40.0 * MediaQuery.textScalerOf(ctx).scale(14) / 14 + 21;
              final sampleWidth = width * (choice.isEven ? .89 : 1.0);
              return GridView.count(
                primary: false,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: count,
                mainAxisSpacing: gap,
                crossAxisSpacing: gap,
                childAspectRatio: width / (sampleWidth * 9 / 16 + lines),
                children: [
                  for (int i = 0; i < count * 2; i++)
                    Center(
                      child: SizedBox(
                        width: sampleWidth,
                        child: channelCard(
                          ctx,
                          i,
                          false,
                          false,
                          lines,
                          sampleWidth,
                          preview: (
                            avatar: true,
                            anchor: true,
                            duration: false,
                            marquee: false,
                            platform: true,
                            badge: sampleWidth >= 86,
                            replay: false,
                            radius: sampleWidth < 166 ? 13.0 : 16.0,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
    },
  );

  Widget creatorCard() => Builder(
    builder: (ctx) {
      final tokens = PureLiveTokens64.of(ctx);
      final expanded = values['expanded'] == true;
      void toggleFollow() => update(() => followed = !followed);
      void toggleText() => update(() => values['expanded'] = !expanded);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(16)),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  photo(7),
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
          ),
          const SizedBox(height: 14),
          Row(
            children: [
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
                child: ClipOval(child: face(4, radius: 20)),
              ),
              const SizedBox(width: 11),
              Expanded(child: txt(b.artwork, bold: true, size: 16, color: tokens.ink)),
              individual(
                'tool:creatorFollow',
                followed ? '已关注' : '关注',
                AstraIcons.heart,
                toggleFollow,
                FilledButton.tonal(
                  onPressed: toggleFollow,
                  child: Text(followed ? '已关注' : '关注'),
                ),
                active: followed,
                words: true,
              ),
            ],
          ),
          const SizedBox(height: 16),
          txt('插画与风景练习。分享旅途中的速写，以及从草稿到完成的过程。', lines: expanded ? 6 : 1),
          individual(
            'tool:creatorDetails',
            expanded ? '收起简介' : '展开简介',
            Icons.info_outline_rounded,
            toggleText,
            TextButton(
              onPressed: toggleText,
              child: Text(expanded ? '收起简介' : '展开简介'),
            ),
            active: expanded,
            words: true,
          ),
        ],
      );
    },
  );
}
