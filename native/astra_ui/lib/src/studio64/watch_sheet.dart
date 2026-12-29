part of 'framework.dart';

extension _RoomToolSheet64 on _Frame {
  Widget watchLink(String name) {
    final destinations = <String, String>{
      '切换直播间': 'ui.room.switch',
      '弹幕设置': 'ui.chat.drawer',
      '定时关闭': 'ui.room.sleep',
      '房间音量': 'ui.room.volume',
      '播放器音量': 'ui.room.volume',
      '投屏': 'ui.remote.cast',
      '录制': 'ui.record.panel',
      '直播回放': 'route.ReplayArchives',
      '分享直播间': 'ui.system.share',
      '更多功能': 'ui.room.menu-panel',
      '播放信息': 'ui.room.info',
      '播放信息显示': 'ui.settings.hud',
      '画面与方向': 'ui.room.orientation',
      '获取播放直链': 'ui.room.direct',
      '在外部播放器中打开': 'ui.room.external',
      '画中画': 'ui.system.pip',
      'DLNA 投屏': 'ui.remote.cast',
      '本房间音量增益': 'ui.room.gain',
      '本房间增益': 'ui.room.gain',
      '房间备注': 'ui.home.room-note',
      '关注标签': 'ui.home.card-tags',
      '弹幕样式': 'ui.chat.local-style',
      '互动记录': 'ui.chat.local-history',
      '标记用户': 'ui.chat.marks',
      '屏蔽用户': 'ui.chat.blocks',
      '屏蔽关键词': 'ui.chat.keyword',
      '保存为常用语': 'ui.chat.phrase',
      '标记备注': 'ui.chat.mark-note',
      '标记样式': 'ui.chat.mark-style',
      '用户管理': 'route.SettingsDanmuShield',
      '新增关键词': 'ui.chat.keyword',
      '本地礼物': 'ui.chat.gifts',
      '跟发到本机': 'detail.localSend',
      '重连设置': 'ui.chat.reconnect',
      '屏蔽这个昵称': 'ui.chat.blocks',
      '分享': 'ui.system.share',
      '保存图片': 'ui.system.save',
      '调整弹幕样式': 'ui.chat.look',
      '画面布局': 'ui.multi.presets',
      '外观': 'ui.multi.style',
      '画面框布局': 'ui.multi.frame',
      '本画面比例': 'ui.multi.aspect',
      '画面比例': 'ui.multi.aspect',
      '主辅叠加': 'ui.multi.overlay',
      '边框颜色': 'ui.multi.border',
      '房间画质': 'ui.room.quality-menu',
      '播放线路': 'ui.room.line-menu',
    };
    void run() {
      if (name == '关注') {
        update(() => followed = !followed);
        return;
      }
      if (name == '取消标记') {
        taskHint('本次预览已取消标记');
        return;
      }
      if (name == '立即重连' || name == '取消下一次') {
        taskHint(name + ' · 离线预览');
        return;
      }
      final dest = destinations[name];
      if (dest != null) {
        fire(dest);
        return;
      }
      taskHint(name + ' · 仅当前预览');
    }

    final icon = switch (name) {
      '投屏' || 'DLNA 投屏' => AstraIcons.cast,
      '主播回放' || '直播回放' => Icons.history_rounded,
      '录制' => AstraIcons.rec,
      '切换直播间' => AstraIcons.switchRoom,
      '弹幕设置' || '弹幕样式' => AstraIcons.dan,
      '播放信息' => Icons.info_outline_rounded,
      '画中画' => Icons.picture_in_picture_alt_outlined,
      '播放器音量' || '房间音量' => Icons.volume_up_outlined,
      '复制文字' || '复制链接' || '复制房间号' || '复制内容' => Icons.copy_rounded,
      '画面与方向' => Icons.screen_rotation_outlined,
      '屏蔽用户' || '屏蔽关键词' => Icons.block_outlined,
      '本地礼物' => Icons.card_giftcard_rounded,
      '播放信息显示' => Icons.monitor_outlined,
      _ => _commandIcon(name),
    };
    return actionU(
      name == '关注' && followed ? '已关注' : name,
      icon,
      onTap: run,
      red: name == '取消标记',
    );
  }

  Widget watchSheet(BuildContext ctx) {
    final k = b.kind;
    final items = b.items;
    if (b.group == 'chat') return scroll(chatItems(ctx));
    if (k == 'timer' || k == 'volume' || k == 'gain') {
      final tokens = PureLiveTokens64.of(ctx);
      final time = k == 'timer', gain = k == 'gain';
      final double amount =
          values['amount'] ??
          (time
              ? 30.0
              : gain
              ? 0.0
              : 70.0);
      final min = time
              ? 1.0
              : gain
              ? -12.0
              : 0.0,
          max = time
              ? 480.0
              : gain
              ? 12.0
              : 100.0;
      return scroll([
        Center(
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: tokens.accentSoft,
              shape: SurfaceScale64.squircle(
                14,
                side: BorderSide(
                  color: tokens.accent.withValues(alpha: 0.28),
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
              child: NumberFlow64(
                text:
                    '${amount.round()}' +
                    (time
                        ? ' 分钟'
                        : gain
                        ? ' dB'
                        : '%'),
                throttle: Duration.zero,
                style: TextStyle(
                  fontSize: 22,
                  color: tokens.onAccentSoft,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
        Slider(
          min: min,
          max: max,
          value: amount,
          divisions: (max - min).round(),
          onChanged: (v) => setU('amount', v),
        ),
        if (time) ...[
          Wrap(
            spacing: 5,
            children: [
              for (final t in items)
                ChoiceChip(
                  selected: amount == double.parse(t),
                  label: Text(t),
                  onSelected: (_) => setU('amount', double.parse(t)),
                ),
            ],
          ),
          FilledButton(
            onPressed: () => taskHint('将在 ${amount.round()} 分钟后关闭 · 演示'),
            child: const Text('开始倒计时'),
          ),
        ] else if (gain) ...[
          helpU(advice),
          TextButton(
            onPressed: () => setU('amount', 0.0),
            child: const Text('恢复全局默认'),
          ),
        ] else ...[
          optionU('静音-', 0),
          watchLink('本房间增益'),
        ],
      ]);
    }
    if (k == 'rotation' || k == 'prefer')
      return scroll([
        if (k == 'rotation') ...[
          note('播放顺序'),
          looseSegments(
            items.take(2).toList(),
            values['sequence'] ?? 0,
            (v) => setU('sequence', v),
          ),
          const SizedBox(height: 12),
          inputU('每间播放秒数', '60', number: true),
          FilledButton(
            onPressed: () {
              if ((int.tryParse(draft('每间播放秒数', '60')) ?? 0) < 1) {
                setU('problem', '每间至少播放 1 秒');
                return;
              }
              fire('ui.room.rotation-list');
            },
            child: const Text('查看轮播列表'),
          ),
        ] else ...[
          note('优先切换到'),
          inputU('关键词', '户外旅行'),
          actionU(
            '标签',
            Icons.label_outline,
            sub: values['tag'] ?? '特别关注',
            onTap: () => setU('tag', values['tag'] == '全部' ? '特别关注' : '全部'),
          ),
          optionU('特别关注优先-', 2),
          FilledButton(
            onPressed: () => taskHint('已保存到预览'),
            child: const Text('保存偏好'),
          ),
        ],
      ]);
    if (k == 'rotAction') {
      final List<int> q = values['queue'] ??= List.generate(12, (i) => i);
      final current = switch (b.stage) {
        'scroll1' => 6,
        'scroll2' => 11,
        _ => 0,
      };
      void move(int i, int delta) => update(() {
        final x = q.removeAt(i);
        q.insert(i + delta, x);
      });
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(child: txt('${q.length} 间直播间', bold: true)),
                if (q.isNotEmpty)
                  individual(
                    'button:cycle',
                    values['cycling'] == true ? '暂停轮播' : '开始轮播',
                    Icons.repeat_rounded,
                    () => setU('cycling', values['cycling'] != true),
                    FilledButton.tonal(
                      onPressed: () =>
                          setU('cycling', values['cycling'] != true),
                      child: Text(values['cycling'] == true ? '暂停轮播' : '开始轮播'),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              primary: false,
              children: [
                for (final i in [
                  for (int shift = 0; shift < q.length; shift++)
                    (shift + current) % q.length,
                ])
                  ListTile(
                    leading: face(q[i]),
                    title: txt(_channelData[q[i]].$3),
                    subtitle: txt(
                      '第 ${i + 1} 间',
                      size: 12,
                      color: colors.onSurfaceVariant,
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (i > 0)
                          IconButton(
                            onPressed: () => move(i, -1),
                            tooltip: '上移',
                            icon: const Icon(Icons.keyboard_arrow_up),
                          ),
                        if (i < q.length - 1)
                          IconButton(
                            onPressed: () => move(i, 1),
                            tooltip: '下移',
                            icon: const Icon(Icons.keyboard_arrow_down),
                          ),
                        IconButton(
                          onPressed: () => update(() => q.removeAt(i)),
                          tooltip: '移出队列',
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    }
    if (k == 'metrics') {
      final tokens = PureLiveTokens64.of(ctx);
      return scroll([
        note('当前播放'),
        RoomSettingGroup(
          children: [
            for (final text in items)
              ListTile(
                title: Text(
                  text.split(':').first,
                  style: TextStyle(color: tokens.ink, fontSize: 13.5),
                ),
                subtitle: Text(
                  text.split(':').skip(1).join(':').trim(),
                  style: TextStyle(
                    color: tokens.inkMuted,
                    fontSize: 12.5,
                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                  ),
                ),
                dense: true,
              ),
          ],
        ),
        watchLink('复制内容'),
      ]);
    }
    if (k == 'shot') {
      final tokens = PureLiveTokens64.of(ctx);
      return scroll([
        DecoratedBox(
          decoration: ShapeDecoration(
            shape: SurfaceScale64.squircle(
              16,
              side: BorderSide(
                color: tokens.cardHairline,
                width: tokens.borderWidth,
              ),
            ),
          ),
          child: ClipPath(
            clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(16)),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: values['shot'] == 1 ? film() : photo(0),
            ),
          ),
        ),
        helpU('原始分辨率 · ' + advice),
        looseSegments(
          items.take(2).toList(),
          values['shot'] ?? 0,
          (i) => setU('shot', i),
        ),
        for (final x in items.skip(2)) watchLink(x),
      ]);
    }
    if (k == 'detailRoom')
      return scroll([
        ListTile(
          leading: face(0, radius: 21),
          title: txt('阿岚在路上', bold: true),
          subtitle: txt('风起雪山，等日照金山', lines: 2),
        ),
        if (b.stage == 'main')
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final s in items.take(3)) capsule(s, active: s == '直播中'),
            ],
          ),
        note('主播与房间'),
        RoomSettingGroup(
          children: [
            for (final x in items.skip(b.stage == 'main' ? 3 : 0)) watchLink(x),
          ],
        ),
      ]);
    return scroll([
      if (k == 'menu' || k == 'list') ...[
        note(k == 'menu' ? '常用操作' : '画面与播放'),
        RoomSettingGroup(
          children: [for (final s in items.take(4)) watchLink(s)],
        ),
        note(k == 'menu' ? '互动与分享' : '工具与输出'),
        RoomSettingGroup(
          children: [for (final s in items.skip(4)) watchLink(s)],
        ),
      ] else
        for (final s in items) watchLink(s),
    ]);
  }
}
