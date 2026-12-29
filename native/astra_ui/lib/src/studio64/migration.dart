part of 'framework.dart';

extension _AccountMigration64 on _Frame {
  Widget migration(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final login = b.id == 'route.SignIn', manage = b.id == 'route.UserManage';
    final short = b.height < 470;
    final hero = _ru64Card(
      t64,
      radius: SurfaceScale64.card,
      color: t64.accentSoft,
      borderColor: t64.accent.withValues(alpha: t64.isDark ? 0.36 : 0.24),
      elevated: true,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _ru64IconWell(
                  t64,
                  Icons.cloud_off_outlined,
                  color: t64.accent,
                  size: 40,
                  iconSize: 21,
                  radius: 11,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: txt(
                    '旧版云账号服务已停用',
                    size: 16,
                    bold: true,
                    color: t64.ink,
                    lines: 2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              login
                  ? '使用 PureLive 无需登录。\n要登录直播平台，请打开「平台账号」。'
                  : manage
                  ? '关注和偏好保存在本机。\n平台账号可单独登录或退出。'
                  : '关注、观看历史与偏好保存在本机。你可以自行备份，或在自己的设备之间同步。',
              style: TextStyle(height: 1.58, fontSize: 14, color: t64.ink),
            ),
            const SizedBox(height: 8),
            Text(
              '云端数据不会自动迁入。请先用旧版导出，\n再从「本地备份」恢复。',
              style: TextStyle(
                color: t64.inkMuted,
                fontSize: 13,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
    Widget account() => zoneHost(
      2,
      _ru64Group(
        context,
        children: [
          setting(
            '平台账号',
            icon: Icons.person_outline_rounded,
            hint: '管理哔哩哔哩、斗鱼等平台的登录状态',
            to: 'route.SettingsAccount',
          ),
        ],
      ),
    );
    final transfers = zoneHost(
      1,
      _ru64Group(
        context,
        children: [
          setting(
            '本地备份',
            icon: Icons.folder_open_rounded,
            hint: '导出本机数据，或从文件恢复',
            to: 'route.Backup',
          ),
          setting(
            '设备同步',
            icon: Icons.sync_rounded,
            hint: '在同一网络内传输数据',
            to: 'route.RemoteSync',
          ),
          setting(
            'WebDAV',
            icon: Icons.cloud_outlined,
            hint: '使用自己的存储空间',
            to: 'route.WebDavPage',
          ),
        ],
      ),
    );
    final intro = [
      hero,
      if (login || b.wide || short) ...[
        _ru64SectionTitle(t64, '直播平台'),
        account(),
      ],
    ];
    final actions = [
      _ru64SectionTitle(t64, '数据迁移'),
      transfers,
      if (!login && !b.wide && !short) ...[
        _ru64SectionTitle(t64, '直播平台'),
        account(),
      ],
    ];
    Widget pane(List<Widget> list) => ListView(
      primary: false,
      padding: EdgeInsets.fromLTRB(inset, 14, inset, 24),
      children: list,
    );
    return frame(
      context,
      login
          ? '登录说明'
          : manage
          ? '本机资料'
          : '云端账号',
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: b.width >= 690 && (b.wide || short)
              ? Row(
                  children: [
                    Expanded(child: pane(intro)),
                    Expanded(child: pane(actions)),
                  ],
                )
              : pane([...intro, ...actions]),
        ),
      ),
      dock: !b.protected,
      hasToolRegion: true,
    );
  }

  Widget followBatch(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    const example =
        'https://live.bilibili.com/12345\nhttps://www.douyu.com/6789\nhttps://www.huya.com/1478';
    if (b.stage.startsWith('scroll') && values['seeded'] == null) {
      values['seeded'] = true;
      importField.text = example;
    }
    final String source = importField.text.trim();
    final List<String> input = source
        .split(RegExp(r'[\s,，]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final platform = values['importPlatform'] as int? ?? -1;
    final rawPrefix = importPrefix.text.trim();
    final prefix = rawPrefix.endsWith('/') ? rawPrefix : '$rawPrefix/';
    final prefixSite = rawPrefix.isEmpty ? null : _directRoom('${prefix}2468');
    final invalidPrefix =
        rawPrefix.isNotEmpty &&
        (prefixSite == null ||
            prefixSite.$2 != '2468' ||
            rawPrefix.contains('?') ||
            rawPrefix.contains('#') ||
            Uri.tryParse(
                  rawPrefix.contains('://') ? rawPrefix : 'https://$rawPrefix',
                )?.pathSegments.where((e) => e.isNotEmpty).isNotEmpty !=
                false);
    final found = <String, (int, String)>{};
    final bareId = RegExp(r'^[0-9]{1,20}$');
    var invalid = 0;
    for (final s in input) {
      final site = invalidPrefix ? -1 : prefixSite?.$1 ?? platform;
      final target = (bareId.hasMatch(s) && site >= 0)
          ? (site, s)
          : _directRoom(s);
      if (target == null) {
        invalid++;
        continue;
      }
      found['${target.$1}/${target.$2}'] = target;
    }
    final Set<String> excluded = values['excluded'] ??= <String>{};
    final int selected = found.keys
        .where((id) => !excluded.contains(id))
        .length;
    final duplicate = input.length - found.length - invalid;
    void reset() {
      excluded.clear();
      values.remove('importDone');
    }

    void exampleText(bool clear) => update(() {
      importField.text = clear ? '' : example;
      reset();
    });
    Future<void> chooseSite() async {
      final index = await shortChoice(context, '房号所属平台', [
        '仅识别完整链接',
        ..._platformTitles,
      ], platform + 1);
      if (!mounted || index == null) return;
      update(() {
        values['importPlatform'] = index - 1;
        importPrefix.clear();
        reset();
      });
    }

    Future<void> fileSample() => previewAction(
      context,
      '从文件导入',
      'Studio 使用本地示例清单，演示文本或 JSON 导入后的选择范围。将替换当前输入，不会读取你的文件。',
      '载入示例',
      () {
        importField.text = '$example\nhttps://www.douyu.com/6789\n房号待补';
        reset();
      },
    );
    final primary = <Widget>[
      _ru64SectionTitle(t64, '直播间链接或房号'),
      TextField(
        key: const ValueKey('batch-input'),
        controller: importField,
        minLines: b.height < 470 ? 2 : 3,
        maxLines: 5,
        maxLength: 3200,
        style: TextStyle(
          fontSize: 14,
          color: t64.ink,
          fontFeatures: _Ru64Optical._ru64Tabular,
        ),
        onChanged: (_) => update(reset),
        decoration: _ru64InputDecoration(
          t64,
          hintText: '每行粘贴一个直播间链接或房号',
          hintMaxLines: 2,
          radius: SurfaceScale64.card,
          fillColor: t64.surface,
        ),
      ),
      const SizedBox(height: 2),
      Wrap(
        spacing: 8,
        children: [
          individual(
            'command:example',
            '填入示例',
            Icons.playlist_add_rounded,
            () => exampleText(false),
            TextButton.icon(
              style: TextButton.styleFrom(
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
              onPressed: () => exampleText(false),
              icon: const Icon(Icons.playlist_add_rounded),
              label: const Text('填入示例'),
            ),
          ),
          individual(
            'command:importFile',
            '从文件导入',
            Icons.file_open_outlined,
            fileSample,
            TextButton.icon(
              style: TextButton.styleFrom(
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
              onPressed: fileSample,
              icon: const Icon(Icons.file_open_outlined, size: 19),
              label: const Text('从文件导入'),
            ),
          ),
          if (input.isNotEmpty)
            if (b.width < 360)
              IconButton(
                key: const ValueKey('batch-clear'),
                tooltip: '清空输入',
                icon: Icon(Icons.clear_rounded, size: 19, color: t64.inkMuted),
                onPressed: () => exampleText(true),
              )
            else
              TextButton(
                key: const ValueKey('batch-clear'),
                style: TextButton.styleFrom(
                  shape: SurfaceScale64.squircle(SurfaceScale64.control),
                ),
                onPressed: () => exampleText(true),
                child: const Text('清空'),
              ),
        ],
      ),
      const SizedBox(height: 4),
      _ru64Group(
        context,
        children: [
          ListTile(
            key: const ValueKey('batch-platform'),
            onTap: chooseSite,
            leading: platform < 0 && prefixSite == null
                ? Icon(Icons.public_rounded, color: t64.accent)
                : mark(prefixSite?.$1 ?? platform, 23),
            title: txt('房号所属平台', bold: true, color: t64.ink),
            subtitle: Text(
              invalidPrefix
                  ? '请检查链接前缀'
                  : prefixSite != null
                  ? '${_platformTitles[prefixSite.$1]} · 来自前缀'
                  : platform >= 0
                  ? _platformTitles[platform]
                  : '仅识别完整链接',
              style: TextStyle(color: invalidPrefix ? t64.danger : t64.inkMuted),
            ),
            trailing: Icon(
              Icons.expand_more_rounded,
              color: t64.inkSubtle,
            ),
          ),
          ListTile(
            onTap: () => update(() {
              values['prefixOpen'] = values['prefixOpen'] != true;
            }),
            key: const ValueKey('batch-advanced'),
            leading: Icon(Icons.link_rounded, color: t64.accent),
            title: txt('链接前缀', bold: true, color: t64.ink),
            subtitle: Text(
              rawPrefix.isEmpty ? '可选，仅用于纯数字房号' : rawPrefix,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t64.inkMuted),
            ),
            trailing: Icon(
              values['prefixOpen'] == true
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              color: t64.inkSubtle,
            ),
          ),
          if (values['prefixOpen'] == true)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
              child: TextField(
                key: const ValueKey('batch-prefix'),
                controller: importPrefix,
                onChanged: (_) => update(reset),
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                style: TextStyle(fontSize: 14, color: t64.ink),
                decoration: _ru64InputDecoration(
                  t64,
                  hintText: 'https://www.huya.com/',
                  errorText: invalidPrefix ? '请填写直播平台根地址' : null,
                  fillColor: t64.surfaceSecondary,
                  suffixIcon: IconButton(
                    tooltip: '清除前缀',
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: t64.inkMuted,
                    ),
                    onPressed: () => update(() {
                      importPrefix.clear();
                      reset();
                    }),
                  ),
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        '支持哔哩哔哩、斗鱼、虎牙、抖音和快手。链接按原平台识别。此处仅预览，不会更改关注。',
        style: TextStyle(color: t64.inkSubtle, fontSize: 12.5, height: 1.55),
      ),
    ];
    final preview = <Widget>[
      _ru64SectionTitle(t64, '关注预览 · ${found.length}'),
      if (invalid + duplicate > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: _ru64StatusPill(
              t64,
              [
                if (duplicate > 0) '重复 $duplicate 条',
                if (invalid > 0) '未识别 $invalid 条',
              ].join(' · '),
              color: t64.warning,
              icon: Icons.info_outline_rounded,
            ),
          ),
        ),
      if (found.isEmpty)
        _ru64Group(
          context,
          children: [
            ListTile(
              leading: _ru64IconWell(
                t64,
                Icons.playlist_add_check_rounded,
                size: 36,
                iconSize: 19,
                radius: 10,
              ),
              title: txt(
                input.isEmpty
                    ? '等待添加直播间'
                    : input.any(bareId.hasMatch) && platform < 0
                    ? '请先选择房号所属平台'
                    : '请检查直播间链接',
                lines: 2,
                bold: true,
                color: t64.ink,
              ),
              subtitle: Text(
                '识别后可以逐个勾选。',
                style: TextStyle(color: t64.inkMuted),
              ),
            ),
          ],
        )
      else ...[
        Wrap(
          spacing: 8,
          children: [
            TextButton(
              style: TextButton.styleFrom(
                shape: SurfaceScale64.squircle(10),
              ),
              onPressed: () => update(reset),
              child: const Text('全选'),
            ),
            TextButton(
              style: TextButton.styleFrom(
                shape: SurfaceScale64.squircle(10),
              ),
              onPressed: () => update(() {
                values['excluded'] = found.keys
                    .where((k) => !excluded.contains(k))
                    .toSet();
                values.remove('importDone');
              }),
              child: const Text('反选'),
            ),
          ],
        ),
        _ru64Group(
          context,
          children: [
            for (final e in found.entries)
              CheckboxListTile(
                key: ValueKey('batch-room-${e.key}'),
                controlAffinity: pref('batchCheck') == 1
                    ? ListTileControlAffinity.leading
                    : ListTileControlAffinity.trailing,
                dense: pref('batchDensity') == 1 ? true : null,
                secondary: pref('batchBadge') == 1
                    ? null
                    : mark(e.value.$1, 24),
                title: txt(
                  _platformTitles[e.value.$1],
                  bold: true,
                  color: t64.ink,
                ),
                subtitle: _ru64TabularTxt(
                  '房间号 · ' + e.value.$2,
                  size: 13,
                  color: t64.inkMuted,
                ),
                value: !excluded.contains(e.key),
                onChanged: (on) => update(() {
                  on == true ? excluded.remove(e.key) : excluded.add(e.key);
                  values.remove('importDone');
                }),
              ),
          ],
        ),
      ],
    ];
    final action = FilledButton(
      style: FilledButton.styleFrom(
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
      ),
      onPressed: selected == 0 || values['importDone'] == true
          ? null
          : () {
              FocusScope.of(context).unfocus();
              previewAction(
                context,
                '确认批量关注',
                '已勾选 $selected 个直播间。此处只演示所选范围。',
                '确认',
                () => values['importDone'] = true,
              );
            },
      child: Text(
        values['importDone'] == true ? '已预览 $selected 个房间' : '确认关注 · $selected',
        style: const TextStyle(fontFeatures: _Ru64Optical._ru64Tabular),
      ),
    );
    Widget pane(List<Widget> list, {bool source = false}) => ListView(
      primary: false,
      controller: source ? subpageScroll : null,
      padding: EdgeInsets.fromLTRB(inset, 0, inset, 24),
      children: list,
    );
    final inputArea = zoneHost(
      1,
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: primary),
    );
    final results = zoneHost(
      2,
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: preview),
    );
    final split = b.width >= 720;
    return frame(
      context,
      '批量关注',
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: split ? 1080 : 580),
          child: Column(
            children: [
              Expanded(
                child: split
                    ? Row(
                        children: [
                          Expanded(child: pane([inputArea], source: true)),
                          _ru64VDivider(t64),
                          Expanded(child: pane([results])),
                        ],
                      )
                    : pane([inputArea, results], source: true),
              ),
              if (found.isNotEmpty)
                SafeArea(
                  top: false,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: inset,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: t64.surface,
                      border: Border(
                        top: BorderSide(color: t64.hairline, width: 0.75),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _ru64TabularTxt(
                            '已选 $selected / ${found.length}',
                            size: 13.5,
                            bold: true,
                            color: t64.ink,
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: action,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      hasToolRegion: true,
    );
  }
}
