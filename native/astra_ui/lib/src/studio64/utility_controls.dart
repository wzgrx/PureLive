part of 'framework.dart';

extension _UtilityControls64 on _Frame {
  Set<String> get utilityChecks => values['utilityChecks'] ??= <String>{
    if (b.kind == 'restore' || (b.kind == 'parts' && unit != 'allow'))
      for (final s in b.items.take(2)) s.split('=').first,
    if (b.kind == 'chips') '全部语言',
    if (b.kind == 'presets') ...b.items,
  };
  String draft(String name, [String initial = '']) =>
      (values['draft:' + name] ?? initial).toString().trim();
  void submitUtility(String action) {
    void error(String why) => setU('problem', why);
    if (action == '收起' || action == '关闭') {
      fire('back');
      return;
    }
    if ((b.kind == 'parts' ||
            b.kind == 'restore' ||
            b.kind == 'chips' ||
            b.kind == 'presets') &&
        utilityChecks.isEmpty) {
      error('至少选择一项');
      return;
    }
    if (b.kind == 'number') {
      final args = advice.split(' ');
      final n = int.tryParse(draft('数值', args[0]));
      if (n == null || n < int.parse(args[2]) || n > int.parse(args[3])) {
        error('请输入 ${args[2]} 至 ${args[3]} 的整数');
        return;
      }
    }
    if (b.kind == 'window') {
      if ((int.tryParse(draft('宽', '1280')) ?? 0) < 320 ||
          (int.tryParse(draft('高', '720')) ?? 0) < 240) {
        error('最小尺寸为 320 × 240');
        return;
      }
    }
    if (b.kind == 'files' && values['chosen'] == null && unit != 'save') {
      error('请先选择一项');
      return;
    }
    if (b.kind == 'files' &&
        unit == 'save' &&
        draft('文件名', b.items.last).isEmpty) {
      error('请填写文件名');
      return;
    }
    if (b.kind == 'restore' && values['mergeMode'] == 1) {
      fire('ui.data.overwrite');
      return;
    }
    if (unit == 'phone-form' && draft('关键词').isEmpty) {
      error('请输入主播或房间号');
      return;
    }
    if (unit == 'phone-form') {
      fire('ui.remote.phone-result');
      return;
    }
    if (b.kind == 'pair' || unit == 'sender' || unit == 'web-pair') {
      if (!RegExp(r'^\d{6}$').hasMatch(draft('配对码'))) {
        error('请填写六位数字');
        return;
      }
    }
    if (unit == 'proxy') {
      final port = int.tryParse(draft('端口', '7897')) ?? 0;
      if (port < 1 || port > 65535) {
        error('端口应在 1 至 65535 之间');
        return;
      }
    }
    if ({'server', 'form', 'manual', 'install', 'proxy'}.contains(b.kind)) {
      for (final raw in b.items.where((s) => s.contains('='))) {
        final name = raw.split('=').first,
            val = draft(name, raw.substring(name.length + 1));
        if (val.isEmpty &&
            !{'用户名', '密码', '名称（可选）', 'User-Agent'}.contains(name)) {
          error('请填写' + name);
          return;
        }
        if (name == '订阅地址' || name == '服务器地址') {
          final uri = Uri.tryParse(val);
          if (uri == null ||
              uri.host.isEmpty ||
              !{'http', 'https'}.contains(uri.scheme)) {
            error('请检查' + name);
            return;
          }
        }
      }
    }
    if (action == '预览导入') {
      setU('preview', true);
      return;
    }
    finishTask(action + ' · 演示完成');
  }

  Widget inputU(
    String name,
    String value, {
    bool number = false,
    bool secret = false,
    bool multi = false,
    String? error,
  }) {
    final t64 = _ru64Tokens();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      child: TextFormField(
        key: ValueKey((name, values['clear'], values['revision:' + name])),
        initialValue: values['draft:' + name] ?? value,
        obscureText: secret,
        enableSuggestions: !secret,
        autocorrect: !secret,
        minLines: multi ? 3 : 1,
        maxLines: multi ? 5 : 1,
        onChanged: (text) {
          values['draft:' + name] = text;
          if (values['problem'] != null || error != null || unit == 'spacing')
            setU('editing:' + name, true);
        },
        keyboardType: number
            ? TextInputType.number
            : multi
            ? TextInputType.multiline
            : TextInputType.text,
        style: TextStyle(
          fontSize: 14,
          color: t64.ink,
          fontFeatures: number ? _Ru64Optical._ru64Tabular : null,
        ),
        decoration: _ru64InputDecoration(
          t64,
          labelText: name,
          errorText: error,
          fillColor: t64.surfaceSecondary,
        ),
      ),
    );
  }

  void fillU(String name, String input) => update(() {
    values['draft:' + name] = input;
    values['revision:' + name] = (values['revision:' + name] ?? 0) + 1;
    values.remove('problem');
  });
  Widget actionU(
    String label,
    IconData icon, {
    VoidCallback? onTap,
    String sub = '',
    bool move = true,
    bool red = false,
    Widget? leading,
    bool disabled = false,
    Widget? trailing,
  }) {
    final t64 = _ru64Tokens();
    final run = onTap ?? () => utilityRun(label);
    final tone = red ? t64.danger : t64.accent;
    final line = ListTile(
      key: ValueKey((b.id, label)),
      enabled: !disabled,
      onTap: disabled ? null : run,
      shape: SurfaceScale64.squircle(SurfaceScale64.control),
      minLeadingWidth: 20,
      horizontalTitleGap: 11,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading:
          leading ??
          Icon(
            icon,
            size: 20,
            color: disabled ? t64.inkSubtle.withValues(alpha: 0.5) : tone,
          ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w500,
          color: disabled
              ? t64.inkSubtle.withValues(alpha: 0.65)
              : red
              ? tone
              : t64.ink,
        ),
      ),
      subtitle: sub.isEmpty
          ? null
          : Text(
              sub,
              style: TextStyle(
                fontSize: 12.5,
                color: t64.inkMuted,
                height: 1.45,
                fontFeatures: _Ru64Optical._ru64Tabular,
              ),
            ),
      trailing:
          trailing ??
          (disabled
              ? null
              : Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: t64.inkSubtle,
                )),
    );
    return !move || disabled || red
        ? line
        : individual('task:' + label, label, icon, run, line);
  }

  Widget optionU(String raw, int index) {
    final t64 = _ru64Tokens();
    final separate = raw.indexOf(RegExp('[=>]'));
    final flag = raw.endsWith('-') || raw.endsWith('+');
    final label = separate > 0
        ? raw.substring(0, separate)
        : flag
        ? raw.substring(0, raw.length - 1)
        : raw;
    final detail = separate > 0 ? raw.substring(separate + 1) : '';
    final kind = b.kind;
    final check = kind == 'restore' || kind == 'parts',
        select =
            kind == 'choice' ||
            kind == 'sites' ||
            kind == 'pick' ||
            kind == 'files' ||
            kind == 'fonts';
    final target = switch (unit) {
      'auto-interval' => 3,
      'auto-count' || 'speed' => 2,
      'timeout' || 'mini-size' || 'log-level' => 1,
      _ => 0,
    };
    final selected = check
        ? utilityChecks.contains(label)
        : (values['chosen'] == null
              ? (kind != 'files' && index == target)
              : values['chosen'] == label);
    if (select || check) {
      final platform = kind == 'sites'
          ? optionMark('setting.prefer_platform', {}, label)
          : null;
      final file = kind == 'files';
      void changeValue() => update(() {
        if (check) {
          if (!utilityChecks.remove(label)) utilityChecks.add(label);
        } else {
          values['chosen'] = label;
          if (kind == 'fonts') values['hint'] = '预览字体 · ' + label;
        }
        values.remove('problem');
      });
      final tile = ListTile(
        key: ValueKey((b.id, label)),
        onTap: changeValue,
        selected: selected,
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
        selectedTileColor: t64.accentSoft,
        selectedColor: t64.onAccentSoft,
        minLeadingWidth: 20,
        horizontalTitleGap: 10,
        contentPadding: const EdgeInsets.symmetric(horizontal: 11),
        leading:
            platform ??
            Icon(
              file
                  ? (label.contains('.')
                        ? Icons.insert_drive_file_outlined
                        : Icons.folder_outlined)
                  : check
                  ? (selected
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded)
                  : (selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded),
              size: 20,
              color: selected ? t64.accent : t64.inkMuted,
            ),
        title: Text(
          label,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? t64.onAccentSoft : t64.ink,
          ),
        ),
        subtitle: detail.isNotEmpty && !check
            ? Text(
                detail,
                style: TextStyle(
                  fontSize: 12,
                  color: t64.inkMuted,
                  fontFeatures: _Ru64Optical._ru64Tabular,
                ),
              )
            : null,
        trailing: check && detail.isNotEmpty
            ? _ru64TabularTxt(detail, size: 12, color: t64.inkMuted)
            : selected && (file || platform != null)
            ? Icon(Icons.check_rounded, color: t64.accent, size: 18)
            : kind == 'fonts'
            ? IconButton(
                onPressed: () => fire('ui.settings.font-menu'),
                tooltip: '字体操作',
                icon: Icon(Icons.more_horiz, color: t64.inkMuted),
              )
            : null,
      );
      if (kind == 'fonts')
        return individual(
          'task:font' + label,
          label,
          Icons.font_download_outlined,
          changeValue,
          tile,
        );
      return tile;
    }
    if (flag) {
      final storageKey = b.kind == 'pip' ? _pipStorageKey64(raw) : raw;
      final bool on = readSetting64(storageKey, raw.endsWith('+')) == true;
      return actionU(
        label,
        utilityOptionIcon64(label, flag: true),
        onTap: () => update(() {
          writeSetting64(storageKey, !on);
          values.remove('problem');
        }),
        trailing: Switch(
          value: on,
          onChanged: (v) => update(() {
            writeSetting64(storageKey, v);
            values.remove('problem');
          }),
        ),
      );
    }
    final shortcut = {'mac', 'shortcuts'}.contains(kind);
    final actions = detail.contains('|') ? detail.split('|') : const <String>[];
    final idx = values['pref:' + label] ?? 0;
    final disabled = unit == 'macControls';
    if (shortcut)
      return ListTile(
        enabled: !disabled,
        onTap: disabled ? null : () => utilityRun(label),
        dense: true,
        shape: SurfaceScale64.squircle(SurfaceScale64.control),
        title: Text(
          label,
          style: TextStyle(color: disabled ? t64.inkSubtle : t64.ink),
        ),
        trailing: detail.isEmpty
            ? null
            : Semantics(
                label: detail,
                child: ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.surfaceSecondary,
                      shape: SurfaceScale64.squircle(
                        7,
                        side: BorderSide(
                          color: t64.cardHairline,
                          width: t64.borderWidth,
                        ),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final symbol in RegExp('Opt|.').allMatches(detail).map((m) => m[0]!))
                            switch (symbol) {
                              '⌘' => Icon(
                                Icons.keyboard_command_key_rounded,
                                size: 14,
                                color: t64.inkMuted,
                              ),
                              '⇧' => Icon(
                                Icons.arrow_upward_rounded,
                                size: 14,
                                color: t64.inkMuted,
                              ),
                              'Opt' => Icon(
                                Icons.keyboard_option_key,
                                size: 14,
                                color: t64.inkMuted,
                              ),
                              _ => Text(
                                symbol,
                                style: TextStyle(
                                  color: t64.inkMuted,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: _Ru64Optical._ru64Tabular,
                                ),
                              ),
                            },
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      );
    final red = RegExp('删除|清空|移除|退出|停止|撤销|清除').hasMatch(label);
    return actionU(
      label,
      _commandIcon(label),
      sub: actions.isEmpty ? detail : actions[idx],
      red: red,
      onTap: actions.isEmpty
          ? null
          : () => setU('pref:' + label, (idx + 1) % actions.length),
    );
  }

  List<Widget> utilityControls(BuildContext ctx) {
    final t64 = PureLiveTokens64.of(ctx);
    final k = b.kind, lines = b.items;
    if (k == 'colors') return colorOptions();
    if (k == 'number' || k == 'window' || k == 'presets')
      return numberControls(ctx);
    if (k == 'chips') {
      return [
        Wrap(
          spacing: 7,
          runSpacing: 6,
          children: [
            for (final x in lines)
              FilterChip(
                label: Text(x),
                selected: utilityChecks.contains(x),
                backgroundColor: t64.surface,
                selectedColor: t64.accentSoft,
                shape: _ru64ChipShape(
                  t64,
                  selected: utilityChecks.contains(x),
                ),
                onSelected: (v) => update(() {
                  if (!v) {
                    utilityChecks.remove(x);
                    return;
                  }
                  if (x == lines.first)
                    utilityChecks.clear();
                  else
                    utilityChecks.remove(lines.first);
                  utilityChecks.add(x);
                }),
              ),
          ],
        ),
      ];
    }
    if (k == 'diagram')
      return [
        for (final (i, t) in lines.indexed) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Center(
                child: Icon(
                  Icons.swap_vert_rounded,
                  size: 18,
                  color: t64.inkSubtle,
                ),
              ),
            ),
          _ru64Card(
            t64,
            radius: SurfaceScale64.control,
            child: ListTile(
              leading: _ru64IconWell(
                t64,
                [
                  Icons.phone_android_rounded,
                  Icons.cloud_outlined,
                  Icons.devices_other_rounded,
                ][i],
                size: 36,
                iconSize: 19,
                radius: 10,
              ),
              title: txt(t, bold: true, color: t64.ink),
              subtitle: txt(
                ['选择备份内容', '存档与版本', '预览差异，再恢复'][i],
                size: 12.5,
                color: t64.inkMuted,
              ),
            ),
          ),
        ],
        helpU(advice),
      ];
    if (k == 'progress') return downloadUI();
    if (k == 'server' || k == 'pair' || k == 'form') return formU();
    if (k == 'files')
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 8),
          child: Align(
            alignment: Alignment.centerLeft,
            child: _ru64StatusPill(
              t64,
              unit == 'files' && b.group == 'data'
                  ? '下载 / PureLive'
                  : '本机 / PureLive',
              color: t64.accent,
              icon: Icons.folder_outlined,
              compact: true,
            ),
          ),
        ),
        if (unit == 'save') inputU('文件名', lines.last),
        _ru64Group(
          ctx,
          children: [
            for (final (i, raw) in lines.indexed)
              if (unit != 'save' || i < lines.length - 1) optionU(raw, i),
          ],
        ),
      ];
    return [
      if (k == 'sites') ...[taskSearch('搜索平台'), const SizedBox(height: 8)],
      if (k == 'restore') ...[
        RoomSegments(
          ['合并', '覆盖'],
          values['mergeMode'] ?? 0,
          (i) => setU('mergeMode', i),
        ),
        const SizedBox(height: 8),
      ],
      if (k == 'recording') ...[
        _ru64Card(
          t64,
          radius: SurfaceScale64.control,
          color: Color.alphaBlend(
            t64.liveDot.withValues(alpha: t64.isDark ? 0.14 : 0.08),
            t64.surface,
          ),
          borderColor: t64.liveDot.withValues(alpha: t64.isDark ? 0.36 : 0.25),
          child: ListTile(
            leading: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: t64.liveDot,
                shape: BoxShape.circle,
                boxShadow: t64.highContrast
                    ? null
                    : [
                        BoxShadow(
                          color: t64.liveDot.withValues(alpha: 0.55),
                          blurRadius: 5,
                        ),
                      ],
              ),
            ),
            title: _ru64TabularTxt(
              advice,
              size: 13.5,
              bold: true,
              color: t64.ink,
              lines: 2,
            ),
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (k == 'upgrade' || k == 'releases' || k == 'source') ...[
        _ru64Card(
          t64,
          radius: SurfaceScale64.control,
          child: ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image(image: img('brand.png'), width: 38, height: 38),
            ),
            title: txt('PureLive', bold: true, color: t64.ink),
            subtitle: txt('发行记录 · 离线样例', size: 12, color: t64.inkMuted),
          ),
        ),
        const SizedBox(height: 8),
      ],
      if (k == 'pick' && unit == 'choose-screen') ...[
        miniScene('共享预览', values['chosen'] ?? '单个窗口'),
        const SizedBox(height: 8),
      ],
      if (advice.isNotEmpty && !{'recording', 'sites'}.contains(k))
        helpU(advice),
      if (k == 'sites' &&
          lines.every(
            (r) => !r.toLowerCase().contains(
              historySearch.text.trim().toLowerCase(),
            ),
          ))
        helpU('没有找到对应平台'),
      _ru64Group(
        ctx,
        children: [
          if (b.id == 'ui.record.task' &&
              widget.visit?.recordingOrigin?.shelf != null) ...[
            if (canFinishRecording)
              actionU(
                '停止并保存',
                Icons.stop_circle_outlined,
                onTap: () => finishRecording(ctx),
                move: false,
                red: true,
              ),
            actionU(
              '打开录制目录',
              Icons.folder_open_rounded,
              onTap: () => fire('ui.record.directory'),
            ),
          ],
          for (final (i, raw) in lines.indexed)
            if ((k != 'sites' ||
                    raw.toLowerCase().contains(
                      historySearch.text.trim().toLowerCase(),
                    )) &&
                !(k == 'recording' && raw == '收起'))
              optionU(raw, i),
        ],
      ),
    ];
  }

  Widget helpU(String s, {bool warn = false}) {
    final t64 = _ru64Tokens();
    if (warn) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: _ru64Card(
          t64,
          radius: SurfaceScale64.control,
          color: Color.alphaBlend(
            t64.danger.withValues(alpha: t64.isDark ? 0.14 : 0.08),
            t64.surface,
          ),
          borderColor: t64.danger.withValues(alpha: t64.isDark ? 0.36 : 0.25),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            child: Text(
              s,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                color: t64.danger,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(
        s,
        style: TextStyle(
          fontSize: 13,
          height: 1.52,
          color: t64.inkMuted,
          fontFeatures: _Ru64Optical._ru64Tabular,
        ),
      ),
    );
  }
  List<Widget> formU({bool includeHelp = true}) {
    final pairing = b.kind == 'pair' || unit == 'web-pair' || unit == 'sender';
    final private =
        b.kind == 'login' || b.kind == 'server' || unit == 'webdavConflict';
    final login = b.kind == 'login';
    return [
      if (includeHelp && advice.isNotEmpty && unit != 'webdavConflict')
        helpU(advice, warn: unit == 'cookieBad'),
      if (private) helpU('本地界面预览，请使用示例内容。'),
      if (unit == 'webdavConflict') helpU('连接未通过，请检查地址与账号后再测试。', warn: true),
      if (unit == 'directory') inputU('目录', 'PureLive / Records'),
      for (final (i, line) in b.items.indexed)
        if (line.contains('='))
          inputU(
            line.split('=').first,
            values['clear'] == null
                ? line.substring(line.indexOf('=') + 1)
                : '',
            number: line.startsWith('配对码') || line.startsWith('端口'),
            secret: login || line.startsWith('密码'),
            multi: line.startsWith('频道文本'),
          )
        else if (!{
          '验证并保存',
          '保存设置',
          '发送到电视',
          '连接',
          '核对设备',
          '重新测试',
        }.contains(line))
          optionU(line, i),
      if (pairing) helpU('六位数字 · 仅演示，不连接设备'),
      if (values['preview'] == true) ...[
        note('待导入 · 本地预览'),
        actionU(
          '家庭电视',
          Icons.live_tv_rounded,
          sub: '同名来源 · 查看替换范围',
          onTap: () => fire('ui.iptv.replace'),
        ),
      ],
    ];
  }
}
