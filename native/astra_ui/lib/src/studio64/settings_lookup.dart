part of 'framework.dart';

// Search has one directory. Every result either edits a local value or opens
// a specific route. Protected actions never become movable shortcuts.
const _lookupTags64 = <String, String>{
  'search.rec_default_quality': '画质 原画 quality',
  'search.rec_directory': '路径 保存位置 folder',
  'search.rec_danmaku': 'xml danmaku',
  'search.rec_pinyin_folder': 'pinyin',
  'search.iptv_epg_guide': 'epg 电视节目',
  'search.bg_pick_image': '壁纸 wallpaper',
  'search.card_show_avatar': '头像 房间封面',
  'search.card_text_scroll': '滚动 跑马灯',
  'search.hud_mode': 'hud 时间 网速',
  'search.video_block_list': '过滤 黑名单',
  'search.player_kernel_entry': '播放器 解码 mpv',
  'search.connect_lan_sync': '局域网 lan',
  'search.connect_screen_mirror': '投屏 mirror',
  'search.playback_remote': '遥控 remote',
  'search.pip_danmaku_entry': '画中画 pip',
  'search.account_bilibili': 'b站 bilibili',
  'search.account_xiaohongshu': 'xhs 小红书',
};

const _lookupLinks64 = <String, (String, String)>{
  'accounts': ('route.SettingsAccount', '管理各平台的登录状态与账号'),
  'rec_directory': ('ui.record.directory', '选择录制文件的保存位置'),
  'iptv_epg_guide': ('ui.iptv.guide', '选择节目单来源并匹配频道'),
  'bg_pick_image': ('ui.settings.background', '选择壁纸，预览界面与文字的可读性'),
  'bg_pick_color': ('ui.settings.background-color', '选择单色背景'),
  'font_import_local': ('ui.settings.fonts', '导入或管理本机字体'),
  'loading_color': ('ui.settings.loader-color', '调整加载指示器的颜色'),
  'card_presets': ('ui.settings.room-cards', '预览封面、标题及主播信息'),
  'hud_color': ('ui.settings.hud', '为不同画面设置文字颜色和对比度'),
  'player_kernel_entry': ('category.playback', '选择当前设备支持的播放与解码方式'),
  'pip_danmaku_entry': ('ui.settings.pip', '调整小窗内的弹幕显示'),
  'local_profile': ('ui.chat.nickname', '修改仅在本机显示的昵称'),
  'local_growth': ('route.LocalInteraction', '查看个人等级与本地成长记录'),
  'local_style': ('ui.chat.local-style', '预览本机消息的颜色与外观'),
  'local_phrases': ('ui.chat.phrase', '编辑本地发送栏中的快捷用语'),
  'local_packs': ('route.LocalInteraction', '查看已安装的平台体验资源'),
};
const _lookupSwitches64 = <String, (bool, String)>{
  'card_show_avatar': (true, '将头像放在主播名称之前'),
  'card_show_anchor': (true, '卡片下方保留主播身份'),
  'card_show_duration': (false, '优先保留主播名称，时长仅占一行'),
  'card_text_scroll': (false, '关闭时以省略号收尾，文字保持静止'),
  'card_show_platform': (true, '在封面左上角标明直播平台'),
  'card_show_audience': (true, '在封面显示平台提供的观看数据'),
  'card_show_replay': (true, '标明可以回放的直播间'),
  'hud_clock': (true, '在全屏播放信息中显示当前时间'),
  'hud_speed': (false, '显示当前直播流的接收速度'),
  'hud_separate': (false, '分别调整两项的显示位置和样式'),
  'local_enable': (true, '本地互动仅自己可见，不发送到平台'),
  'local_overlay': (true, '关闭后仅在消息列表中展示'),
  'local_badge': (true, '在本地昵称前显示平台身份'),
  'local_level': (true, '在本地昵称旁显示体验等级'),
  'local_replay': (false, '返回直播间时恢复本机消息'),
  'local_gift_fx': (true, '本机播放送礼动效，减少动态效果时会简化'),
};
const _lookupChoices64 = <String, (List<String>, String)>{
  'bg_fit': (['填充', '完整显示', '拉伸', '居中'], '决定图片与窗口比例不同时的裁剪方式'),
  'card_size': (['标准', '紧凑', '宽松'], '根据可用宽度调整卡片密度'),
  'card_layout': (['网格', '列表'], '选择房间列表的呈现方式'),
  'hud_mode': (['仅横屏全屏', '关闭', '全屏时显示'], '默认沿用系统状态栏，横屏全屏时补充信息'),
  'hud_position': (['左上', '右上', '左下', '右下'], '避让刘海、电池和播放控件'),
  'hud_font': (['跟随系统', '等宽数字'], '用于时间和实时网速'),
};
const _lookupScales64 = <String, (int, int, int, String, String)>{
  'bg_mask': (30, 0, 100, '%', '提高遮罩强度可以改善文字对比度'),
  'card_radius': (16, 0, 24, 'dp', '控制封面与卡片外沿的圆角'),
  'hud_size': (13, 10, 24, 'sp', '时间和网速的文字大小'),
  'font_size_body_small': (12, 10, 20, 'sp', '辅助说明 · 12 分钟前'),
  'font_size_body_medium': (14, 11, 24, 'sp', '正文 · 和你分享旅途的风景'),
  'font_size_body_large': (16, 12, 28, 'sp', '重点正文 · 欢迎来到直播间'),
  'font_size_title_medium': (16, 12, 28, 'sp', '卡片标题 · 海边的日落'),
  'font_size_title_large': (22, 16, 32, 'sp', '顶栏标题 · 我的关注'),
};

Map _lookupConfig64(String key, Map item) {
  if (key.startsWith('setting.')) {
    final origin = item['config'] as Map;
    final target = const {
      'setting.live_alert_tags': 'ui.home.alert-limit',
      'setting.overlay_permission': 'ui.system.android-float',
      'setting.room_switch_preferences': 'ui.room.switch-pref',
      'setting.background_guide_checks': 'ui.settings.background-guide',
      'setting.download_directory': 'ui.system.download-dir',
    }[key];
    if (target != null) return {...origin, 'kind': 'link', 'to': target};
    return origin;
  }
  final id = key.substring(7);
  final source = item['config'] as Map? ?? const {};
  final site = source['site'];
  final path = _accountPaths64[site];
  if (path != null &&
      path.isNotEmpty &&
      source['to'] == 'route.SettingsAccount') {
    return {
      ...source,
      'to': 'route.' + path,
      'help': '管理' + item['title'] + '账号',
    };
  }
  if (id == 'bg_clear') return {'kind': 'confirm', 'help': '移除自定义背景，恢复主题底色'};
  if (id == 'iptv_sync_sources')
    return {'kind': 'confirm', 'help': '刷新所有网络订阅，保留本地来源'};
  final link = _lookupLinks64[id];
  if (link != null)
    return {...source, 'kind': 'link', 'to': link.$1, 'help': link.$2};
  final toggle = _lookupSwitches64[id];
  if (toggle != null)
    return {
      'kind': 'toggle',
      'initial': toggle.$1,
      'help': toggle.$2,
      if (id.startsWith('local_') && id != 'local_enable')
        'needs': {'search.local_enable': true},
    };
  final choices = _lookupChoices64[id];
  if (choices != null)
    return {
      'kind': 'choice',
      'initial': choices.$1.first,
      'options': choices.$1,
      'help': choices.$2,
    };
  final scale = _lookupScales64[id];
  if (scale != null)
    return {
      'kind': 'slider',
      'initial': scale.$1,
      'low': scale.$2,
      'high': scale.$3,
      'step': 1,
      'unit': scale.$4,
      'help': scale.$5,
    };
  return source;
}

extension _SettingsLookup64 on _Frame {
  Widget lookupView(BuildContext context, Widget search, Map data, bool split) {
    final t64 = PureLiveTokens64.of(context);
    final key = b.id;
    final normal = key.startsWith('setting.');
    final apple = const {'ios', 'mac', 'ipad', 'iosland'}.contains(b.profile);
    final category = b.items.first;
    final section = b.items.elementAtOrNull(1) ?? category;
    final index = _options64.indexOf(category);
    final icon = _icons64[index];
    final siblings = <String>[
      for (final String k in data.keys)
        if (k != key &&
            k.startsWith(normal ? 'setting.' : 'search.') &&
            (data[k]['fields'] as List).first == category &&
            ((data[k]['fields'] as List).elementAtOrNull(1) ?? category) ==
                section)
          k,
    ];
    Map spec(String id) => _lookupConfig64(id, data[id] ?? b.record);
    dynamic current(String id) => readSetting64(id, spec(id)['initial']);
    final info = spec(key);
    // Display prerequisites in dependency order, including switches needed
    // by an intermediate control. Disabled children retain their value.
    final needs = <String, bool>{};
    final visiting = <String>{};
    void collect(String id) {
      if (!visiting.add(id)) return;
      for (final req in (spec(id)['needs'] as Map? ?? const {}).entries) {
        if (needs.containsKey(req.key)) continue;
        collect(req.key);
        needs[req.key] = req.value;
      }
    }

    collect(key);
    final related = siblings.where((id) {
      if (needs.containsKey(id) || id == 'search.accounts') return false;
      if (id == 'search.douyu_renew') return key == 'search.account_douyu';
      if (key == 'search.douyu_renew') return id == 'search.account_douyu';
      return true;
    }).toList();
    if (key == 'search.account_douyu' && related.remove('search.douyu_renew')) {
      related.insert(0, 'search.douyu_renew');
    }
    final ok = needs.keys.every((id) => current(id) == needs[id]);
    final kind = info['kind'];
    final title = apple ? info['appleTitle'] as String? ?? b.title : b.title;
    final defaultHelp = adaptSettingHelp64(
      key,
      (apple ? info['appleHelp'] as String? : null) ??
          info['help'] as String? ??
          '',
      desktop: b.desktop,
    );
    final value = current(key);
    final help = switch ((key, value)) {
      ('setting.portrait_display', '完整显示') => '保留完整画面，空白处留黑边',
      ('setting.portrait_display', '适度裁剪') => '比例接近屏幕时裁剪，差异较大时完整显示',
      ('setting.portrait_display', '铺满画面') => '等比放大至铺满屏幕，超出部分会被裁掉',
      _ => defaultHelp,
    };
    final site = normal ? null : info['site'];
    final done = values['done:' + key] == true;
    Widget caption(String label) =>
        txt(label, lines: 4, size: 13, color: t64.inkMuted);
    Widget shortcut(String id) {
      final record = data[id];
      final cfg = spec(id);
      final label = record['title'] as String;
      final flag = current(id);
      final sub = cfg['kind'] == 'toggle'
          ? (flag == true ? '开启' : '关闭')
          : cfg['kind'] == 'slider'
          ? flag.toString() + ' ' + cfg['unit']
          : flag is String
          ? flag
          : '';
      void run() => fire(id);
      final row = ListTile(
        onTap: run,
        leading: cfg['site'] != null ? siteMark(cfg['site']) : null,
        title: txt(label, lines: 2, size: 14, color: t64.ink),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            if (sub != '' && sub.length < 13)
              _s64TabText(sub, size: 12, color: t64.inkMuted),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 17, color: t64.inkSubtle),
          ],
        ),
      );
      return const {'confirm', 'status', 'radio'}.contains(cfg['kind']) ||
              id == 'setting.overlay_permission'
          ? row
          : individual('option:' + id, label, icon, run, row, words: true);
    }

    Widget prerequisite(String id) {
      final requirements = spec(id)['needs'] as Map? ?? const {};
      final enabled = requirements.keys.every(
        (k) => current(k) == requirements[k],
      );
      return SwitchListTile.adaptive(
        title: txt(data[id]['title'], lines: 2),
        value: current(id) == true,
        onChanged: enabled
            ? (checked) => update(() => writeSetting64(id, checked))
            : null,
      );
    }

    final landscape =
        b.height < 500 && b.width >= 700 && widget.fontScale * b.scale <= 1.35;
    Widget cardSample() {
      dynamic get(String name) => current('search.card_' + name);
      final replay = key == 'search.card_show_replay';
      final slim = get('layout') == '列表';
      final width = slim
          ? 368.0
          : switch (get('size')) {
              '紧凑' => 156.0,
              '宽松' => 234.0,
              _ => 188.0,
            };
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final lines = 40 * scale + 21;
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: LayoutBuilder(
              builder: (ctx, box) {
                final w = box.maxWidth;
                return SizedBox(
                  height: slim ? 38 + 51 * scale : w * 9 / 16 + lines,
                  child: channelCard(
                    ctx,
                    0,
                    slim,
                    false,
                    lines,
                    w,
                    preview: (
                      avatar: get('show_avatar') == true,
                      anchor: get('show_anchor') == true,
                      duration: get('show_duration') == true,
                      marquee: get('text_scroll') == true,
                      platform: get('show_platform') == true,
                      badge:
                          get(replay ? 'show_replay' : 'show_audience') == true,
                      replay: replay,
                      radius: (get('radius') as num).toDouble(),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    Widget result() {
      final warning = kind == 'confirm' && key != 'search.iptv_sync_sources';
      void toggle() => update(() => writeSetting64(key, value != true));
      void follow() => fire(info['to']);
      final editable = ok && (kind == 'toggle' || kind == 'link');
      final item = ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        onTap: !editable
            ? null
            : kind == 'toggle'
            ? toggle
            : follow,
        title: txt(title, size: 16, bold: true, lines: 3, color: t64.ink),
        subtitle: help.isEmpty
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 4),
                child: caption(help),
              ),
        trailing: switch (kind) {
          'link' when site != null => Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _s64Pill(
                context,
                value.toString(),
                bg: t64.surfaceSecondary,
                fg: t64.inkMuted,
                borderColor: t64.hairline,
                bold: false,
                fontSize: 11.5,
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: t64.inkSubtle),
            ],
          ),
          'toggle' => Switch.adaptive(
            value: value == true,
            onChanged: ok ? (_) => toggle() : null,
          ),
          'link' => Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: t64.inkSubtle,
          ),
          _ => null,
        },
      );
      return _s64Group(context, [
        for (final dep in needs.keys) prerequisite(dep),
        if (key.startsWith('search.card_') || key == 'setting.room_card')
          cardSample(),
        if (const {
          'setting.app_font',
          'setting.text_scale',
          'setting.font_sizes',
          'setting.liquid_glass',
          'setting.liquid_glass_frost',
          'setting.cross_spacing',
          'setting.main_spacing',
          'setting.video_fit',
          'setting.portrait_display',
        }.contains(key))
          lookSample(context, key, value, ok),
        if (kind == 'radio')
          Padding(
            padding: const EdgeInsets.all(14),
            child: txt('优先展示的观看指标', bold: true, size: 16, color: t64.ink),
          )
        else if (editable && key != 'setting.overlay_permission')
          individual(
            'option:' + key,
            title,
            icon,
            kind == 'toggle' ? toggle : follow,
            item,
            active: value == true,
            words: true,
          )
        else
          item,
        if (!ok)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: t64.surfaceSecondary,
                shape: SurfaceScale64.squircle(
                  10,
                  side: BorderSide(color: t64.hairline, width: 0.75),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: t64.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: caption(
                        normal
                            ? pendingHint(needs, current, data)
                            : '开启上方选项后即可调整',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (normal) ...specialSetting(context, key, info, data, value, ok),
        if (kind == 'choice' || kind == 'segments')
          for (final String option in info['options'])
            ListTile(
              minTileHeight: landscape ? 48 : null,
              enabled: ok,
              leading: optionMark(key, info, option),
              selected: value == option && ok,
              selectedTileColor: t64.accentSoft.withValues(alpha: 0.72),
              onTap: ok ? () => update(() => writeSetting64(key, option)) : null,
              title: txt(
                StudioVideoModes64.settingLabel(key, option),
                lines: 2,
                bold: value == option,
                color: !ok
                    ? t64.inkSubtle
                    : value == option
                    ? t64.onAccentSoft
                    : t64.ink,
              ),
              trailing: value == option
                  ? Icon(
                      Icons.check_rounded,
                      color: ok ? t64.accent : t64.inkSubtle,
                    )
                  : null,
            ),
        if (kind == 'slider')
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                if (key.startsWith('search.font_size_'))
                  txt(
                    '风起雪山，等日照金山',
                    size: (value as num).toDouble(),
                    lines: 2,
                    bold: key.contains('title_') || key.endsWith('body_large'),
                    color: t64.ink,
                  ),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: (value as num).toDouble(),
                        min: (info['low'] as num).toDouble(),
                        max: (info['high'] as num).toDouble(),
                        divisions:
                            ((info['high'] - info['low']) / info['step'])
                                .round(),
                        onChanged: ok
                            ? (v) => update(
                                () => writeSetting64(key, quantize(v, info)),
                              )
                            : null,
                      ),
                    ),
                    const SizedBox(width: 4),
                    _s64Pill(
                      context,
                      value.toString() + ' ' + info['unit'],
                      fontSize: 12.5,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: ok && value != info['initial']
                        ? () => update(() => removeSetting64(key))
                        : null,
                    child: const Text('恢复默认'),
                  ),
                ),
              ],
            ),
          ),
        if (kind == 'status' && !normal)
          ListTile(
            title: txt('录制目录', color: t64.ink),
            trailing: _s64TabText(value.toString(), color: t64.inkMuted),
            onTap: () => fire('ui.record.directory'),
          ),
        if (kind == 'confirm')
          Padding(
            padding: const EdgeInsets.all(12),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: warning ? t64.danger : t64.accent,
                side: BorderSide(
                  color: (warning ? t64.danger : t64.accent).withValues(
                    alpha: done ? 0.25 : 0.48,
                  ),
                  width: 1,
                ),
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
              ),
              icon: Icon(
                done
                    ? Icons.check_rounded
                    : warning
                    ? Icons.delete_outline_rounded
                    : Icons.refresh_rounded,
                size: 17,
              ),
              label: Text(done ? '演示已完成' : title),
              onPressed: done
                  ? null
                  : () => previewAction(
                      context,
                      title,
                      switch (key) {
                        'search.rec_clear_all' =>
                          '清空当前录制目录中的全部录制文件？此操作不可撤销。请先备份要保留的录制。',
                        'search.bg_clear' => '清除自定义背景后将恢复主题底色，原始图片会保留。',
                        'search.iptv_sync_sources' =>
                          '将重新获取全部网络订阅，保留手动添加的本地来源。',
                        _ => help + '。确定继续？',
                      },
                      normal
                          ? (key == 'setting.clear_cache' ? '清空' : '重置')
                          : key == 'search.rec_clear_all'
                          ? '清空'
                          : warning
                          ? '清除'
                          : '同步',
                      () {
                        for (final id in info['reset'] as List? ?? const []) {
                          removeSetting64(id.toString());
                        }
                        if (key == 'setting.pip_reset') {
                          for (final id in _pipSettings64) {
                            removeSetting64(id);
                          }
                        }
                        values['done:' + key] = true;
                      },
                      destructive: warning,
                    ),
            ),
          ),
      ]);
    }

    Widget pathBar() => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: _s64Card(
        context,
        radius: 14,
        child: ListTile(
          dense: landscape,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: site == null
              ? DecoratedBox(
                  decoration: ShapeDecoration(
                    color: t64.accentSoft,
                    shape: SurfaceScale64.squircle(9),
                  ),
                  child: SizedBox.square(
                    dimension: 32,
                    child: Icon(icon, color: t64.accent, size: 18),
                  ),
                )
              : siteMark(site),
          title: txt(category, bold: true, size: 14.5, color: t64.ink),
          subtitle: category == section ? null : caption(section),
          trailing: Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: t64.inkSubtle,
          ),
          onTap: () => fire('category.' + _areas64[index]),
        ),
      ),
    );
    List<Widget> neighbours() => [
      if (related.isNotEmpty) ...[
        _s64Heading(
          context,
          info['site'] != null && key != 'search.account_douyu'
              ? '其他平台'
              : '相关设置',
        ),
        _s64Group(context, [for (final id in related) shortcut(id)]),
      ],
    ];
    Widget list(List<Widget> children) => ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(inset, 4, inset, 24),
      children: children,
    );
    if (landscape) {
      return frame(
        context,
        '设置搜索',
        Row(
          children: [
            SizedBox(
              width: b.width * .395,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(inset, 6, inset, 0),
                    child: search,
                  ),
                  Expanded(child: list([pathBar(), ...neighbours()])),
                ],
              ),
            ),
            VerticalDivider(width: 1, thickness: 0.75, color: t64.hairline),
            Expanded(child: list([result()])),
          ],
        ),
      );
    }
    if (b.tv && kind == 'toggle') {
      return tvSwitch(context, key, title, help, data);
    }
    final body = Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 8, inset, 4),
          child: search,
        ),
        Expanded(
          child: split
              ? Row(
                  children: [
                    SizedBox(
                      width: math.min(386, (b.width - 76) * .4),
                      child: list([
                        pathBar(),
                        _s64Group(context, [
                          ListTile(
                            selected: true,
                            selectedTileColor: t64.accentSoft,
                            leading: Icon(
                              Icons.search_rounded,
                              size: 19,
                              color: t64.accent,
                            ),
                            title: txt(
                              title,
                              lines: 3,
                              bold: true,
                              color: t64.onAccentSoft,
                            ),
                          ),
                        ]),
                        ...neighbours(),
                      ]),
                    ),
                    VerticalDivider(
                      width: 1,
                      thickness: 0.75,
                      color: t64.hairline,
                    ),
                    Expanded(
                      child: list([_s64Heading(context, section), result()]),
                    ),
                  ],
                )
              : list([pathBar(), result(), ...neighbours()]),
        ),
      ],
    );
    return frame(context, '设置搜索', body, nav: split);
  }
}
