part of 'framework.dart';

const _aboutAddress64 = 'https://github.com/wzgrx/PureLive';
const _aboutVersion64 =
    'PureLive Studio 6.4 · 设计预览 (主线基线 v6.1.1+6102 · 413f5467c)';

extension _AboutView64 on _Frame {
  Future<bool> _copyAbout(String source) async {
    try {
      await Clipboard.setData(ClipboardData(text: source));
      return true;
    } catch (_) {
      return false;
    }
  }

  void _projectInfo(BuildContext context) {
    bool? copied;
    surface<void>(
      context,
      PanelMode64.confirm,
      '项目主页',
      (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final t64 = PureLiveTokens64.of(ctx);
          return Column(
            children: [
              const PanelTitle64('项目主页'),
              Divider(
                height: 1,
                thickness: t64.borderWidth,
                color: t64.hairline,
              ),
              Expanded(
                child: ListView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                  children: [
                    Text(
                      'PureLive 在 GitHub 上开源。可复制下方地址，在浏览器中查看源码与反馈。',
                      style: TextStyle(color: t64.inkMuted, height: 1.5),
                    ),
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
                          _aboutAddress64,
                          style: TextStyle(
                            color: t64.ink,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      key: const ValueKey('about-copy-url'),
                      style: FilledButton.styleFrom(
                        shape: SurfaceScale64.squircle(SurfaceScale64.control),
                      ),
                      onPressed: () async {
                        final ok = await _copyAbout(_aboutAddress64);
                        if (ctx.mounted) refresh(() => copied = ok);
                      },
                      icon: Icon(
                        copied == true ? Icons.check_rounded : Icons.copy_rounded,
                        size: 17,
                      ),
                      label: Text(copied == true ? '项目地址已复制' : '复制项目地址'),
                    ),
                    if (copied == false)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '请选择上方地址手动复制。',
                          style: TextStyle(color: t64.inkMuted, fontSize: 12.5),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
      height: widget.fontScale * b.scale > 1.12 ? 306 : 244,
    );
  }

  void _noticeInfo(BuildContext context) {
    surface<void>(
      context,
      PanelMode64.tools,
      '项目声明',
      (ctx) {
        final t64 = PureLiveTokens64.of(ctx);
        return Column(
          children: [
            const PanelTitle64('项目声明'),
            Divider(
              height: 1,
              thickness: t64.borderWidth,
              color: t64.hairline,
            ),
            Expanded(
              child: ListView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  for (final item in const [
                    (
                      '关于项目',
                      '纯粹直播（PureLive）是一个开源直播客户端。直播内容由对应平台提供，项目不托管或分发直播流。',
                    ),
                    (
                      '本地数据',
                      '关注、观看记录与设置在本地管理。使用第三方平台、同步或翻译服务时，请留意所选服务的数据处理说明。',
                    ),
                    ('使用说明', '请遵守来源平台的使用规则，尊重主播与内容创作者的权利。'),
                    (
                      '当前预览',
                      '此处为 PureLive Studio 设计预览。版本信息采用离线示例，检查更新不会下载或安装应用。',
                    ),
                  ]) ...[
                    _s64Heading(ctx, item.$1),
                    _s64Card(
                      ctx,
                      radius: 14,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(
                          item.$2,
                          style: TextStyle(
                            color: t64.ink,
                            height: 1.62,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
      },
      width: 424,
    );
  }

  Widget aboutOverview(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final compact = b.height < 460;
    final tight = b.height < 730;
    final projectFirst = b.stage.startsWith('scroll');
    final automatic = autoUpdatePreview;
    final versionCopied = values['aboutVersionCopied'];
    void copyVersion() async {
      final done = await _copyAbout(_aboutVersion64);
      update(() => values['aboutVersionCopied'] = done);
    }

    void toggle() => toggleUpdatePreview();
    final badge = individual(
      'about:version',
      '复制版本',
      Icons.copy_rounded,
      copyVersion,
      Tooltip(
        message: '复制版本',
        triggerMode: TooltipTriggerMode.manual,
        child: TextButton.icon(
          key: const ValueKey('about-version'),
          onPressed: copyVersion,
          icon: Icon(
            versionCopied == true ? Icons.check_rounded : Icons.copy_rounded,
            size: 14,
            color: versionCopied == true ? t64.success : t64.onAccentSoft,
          ),
          label: Text(
            versionCopied == true
                ? '6.4 · 已复制'
                : versionCopied == false
                ? '6.4 · 复制失败，重试'
                : 'PureLive 6.4',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: [ui.FontFeature.tabularFigures()],
            ),
          ),
          style: TextButton.styleFrom(
            backgroundColor: t64.accentSoft,
            foregroundColor: t64.onAccentSoft,
            side: BorderSide(
              color: t64.accent.withValues(alpha: t64.isDark ? 0.28 : 0.18),
              width: 0.75,
            ),
            shape: SurfaceScale64.squircle(11),
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
        ),
      ),
    );
    final logo = _s64Card(
      context,
      radius: compact ? 13 : 20,
      child: Padding(
        padding: EdgeInsets.all(compact ? 5 : 10),
        child: Image(
          image: img('brand.png'),
          width: compact
              ? 32
              : tight
              ? 43
              : 56,
        ),
      ),
    );
    final name = txt(
      '纯粹直播',
      size: compact ? 17 : 20,
      bold: true,
      lines: 2,
      color: t64.ink,
    );
    final hero = Padding(
      padding: EdgeInsets.fromLTRB(
        12,
        compact
            ? 5
            : tight
            ? 14
            : 24,
        12,
        compact
            ? 0
            : tight
            ? 0
            : 6,
      ),
      child: compact
          ? Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.center,
              spacing: 12,
              children: [logo, name, badge],
            )
          : Column(
              children: [
                logo,
                const SizedBox(height: 10),
                name,
                badge,
                if (!tight) ...[
                  const SizedBox(height: 4),
                  Text(
                    '主线基线 v6.1.1+6102 · 413f5467c',
                    style: TextStyle(
                      fontSize: 11,
                      color: t64.inkMuted,
                      fontFeatures: const [ui.FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
    );
    final updates = <Widget>[], project = <Widget>[];
    void item(
      List<Widget> group,
      String id,
      String title,
      IconData icon,
      VoidCallback run, {
      String? hint,
      bool switchRow = false,
    }) {
      final key = 'about:' + id;
      addBit(
        key,
        title,
        icon,
        run,
        words: true,
        active: switchRow && automatic,
      );
      if (separated(key)) return;
      group.add(
        inlineBit(
          key,
          ListTile(
            key: ValueKey(key),
            onTap: run,
            dense: compact || b.desktop || density == 2,
            minTileHeight: b.desktop ? 48 : 52,
            leading: Icon(icon, size: 20, color: t64.accent),
            title: txt(title, size: 15, lines: 2, color: t64.ink),
            subtitle: hint == null
                ? null
                : txt(hint, size: 12, color: t64.inkMuted, lines: 2),
            trailing: switchRow
                ? Switch.adaptive(value: automatic, onChanged: (_) => run())
                : Icon(
                    Icons.chevron_right_rounded,
                    color: t64.inkSubtle,
                    size: 19,
                  ),
          ),
        ),
      );
    }

    item(
      updates,
      'updateAuto',
      '自动检查更新',
      Icons.autorenew_rounded,
      toggle,
      switchRow: true,
    );
    item(
      updates,
      'updateCheck',
      '检查更新',
      Icons.cloud_download_outlined,
      () => fire('route.VersionPage'),
      hint: '查看当前设备的版本信息',
    );
    item(
      updates,
      'updateHistory',
      '版本历史',
      AstraIcons.recent,
      () => fire('route.VersionHistory'),
      hint: '查看历次更新说明',
    );
    item(
      project,
      'projectHome',
      '项目主页',
      Icons.code_rounded,
      () => _projectInfo(context),
      hint: 'github.com/wzgrx/PureLive',
    );
    item(project, 'projectLicenses', '开源许可', Icons.policy_outlined, () {
      surface<void>(
        context,
        PanelMode64.tools,
        '开源许可',
        (_) => const _StudioLicenses64(),
        width: 460,
      );
    });
    item(
      project,
      'projectNotice',
      '项目声明',
      Icons.info_outline_rounded,
      () => _noticeInfo(context),
    );
    Widget section(String label, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _s64Heading(
          context,
          label,
          padding: EdgeInsets.fromLTRB(
            10,
            compact
                ? 7
                : tight
                ? 11
                : 14,
            8,
            7,
          ),
        ),
        if (rows.isNotEmpty) _s64Group(context, rows),
      ],
    );
    const topKey = ValueKey('about-identity');
    const projectKey = ValueKey('about-project');
    final margin = b.width < 360 ? 12.0 : inset;
    final list = CustomScrollView(
      key: const ValueKey('about-scroll'),
      controller: subpageScroll,
      primary: false,
      center: projectFirst ? projectKey : topKey,
      slivers: [
        SliverToBoxAdapter(
          key: topKey,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [hero, zoneHost(1, section('版本与更新', updates))],
            ),
          ),
        ),
        SliverToBoxAdapter(
          key: projectKey,
          child: Padding(
            padding: EdgeInsets.fromLTRB(margin, 4, margin, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                section('项目信息', project),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 13, 8, 0),
                  child: txt(
                    'Studio 设计预览 · 更新流程为离线演示',
                    size: 12,
                    color: t64.inkSubtle,
                    lines: 3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return frame(
      context,
      '关于',
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 816),
          child: list,
        ),
      ),
      hasToolRegion: true,
    );
  }
}

// Read the current Flutter bundle. Client application binaries have their own
// registry, so this list is never presented as the client dependency manifest.
class _StudioLicenses64 extends StatefulWidget {
  const _StudioLicenses64();
  @override
  State<_StudioLicenses64> createState() => _StudioLicenses64State();
}

class _StudioLicenses64State extends State<_StudioLicenses64> {
  late final licenses = _read();
  String? selected;
  Future<Map<String, List<LicenseEntry>>> _read() async {
    final result = <String, List<LicenseEntry>>{};
    await for (final entry in LicenseRegistry.licenses) {
      for (final name in entry.packages.toSet()) {
        (result[name] ??= []).add(entry);
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    return Column(
      children: [
        PanelTitle64(
          selected ?? '开源许可',
          back: selected == null ? null : () => setState(() => selected = null),
        ),
        Divider(
          height: 1,
          thickness: t64.borderWidth,
          color: t64.hairline,
        ),
        Expanded(
          child: FutureBuilder<Map<String, List<LicenseEntry>>>(
            future: licenses,
            builder: (ctx, snapshot) {
              final all = snapshot.data ?? const <String, List<LicenseEntry>>{};
              final names = all.keys.toList()
                ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
              if (selected != null) {
                final source = all[selected]!;
                return ListView(
                  key: const ValueKey('about-license-text'),
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 22),
                  children: [
                    for (final entry in source)
                      SelectableText(
                        entry.paragraphs.map((p) => p.text).join('\n\n'),
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.55,
                          color: t64.ink,
                        ),
                      ),
                  ],
                );
              }
              return ListView.builder(
                key: const ValueKey('about-license-list'),
                primary: false,
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 22),
                itemCount: names.length + 1,
                itemBuilder: (ctx, i) {
                  if (i == 0)
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(6, 6, 6, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '仅列出本次 PureLive Studio 构建的组件许可。客户端的完整清单请在对应安装包中查看。',
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.55,
                              color: t64.inkMuted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (snapshot.hasError)
                            Text(
                              '当前构建的许可数据读取失败。',
                              style: TextStyle(color: t64.danger),
                            )
                          else if (!snapshot.hasData)
                            const LinearProgressIndicator()
                          else if (names.isEmpty)
                            Text(
                              '当前构建没有登记组件许可。',
                              style: TextStyle(color: t64.inkMuted),
                            )
                          else
                            DecoratedBox(
                              decoration: ShapeDecoration(
                                color: t64.accentSoft,
                                shape: SurfaceScale64.squircle(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                child: Text(
                                  '随附组件 · ${names.length}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: t64.onAccentSoft,
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  final name = names[i - 1];
                  return ListTile(
                    key: ValueKey('about-license-package-$i'),
                    shape: SurfaceScale64.squircle(SurfaceScale64.control),
                    title: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t64.ink),
                    ),
                    trailing: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: t64.inkSubtle,
                    ),
                    onTap: () => setState(() => selected = name),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}
