part of 'framework.dart';

/// The current Studio build is an offline design preview. Package types are
/// examples of the respective platform, not URLs or downloadable binaries.
extension _ReleasePreview64 on _Frame {
  String _packageHint(int index) => switch (index) {
    0 => '适用于大多数 64 位 ARM 手机和平板。',
    1 => '适用于使用 32 位 ARM 系统的设备。',
    2 => '适用于 x86_64 设备或模拟器。',
    3 => '适用于支持 TrollStore 的系统版本。',
    4 => '需要先签名，再通过兼容的工具安装。',
    5 => '解压后使用，适用于 x64 Linux。',
    6 => '打开磁盘映像并将应用拖入“应用程序”。',
    7 => '解压后移动完整的应用程序包。',
    8 => '解压到可写目录，保留同目录下的依赖文件。',
    _ => '通过 Windows 安装程序更新。',
  };

  void _installGuide(BuildContext context, int selected) {
    final help = switch (_releaseSystem) {
      'Windows' =>
        selected == 9
            ? '退出正在运行的客户端，核对安装目录后再运行安装程序。'
            : '先关闭旧版，解压到单独目录。确认新版本可用后再整理旧目录。',
      'macOS' => '请先退出 PureLive，再将应用放入“应用程序”。遇到系统验证提示时，先核实发布者和文件来源。',
      'Linux' => '请核对处理器架构和系统依赖，解压到单独目录，保留整个应用目录。',
      'iPad' || 'iPhone' => '请按发布页说明核对设备、系统版本和签名要求。此预览不会在设备上安装描述文件或应用。',
      _ => '先核对系统架构和原安装包签名。遇到签名不一致的提示时，请先备份数据并核对版本来源。',
    };
    surface<void>(
      context,
      PanelMode64.tools,
      '安装说明',
      (ctx) => Column(
        children: [
          const PanelTitle64('安装说明'),
          Expanded(
            child: ListView(
              key: const ValueKey('release-guide-body'),
              primary: false,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                _s64Heading(
                  ctx,
                  _releaseSystem + ' · ' + _releaseFiles64[selected].$2,
                ),
                _s64Card(
                  ctx,
                  radius: 14,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: _releaseText(_packageHint(selected)),
                  ),
                ),
                _s64Heading(ctx, '使用前'),
                _s64Card(
                  ctx,
                  radius: 14,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: _releaseText(help),
                  ),
                ),
                _s64Heading(ctx, '来源核对'),
                _s64Card(
                  ctx,
                  radius: 14,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: _releaseText(
                      '从项目正式发布页核对版本、文件名和校验值。Studio 仅作离线演示，不提供本次预览的安装文件。',
                      muted: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      width: 436,
    );
  }

  void _packagePreview(BuildContext context, int selected) {
    final choices = _releaseChoices;
    final title = _ipa ? '发行说明' : '下载预览';
    bool source = false;
    surface<void>(
      context,
      PanelMode64.tools,
      title,
      (_) => StatefulBuilder(
        builder: (ctx, refresh) {
          final t64 = PureLiveTokens64.of(ctx);
          return Column(
            children: [
              PanelTitle64(
                source ? '文件来源' : title,
                back: source ? () => refresh(() => source = false) : null,
              ),
              Expanded(
                child: ListView(
                  key: ValueKey(
                    source ? 'release-source-details' : 'release-package-list',
                  ),
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: source
                      ? [
                          _s64Heading(ctx, 'GitHub Releases'),
                          _releaseText('项目正式发布页会列出各平台文件。这里只展示来源，不会访问网络。'),
                          const SizedBox(height: 12),
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: t64.surfaceSecondary,
                              shape: SurfaceScale64.squircle(
                                10,
                                side: BorderSide(
                                  color: t64.cardHairline,
                                  width: t64.borderWidth,
                                ),
                              ),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: SelectableText(
                                _aboutAddress64 + '/releases',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.5,
                                  color: t64.ink,
                                ),
                              ),
                            ),
                          ),
                          _s64Heading(ctx, '已选规格'),
                          _s64Pill(
                            ctx,
                            _releaseSystem + ' · ' + _releaseFiles64[selected].$2,
                            fontSize: 12.5,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                          ),
                        ]
                      : [
                          _s64Heading(
                            ctx,
                            _releaseSystem +
                                ' · ' +
                                (choices.length > 1 ? '选择规格' : '文件规格'),
                          ),
                          _s64Group(ctx, [
                            for (final i in choices)
                              Semantics(
                                selected: i == selected,
                                child: ListTile(
                                  key: ValueKey('release-option-$i'),
                                  selected: selected == i,
                                  selectedTileColor: t64.accentSoft.withValues(
                                    alpha: 0.65,
                                  ),
                                  title: Text(
                                    _releaseFiles64[i].$2,
                                    style: TextStyle(
                                      fontWeight: selected == i
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: selected == i
                                          ? t64.onAccentSoft
                                          : t64.ink,
                                    ),
                                  ),
                                  subtitle: Text(_packageHint(i)),
                                  trailing: Icon(
                                    selected == i
                                        ? Icons.radio_button_checked
                                        : Icons.radio_button_unchecked,
                                    size: 20,
                                    color: selected == i
                                        ? t64.accent
                                        : t64.inkSubtle,
                                  ),
                                  onTap: () {
                                    refresh(() => selected = i);
                                    _releaseSave('releaseFormat', i);
                                  },
                                ),
                              ),
                          ]),
                          const SizedBox(height: 12),
                          _s64Group(ctx, [
                            ListTile(
                              key: const ValueKey('release-source'),
                              title: const Text('文件来源'),
                              subtitle: const Text('GitHub Releases'),
                              trailing: Icon(
                                Icons.chevron_right_rounded,
                                size: 19,
                                color: t64.inkSubtle,
                              ),
                              onTap: () => refresh(() => source = true),
                            ),
                          ]),
                          const SizedBox(height: 14),
                          _releaseText(
                            _ipa
                                ? 'iPhone 和 iPad 需按发布说明选择适用的 IPA。此处仅预览，不会下载安装。'
                                : '选择仅影响当前演示的安装说明，不会创建下载任务。',
                            muted: true,
                          ),
                        ],
                ),
              ),
            ],
          );
        },
      ),
      width: 436,
    );
  }

  Widget releaseCheck(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final split = b.width >= 780 && widget.fontScale * b.scale <= 1.4;
    final compact = b.height < 460;
    final failed =
        b.stage == 'error' && !_releaseValue('releaseRetried', false);
    final automatic = autoUpdatePreview;
    final choices = _releaseChoices;
    final picked = _releaseValue('releaseFormat', choices.first);
    final selected = choices.contains(picked) ? picked : choices.first;
    void toggle() => toggleUpdatePreview();
    void history() => fire('route.VersionHistory');
    final rows = <Widget>[];
    void link(
      String id,
      String title,
      IconData icon,
      VoidCallback run, {
      bool flip = false,
    }) {
      addBit(id, title, icon, run, words: true, active: flip && automatic);
      if (!separated(id))
        rows.add(
          inlineBit(
            id,
            ListTile(
              key: ValueKey(id),
              onTap: run,
              dense: compact || b.desktop || density == 2,
              minTileHeight: compact || b.desktop ? 48 : 54,
              leading: Icon(icon, size: 20, color: t64.accent),
              title: txt(title, size: 15, lines: 2, color: t64.ink),
              trailing: flip
                  ? Switch.adaptive(value: automatic, onChanged: (_) => run())
                  : Icon(
                      Icons.chevron_right_rounded,
                      size: 19,
                      color: t64.inkSubtle,
                    ),
            ),
          ),
        );
    }

    link('release:auto', '自动检查更新', Icons.autorenew_rounded, toggle, flip: true);
    link('release:history', '版本历史', AstraIcons.recent, history);
    final prefs = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(0, compact ? 6 : 12, 0, compact ? 2 : 6),
          child: _s64Card(
            context,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: ShapeDecoration(
                      color: t64.surfaceSecondary,
                      shape: SurfaceScale64.squircle(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Image(image: img('brand.png'), width: 40, height: 40),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        txt(
                          'PureLive Studio',
                          size: 18,
                          bold: true,
                          lines: 2,
                          color: t64.ink,
                        ),
                        const SizedBox(height: 3),
                        _s64TabText(
                          '6.4 · ' + _releaseSystem + ' 设计预览',
                          size: 12.5,
                          color: t64.inkMuted,
                          lines: 2,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (rows.isNotEmpty) ...[
          _s64Heading(context, '版本与偏好'),
          _s64Group(context, rows),
        ],
      ],
    );
    Widget action(
      String id,
      String label,
      IconData icon,
      VoidCallback tap, {
      bool primary = false,
    }) {
      final glyph = Icon(icon, size: 18);
      final key = ValueKey(id);
      final child = primary
          ? FilledButton.icon(
              key: key,
              onPressed: tap,
              icon: glyph,
              label: Text(label),
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
            )
          : TextButton.icon(
              key: key,
              onPressed: tap,
              icon: glyph,
              label: Text(label),
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 48),
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
            );
      return individual(id, label, icon, tap, child);
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _s64Heading(context, failed ? '检查失败' : '更新预览'),
        _s64Group(context, [
          ListTile(
            leading: DecoratedBox(
              decoration: ShapeDecoration(
                color: (failed ? t64.danger : t64.accent).withValues(
                  alpha: t64.isDark ? 0.18 : 0.10,
                ),
                shape: SurfaceScale64.squircle(11),
              ),
              child: SizedBox.square(
                dimension: 36,
                child: Icon(
                  failed
                      ? Icons.cloud_off_rounded
                      : Icons.system_update_alt_rounded,
                  size: 20,
                  color: failed ? t64.danger : t64.accent,
                ),
              ),
            ),
            title: _s64TabText(
              failed ? '暂时无法获取版本信息' : 'PureLive 6.4 · 预览版',
              bold: true,
              size: 16,
              lines: 2,
              color: t64.ink,
            ),
            subtitle: Text(
              failed ? '离线示例加载失败，请重试。' : '优化直播间工具编辑，统一设置分组、菜单与确认操作。',
            ),
          ),
          if (!failed)
            ListTile(
              leading: Icon(
                Icons.inventory_2_outlined,
                size: 20,
                color: t64.accent,
              ),
              title: Text(
                _releaseFiles64[selected].$2,
                key: const ValueKey('release-format'),
              ),
              subtitle: Text(_packageHint(selected)),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                if (failed)
                  action(
                    'release:detailRetry',
                    '重试',
                    Icons.refresh_rounded,
                    () => _releaseSave('releaseRetried', true),
                    primary: true,
                  )
                else ...[
                  action(
                    'release:detailPackage',
                    _ipa ? '查看发行说明' : '预览下载',
                    _ipa ? Icons.article_outlined : Icons.download_rounded,
                    () => _packagePreview(context, selected),
                    primary: true,
                  ),
                  action(
                    'release:detailGuide',
                    '查看安装说明',
                    Icons.info_outline_rounded,
                    () => _installGuide(context, selected),
                  ),
                ],
              ],
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
          child: _releaseText('Studio 离线示例，不会检查网络、下载或安装软件。', muted: true),
        ),
      ],
    );
    return _releaseLayout(context, '检查更新', split, prefs, body);
  }
}
