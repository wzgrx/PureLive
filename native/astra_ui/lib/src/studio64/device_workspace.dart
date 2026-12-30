part of 'framework.dart';

// Preview files belong to one board. Store their original scope separately
// from both the layout and the checkboxes for the next export.
typedef _BackupSnapshot64 = ({
  String name,
  String date,
  String detail,
  List<String> parts,
});

/// Offline interaction model. A simulation must never probe the network, read
/// a clipboard, export a real backup or establish a real device session.
extension _DeviceWorkspaces64 on _Frame {
  Future<void> previewAction(
    BuildContext ctx,
    String title,
    String message,
    String accept,
    VoidCallback action, {
    bool destructive = false,
    String? secondaryRoute,
  }) async {
    var openMore = false;
    final ok = await surface<bool>(
      ctx,
      PanelMode64.confirm,
      title,
      (dialog) {
        final t64 = PureLiveTokens64.of(dialog);
        return Column(
          children: [
            PanelTitle64(title, close: () => Navigator.pop(dialog, false)),
            _ru64Divider(t64),
            Expanded(
              child: ListView(
                primary: false,
                padding: const EdgeInsets.all(16),
                children: [
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.6,
                      color: t64.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _ru64StatusPill(
                      t64,
                      'Studio 演示 · 仅影响此预览',
                      color: destructive ? t64.danger : t64.accent,
                      icon: Icons.visibility_outlined,
                      compact: true,
                    ),
                  ),
                  if (secondaryRoute != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            shape: SurfaceScale64.squircle(
                              SurfaceScale64.control,
                            ),
                          ),
                          onPressed: () {
                            openMore = true;
                            Navigator.pop(dialog, false);
                          },
                          icon: Icon(
                            secondaryRoute == 'ui.remote.sender'
                                ? Icons.qr_code_scanner
                                : Icons.screen_share_outlined,
                            size: 18,
                          ),
                          label: Text(
                            secondaryRoute == 'ui.remote.sender'
                                ? '扫码或输入地址'
                                : '屏幕共享设置',
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            _ru64Divider(t64),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        shape: SurfaceScale64.squircle(SurfaceScale64.control),
                      ),
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      style: destructive
                          ? FilledButton.styleFrom(
                              backgroundColor: t64.danger,
                              foregroundColor: colors.onError,
                              shape: SurfaceScale64.squircle(
                                SurfaceScale64.control,
                              ),
                            )
                          : FilledButton.styleFrom(
                              shape: SurfaceScale64.squircle(
                                SurfaceScale64.control,
                              ),
                            ),
                      onPressed: () => Navigator.pop(dialog, true),
                      child: Text(accept),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    if (openMore && secondaryRoute != null) {
      fire(secondaryRoute);
      return;
    }
    if (ok == true) update(action);
  }

  static const _previewFolders = ['默认目录', '文档 / PureLive'];
  int get _folderIndex => values['backupFolder'] ?? 0;
  List<_BackupSnapshot64> get _localExamples => _folderIndex == 1
      ? values['documentsExamples'] ??= <_BackupSnapshot64>[]
      : values['localExamples'] ??= <_BackupSnapshot64>[
          (
            name: '周末看播',
            date: '今天 09:41',
            detail: '268 KB',
            parts: const ['关注与分组', '偏好与布局', '观看历史'],
          ),
          (
            name: '关注列表',
            date: '昨天 21:08',
            detail: '34 KB',
            parts: const ['关注与分组'],
          ),
          (
            name: '出发前备份',
            date: '上周五 16:30',
            detail: '256 KB',
            parts: const ['关注与分组', '偏好与布局'],
          ),
          (
            name: '朋友推荐',
            date: '上周三 20:15',
            detail: '18 KB',
            parts: const ['关注与分组'],
          ),
          (
            name: '旧手机备份',
            date: '上周一 11:23',
            detail: '254 KB',
            parts: const ['关注与分组', '偏好与布局', '观看历史'],
          ),
          (
            name: '首次备份',
            date: '两周前 18:15',
            detail: '184 KB',
            parts: const ['关注与分组', '偏好与布局'],
          ),
        ];

  Future<void> _reviewLocal(
    BuildContext ctx,
    _BackupSnapshot64 file, {
    bool followsOnly = false,
  }) async {
    final short = b.height < 460;
    final selected = followsOnly ? {'关注与分组'} : file.parts.toSet();
    final choice = await surface<List<String>>(
      ctx,
      PanelMode64.tools,
      '恢复预览',
      (dialog) => StatefulBuilder(
        builder: (context, refresh) {
          final t64 = PureLiveTokens64.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PanelTitle64('恢复预览'),
              _ru64Divider(t64),
              Expanded(
                child: ListView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                  children: [
                    if (short) ...[
                      Row(
                        children: [
                          Expanded(
                            child: txt(
                              file.name,
                              bold: true,
                              size: 15,
                              color: t64.ink,
                            ),
                          ),
                          _ru64TabularTxt(
                            file.detail,
                            size: 12,
                            color: t64.inkMuted,
                          ),
                        ],
                      ),
                      const SizedBox(height: 7),
                    ] else ...[
                      txt(
                        file.name,
                        bold: true,
                        size: 16,
                        color: t64.ink,
                        lines: 2,
                      ),
                      const SizedBox(height: 2),
                      _ru64TabularTxt(
                        file.date + ' · ' + file.detail,
                        size: 12,
                        color: t64.inkMuted,
                      ),
                      _ru64SectionTitle(t64, '选择恢复范围'),
                    ],
                    _ru64Group(
                      context,
                      children: [
                        for (final part in file.parts)
                          CheckboxListTile(
                            key: ValueKey('backup-part-' + part),
                            title: txt(part, lines: 2, color: t64.ink),
                            value: selected.contains(part),
                            onChanged: (value) => refresh(() {
                              if (value == true) {
                                selected.add(part);
                              } else {
                                selected.remove(part);
                              }
                            }),
                          ),
                      ],
                    ),
                    SizedBox(height: short ? 6 : 14),
                    txt(
                      short
                          ? '不恢复登录信息、密钥或本地字幕。'
                          : '保留本机未选中的资料。登录信息、密钥和本地字幕不会随备份恢复。',
                      size: short ? 12 : 13,
                      lines: 5,
                      color: t64.inkMuted,
                    ),
                  ],
                ),
              ),
              _ru64Divider(t64),
              Padding(
                padding: const EdgeInsets.all(14),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    shape: SurfaceScale64.squircle(SurfaceScale64.control),
                  ),
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.pop(dialog, [
                          for (final e in file.parts)
                            if (selected.contains(e)) e,
                        ]),
                  child: Text(
                    selected.isEmpty
                        ? '请选择恢复内容'
                        : '下一步 · ${selected.length} 项',
                    style: const TextStyle(
                      fontFeatures: _Ru64Optical._ru64Tabular,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    if (choice == null || !mounted || !ctx.mounted) return;
    await previewAction(
      ctx,
      '确认恢复',
      '从「${file.name}」合并${choice.join('、')}。其余资料保持原样。',
      '恢复',
      () {
        values['deviceNote'] = '已预览恢复「${file.name}」 · ${choice.length} 项';
      },
    );
  }

  Future<void> _localActions(BuildContext ctx, _BackupSnapshot64 file) async {
    final all = file.parts.length > 1 && file.parts.contains('关注与分组');
    final actions = ['查看恢复范围', if (all) '仅恢复关注', '删除备份'];
    final selected = await shortChoice(ctx, file.name, actions, -1);
    if (selected == null ||
        !mounted ||
        !ctx.mounted ||
        !_localExamples.contains(file))
      return;
    if (actions[selected] == '删除备份') {
      await previewAction(
        ctx,
        '删除此备份？',
        '只从当前预览中移除「${file.name}」，已选的备份内容保持不变。',
        '确认删除',
        () {
          _localExamples.remove(file);
          values['deviceNote'] = '已移除「${file.name}」';
        },
        destructive: true,
      );
      return;
    }
    await _reviewLocal(ctx, file, followsOnly: selected == 1);
  }

  Future<void> _chooseBackupFolder(BuildContext ctx) async {
    final i = await shortChoice(ctx, '备份目录', _previewFolders, _folderIndex);
    if (i != null && mounted && i != _folderIndex) {
      update(() {
        values['backupFolder'] = i;
        values['deviceNote'] = '示例目录 · ' + _previewFolders[i];
      });
    }
  }

  Future<void> _pickLocalExample(BuildContext ctx) async {
    final file = await surface<_BackupSnapshot64>(
      ctx,
      PanelMode64.tools,
      '选择本地文件',
      (dialog) {
        final t64 = PureLiveTokens64.of(dialog);
        return Column(
          children: [
            const PanelTitle64('选择本地文件'),
            _ru64Divider(t64),
            Expanded(
              child: ListView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 16),
                children: [
                  txt(
                    '仅显示示例文件，不读取设备存储。',
                    size: 13,
                    lines: 3,
                    color: t64.inkMuted,
                  ),
                  const SizedBox(height: 12),
                  _ru64Group(
                    dialog,
                    children: [
                      for (final sample in [
                        (
                          name: '旧手机备份.json',
                          date: '上周三',
                          detail: '182 KB',
                          parts: const ['关注与分组', '偏好与布局'],
                        ),
                        (
                          name: '仅关注.txt',
                          date: '上周一',
                          detail: '27 KB',
                          parts: const ['关注与分组'],
                        ),
                      ])
                        ListTile(
                          leading: _ru64IconWell(
                            t64,
                            Icons.description_outlined,
                            size: 34,
                            iconSize: 18,
                            radius: 9,
                          ),
                          title: txt(
                            sample.name,
                            bold: true,
                            color: t64.ink,
                            lines: 2,
                          ),
                          subtitle: _ru64TabularTxt(
                            sample.detail,
                            size: 12,
                            color: t64.inkMuted,
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 18,
                            color: t64.inkSubtle,
                          ),
                          onTap: () => Navigator.pop(dialog, sample),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
    if (file != null && mounted && ctx.mounted) await _reviewLocal(ctx, file);
  }

  Future<void> chooseDeviceChannel(BuildContext ctx) async {
    final chosen = await surface<int>(
      ctx,
      PanelMode64.tools,
      '选择直播间',
      (dialog) {
        final t64 = PureLiveTokens64.of(dialog);
        return Column(
          children: [
            PanelTitle64('选择直播间', close: () => Navigator.pop(dialog)),
            _ru64Divider(t64),
            Expanded(
              child: ListView.separated(
                primary: false,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                itemCount: _stories.length,
                separatorBuilder: (_, _) =>
                    _ru64Divider(t64, indent: 50),
                itemBuilder: (_, i) {
                  final active = (values['channel'] ?? 0) == i;
                  return ListTile(
                    key: ValueKey('device-room-' + i.toString()),
                    selected: active,
                    selectedTileColor: t64.accentSoft,
                    shape: SurfaceScale64.squircle(SurfaceScale64.control),
                    leading: ClipPath(
                      clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(8)),
                      child: SizedBox(width: 58, height: 40, child: photo(i)),
                    ),
                    title: txt(
                      _stories[i].$2,
                      bold: true,
                      color: active ? t64.onAccentSoft : t64.ink,
                    ),
                    subtitle: txt(_stories[i].$3, size: 12, color: t64.inkMuted),
                    trailing: active
                        ? Icon(Icons.check_rounded, color: t64.accent)
                        : null,
                    onTap: () => Navigator.pop(dialog, i),
                  );
                },
              ),
            ),
          ],
        );
      },
      width: 408,
    );
    if (chosen != null && mounted)
      update(() {
        values['channel'] = chosen;
        values['playing'] = true;
      });
  }

  Widget deviceWorkspace(BuildContext context, String code) {
    final t64 = PureLiveTokens64.of(context);
    final backup = code == 'Backup',
        cloud = code == 'WebDavPage',
        sync = code == 'RemoteSync',
        remote = code == 'PlaybackRemote';
    final bool joined = values['joined'] ?? (b.stage == 'connected'),
        failed = values['joined'] == null && b.stage == 'error';
    final history = b.stage != 'empty';
    final bool wide =
        b.wide && b.width >= 800 ||
        b.width >= 684 &&
            b.height < 460 &&
            (backup || cloud && !b.stage.startsWith('scroll'));
    final shortDevice =
        devicePanel && b.height < 460 && widget.fontScale <= 1.2;
    final summary = <Widget>[], controls = <Widget>[];
    final GlobalKey? localAnchor =
        backup && b.stage == 'scroll1' && b.height < 460
        ? values['backupAnchor'] ??= GlobalKey()
        : null;
    final scrollStep = b.stage.startsWith('scroll')
        ? int.tryParse(b.stage.substring(6)) ?? 0
        : 0;
    void message(String value) => values['deviceNote'] = value;
    Widget row(
      String id,
      IconData icon,
      String title,
      String hint,
      VoidCallback run, {
      bool fixed = false,
    }) {
      final entry = ListTile(
        key: devicePanel ? ValueKey('device-' + id) : null,
        dense: shortDevice || backup && wide && b.height < 460 ? true : null,
        visualDensity: shortDevice ? const VisualDensity(vertical: -1) : null,
        leading: Icon(icon, size: 20, color: t64.accent),
        title: txt(title, bold: true, color: t64.ink, lines: 2),
        subtitle: hint.isEmpty
            ? null
            : _ru64TabularTxt(hint, size: 12, lines: 2, color: t64.inkMuted),
        trailing: Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: t64.inkSubtle,
        ),
        onTap: run,
      );
      return fixed
          ? entry
          : individual('command:' + id, title, icon, run, entry, words: true);
    }

    void group(List<Widget> dst, String title, List<Widget> items) {
      final visible = devicePanel
          ? items
                .where((w) => w is! SizedBox || w.width != 0 || w.height != 0)
                .toList()
          : items;
      if (visible.isEmpty) return;
      dst.add(_ru64SectionTitle(t64, title, compact: shortDevice));
      dst.add(_ru64Group(context, compact: shortDevice, children: visible));
    }

    Widget identity(
      IconData icon,
      String title,
      String hint, {
      bool danger = false,
      bool positive = false,
      Widget? action,
    }) {
      final tone = danger
          ? t64.danger
          : positive
          ? t64.success
          : t64.accent;
      return Padding(
        padding: const EdgeInsets.only(top: 5),
        child: _ru64Card(
          t64,
          radius: SurfaceScale64.card,
          borderColor: danger || positive
              ? tone.withValues(alpha: t64.isDark ? 0.42 : 0.30)
              : t64.cardHairline,
          elevated: true,
          child: Padding(
            padding: EdgeInsets.all(
              shortDevice || backup && wide && b.height < 460 ? 10 : 14,
            ),
            child: Row(
              children: [
                _ru64IconWell(
                  t64,
                  icon,
                  color: tone,
                  size: 44,
                  iconSize: 22,
                  radius: 13,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(title, size: 16, bold: true, color: t64.ink, lines: 2),
                      const SizedBox(height: 3),
                      _ru64TabularTxt(
                        hint,
                        size: 12.5,
                        color: danger
                            ? t64.danger
                            : positive
                            ? ensureContrast64(
                                t64.success,
                                t64.surface,
                                minRatio: t64.highContrast ? 7.0 : 4.5,
                              )
                            : t64.inkMuted,
                        lines: 3,
                      ),
                    ],
                  ),
                ),
                if (action != null) action,
              ],
            ),
          ),
        ),
      );
    }

    final scope = <String, String>{
      '关注与分组+': '关注与分组',
      '偏好与布局+': '偏好与布局',
      '观看历史-': '观看历史',
    };
    String selected() => scope.entries
        .where((e) => values[e.key] ?? e.key.endsWith('+'))
        .map((e) => e.value)
        .join('、');
    if (backup || cloud) {
      final int count = values['newBackup'] ?? 0;
      final compact = wide && b.height < 460;
      final List<_BackupSnapshot64> snapshots = backup
          ? _localExamples
          : values['cloudSnapshots'] ??= <_BackupSnapshot64>[];
      final last = snapshots.firstOrNull;
      final canCreate = selected().isNotEmpty;
      final GlobalKey? warning = canCreate
          ? null
          : values['backupWarning'] ??= GlobalKey();
      void revealWarning() {
        final target = warning?.currentContext;
        if (target != null) Scrollable.ensureVisible(target, alignment: .64);
      }

      void create() {
        final parts = selected();
        if (parts.isEmpty) {
          revealWarning();
          return;
        }
        previewAction(
          context,
          '新建备份',
          '将保存' + parts + '。登录信息、密钥和本地字幕不包含在内。',
          '创建',
          () {
            snapshots.insert(0, (
              name: backup ? '本机备份 · ${count + 1}' : '云端备份 · ${count + 1}',
              date: '刚刚',
              detail: '预览',
              parts: parts.split('、'),
            ));
            values['newBackup'] = count + 1;
            message('已在预览中创建备份');
          },
        );
      }

      final createButton = compact
          ? IconButton.filled(
              tooltip: '新建备份',
              style: IconButton.styleFrom(
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
              onPressed: canCreate ? create : null,
              icon: const Icon(Icons.add_rounded),
            )
          : FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: backup ? const Size(0, 44) : null,
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
              onPressed: canCreate ? create : null,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('新建备份'),
            );
      final newFile = backup
          ? individual(
              'command:create',
              '新建备份',
              Icons.add_rounded,
              create,
              createButton,
            )
          : createButton;
      summary.add(
        identity(
          cloud ? Icons.cloud_outlined : Icons.folder_open_rounded,
          cloud ? 'WebDAV 云端存储' : '本机备份',
          cloud
              ? count > 0
                    ? '示例备份 · 刚刚'
                    : history
                    ? '云端示例 · 2 份备份'
                    : '云端暂无备份 · 可从本机新建'
              : last == null
              ? '尚无备份'
              : '最近备份 · ' + last.date,
          action: compact ? newFile : null,
        ),
      );
      final choices = [
        for (final (name, icon) in [
          ('关注与分组+', AstraIcons.heart),
          ('偏好与布局+', Icons.tune_rounded),
          ('观看历史-', AstraIcons.recent),
        ])
          setting(name, icon: icon),
      ];
      final shown = [
        for (final (i, value) in scope.values.indexed)
          if (!backup || !separated('setting:' + value)) choices[i],
      ];
      if (shown.isNotEmpty) {
        if (backup && compact) {
          summary.addAll([
            _ru64SectionTitle(t64, '备份内容', compact: true),
            Theme(
              data: theme.copyWith(visualDensity: VisualDensity.compact),
              child: _ru64Group(context, compact: true, children: shown),
            ),
          ]);
        } else {
          group(summary, '备份内容', shown);
        }
      }
      summary.addAll([
        if (!compact && (!backup || !separated('command:create'))) ...[
          const SizedBox(height: 12),
          newFile,
        ],
        Padding(
          key: warning,
          padding: EdgeInsets.fromLTRB(4, backup && compact ? 6 : 10, 4, 0),
          child: txt(
            canCreate ? '登录信息、密钥和本地字幕不随备份传输。' : '请至少选择一项备份内容',
            color: canCreate ? t64.inkSubtle : t64.danger,
            bold: !canCreate,
            size: 12,
            lines: 2,
          ),
        ),
      ]);
      if (cloud)
        group(summary, '连接与计划', [
          row(
            'dav-server',
            Icons.dns_outlined,
            '服务器与账号',
            '查看连接配置',
            () => fire('ui.data.webdav-config'),
            fixed: true,
          ),
          row(
            'dav-auto',
            Icons.schedule_outlined,
            '自动备份',
            '选择备份内容和时间',
            () => fire('ui.data.auto'),
          ),
          row(
            'dav-help',
            Icons.help_outline_rounded,
            '连接帮助',
            '查看支持的服务与配置示例',
            () => fire('ui.data.webdav-help'),
          ),
        ]);
      final transfer = [
        if (!cloud)
          row(
            'webdav',
            Icons.cloud_outlined,
            'WebDAV',
            '管理云端备份',
            () => fire('route.WebDavPage'),
          ),
        if (cloud) ...[
          row(
            'upload',
            Icons.cloud_upload_outlined,
            '上传到云端',
            '本机 → WebDAV',
            () => previewAction(
              context,
              '上传备份',
              '在云端保存一份新的备份。',
              '上传',
              () => message('上传预览完成'),
            ),
            fixed: true,
          ),
          row(
            'download',
            Icons.cloud_download_outlined,
            '从云端下载',
            'WebDAV → 本机',
            () => previewAction(
              context,
              '下载备份',
              '仅保存文件，保留当前配置。',
              '下载',
              () => message('下载预览完成'),
            ),
            fixed: true,
          ),
        ],
        row(
          'sync',
          Icons.devices_rounded,
          '设备同步',
          '同一网络内传输配置',
          () => fire('route.RemoteSync'),
        ),
        if (backup)
          row('tv', Icons.tv_rounded, '同步到电视', '在接收端确认后传输', () {
            if (selected().isEmpty) {
              revealWarning();
              return;
            }
            previewAction(
              context,
              '同步到电视',
              '向客厅电视发送${selected()}。请在电视上核对接收请求。',
              '发送',
              () => message('已完成电视同步预览'),
            );
          }),
        row(
          'local',
          Icons.folder_open_rounded,
          '本地文件',
          '选择已有备份并预览内容',
          backup
              ? () => _pickLocalExample(context)
              : () => previewAction(
                  context,
                  '恢复预览',
                  '恢复前会列出受影响的数据。此处为离线预览。',
                  '查看',
                  () => message('选择一条记录查看恢复范围'),
                ),
          fixed: !backup,
        ),
      ];
      if (backup) {
        const links = [
          'command:webdav',
          'command:sync',
          'command:tv',
          'command:local',
        ];
        final entries = [
          for (final (i, id) in links.indexed)
            if (!separated(id))
              if (id == 'command:local' && localAnchor != null)
                KeyedSubtree(key: localAnchor, child: transfer[i])
              else
                transfer[i],
        ];
        controls.add(
          zoneHost(
            1,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ru64SectionTitle(t64, '保存与传输', compact: compact),
                if (entries.isNotEmpty)
                  _ru64Group(context, compact: compact, children: entries),
              ],
            ),
          ),
        );
        controls.add(
          _ru64SectionTitle(
            t64,
            '备份记录 · ${snapshots.length}',
            compact: compact,
            trailing: TextButton.icon(
              key: const ValueKey('backup-dir'),
              style: TextButton.styleFrom(
                shape: SurfaceScale64.squircle(10),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => _chooseBackupFolder(context),
              icon: const Icon(Icons.folder_outlined, size: 17),
              label: Text(_previewFolders[_folderIndex]),
            ),
          ),
        );
        controls.add(
          _ru64Group(
            context,
            compact: compact,
            children: [
              if (snapshots.isEmpty)
                ListTile(title: txt('此目录还没有备份', color: t64.inkMuted)),
              for (final f in snapshots)
                ListTile(
                  key: ValueKey('backup-file-' + f.name),
                  leading: Icon(switch (f.parts) {
                    ['关注与分组'] => AstraIcons.heart,
                    ['偏好与布局'] => Icons.tune_rounded,
                    _ => AstraIcons.recent,
                  }, size: 20, color: t64.accent),
                  title: txt(f.name, bold: true, color: t64.ink, lines: 2),
                  subtitle: _ru64TabularTxt(
                    f.date + ' · ' + f.detail,
                    size: 12,
                    color: t64.inkMuted,
                  ),
                  trailing: IconButton(
                    tooltip: f.name + '的操作',
                    onPressed: () => _localActions(context, f),
                    icon: Icon(
                      Icons.more_horiz_rounded,
                      size: 20,
                      color: t64.inkMuted,
                    ),
                  ),
                  onTap: () => _reviewLocal(context, f),
                ),
            ],
          ),
        );
      } else {
        group(controls, '同步方向', transfer);
        group(controls, '备份记录', [
          if (!history && snapshots.isEmpty) const ListTile(title: Text('此处还没有备份')),
          for (final file in snapshots)
            row(
              'restore',
              Icons.history_rounded,
              file.name,
              file.date + ' · ' + file.parts.join('、'),
              () => _reviewLocal(context, file),
              fixed: true,
            ),
          for (final title in [if (history) ...['周末看播', '关注列表']])
            row(
              'restore',
              Icons.history_rounded,
              title,
              title == '关注列表'
                  ? '昨天 21:08 · 34 KB'
                  : '今天 09:41 · 268 KB',
              () => previewAction(
                context,
                '恢复备份',
                '将从「' + title + '」恢复选中的数据。确认前不会覆盖当前内容。',
                '恢复',
                () => message('已预览恢复「' + title + '」'),
              ),
              fixed: true,
            ),
        ]);
      }
    } else {
      final name = sync
          ? '设备同步'
          : remote
          ? '播放遥控'
          : '屏幕镜像';
      final IconData icon = sync
          ? Icons.sync_rounded
          : remote
          ? Icons.settings_remote_outlined
          : Icons.screen_share_outlined;
      Future<void> connection([VoidCallback? next]) async {
        if (joined) {
          if (next != null) {
            next();
            return;
          }
          update(() {
            values['joined'] = false;
            values.remove('deviceNote');
          });
          return;
        }
        await previewAction(
          context,
          '选择接收设备',
          '客厅电视 · 同一网络\n请在接收端确认本次' + name + '请求。',
          '连接',
          () {
            values['joined'] = true;
            values.remove('deviceNote');
          },
          secondaryRoute: sync
              ? null
              : remote
              ? 'ui.remote.sender'
              : 'ui.remote.screen',
        );
        if (mounted && values['joined'] == true) next?.call();
      }

      summary.add(
        identity(
          failed ? Icons.link_off_rounded : icon,
          failed
              ? '连接已中断'
              : joined
              ? '客厅电视'
              : remote
              ? '尚未连接播放设备'
              : sync
              ? '选择同步设备'
              : '等待接收画面',
          failed
              ? '检查接收端和网络后重试。'
              : joined
              ? '已连接 · 本地网络'
              : sync
              ? '选择同步内容，再连接另一台设备。'
              : remote
              ? '在电视上开启遥控接收。'
              : '在接收端允许显示画面。',
          danger: failed,
          positive: joined && !failed,
        ),
      );
      if (!joined) {
        group(summary, '连接方式', [
          row(
            'find',
            Icons.wifi_find_rounded,
            failed ? '重新查找设备' : '查找附近设备',
            '两台设备需在同一网络中',
            () => connection(),
          ),
          row(
            'pair',
            Icons.dialpad_rounded,
            '配对码连接',
            '在接收端查看配对码',
            () => previewAction(
              context,
              '配对码连接',
              '确认接收端也显示「82 64 10」。这是演示配对码，请勿输入真实凭据。',
              '配对',
              () {
                values['joined'] = true;
                values.remove('deviceNote');
              },
            ),
            fixed: true,
          ),
          if (sync)
            row(
              'manual',
              Icons.edit_rounded,
              '手动添加设备',
              '输入接收端地址或扫码',
              () => fire('ui.remote.manual'),
            ),
          if (remote)
            row(
              'receiver',
              Icons.devices_rounded,
              '在本机接收遥控',
              '管理接收开关与已配对设备',
              () => fire('ui.remote.receiver'),
            ),
        ]);
      } else {
        summary.addAll([
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              shape: SurfaceScale64.squircle(SurfaceScale64.control),
              side: BorderSide(color: t64.cardHairline, width: t64.borderWidth),
            ),
            onPressed: () => connection(),
            icon: const Icon(Icons.link_off_rounded, size: 17),
            label: const Text('断开连接'),
          ),
        ]);
      }
      if (remote && joined) {
        group(summary, '本机遥控', [
          row(
            'receiver',
            Icons.devices_rounded,
            '在本机接收遥控',
            '管理接收开关与已配对设备',
            () => fire('ui.remote.receiver'),
          ),
        ]);
      }
      if (sync) {
        group(controls, '同步内容', [
          setting('关注与分组+', icon: AstraIcons.heart),
          setting('偏好与布局+', icon: Icons.dashboard_customize_outlined),
          setting('观看历史-', icon: AstraIcons.recent),
        ]);
        if (selected().isEmpty || values['deviceNote'] != null) {
          final isErr = selected().isEmpty;
          controls.add(
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _ru64Card(
                  t64,
                  radius: SurfaceScale64.control,
                  color: Color.alphaBlend(
                    (isErr ? t64.danger : t64.accent).withValues(
                      alpha: t64.isDark ? 0.14 : 0.08,
                    ),
                    t64.surface,
                  ),
                  borderColor: (isErr ? t64.danger : t64.accent).withValues(
                    alpha: t64.isDark ? 0.36 : 0.24,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    child: txt(
                      isErr ? '请至少选择一项同步内容' : values['deviceNote'],
                      color: isErr ? t64.danger : t64.onAccentSoft,
                      bold: isErr,
                      size: 13,
                      lines: 2,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        group(controls, '传输方向', [
          for (final send in [true, false])
            row(
              send ? 'send' : 'receive',
              send ? Icons.north_east_rounded : Icons.south_west_rounded,
              send ? '发送到另一台设备' : '接收其他设备的数据',
              send ? '本机 → 接收端' : '接收端 → 本机',
              () {
                final parts = selected();
                if (parts.isEmpty) {
                  update(() => values.remove('deviceNote'));
                  return;
                }
                connection(
                  () => previewAction(
                    context,
                    '核对同步内容',
                    (send ? '本机 → 客厅电视' : '客厅电视 → 本机') +
                        '。将传输' +
                        parts +
                        '。登录信息及密钥保留在本机。',
                    send ? '发送' : '接收',
                    () => message(send ? '已预览发送到客厅电视' : '已预览从客厅电视接收'),
                  ),
                );
              },
              fixed: true,
            ),
        ]);
      } else if (remote) {
        if (joined) {
          final int channel = values['channel'] ?? 0;
          final bool playing = values['playing'] ?? true;
          group(controls, playing ? '正在播放' : '已暂停', [
            ListTile(
              leading: ClipPath(
                clipper: ShapeBorderClipper(shape: SurfaceScale64.squircle(8)),
                child: SizedBox(width: 58, height: 40, child: photo(channel)),
              ),
              title: txt(_stories[channel].$2, bold: true, color: t64.ink),
              subtitle: txt(_stories[channel].$3, size: 12, color: t64.inkMuted),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: t64.surfaceSecondary,
                  shape: SurfaceScale64.squircle(
                    SurfaceScale64.control,
                    side: BorderSide(
                      color: t64.cardHairline,
                      width: t64.borderWidth,
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final n in [-1, 0, 1])
                        bitIcon(
                          'transport$n',
                          n < 0
                              ? '上一台'
                              : n > 0
                              ? '下一台'
                              : playing
                              ? '暂停'
                              : '播放',
                          IconButton(
                            onPressed: () => update(() {
                              if (n == 0) {
                                values['playing'] = !playing;
                              } else {
                                values['channel'] =
                                    (channel + n) % _stories.length;
                              }
                            }),
                            icon: Icon(
                              n < 0
                                  ? AstraIcons.previous
                                  : n > 0
                                  ? AstraIcons.next
                                  : playing
                                  ? Icons.pause_circle_filled_rounded
                                  : AstraIcons.play,
                              size: n == 0 ? 32 : 21,
                              color: n == 0 ? t64.accent : t64.ink,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ]);
        }
        group(controls, '遥控操作', [
          row(
            'pad',
            Icons.control_camera_rounded,
            '遥控器',
            '播放、返回、全屏与静音',
            () => connection(() => fire('ui.remote.dpad')),
          ),
          row(
            'rooms',
            AstraIcons.switchRoom,
            '选择直播间',
            '从关注列表切换频道',
            () => connection(() => chooseDeviceChannel(context)),
          ),
          row(
            'link',
            Icons.link_rounded,
            '推送直播链接',
            '在接收端打开直播间',
            () => connection(() => fire('ui.remote.push')),
          ),
          row(
            'mirror',
            AstraIcons.cast,
            '屏幕镜像',
            '查看接收端实时画面',
            () => fire('route.ScreenMirror'),
          ),
        ]);
      } else {
        final mode = values['适应屏幕+'] == false ? BoxFit.cover : BoxFit.contain;
        final showState = values['显示连接状态+'] != false;
        Widget picture() => Image(image: img('fly_2.jpg'), fit: mode);
        Future<void> expand() async {
          final stop = await surface<bool>(
            context,
            PanelMode64.confirm,
            '屏幕镜像预览',
            (page) {
              final tokens = PureLiveTokens64.of(page);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PanelTitle64(
                    showState ? '客厅电视 · 演示' : '屏幕镜像',
                    close: () => Navigator.pop(page, false),
                    action: IconButton(
                      tooltip: '退出全屏',
                      onPressed: () => Navigator.pop(page, false),
                      icon: const Icon(Icons.fullscreen_exit_rounded, size: 20),
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: tokens.borderWidth,
                    color: tokens.hairline,
                  ),
                  Expanded(
                    child: ColoredBox(
                      color: Colors.black,
                      child: ClipRect(child: picture()),
                    ),
                  ),
                  Divider(
                    height: 1,
                    thickness: tokens.borderWidth,
                    color: tokens.hairline,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(page, false),
                          child: const Text('返回'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            foregroundColor: tokens.danger,
                          ),
                          onPressed: () => Navigator.pop(page, true),
                          child: const Text('停止镜像'),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
            width: math.min(b.width - 24, 640),
            height: math.min(b.height - 24, 460),
          );
          if (mounted && stop == true) await connection();
        }

        controls.add(_ru64SectionTitle(t64, '画面预览', compact: shortDevice));
        controls.add(
          _ru64Card(
            t64,
            radius: SurfaceScale64.card,
            color: joined ? Colors.black : t64.surfaceSecondary,
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: joined
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Colors.black),
                        picture(),
                        Positioned(
                          bottom: 8,
                          right: 8,
                          child: IconButton.filled(
                            tooltip: '全屏预览',
                            onPressed: expand,
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xCC0D1119),
                              foregroundColor: Colors.white,
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.20),
                                width: 0.75,
                              ),
                              shape: SurfaceScale64.squircle(
                                SurfaceScale64.control,
                              ),
                            ),
                            icon: const Icon(Icons.fullscreen_rounded),
                          ),
                        ),
                        if (showState)
                          Positioned(
                            top: 8,
                            left: 8,
                            child: _ru64VideoGlass(
                              t64,
                              radius: 10,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6.5,
                                    height: 6.5,
                                    decoration: BoxDecoration(
                                      color: t64.success,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Text(
                                    '已连接 · 客厅电视',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    )
                  : Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ru64IconWell(
                            t64,
                            Icons.desktop_windows_outlined,
                            color: t64.inkMuted,
                            size: 46,
                            iconSize: 24,
                            radius: 14,
                          ),
                          const SizedBox(height: 8),
                          txt(
                            '连接后显示接收端画面',
                            size: 13,
                            color: t64.inkMuted,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        );
        group(controls, '显示选项', [
          setting('适应屏幕+', icon: Icons.fit_screen_rounded),
          setting('显示连接状态+', icon: Icons.network_check_rounded),
        ]);
      }
    }
    if (!sync &&
        values['deviceNote'] != null &&
        (!(backup || cloud) || selected().isNotEmpty))
      summary.insert(
        1,
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _ru64Card(
              t64,
              radius: SurfaceScale64.control,
              color: t64.accentSoft,
              borderColor: t64.accent.withValues(
                alpha: t64.isDark ? 0.36 : 0.24,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                child: _ru64TabularTxt(
                  values['deviceNote'],
                  size: 13,
                  color: t64.onAccentSoft,
                  bold: true,
                  lines: 3,
                ),
              ),
            ),
          ),
        ),
      );
    if (backup) {
      // On a short screen, begin the second view at the last transfer
      // action. The final view ends at the last record, even if the default
      // row height changes. Keep both columns available during the scroll.
      if (scrollStep > 0 && values['backupAligned'] != true) {
        values['backupAligned'] = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !subpageScroll.hasClients) return;
          final pos = subpageScroll.position;
          if (!pos.hasContentDimensions) return;
          final start = localAnchor?.currentContext?.findRenderObject();
          if (start != null) {
            pos.ensureVisible(start);
          } else {
            // A viewport with less than one row of movement can display
            // both the group label and the last file by sharing the padding.
            final end = pos.maxScrollExtent;
            pos.jumpTo(end < 44 ? end / 2 : end);
          }
        });
      }
      // A scroll board keeps the complete page. Only the initial offset changes.
      Widget column(List<Widget> nodes, {required bool primary}) =>
          SingleChildScrollView(
            key: ValueKey(primary ? 'backup-main' : 'backup-status'),
            primary: false,
            controller: primary ? subpageScroll : null,
            padding: EdgeInsets.fromLTRB(inset, 6, inset, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: nodes,
            ),
          );
      final split = wide && widget.fontScale <= 1.35;
      return frame(
        context,
        b.title,
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: split ? 1100 : 660),
            child: split
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: math.min(b.width * .42, 432),
                        child: column(summary, primary: false),
                      ),
                      Expanded(child: column(controls, primary: true)),
                    ],
                  )
                : column([...summary, ...controls], primary: true),
          ),
        ),
        hasToolRegion: true,
      );
    }
    if (devicePanel) {
      // Scroll states show the actual lower group; preserve earlier controls
      // and a continuous gesture path back to the connection status.
      final split =
          b.wide && b.width >= 800 && widget.fontScale <= 1.35 ||
          code == 'ScreenMirror' && shortDevice && b.width >= 684;
      final initial = scrollStep > 0 && !split;
      Widget region(int zone, List<Widget> rows) => zoneHost(
        zone,
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
      );
      Widget pane(String name, List<Widget> rows, {bool main = false}) {
        final start = ValueKey(name + '-start'), end = ValueKey(name + '-end');
        return CustomScrollView(
          primary: false,
          controller: main ? subpageScroll : null,
          key: ValueKey('device-' + name),
          center: initial ? end : start,
          slivers: [
            for (final (i, node) in rows.indexed)
              SliverToBoxAdapter(
                key: i == 0 ? start : end,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    i == 0 ? 6 : 0,
                    inset,
                    i + 1 == rows.length ? 22 : 0,
                  ),
                  child: node,
                ),
              ),
          ],
        );
      }

      final first = region(1, summary);
      final second = region(2, controls);
      return frame(
        context,
        b.title,
        Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: split ? 1100 : 680),
            child: split
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: math.min(b.width * .42, 432),
                        child: pane('connection', [first]),
                      ),
                      Expanded(child: pane('detail', [second], main: true)),
                    ],
                  )
                : pane('combined', [first, second], main: true),
          ),
        ),
        hasToolRegion: true,
      );
    }
    Widget list(List<Widget> nodes, String name) => ListView(
      primary: false,
      controller: cloud && name != 'actions' ? subpageScroll : null,
      key: ValueKey(name),
      padding: EdgeInsets.fromLTRB(inset, 6, inset, 20),
      children: nodes,
    );
    return frame(
      context,
      b.title,
      wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: math.min(b.width * .42, 420),
                  child: list(summary, 'status'),
                ),
                Expanded(child: list(controls, 'actions')),
              ],
            )
          : list([...summary, ...controls], 'combined'),
    );
  }
}
