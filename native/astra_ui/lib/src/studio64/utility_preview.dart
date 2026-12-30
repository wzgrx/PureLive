part of 'framework.dart';

extension _UtilityPreview64 on _Frame {
  List<Widget> colorOptions() {
    final t64 = _ru64Tokens();
    final hex = advice.replaceAll('#', '');
    final base = Color((int.tryParse(hex, radix: 16) ?? 0x295fbe) | 0xff000000);
    final int tab = values['shade'] ?? 0;
    final current = values['pickedColor'] as Color? ?? base;
    final palette = <Color>[
      base,
      for (final c in [
        0x235bc6,
        0x526695,
        0x624bb2,
        0x945da0,
        0xbb4567,
        0xbd4737,
        0xc0742e,
        0x9c872b,
        0x477547,
        0x098079,
        0x377895,
        0x415166,
        0x171923,
        0xe1e7f4,
        0xfcfcff,
      ])
        Color(c | 0xff000000),
    ];
    final samples = [
      for (final c in palette)
        switch (tab) {
          2 => Color.lerp(c, Colors.white, .48)!,
          3 => Color.lerp(c, Colors.black, .38)!,
          _ => c,
        },
    ];
    final title =
        '#' + current.toARGB32().toRadixString(16).substring(2).toUpperCase();
    final swatchInk = current.computeLuminance() > .18
        ? const Color(0xFF0D1117)
        : Colors.white;
    return [
      DecoratedBox(
        decoration: ShapeDecoration(
          color: current,
          shape: SurfaceScale64.squircle(
            SurfaceScale64.card,
            side: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
          ),
        ),
        child: SizedBox(
          height: 86,
          child: Center(
            child: _ru64TabularTxt(
              title,
              bold: true,
              size: 20,
              letterSpacing: 1.1,
              color: swatchInk,
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),
      RoomSegments(
        b.items.isEmpty ? const ['推荐', '常用色', '浅色', '深色'] : b.items,
        tab,
        (i) => setU('shade', i),
      ),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 5,
        runSpacing: 6,
        children: [
          for (final (i, c) in (tab == 0 ? samples.take(10) : samples).indexed)
            Semantics(
              button: true,
              selected: current == c,
              label: '色样 ${i + 1}',
              child: InkWell(
                onTap: () => setU('pickedColor', c),
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  margin: const EdgeInsets.all(3),
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: current == c ? t64.accent : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c,
                      border: Border.all(
                        color: t64.cardHairline,
                        width: t64.borderWidth,
                      ),
                    ),
                    child: current == c
                        ? Icon(
                            Icons.check_rounded,
                            size: 19,
                            color: c.computeLuminance() > .18
                                ? const Color(0xFF0D1117)
                                : Colors.white,
                          )
                        : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    ];
  }

  List<Widget> numberControls(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final window = b.kind == 'window', list = b.kind == 'presets';
    final args = advice.split(' ');
    final init = list || window ? '' : args.first;
    final value = draft('数值', init);
    final invalid =
        unit == 'transient' &&
        values['editing:数值'] != true &&
        values['draft:数值'] == null;
    return [
      if (unit == 'spacing')
        lookSample(
          ctx,
          'setting.cross_spacing',
          (int.tryParse(value) ?? 6).clamp(0, 40),
          true,
        ),
      if (window)
        Row(
          children: [
            Expanded(child: inputU('宽', '1280', number: true)),
            txt('×', color: t64.inkMuted, bold: true),
            Expanded(child: inputU('高', '720', number: true)),
          ],
        )
      else if (!list)
        inputU(
          '数值',
          init,
          number: true,
          error: invalid ? '等待时间至少为 1 分钟' : null,
        ),
      helpU(
        list || window ? advice : '${args[2]} – ${args[3]} ${args[1]}',
        warn: invalid,
      ),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final line in b.items)
            Builder(
              builder: (_) {
                final active = list
                    ? utilityChecks.contains(line)
                    : window
                    ? draft('宽', '1280') + '×' + draft('高', '720') == line
                    : value == line;
                return ChoiceChip(
                  selected: active,
                  selectedColor: t64.accentSoft,
                  backgroundColor: t64.surface,
                  shape: _ru64ChipShape(t64, selected: active),
                  label: Text(
                    line,
                    style: const TextStyle(
                      fontFeatures: _Ru64Optical._ru64Tabular,
                    ),
                  ),
                  onSelected: (sel) {
                    if (window) {
                      final dims = line.split('×');
                      fillU('宽', dims.first);
                      fillU('高', dims.last);
                    } else if (list) {
                      update(() {
                        if (!utilityChecks.remove(line))
                          utilityChecks.add(line);
                        values.remove('problem');
                      });
                    } else
                      fillU('数值', line);
                  },
                );
              },
            ),
        ],
      ),
      if (list)
        Row(
          children: [
            Expanded(child: inputU('新增数量', '', number: true)),
            IconButton(
              tooltip: '添加数量',
              onPressed: () {
                final num = int.tryParse(draft('新增数量')) ?? 0;
                if (num < 1 || num > 100) {
                  setU('problem', '请输入 1 至 100 的整数');
                  return;
                }
                update(() {
                  utilityChecks.add(num.toString());
                  values.remove('problem');
                });
              },
              icon: Icon(Icons.add_rounded, color: t64.accent),
            ),
          ],
        ),
      if (list)
        Wrap(
          spacing: 8,
          children: [
            for (final v in utilityChecks.difference(b.items.toSet()))
              InputChip(
                backgroundColor: t64.surface,
                shape: _ru64ChipShape(t64, selected: true),
                label: Text(
                  v,
                  style: const TextStyle(
                    fontFeatures: _Ru64Optical._ru64Tabular,
                  ),
                ),
                onDeleted: () => update(() => utilityChecks.remove(v)),
              ),
          ],
        ),
    ];
  }

  List<Widget> downloadUI() {
    final t64 = _ru64Tokens();
    final complete = unit == 'updateComplete',
        fail = unit == 'updateError',
        paused = values['pause'] == true;
    final tone = fail
        ? t64.danger
        : complete
        ? t64.success
        : paused
        ? t64.warning
        : t64.accent;
    final stateText = complete
        ? '已校验 · 100%'
        : fail
        ? '已中断 · 62%'
        : paused
        ? '已暂停 · 62%'
        : '下载中 · 62%';
    return [
      _ru64Card(
        t64,
        radius: SurfaceScale64.card,
        borderColor: fail || complete
            ? tone.withValues(alpha: t64.isDark ? 0.40 : 0.28)
            : t64.cardHairline,
        child: Column(
          children: [
            ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image(image: img('brand.png'), width: 40, height: 40),
              ),
              title: txt('PureLive', bold: true, color: t64.ink),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _ru64StatusPill(
                    t64,
                    stateText,
                    color: tone,
                    dot: !complete,
                    compact: true,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
              child: _ru64ProgressBar(
                t64,
                value: complete ? 1 : .62,
                color: tone,
                height: 6,
              ),
            ),
          ],
        ),
      ),
      helpU(advice, warn: fail),
      _ru64Card(
        t64,
        radius: SurfaceScale64.card,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final line in b.items)
              if (line != '关闭')
                actionU(
                  paused ? '继续下载' : line,
                  fail
                      ? AstraIcons.refresh
                      : complete
                      ? Icons.folder_open_rounded
                      : paused
                      ? AstraIcons.play
                      : Icons.pause_rounded,
                ),
          ],
        ),
      ),
    ];
  }

  Widget utilityPage(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final k = unit == 'hud' ? 'hud' : b.kind;
    final form = {
      'editor',
      'browser',
      'login',
      'proxy',
      'manual',
      'install',
      'server',
    }.contains(k);
    final search = {'find', 'sites', 'fonts', 'audience'}.contains(k);
    final failure =
        k == 'failure' || unit == 'cookieBad' || unit == 'webdavConflict';
    final confirm = switch (unit) {
      'phone-form' => '发送到电视',
      'web-pair' => '连接',
      'manual' when b.group == 'remote' => '核对设备',
      'sender' => '连接',
      'windows-install' => '安装预览',
      'auto' => '保存设置',
      'proxy' => '应用',
      'webdavConflict' => '重新测试',
      _ => k == 'login' ? '验证并保存' : null,
    };
    if (values['complete'] != null)
      return frame(
        ctx,
        utilityTitle,
        Center(
          child: SingleChildScrollView(
            primary: false,
            padding: const EdgeInsets.all(20),
            child: _ru64Card(
              t64,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 28,
                ),
                child: _ru64EmptyState(
                  t64,
                  icon: Icons.task_alt_rounded,
                  tone: t64.success,
                  title: values['complete'],
                  action: TextButton(
                    onPressed: () => fire('back'),
                    child: const Text('返回'),
                  ),
                ),
              ),
            ),
          ),
        ),
        dock: false,
      );
    final items = <Widget>[];
    final head = <Widget>[];
    final group = switch (k) {
      'login' || 'accounts' => '平台账号',
      'proxy' => '网络设置',
      'editor' || 'browser' || 'manual' => unit == 'auto' ? 'WebDAV' : '设备连接',
      'system' => '系统设置预览',
      'journal' => '本地记录',
      'failure' => '恢复操作',
      'install' => '安装选项',
      'audience' => '平台',
      'success' || 'read' => '后续操作',
      'sites' => '直播平台',
      'server' => '云端连接',
      'hud' || 'pip' => '画面信息',
      'fonts' || 'type' => '字体与阅读',
      'wall' || 'contrast' => '背景与对比度',
      'help' => '使用步骤',
      'find' => unit == 'config' ? '仅供查看' : '软件组件',
      _ => '显示设置',
    };
    if (search)
      head.add(
        taskSearch(
          k == 'sites' || k == 'audience'
              ? '搜索平台'
              : k == 'fonts'
              ? '搜索字体'
              : unit == 'config'
              ? '查找配置项'
              : '搜索组件',
        ),
      );
    if ({
      'cards',
      'wall',
      'hud',
      'pip',
      'type',
      'loaders',
      'contrast',
      'motion',
      'fonts',
      'templates',
    }.contains(k)) {
      head.add(_ru64SectionTitle(t64, '效果预览'));
      head.add(appearanceDemo(ctx));
    } else if (!search) {
      final icon = switch (k) {
        'success' => Icons.check_circle_outline_rounded,
        'journal' => Icons.history_rounded,
        'login' || 'accounts' => Icons.person_outline_rounded,
        'system' => AstraIcons.prefs,
        'install' => Icons.desktop_windows_outlined,
        'read' => Icons.chat_bubble_outline_rounded,
        'settings' || 'manual' || 'browser' => Icons.devices_rounded,
        _ => Icons.cloud_outlined,
      };
      final info = switch (k) {
        'login' => '仅用于查看登录步骤',
        'journal' => unit == 'journal' ? '已暂停记录' : '本周 · 0 条记录',
        'system' => '系统界面示意，开关仅在本预览生效',
        'read' => '来自客厅电视',
        'success' => '发送成功',
        'failure' => unit == 'failure' ? '启动遇到问题' : '请求已结束',
        'help' => '本机与云端备份',
        'browser' => '客厅电视 · 本地演示',
        _ => b.title,
      };
      final heroTone = failure
          ? t64.danger
          : k == 'success'
          ? t64.success
          : t64.accent;
      head.add(
        _ru64Group(
          ctx,
          borderColor: failure || k == 'success'
              ? heroTone.withValues(alpha: t64.isDark ? 0.42 : 0.28)
              : t64.cardHairline,
          children: [
            ListTile(
              leading: _ru64IconWell(
                t64,
                failure ? Icons.error_outline_rounded : icon,
                color: heroTone,
                size: 38,
                iconSize: 20,
                radius: 11,
              ),
              title: _ru64TabularTxt(
                info,
                bold: true,
                size: 15,
                color: t64.ink,
                lines: 2,
              ),
              subtitle: advice.isNotEmpty && !form
                  ? Text(
                      advice,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.5,
                        color: t64.inkMuted,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      );
    }
    if (form) {
      if (k == 'proxy') {
        if (advice.isNotEmpty) items.add(helpU(advice));
        items.add(
          _ru64Group(
            ctx,
            children: [
              for (final w in formU(includeHelp: false))
                w is Padding ? Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: w) : w,
            ],
          ),
        );
        items.add(_ru64SectionTitle(t64, '内置代理引擎'));
        items.add(
          _ru64Group(
            ctx,
            children: [
              actionU(
                '内置代理订阅与分流',
                Icons.hub_outlined,
                sub: 'sing-box 1.13 订阅导入、测速与按平台分流',
                onTap: () => fire('proxy.hub'),
              ),
            ],
          ),
        );
      } else {
        items.addAll(formU());
      }
    } else {
      final results = <Widget>[];
      for (final (i, r) in b.items.indexed) {
        if (search &&
            !r.toLowerCase().contains(historySearch.text.trim().toLowerCase()))
          continue;
        if (k == 'type' && r.contains('=') ||
            k == 'pip' && r.contains('=') ||
            k == 'wall' && r.contains('=')) {
          final name = r.split('=').first,
              initial = num.parse(r.split('=').last);
          final storageKey = k == 'pip' ? _pipStorageKey64(name) : name;
          final low = k == 'type'
              ? 10.0
              : k == 'pip' && name == '不透明度'
              ? 10.0
              : k == 'pip' && name == '速度'
              ? 20.0
              : k == 'pip' && name == '字号'
              ? 8.0
              : 0.0;
          final hi = k == 'type'
              ? 34.0
              : k == 'pip' && name == '速度'
              ? 400.0
              : k == 'pip' && name == '字号'
              ? 24.0
              : k == 'pip' && name == '行距'
              ? 24.0
              : name == '速度'
              ? 160.0
              : 100.0;
          final step = k == 'pip' && name == '不透明度'
              ? 5.0
              : k == 'pip' && name == '字号'
              ? 0.5
              : 1.0;
          final num rawVal = readSetting64(storageKey, initial) as num;
          final double v = rawVal.toDouble().clamp(low, hi);
          final num displayVal = step < 1
              ? (v * 2).round() / 2
              : (low + ((v - low) / step).round() * step).round();
          results.add(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                children: [
                  SizedBox(
                    width: 72,
                    child: txt(name, color: t64.ink, lines: 2),
                  ),
                  Expanded(
                    child: Slider(
                      value: v,
                      min: low,
                      max: hi,
                      divisions: ((hi - low) / step).round(),
                      onChanged: (val) => update(() {
                        final quantized = step < 1
                            ? (val * 2).round() / 2
                            : (low + ((val - low) / step).round() * step)
                                  .round();
                        writeSetting64(storageKey, quantized);
                        values.remove('problem');
                      }),
                    ),
                  ),
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.accentSoft,
                      shape: SurfaceScale64.squircle(8),
                    ),
                    child: SizedBox(
                      width: 56,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: _ru64TabularTxt(
                          utilitySliderValueLabel64(k, name, displayVal),
                          size: 11.5,
                          bold: true,
                          color: t64.onAccentSoft,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        } else if (k == 'loaders') {
          final selected = (values['effect'] ?? 0) == i;
          results.add(
            actionU(
              r,
              Icons.animation_rounded,
              leading: loaderU(i, 22),
              onTap: () => setU('effect', i),
              trailing: selected
                  ? Icon(Icons.check_rounded, color: t64.accent)
                  : const SizedBox.shrink(),
            ),
          );
        } else if (k == 'contrast' || k == 'templates' && i < 3) {
          results.add(
            actionU(
              r,
              Icons.tonality_outlined,
              onTap: () => setU('contrast', i),
              trailing: (values['contrast'] ?? 1) == i
                  ? Icon(Icons.check_rounded, color: t64.accent)
                  : const SizedBox.shrink(),
            ),
          );
        } else if (k == 'audience') {
          final isHeat = {'斗鱼', '虎牙', '网易CC'}.contains(r);
          final isUnknown = {'哔哩哔哩', 'YY'}.contains(r);
          results.add(
            actionU(
              r,
              Icons.groups_outlined,
              sub: isUnknown
                  ? '按平台返回字段显示，缺数时隐藏'
                  : isHeat
                  ? '热度指标，和实际人数分别标记'
                  : '观看信息按来源标注',
              leading: optionMark('setting.prefer_platform', {}, r),
              onTap: () => taskHint('各平台的热度不可直接比较'),
            ),
          );
        } else if (k == 'find') {
          if (unit == 'config') {
            final pair = r.split(':');
            results.add(
              ListTile(
                title: Text(
                  pair.first,
                  style: TextStyle(color: t64.ink, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  pair.skip(1).join(':'),
                  style: TextStyle(
                    color: t64.inkMuted,
                    fontFeatures: _Ru64Optical._ru64Tabular,
                  ),
                ),
              ),
            );
          } else
            results.add(
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(r),
                children: [helpU('组件许可摘要 · 本地演示页，完整授权内容以发布包内声明为准。')],
              ),
            );
        } else if (k == 'accounts' && i < 2) {
          results.add(
            actionU(
              r,
              Icons.person_rounded,
              leading: face(i),
              sub: (values['user'] ?? 0) == i ? '当前使用' : '切换账号',
              onTap: () => setU('user', i),
            ),
          );
        } else if (k == 'help' && i < 3) {
          results.add(
            ListTile(
              leading: SizedBox(
                width: 28,
                height: 28,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: t64.accentSoft,
                    shape: SurfaceScale64.squircle(9),
                  ),
                  child: Center(
                    child: _ru64TabularTxt(
                      '${i + 1}',
                      size: 13,
                      bold: true,
                      color: t64.onAccentSoft,
                    ),
                  ),
                ),
              ),
              title: Text(
                r,
                style: TextStyle(color: t64.ink, fontWeight: FontWeight.w500),
              ),
              subtitle: Text(
                ['开启服务端的 WebDAV 功能。', '核对服务器地址和账号。', '先测试连接，再选择需要备份的资料。'][i],
                style: TextStyle(color: t64.inkMuted),
              ),
            ),
          );
        } else if (r == '文字滚动>不滚动' || r == '卡片样式>标准' || r == '显示位置>左上角') {
          final choices = r.startsWith('文字')
              ? ['不滚动', '主播名', '时长']
              : r.startsWith('卡片')
              ? ['标准', '紧凑']
              : ['左上角', '右上角'];
          final int x = values[r] ?? 0;
          final label = r.split('>').first;
          results.add(
            actionU(
              label,
              utilityOptionIcon64(label),
              sub: choices[x],
              onTap: () => setU(r, (x + 1) % choices.length),
            ),
          );
        } else {
          if (k == 'pip' && r == '恢复默认') {
            results.add(optionU('小窗显示实时字幕+', i));
            results.add(optionU('小窗弹幕实时翻译-', i));
          }
          results.add(optionU(r, i));
        }
      }
      items.add(
        results.isEmpty
            ? helpU('没有匹配项')
            : _ru64Group(ctx, children: results),
      );
      if (k == 'journal')
        items.addAll([
          _ru64SectionTitle(t64, '观看明细'),
          _ru64Group(
            ctx,
            children: [
              if (unit == 'journalRange')
                actionU(
                  '扩大日期范围',
                  Icons.date_range_outlined,
                  onTap: () => fire('route.WatchJournal'),
                )
              else
                actionU(
                  '上次观看 · 雪山之巅',
                  Icons.history_rounded,
                  onTap: () => fire('route.History'),
                ),
            ],
          ),
        ]);
      if (k == 'loaders')
        items.addAll([
          _ru64SectionTitle(t64, '动画外观'),
          _ru64Group(
            ctx,
            children: [
              actionU(
                '动画颜色',
                Icons.palette_outlined,
                onTap: () => fire('ui.settings.loader-color'),
              ),
              actionU(
                '恢复默认',
                Icons.restart_alt_rounded,
                onTap: () => fire('ui.settings.loader-reset'),
              ),
            ],
          ),
        ]);
    }
    return taskPage(ctx, utilityTitle, head, [
      _ru64SectionTitle(t64, group),
      ...items,
      if (values['hint'] != null || values['problem'] != null) feedbackLine(),
      if (confirm != null)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              shape: SurfaceScale64.squircle(SurfaceScale64.control),
            ),
            onPressed: () => submitUtility(confirm),
            child: Text(confirm),
          ),
        ),
    ], fixed: true);
  }

  Widget loaderU(int i, double size) {
    final t64 = _ru64Tokens();
    const icons = [
      Icons.donut_large_rounded,
      Icons.more_horiz_rounded,
      Icons.graphic_eq_rounded,
      Icons.rotate_right_rounded,
      Icons.wifi_tethering_rounded,
      Icons.grain_rounded,
      Icons.signal_cellular_alt_rounded,
      Icons.favorite_border_rounded,
    ];
    return Icon(icons[i], color: t64.accent, size: size);
  }

  Widget appearanceDemo(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final k = unit == 'hud' ? 'hud' : b.kind;
    if (k == 'cards')
      return LayoutBuilder(
        builder: (ctx, box) {
          final compact = values['卡片样式>标准'] == 1;
          final width = math.min(box.maxWidth, compact ? 201.0 : 316.0);
          return Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: width,
              height: width * 9 / 16 + 73,
              child: channelCard(
                ctx,
                0,
                false,
                false,
                73,
                width,
                preview: (
                  avatar: true,
                  anchor: true,
                  duration: values['显示已播时长-'] == true,
                  marquee: values['文字滚动>不滚动'] == 1,
                  platform: true,
                  badge: true,
                  replay: false,
                  radius: compact ? 10.0 : 16.0,
                ),
              ),
            ),
          );
        },
      );
    if (k == 'type' || k == 'fonts') {
      return _ru64Card(
        t64,
        radius: SurfaceScale64.card,
        elevated: true,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, p) in ['大标题', '标题', '大正文', '正文', '辅助文字'].indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    [
                      '纯粹直播',
                      '风起雪山，等日照金山',
                      '早安，今天一起看直播',
                      '试试调节字号和阅读间距',
                      '阿岚在路上 · 18.6 万',
                    ][i],
                    style: TextStyle(
                      fontSize: (values[p] ?? [20, 15, 14, 13, 12][i])
                          .toDouble(),
                      fontWeight: i < 2 ? FontWeight.w700 : FontWeight.w400,
                      color: i == 4 ? t64.inkMuted : t64.ink,
                      fontFeatures: i == 4 ? _Ru64Optical._ru64Tabular : null,
                    ),
                  ),
                ),
              if (k == 'fonts') helpU('字体选择示意 · 预览使用工作台已装字体'),
            ],
          ),
        ),
      );
    }
    if (k == 'loaders')
      return _ru64Card(
        t64,
        radius: SurfaceScale64.card,
        color: t64.surfaceSecondary,
        child: SizedBox(
          height: 112,
          child: Center(child: loaderU(values['effect'] ?? 0, 44)),
        ),
      );
    if (k == 'contrast') {
      final int c = values['contrast'] ?? 1;
      return Material(
        shape: SurfaceScale64.squircle(
          SurfaceScale64.card,
          side: BorderSide(
            color: c == 0 ? const Color(0xFFE2E6EE) : const Color(0xFF282E3D),
            width: 0.85,
          ),
        ),
        color: [Colors.white, const Color(0xFF151922), Colors.black][c],
        child: ListTile(
          leading: Icon(
            Icons.visibility_outlined,
            color: c == 0 ? const Color(0xFF1E56C5) : const Color(0xFF82B3FF),
          ),
          title: txt(
            '画面与文字',
            color: c == 0 ? const Color(0xFF0D1117) : const Color(0xFFF4F6FA),
            bold: true,
          ),
          subtitle: txt(
            '风起雪山，等日照金山',
            color: c == 0 ? const Color(0xFF5A6577) : const Color(0xFFAEB8C9),
          ),
        ),
      );
    }
    if (k == 'motion')
      return _ru64Group(
        ctx,
        children: [
          ListTile(
            leading: _ru64IconWell(
              t64,
              Icons.animation_rounded,
              size: 36,
              iconSize: 19,
              radius: 10,
            ),
            title: Text(
              values['减少动态效果+'] == false && !widget.reduce
                  ? '标准过渡'
                  : '减少动态 · 静态反馈',
              style: TextStyle(color: t64.ink, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      );
    return miniScene(
      k == 'wall'
          ? '关注      热门      分区      录制'
          : k == 'templates'
          ? '弹幕覆盖 · ' + b.items[values['contrast'] ?? 1]
          : k == 'pip'
          ? '画中画'
          : values['显示时钟+'] == false
          ? '播放信息'
          : '09:41',
      k == 'hud'
          ? values['显示网速-'] == true
                ? '2.4 MB/s'
                : ''
          : k == 'wall'
          ? ''
          : k == 'pip' && readSetting64('setting.pip_danmaku', true) == false
          ? ''
          : '今天的雪山好美',
    );
  }

  Widget miniScene(String label, String text, {bool rec = false}) {
    final t64 = _ru64Tokens();
    final wall = b.kind == 'wall', pip = b.kind == 'pip';
    final right = values['显示位置>左上角'] == 1;
    final int dim =
        (readSetting64('遮罩强度', unit == 'wallpaperPane' ? 65 : 70) as num)
            .round();
    return _ru64Card(
      t64,
      radius: SurfaceScale64.card,
      color: Colors.black,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            photo(0),
            ColoredBox(
              color: Colors.black.withValues(alpha: wall ? dim / 100 : .20),
            ),
            Align(
              alignment: wall
                  ? Alignment.bottomCenter
                  : right
                  ? Alignment.topRight
                  : Alignment.topLeft,
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: wall
                    ? DecoratedBox(
                        decoration: ShapeDecoration(
                          color: t64.surface.withValues(alpha: 0.94),
                          shape: SurfaceScale64.squircle(
                            14,
                            side: BorderSide(
                              color: t64.cardHairline,
                              width: t64.borderWidth,
                            ),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: _ru64TabularTxt(
                            label,
                            size: 12.5,
                            color: t64.accent,
                            bold: true,
                          ),
                        ),
                      )
                    : _ru64VideoGlass(
                        t64,
                        radius: 12,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (rec) ...[
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: t64.liveDot,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: _ru64TabularTxt(
                                label,
                                size: 12.5,
                                color: Colors.white,
                                bold: true,
                              ),
                            ),
                            if (unit == 'hud') ...[
                              const SizedBox(width: 6),
                              const RotatedBox(
                                quarterTurns: 1,
                                child: Icon(
                                  Icons.battery_full_rounded,
                                  size: 15,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
              ),
            ),
            if (text.isNotEmpty)
              Center(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: pip
                        ? (readSetting64('setting.pip_size', 12) as num)
                              .clamp(10, 32)
                              .toDouble()
                        : 15,
                    color: Colors.white.withValues(
                      alpha: pip
                          ? ((readSetting64('setting.pip_opacity', 90) as num)
                                    .clamp(10, 100) /
                                100)
                          : 1.0,
                    ),
                    fontWeight: FontWeight.bold,
                    fontFeatures: _Ru64Optical._ru64Tabular,
                    shadows: const [Shadow(blurRadius: 4)],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
