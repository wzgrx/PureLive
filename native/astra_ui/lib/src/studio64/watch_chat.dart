part of 'framework.dart';

const _liveVpnOptions64 = <(String, String, String, String, bool)>[
  ('tokyo', 'JP-Tokyo-01 · 28ms', '28ms', 'VLESS-Reality · 148 Mbps', true),
  ('hk', 'HK-BGP-02 · 36ms', '36ms', 'Hysteria2 · 182 Mbps', true),
  ('sg', 'SG-Edge-01 · 44ms', '44ms', 'TUIC v5 · 162 Mbps', true),
  ('direct', '直连', '直连', '国内平台零代理开销', false),
];

extension _DiscussionPreview64 on _Frame {
  List<String> get _terms =>
      values['terms'] ??= _preferences.watch['terms'] ??= <String>[];

  bool _blocked(String text) => _terms.any(text.contains);

  double get _danFont => 12.0 + 6.0 *
      (values['font'] ?? readSetting64('danFont', [.5, 0.0, 1.0][pref('read')]));
  double get _danAlpha => values['alpha'] ?? readSetting64('danAlpha', 1.0);

  Widget _danOverlay({bool mini = false}) {
    final text = localChatOnly ? local.lastOrNull : _roomMessage;
    if (text == null || _blocked(text)) return const SizedBox.shrink();
    if (mini) {
      final translated = readSetting64('setting.pip_danmaku_translate', true) == true;
      final line = Row(mainAxisSize: MainAxisSize.min, children: [
        if (translated)
          Container(
            margin: const EdgeInsets.only(right: 4),
            padding: const EdgeInsets.symmetric(horizontal: 5),
            decoration: ShapeDecoration(
              color: tokens64.accent, shape: SurfaceScale64.squircle(7),
            ),
            child: txt('译', size: 11, bold: true, color: tokens64.onAccent),
          ),
        Text(translated ? 'Look at the snow mountain! · $text' : text,
          style: const TextStyle(fontSize: 12, color: Colors.white,
              fontWeight: FontWeight.w600, shadows: [Shadow(blurRadius: 6)])),
      ]);
      return IgnorePointer(child: TweenAnimationBuilder<double>(
        tween: Tween(begin: widget.reduce ? 0.0 : 1.0, end: 0.0),
        duration: widget.reduce ? Duration.zero : const Duration(seconds: 4),
        builder: (_, x, child) => FractionalTranslation(
          translation: Offset(x, 0), child: child),
        child: FittedBox(fit: BoxFit.scaleDown, child: line),
      ));
    }
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 50),
        child: Align(
          alignment: Alignment(-.68, switch (values['flow']) {
            1 => -.5,
            2 => .48,
            null || 0 when values['cc'] == true ||
                prefs64['liveRoomEnabled'] == true ||
                b.id == 'translation.live' => -.52,
            _ => -.19,
          }),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: _danFont,
              color: Colors.white.withValues(alpha: _danAlpha),
              fontWeight: FontWeight.w600,
              shadows: const [Shadow(blurRadius: 6)],
            ),
          ),
        ),
      ),
    );
  }

  Widget chatInspector(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final int selected =
        values['inspector'] ??
        (unit == 'filter'
            ? 1
            : unit == 'more'
            ? 2
            : 0);
    final sub = b.stage.startsWith('scroll') && values['inspector'] == null;
    final controls = <Widget>[];
    double value(String label, int start) => switch (label) {
      '字号' => _danFont,
      '不透明度' => _danAlpha * 100,
      _ => values[label] ?? start.toDouble(),
    };
    void change(String label, double v) {
      if (label == '字号') {
        writeSetting64('danFont', (v - 12) / 6);
        setU('font', (v - 12) / 6);
      } else if (label == '不透明度') {
        writeSetting64('danAlpha', v / 100);
        setU('alpha', v / 100);
      } else {
        setU(label, v);
      }
    }
    Widget toggle(String key, bool on) => optionU(key + (on ? '+' : '-'), 0);
    if (selected == 0) {
      if (!sub)
        controls.addAll([
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: SurfaceScale64.squircle(
                14,
                side: BorderSide(
                  color: tokens.cardHairline,
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(14)),
              child: AspectRatio(
                aspectRatio: 3.45,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    photo(0),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x66060910), Color(0x8A060910)],
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        '今天的云好漂亮',
                        style: TextStyle(
                          fontSize: _danFont,
                          fontWeight: FontWeight.w700,
                          shadows: const [
                            Shadow(blurRadius: 6, color: Colors.black87),
                          ],
                          color: Colors.white.withValues(
                            alpha: _danAlpha,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          note('显示方式'),
          RoomSettingGroup(
            children: [
              toggle('显示弹幕', true),
              toggle('在画面上显示弹幕', true),
              toggle('滚动弹幕', true),
              toggle('顶部固定弹幕', false),
              toggle('底部固定弹幕', false),
            ],
          ),
        ]);
      if (b.stage != 'scroll2' || !sub)
        controls.addAll([
          note('字号与画面'),
          RoomSettingGroup(
            children: [
              for (final (label, lo, hi, start, unitV) in [
                ('字号', 12, 18, 15, ' sp'),
                ('弹幕区域', 10, 100, 60, '%'),
                ('不透明度', 0, 100, 100, '%'),
                ('速度', 20, 220, 120, ' px/s'),
              ])
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 12, 2),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(child: txt(label, color: tokens.ink)),
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tokens.accentSoft,
                              shape: SurfaceScale64.squircle(8),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              child: Text(
                                value(label, start).round().toString() +
                                    unitV,
                                style: TextStyle(
                                  color: tokens.onAccentSoft,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Slider(
                        value: value(label, start),
                        min: lo.toDouble(),
                        max: hi.toDouble(),
                        divisions: hi - lo,
                        onChanged: (v) => change(label, v),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ]);
      controls.addAll([
        note('列表与位置'),
        RoomSettingGroup(
          children: [
            SwitchListTile(
              title: const Text('显示昵称'),
              value: readSetting64('showName', true),
              onChanged: (v) => update(() => writeSetting64('showName', v)),
            ),
            toggle('连续消息合并', false),
            actionU(
              '弹幕预设',
              AstraIcons.adjust,
              onTap: () => fire('ui.settings.templates'),
            ),
            actionU(
              '本地样式',
              AstraIcons.dan,
              onTap: () => fire('ui.chat.local-style'),
            ),
          ],
        ),
      ]);
    } else if (selected == 1) {
      controls.addAll([
        note('屏蔽范围'),
        RoomSettingGroup(
          children: [
            if (!sub) ...[
              actionU(
                '屏蔽关键词',
                Icons.block_rounded,
                onTap: () => fire('ui.chat.blocks'),
              ),
              actionU(
                '屏蔽用户',
                Icons.person_off_outlined,
                onTap: () => fire('route.SettingsDanmuShield'),
              ),
            ],
            toggle('过滤重复弹幕', true),
            toggle('隐藏礼物消息', false),
            toggle('隐藏关注通知', false),
            toggle('隐藏进场提示', false),
            actionU(
              '管理标记用户',
              Icons.bookmark_border_rounded,
              onTap: () => fire('ui.chat.marks'),
            ),
          ],
        ),
      ]);
    } else {
      controls.addAll([
        note('列表与互动'),
        RoomSettingGroup(
          children: [
            if (!sub) ...[
              toggle('显示等级徽章', true),
              toggle('显示礼物', true),
              toggle('显示醒目留言入口', true),
            ],
            actionU(
              '本场醒目留言',
              Icons.star_border_rounded,
              onTap: () => fire('ui.chat.super'),
            ),
            actionU(
              '本地互动',
              Icons.local_activity_outlined,
              onTap: () => fire('ui.chat.local'),
            ),
            actionU(
              '弹幕诊断',
              Icons.network_check_rounded,
              onTap: () => fire('ui.chat.diagnostics'),
            ),
            actionU(
              '连接与重试',
              AstraIcons.refresh,
              onTap: () => fire('ui.chat.reconnect'),
            ),
          ],
        ),
      ]);
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
          child: looseSegments(
            ['外观', '屏蔽管理', '更多'],
            selected,
            (v) => setU('inspector', v),
          ),
        ),
        Expanded(
          child: ListView(
            key: ValueKey(selected),
            primary: false,
            padding: const EdgeInsets.fromLTRB(14, 5, 14, 18),
            children: controls,
          ),
        ),
      ],
    );
  }

  Widget chatSample(BuildContext ctx) {
    final tokens = PureLiveTokens64.of(ctx);
    final backoff = b.kind == 'backoff';
    return Column(
      children: [
        if (!featured &&
            {'backoff', 'guest'}.contains(b.kind) &&
            values['dismissed'] != true)
          DecoratedBox(
            decoration: BoxDecoration(
              color: tokens.surfaceSecondary,
              border: Border(
                bottom: BorderSide(
                  color: tokens.hairline,
                  width: tokens.borderWidth,
                ),
              ),
            ),
            child: Row(
              children: [
                Expanded(child: helpU(advice)),
                TextButton(
                  onPressed: () => setU('dismissed', true),
                  child: Text(backoff ? '立即重连' : '收起提示'),
                ),
              ],
            ),
          ),
        Expanded(child: conversation(ctx)),
      ],
    );
  }

  List<Widget> chatItems(BuildContext ctx) {
    final k = b.kind;
    if (k == 'edit') {
      final raw = b.items.first;
      final name = raw.split('=').first;
      return [
        if (unit == 'keyword') helpU('北纬三十度 · 今天山顶风景真好'),
        inputU(name, raw.substring(name.length + 1)),
        FilledButton(
          onPressed: () {
            final text = draft(name, raw.substring(name.length + 1));
            if (text.isEmpty && unit != 'mark-note') {
              setU('problem', '请填写' + name);
              return;
            }
            if (unit == 'keyword' && !_terms.contains(text)) _terms.add(text);
            setU('hint', unit == 'keyword' ? '已在本地预览中屏蔽' : '已保存到本次预览');
          },
          child: Text(unit == 'keyword' ? '屏蔽关键词' : '保存'),
        ),
      ];
    }
    if (k == 'message') {
      final (String author, String content) =
          values['pickedMessage'] ?? _roomDialogue[1];
      return [
        ListTile(
          leading: face(1),
          title: txt(author, bold: true),
          subtitle: txt(content, lines: 3),
        ),
        for (final a in b.items) watchLink(a),
      ];
    }
    if (k == 'composer' || k == 'localStyle') {
      if (unit == 'miniColor') return colorOptions();
      final bool style = k == 'localStyle';
      final int shape = values['style'] ?? 0;
      final double font = values['messageSize'] ?? 16.0;
      return [
        if (style) ...[
          DecoratedBox(
            decoration: ShapeDecoration(
              shape: SurfaceScale64.squircle(
                14,
                side: BorderSide(
                  color: PureLiveTokens64.of(ctx).cardHairline,
                  width: PureLiveTokens64.of(ctx).borderWidth,
                ),
              ),
            ),
            child: ClipPath(
              clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(14)),
              child: AspectRatio(
                aspectRatio: 3,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    photo(0),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x66060910), Color(0x8A060910)],
                        ),
                      ),
                    ),
                    Center(
                      child: Text(
                        '风起雪山，等日照金山',
                        style: TextStyle(
                          color: [
                            Colors.white,
                            Colors.amberAccent,
                            Colors.pinkAccent,
                            Colors.white70,
                            Colors.lightBlueAccent,
                            Colors.lightGreenAccent,
                          ][shape],
                          fontWeight: FontWeight.w700,
                          shadows: const [
                            Shadow(blurRadius: 6, color: Colors.black87),
                          ],
                          fontSize: font,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (b.stage == 'scroll1') ...[
            note('弹幕位置'),
            looseSegments(
              ['顶部', '滚动', '底部'],
              values['flow'] ?? 1,
              (i) => setU('flow', i),
            ),
          ] else ...[
            note('文字样式'),
            Wrap(
              spacing: 7,
              runSpacing: 5,
              children: [
                for (final (i, t)
                    in (b.items.isEmpty
                            ? const ['清爽', '暖阳', '霓虹', '极简', '自带字幕', '青柠']
                            : b.items)
                        .take(6)
                        .indexed)
                  ChoiceChip(
                    label: Text(t),
                    selected: shape == i,
                    onSelected: (_) => setU('style', i),
                  ),
              ],
            ),
          ],
          note('字号 · ${font.round()} sp'),
          Slider(
            value: font,
            min: 10,
            max: 32,
            divisions: 22,
            onChanged: (v) => setU('messageSize', v),
          ),
        ],
        if (!style) ...[
          note('常用语'),
          Wrap(
            spacing: 7,
            runSpacing: 6,
            children: [
              for (final q in ['风景好美', '注意安全', '晚上好'])
                individual(
                  'phrase:' + q,
                  q,
                  AstraIcons.discussion,
                  () => localComposer.currentState?.insertPhrase(q),
                  ActionChip(
                    label: Text(q),
                    onPressed: () =>
                        localComposer.currentState?.insertPhrase(q),
                  ),
                  words: true,
                ),
            ],
          ),
          for (final message in local)
            ListTile(
              leading: const Icon(AstraIcons.dan),
              title: Text(message),
              subtitle: const Text('仅本机可见'),
            ),
        ],
        note('发送到本机'),
        composerBit(draft: style ? '今天的雪山真美' : b.items.firstOrNull),
      ];
    }
    if (k == 'quantity' || k == 'coins') {
      final int selected = values['amount'] ?? 0;
      final int amount = int.parse(b.items[selected]);
      final bool buying = k == 'quantity';
      final int balance = values['balance'] ?? 1200;
      return [
        ListTile(
          leading: Icon(Icons.card_giftcard_rounded, color: colors.primary),
          title: txt('余额 · $balance 本地币', bold: true),
          subtitle: const Text('仅本机可见，无实际支付'),
        ),
        Wrap(
          spacing: 5,
          children: [
            for (final (i, l) in b.items.indexed)
              ChoiceChip(
                label: Text(l),
                selected: selected == i,
                onSelected: (_) => setU('amount', i),
              ),
          ],
        ),
        const SizedBox(height: 9),
        FilledButton(
          onPressed: buying && amount > balance
              ? null
              : () => setU('balance', balance + (buying ? -amount : amount)),
          child: Text(buying ? '送出 · 消耗 $amount' : '增加 $amount'),
        ),
      ];
    }
    if (k == 'retry') {
      return [
        helpU('两次尝试之间的等待时间（秒）'),
        inputU('秒数', '15', number: true),
        Wrap(
          spacing: 6,
          children: [
            for (final t in b.items)
              ChoiceChip(
                label: Text(t + ' 秒'),
                selected: draft('秒数', '15') == t,
                onSelected: (_) => fillU('秒数', t),
              ),
          ],
        ),
        FilledButton(
          onPressed: () {
            if ((int.tryParse(draft('秒数', '15')) ?? 0) < 1) {
              setU('problem', '至少等待一秒');
              return;
            }
            taskHint('已调整重试间隔');
          },
          child: const Text('应用'),
        ),
      ];
    }
    if (k == 'time') {
      values.putIfAbsent('hours', () => 20);
      values.putIfAbsent('minutes', () => 0);
      return [taskDate(ctx)];
    }
    if (k == 'blocks') {
      final int idx = values['blockType'] ?? 0;
      final words = idx == 0 ? {'剧透', '引战', '广告', ..._terms} : ['游客 017', '游客 023'];
      final Set<String> hidden = values['hidden'] ??= <String>{
        if (unit == 'toast') '广告',
      };
      return [
        looseSegments(b.items, idx, (v) => setU('blockType', v)),
        if (hidden.isNotEmpty)
          ListTile(
            title: txt('已移除「${hidden.last}」', lines: 2),
            trailing: TextButton(
              onPressed: () => update(() => hidden.remove(hidden.last)),
              child: const Text('撤销'),
            ),
          ),
        note(idx == 0 ? '已屏蔽关键词' : '已屏蔽用户'),
        RoomSettingGroup(
          children: [
            for (final t in words)
              if (!hidden.contains(t))
                ListTile(
                  title: Text(t),
                  trailing: IconButton(
                    tooltip: '移除' + t,
                    onPressed: () => update(() => hidden.add(t)),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
          ],
        ),
        watchLink(idx == 0 ? '新增关键词' : '用户管理'),
      ];
    }
    if (k == 'marks')
      return [
        taskSearch('查找昵称或备注'),
        note('已标记用户'),
        for (int i = 0; i < 6; i++)
          if (_dialogue[i].$1.contains(historySearch.text.trim()))
            actionU(
              _dialogue[i].$1,
              Icons.person_outline,
              leading: face(i),
              onTap: () => fire('ui.chat.mark-actions'),
            ),
      ];
    if (k == 'markStyle')
      return [
        for (final (i, t) in b.items.indexed)
          actionU(
            t,
            Icons.circle,
            leading: Icon(
              Icons.circle,
              color: [
                colors.primary,
                Colors.deepOrangeAccent,
                Colors.blue,
                Colors.purple,
              ][i],
            ),
            onTap: () => setU('chosen', t),
            trailing: (values['chosen'] ?? b.items.first) == t
                ? Icon(Icons.check, color: colors.primary)
                : const SizedBox(),
          ),
      ];
    if (k == 'localLog') {
      final int selected = values['logs'] ?? 0;
      return [
        looseSegments(b.items, selected, (i) => setU('logs', i)),
        note('仅本机 · 本场记录'),
        for (final (i, s) in ['今天的雪山好美', '小电视 ×2', '调整了昵称', '晚上好'].indexed)
          if (selected == 0 || selected == i % 3 + 1)
            ListTile(title: Text(s), subtitle: Text('09:4$i')),
      ];
    }
    if (k == 'diag') {
      final tokens = PureLiveTokens64.of(ctx);
      return [
        helpU(advice),
        RoomSettingGroup(
          children: [
            for (final (i, x) in b.items.indexed)
              if (i < 4)
                ListTile(
                  title: Text(x, style: TextStyle(color: tokens.ink)),
                  trailing: Text(
                    ['09:41:05', '连接成功', '2', '等待消息'][i],
                    style: TextStyle(
                      color: i == 1 ? tokens.success : tokens.inkMuted,
                      fontWeight: i == 1 ? FontWeight.w600 : FontWeight.w500,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ),
          ],
        ),
        for (final x in b.items.skip(4)) watchLink(x),
      ];
    }
    if (k == 'reconnect')
      return [
        if (b.stage == 'scroll1') note('重连日程'),
        for (final (i, x) in b.items.indexed.skip(b.stage == 'scroll1' ? 3 : 0))
          if (x.endsWith('重连') || x == '自定义重连计划')
            optionU(x + '+', i)
          else
            actionU(
              x,
              Icons.schedule_rounded,
              onTap: () => fire(
                x.contains('时间点')
                    ? 'ui.chat.connection-time'
                    : 'ui.chat.connection-number',
              ),
            ),
      ];
    if (k == 'local')
      return [
        helpU('本地互动仅自己可见。'),
        actionU(
          '余额 · 1,200 本地币',
          Icons.wallet_outlined,
          onTap: () => fire('ui.chat.top-up'),
        ),
        for (final x in b.items) watchLink(x),
      ];
    return [for (final x in b.items) watchLink(x)];
  }

  String get liveVpnNode =>
      (values['vpnNode'] as String?) ?? _liveVpnOptions64.first.$1;

  (String, String, String, String, bool)? get _liveVpnOption {
    final node = readSetting64('proxy.roomNode', liveVpnNode);
    return _liveVpnOptions64.where((opt) => opt.$1 == node).firstOrNull;
  }

  String get liveVpnLabel =>
      _liveVpnOption?.$3 ?? (values['vpnLabel'] as String?) ?? _liveVpnOptions64.first.$3;

  bool get liveVpnActive =>
      _liveVpnOption?.$5 ?? (values['vpnActive'] as bool?) ?? true;

  Widget? liveScTicker(BuildContext ctx) {
    if (localChatOnly || pendingLive || waitingRoom || unit == 'superEmpty') {
      return null;
    }
    final scope = Room64Scope.of(ctx);
    if (scope != null &&
        (!scope.plan.flag('scTicker') || !scope.plan.flag('highlights'))) {
      return null;
    }
    if (scope == null && b.stage != 'super' && values['showScTicker'] != true) {
      return null;
    }
    final tokens = PureLiveTokens64.of(ctx);
    return DecoratedBox(
      key: const ValueKey('studio-live-sc-ticker'),
      decoration: BoxDecoration(
        color: tokens.surfaceSecondary,
        border: Border(
          bottom: BorderSide(
            color: tokens.hairline,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          children: [
            Material(
              color: tokens.accentSoft,
              clipBehavior: Clip.antiAlias,
              shape: SurfaceScale64.squircle(
                9,
                side: BorderSide(
                  color: tokens.accent.withValues(alpha: 0.34),
                  width: tokens.borderWidth,
                ),
              ),
              child: InkWell(
                onTap: () => update(() {
                  featured = true;
                  if (values['chatFilter'] == 1) values['chatFilter'] = 0;
                }),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: tokens.warning,
                        ),
                      ),
                      Text(
                        '山野来信 · ¥30 · 01:48',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: tokens.onAccentSoft,
                          fontFeatures: const [ui.FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget? liveFilterStrip(BuildContext ctx) {
    if (localChatOnly || pendingLive || waitingRoom || Room64Scope.of(ctx) == null) {
      return null;
    }
    final tokens = PureLiveTokens64.of(ctx);
    final int active = (values['chatFilter'] as int?) ?? 0;
    const labels = ['全部', '醒目留言', '礼物', '译文'];
    return DecoratedBox(
      key: const ValueKey('studio-live-filter-strip'),
      decoration: BoxDecoration(
        color: tokens.surface,
        border: Border(
          bottom: BorderSide(
            color: tokens.hairline,
            width: tokens.borderWidth,
          ),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            for (final (i, label) in labels.indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Material(
                color: active == i
                    ? tokens.accentSoft
                    : tokens.surfaceSecondary,
                shape: SurfaceScale64.squircle(
                  9,
                  side: BorderSide(
                    color: active == i
                        ? tokens.accent.withValues(alpha: 0.36)
                        : tokens.cardHairline,
                    width: tokens.borderWidth,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => update(() {
                    featured = false;
                    values['chatFilter'] = i;
                  }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: active == i
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: active == i
                            ? tokens.onAccentSoft
                            : tokens.inkMuted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
