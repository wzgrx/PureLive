part of 'framework.dart';

const _tvDestinations = {
  '外观与界面': 'ui.tv.appearance',
  '背景与壁纸': 'ui.tv.wallpaper',
  '界面模式': 'ui.tv.mode',
  '导航显示': 'ui.tv.menu-settings',
  '平台显示与排序': 'tv.route.SettingsHotAreas',
  'IPTV 设置': 'tv.shell.Iptv',
  '标签管理': 'tv.shell.SettingsTags',
  '播放偏好': 'ui.tv.playback',
  '录制设置': 'tv.shell.RecordSettings',
  '弹幕显示': 'ui.tv.danmaku-page',
  '屏蔽规则': 'ui.tv.room-shield',
  '本地互动': 'tv.shell.LocalInteraction',
  '平台账号': 'tv.shell.SettingsAccount',
  'WebDAV 云端备份': 'tv.shell.WebDavPage',
  '局域网设备同步': 'tv.shell.RemoteSync',
  '播放遥控': 'tv.shell.PlaybackRemote',
  '备份与恢复': 'tv.shell.Backup',
  '日志管理': 'tv.shell.Logs',
  '检查更新': 'tv.shell.VersionPage',
  '版本历史': 'tv.shell.VersionHistory',
  '关于': 'tv.shell.About',
  '在线更新': 'tv.shell.VersionPage',
  '本地弹幕样式': 'ui.tv.room-danmaku',
  '通过手机配置': 'ui.tv.phone-input',
  '电视实时字幕焦点设置': 'tv.issue362_caption_focus',
  '局域网翻译主机 (18765)': 'translation.companion_host',
  '离线模型与双语样式': 'translation.settings',
  '代理订阅与分流 (sing-box)': 'proxy.tv',
  '节点延迟测速': 'proxy.nodes',
  '局域网桥接地址': 'proxy.hub',
};
const _tvTasks = <String, (IconData, String, String)>{
  'Mine': (Icons.devices_rounded, '旧版云账号已停用', '通过本机备份或局域网迁移资料。原有平台账号分别管理。'),
  'SettingsHotAreas': (
    Icons.layers_outlined,
    '直播平台',
    '选中平台后可调整排序或隐藏。至少保留一个平台。',
  ),
  'SettingsAccount': (
    Icons.account_circle_outlined,
    '平台授权',
    '在对应平台单独管理登录。工作台只展示连接说明。',
  ),
  'SettingsTags': (
    Icons.label_outline_rounded,
    '关注分组',
    '为关注的房间添加分组，可单独重命名和调整顺序。',
  ),
  'WebDavPage': (Icons.cloud_outlined, '备份位置', '在电视上配置存储位置，或通过同一网络的手机输入。'),
  'RemoteSync': (Icons.sync_rounded, '设备连接', '先开启同步，再选择设备。账号信息默认不参与。'),
  'PlaybackRemote': (Icons.cast_rounded, '播放设备', '启动遥控接收，或选择附近的接收端。'),
  'Iptv': (Icons.live_tv_rounded, '频道来源', '节目单和播放列表可分别设置。'),
  'RecordSettings': (AstraIcons.rec, '录制偏好', '录制画质独立于当前播放画质。'),
  'LocalInteraction': (AstraIcons.dan, '本机可见', '仅在本机展示，关闭后保留上次的样式。'),
  'Backup': (
    Icons.folder_copy_outlined,
    '本地与设备备份',
    '导入前先核对范围。在此仅查看示例，不读写设备文件。',
  ),
  'Logs': (Icons.article_outlined, '本机诊断', '按级别和时间筛选，分享前检查隐私内容。'),
  'About': (Icons.info_outline_rounded, 'PureLive 6.4', '电视界面设计预览，版本状态使用本地示例。'),
  'VersionPage': (
    Icons.system_update_alt_rounded,
    '当前版本 6.4',
    '仅预览检查流程，应用和设备保持原状。',
  ),
  'VersionHistory': (Icons.history_rounded, '历史版本', '选择版本查看对应的更新摘要。'),
};
const _tvChoices = {
  '默认录制画质': _quality64,
  '单个文件上限': ['不限', '1 GB', '2 GB', '4 GB'],
  '记录级别': ['信息', '警告', '错误'],
  '筛选日志': ['全部级别', '信息', '警告', '错误'],
  '时间范围': ['今天', '最近 7 天', '最近 30 天'],
  '下载来源': ['GitHub', '手动选择'],
  '礼物预览平台': ['通用', '哔哩哔哩', '斗鱼', '虎牙'],
  '同步间隔': ['手动', '15 分钟', '1 小时', '每天'],
  '显示区域': ['25%', '50%', '75%', '100%'],
  '透明度': ['100%', '80%', '60%', '40%'],
  '画质': _quality64,
  '线路': _routes64,
};

extension _RemoteSettings on _Frame {
  Future<bool> tvConfirm(
    BuildContext ctx,
    String title,
    String detail,
    String verb,
  ) async {
    final t = _tv64Tokens;
    return await surface<bool>(
          ctx,
          PanelMode64.confirm,
          title,
          (c) => _tvKeys(
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _tv64IconEmblem(
                        t,
                        Icons.warning_amber_rounded,
                        size: 40,
                        iconSize: 22,
                        destructive: true,
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: _tv64Txt(
                          title,
                          size: 23,
                          bold: true,
                          color: t.ink,
                          lines: 2,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: SingleChildScrollView(
                      child: _tv64Txt(
                        detail,
                        size: 18,
                        lines: 8,
                        color: t.inkMuted,
                        tabular: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _tv64Divider(t),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      tvKey(
                        'safe',
                        '取消',
                        null,
                        () => Navigator.pop(c, false),
                        first: true,
                        active: true,
                        fixed: true,
                      ),
                      const SizedBox(width: 14),
                      tvKey(
                        'confirm',
                        verb,
                        null,
                        () => Navigator.pop(c, true),
                        destructive: true,
                        fixed: true,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          width: 520,
          height: b.scale > 1 ? 305 : 280,
        ) ??
        false;
  }

  Future<String?> tvText(
    BuildContext ctx,
    String title, {
    String initial = '',
  }) async {
    final t = _tv64Tokens;
    var changed = initial;
    return surface<String>(
      ctx,
      PanelMode64.input,
      title,
      (c) => _tvKeys(
        Padding(
          padding: const EdgeInsets.all(24),
          child: ListView(
            primary: false,
            children: [
              Row(
                children: [
                  _tv64IconEmblem(
                    t,
                    Icons.edit_rounded,
                    size: 38,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _tv64Txt(title, size: 22, bold: true, color: t.ink),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _tv64Divider(t),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: initial,
                autofocus: true,
                style: TextStyle(fontSize: 19, color: t.ink),
                cursorColor: t.accent,
                decoration: _tv64InputDecoration(t, hintText: '请输入' + title),
                onChanged: (s) => changed = s,
                onFieldSubmitted: (s) {
                  if (s.trim().isNotEmpty) Navigator.pop(c, s.trim());
                },
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  tvKey(
                    'cancel',
                    '取消',
                    null,
                    () => Navigator.pop(c),
                    fixed: true,
                  ),
                  const SizedBox(width: 12),
                  tvKey(
                    'save',
                    '保存',
                    null,
                    () {
                      if (changed.trim().isNotEmpty)
                        Navigator.pop(c, changed.trim());
                    },
                    fixed: true,
                    active: true,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      width: 544,
      height: b.scale > 1 ? 305 : 284,
    );
  }

  Widget tvPreferences(BuildContext ctx, bool home) {
    final t = _tv64Tokens;
    final page = b.id.split('.').last;
    final info =
        _tvTasks[page] ??
        (_tvMenuCategories[page] != null
            ? (
                _tvMenuCategories[page]!.$2,
                _tvMenuCategories[page]!.$1,
                _tvMenuCategories[page]!.$3.join(' · '),
              )
            : null);
    final category = values['category'] ?? 'appearance';
    final more = values['more'] ?? b.stage == 'scroll1';
    final currentKey = more ? 'additionalRows' : 'tv-rows';
    final items = List<String>.from(
      values[currentKey] ??
          (home
              ? _tvMenuCategories[category]!.$3
              : b.record['modes']?[more ? 'scroll1' : 'main']?['options'] ??
                    b.items),
    );
    final group = page == 'SettingsTags', platform = page == 'SettingsHotAreas';
    final navControl =
        page == 'menu-settings' ||
        b.artwork.contains('导航') ||
        b.title.contains('导航');
    final centerOptions = platform || navControl;
    final notes = values['detail'] as String?;
    final focusHintPill = Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: t.surfaceSecondary,
          shape: SurfaceScale64.squircle(
            10,
            side: BorderSide(color: t.cardHairline, width: t.borderWidth),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.gamepad_outlined,
                size: 16,
                color: t.accent,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _tv64Txt(
                  '按确定键操作 · 左右切栏不误触',
                  size: 13.5,
                  color: t.inkMuted,
                  lines: 1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final left = home
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  primary: false,
                  children: [
                    for (final entry in _tvMenuCategories.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 7),
                        child: tvKey(
                          'browse:' + entry.key,
                          entry.value.$1,
                          entry.value.$2,
                          () => update(() => values['category'] = entry.key),
                          active: entry.key == category,
                          wide: true,
                          first: entry.key == category,
                        ),
                      ),
                  ],
                ),
              ),
              focusHintPill,
            ],
          )
        : SingleChildScrollView(
            primary: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _tv64SquircleCard(
                  t: t,
                  radius: SurfaceScale64.card,
                  color: t.surface,
                  borderColor: t.cardHairline,
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _tv64IconEmblem(
                          t,
                          info?.$1 ?? Icons.tune_rounded,
                          size: 52,
                          iconSize: 27,
                        ),
                        const SizedBox(height: 16),
                        _tv64Txt(
                          info?.$2 ?? b.artwork,
                          bold: true,
                          size: 21,
                          color: t.ink,
                          lines: 2,
                          tabular: true,
                        ),
                        const SizedBox(height: 9),
                        _tv64Txt(
                          info?.$3 ?? b.title,
                          size: 16.5,
                          color: t.inkMuted,
                          lines: 5,
                        ),
                        if (notes != null) ...[
                          const SizedBox(height: 16),
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: t.accentSoft,
                              shape: SurfaceScale64.squircle(
                                SurfaceScale64.control,
                                side: BorderSide(
                                  color: t.accent.withValues(alpha: 0.36),
                                  width: t.borderWidth,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 13,
                                vertical: 10,
                              ),
                              child: _tv64Txt(
                                notes,
                                size: 16,
                                color: t.onAccentSoft,
                                lines: 6,
                                tabular: true,
                              ),
                            ),
                          ),
                        ],
                        focusHintPill,
                      ],
                    ),
                  ),
                ),
                if (b.record['modes']?['scroll1'] != null) ...[
                  const SizedBox(height: 12),
                  tvKey(
                    'tool:more',
                    more ? '首组选项' : '更多选项',
                    more ? Icons.expand_less : Icons.expand_more,
                    () => update(() {
                      values['more'] = !more;
                      values.remove('detail');
                    }),
                    wide: true,
                  ),
                ],
              ],
            ),
          );
    void explain(String s) => update(() => values['detail'] = s);
    Widget row(int i, String raw) {
      final parts = raw.split('='),
          title = parts.first,
          initial = parts.length > 1 ? parts.last : '';
      final toggle = const {'开', '关'}.contains(initial);
      final bool on = values['switch:' + title] ?? initial == '开';
      final list = _tvChoices[title];
      final int option =
          values['pref:' + title] ??
          (list != null ? math.max(0, list.indexOf(initial)) : 0);
      final bool hidden = values['hide:' + title] ?? false;
      final String? value = platform
          ? (hidden ? '已隐藏' : '显示')
          : list != null
          ? list[option]
          : initial.isEmpty
          ? null
          : initial;
      final risk = RegExp('清空|删除|退出应用|取消关注|移除|清除').hasMatch(title);
      final secret = RegExp('授权|登录|密钥|备份|导入|导出|接收端|密码|设备|手机|同步|服务器|Cookie')
          .hasMatch(title);
      Future<void> press() async {
        if (title == '返回') {
          fire('back');
          return;
        }
        if (toggle) {
          if (title.contains('Cookie')) {
            explain('示例中保持关闭，真实账号的同步需要单独确认。');
            return;
          }
          update(() => values['switch:' + title] = !on);
          return;
        }
        if (risk) {
          if (await tvConfirm(ctx, title, '仅清除当前工作台里的示例内容。设备上的记录会保留。', '清空')) {
            update(
              () => values[currentKey] = items
                  .where((r) => !r.startsWith(RegExp(r'\d{2}:')))
                  .toList(),
            );
            explain('示例日志已清空。');
          }
          return;
        }
        if (page == 'VersionPage' && title == '检查更新') {
          explain('检查完成 · 当前为 6.4 预览样本，未连接更新服务。');
          return;
        }
        if (list != null) {
          await tvPick(ctx, 'pref:' + title, title, list, initial: option);
          return;
        }
        if (b.id.startsWith('ui.tv.') && tvLink(title) != null) {
          fire(tvLink(title)!);
          return;
        }
        if (_tvDestinations.containsKey(title)) {
          fire(_tvDestinations[title]!);
          return;
        }
        if (group && title == '新建标签') {
          final name = await tvText(ctx, '分组名称');
          if (name == null) return;
          if (items.any((v) => v.split('=').first == name)) {
            explain('名称已存在');
            return;
          }
          update(() => values[currentKey] = items..insert(1, name + '=0 间'));
          return;
        }
        if (platform || group) {
          final basic = group && items.first == '新建标签' ? 1 : 0;
          final choices = [
            if (group) '重命名' else hidden ? '显示' : '隐藏',
            if (i > basic) '上移',
            if (i + 1 < items.length) '下移',
          ];
          final j = await shortChoice(ctx, title, choices, -1);
          if (j == null || !mounted) return;
          if (j == 0 && group) {
            final name = await tvText(ctx, '分组名称', initial: title);
            if (name == null) return;
            if (name != title && items.any((v) => v.split('=').first == name)) {
              explain('名称已存在');
              return;
            }
            items[i] = name + '=' + initial;
          } else if (j == 0) {
            if (!hidden &&
                items
                        .where(
                          (x) => values['hide:' + x.split('=').first] != true,
                        )
                        .length <=
                    1) {
              explain('请保留一个可见平台。');
              return;
            }
            update(() => values['hide:' + title] = !hidden);
            return;
          } else {
            final at = i + (choices[j] == '上移' ? -1 : 1);
            items.insert(at, items.removeAt(i));
          }
          update(() => values[currentKey] = items);
          return;
        }
        if (page == 'SettingsAccount') {
          explain(title + ' · 暂未连接。正式登录须在平台授权页完成。');
          return;
        }
        if (page == 'VersionHistory') {
          explain('版本 ' + title + ' · 仅保留目录样本，发行说明待核对。');
          return;
        }
        if (page == 'LocalInteraction' && ['本地昵称', '本地称号'].contains(title)) {
          final text = await tvText(ctx, title, initial: initial);
          if (text != null)
            update(() => values[currentKey] = items..[i] = title + '=' + text);
          return;
        }
        explain(
          title + ' · ' + (secret ? '实际连接和数据读写由客户端完成。' : '本页只演示布局，此操作待客户端接入。'),
        );
      }

      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: tvKey(
          'setting:' + title,
          title,
          risk
              ? Icons.delete_outline_rounded
              : toggle
              ? null
              : group
              ? Icons.label_outline_rounded
              : platform
              ? Icons.drag_handle_rounded
              : Icons.chevron_right_rounded,
          press,
          wide: true,
          first:
              !home && (b.id == 'detail.tvReturn' ? title == '录制设置' : i == 0),
          value: toggle ? null : value,
          toggle: toggle ? on : null,
          destructive: risk,
          fixed:
              risk ||
              secret ||
              group ||
              platform ||
              page == 'SettingsAccount' ||
              page == 'VersionHistory' ||
              title.contains(':'),
        ),
      );
    }

    Widget buildDirectTvRow(TvSettingRowSpec64 spec, {required bool first}) {
      final optKey = 'tv-opt:$category:${spec.id}';
      final on = values[optKey] is bool
          ? values[optKey] as bool
          : spec.initialBool;
      final choiceIdx = (values[optKey] is int
              ? (values[optKey] as int).clamp(
                  0,
                  math.max(0, spec.choices.length - 1),
                )
              : math.max(0, spec.choices.indexOf(spec.initialValue)))
          .toInt();
      final choiceText = spec.choices.isNotEmpty
          ? spec.choices[choiceIdx]
          : spec.initialValue;
      Future<void> invoke() async {
        switch (spec.kind) {
          case TvSettingKind64.toggle:
            update(() => values[optKey] = !on);
          case TvSettingKind64.choice:
            await tvPick(
              ctx,
              optKey,
              spec.title,
              spec.choices,
              initial: choiceIdx,
            );
          case TvSettingKind64.link:
            if (spec.route != null) fire(spec.route!);
        }
      }

      final swatch = spec.swatchColor == null
          ? null
          : switch (choiceText) {
              '海蓝' => const Color(0xFF2B6CE6),
              '靛青' => const Color(0xFF5B5CE6),
              '翡翠' => const Color(0xFF10B981),
              '琥珀' => const Color(0xFFF59E0B),
              _ => spec.swatchColor,
            };
      return _TvTarget(
        key: ValueKey('tv-direct-$category-${spec.id}'),
        first: false,
        radius: 10,
        invoke: invoke,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Row(
            children: [
              Icon(spec.icon, size: 22, color: t.accent),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _tv64Txt(
                      spec.title,
                      size: 18,
                      bold: true,
                      color: t.ink,
                      lines: 1,
                    ),
                    if (spec.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      _tv64Txt(
                        spec.subtitle,
                        size: 14,
                        color: t.inkMuted,
                        lines: 2,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              switch (spec.kind) {
                TvSettingKind64.toggle => _tv64TogglePill(t, on: on),
                TvSettingKind64.choice => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (swatch != null) ...[
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: swatch,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.45),
                            width: 1,
                          ),
                        ),
                        child: const SizedBox.square(dimension: 14),
                      ),
                      const SizedBox(width: 8),
                    ],
                    _tv64Txt(
                      choiceText,
                      size: 16,
                      bold: true,
                      color: t.inkMuted,
                      tabular: true,
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 20,
                      color: t.inkSubtle,
                    ),
                  ],
                ),
                TvSettingKind64.link => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (spec.initialValue.isNotEmpty) ...[
                      _tv64Badge(
                        t,
                        spec.initialValue,
                        accent: false,
                        fontSize: 13.5,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 22,
                      color: t.inkSubtle,
                    ),
                  ],
                ),
              },
            ],
          ),
        ),
      );
    }

    final tvGroups = tvDirectSettings64[category] ?? const [];
    final optionsList = home
        ? ListView(
            primary: false,
            key: ValueKey('tv-direct-$category'),
            children: [
              for (final (gIdx, grp) in tvGroups.indexed) ...[
                Padding(
                  padding: EdgeInsets.fromLTRB(6, gIdx == 0 ? 2 : 18, 6, 8),
                  child: _tv64Txt(
                    grp.title,
                    size: 15.5,
                    bold: true,
                    color: t.accent,
                  ),
                ),
                _tv64SquircleCard(
                  t: t,
                  radius: SurfaceScale64.card,
                  color: t.surface,
                  borderColor: t.cardHairline,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (rIdx, spec) in grp.rows.indexed) ...[
                        if (rIdx > 0)
                          Divider(
                            height: 0.75,
                            thickness: 0.75,
                            indent: 56,
                            endIndent: 18,
                            color: t.hairline.withValues(alpha: 0.72),
                          ),
                        buildDirectTvRow(spec, first: gIdx == 0 && rIdx == 0),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          )
        : ListView(
            primary: false,
            key: ValueKey(category),
            children: [for (final (i, item) in items.indexed) row(i, item)],
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: home ? b.width * .216 : b.width * .23, child: left),
        const SizedBox(width: 24),
        Expanded(
          child: centerOptions
              ? Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: b.width >= 1400 ? 780 : 680,
                    ),
                    child: optionsList,
                  ),
                )
              : optionsList,
        ),
      ],
    );
  }
}
