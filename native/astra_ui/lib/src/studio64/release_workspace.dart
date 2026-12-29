part of 'framework.dart';

// Names and sizes below describe the archived releases only. Never present
// those files, checksums or sizes as artifacts of the Studio preview.
const _releaseFiles64 = [
  ('Android', 'arm64-v8a · APK', 'debug-signed-android-arm64-v8a-release.apk'),
  (
    'Android',
    'armeabi-v7a · APK',
    'debug-signed-android-armeabi-v7a-release.apk',
  ),
  ('Android', 'x86_64 · APK', 'debug-signed-android-x86_64-release.apk'),
  ('iOS', 'TrollStore · IPA', 'ios-trollstore.ipa'),
  ('iOS', '未签名 · IPA', 'ios-unsigned.ipa'),
  ('Linux', 'x64 · tar.gz', 'linux-x64.tar.gz'),
  ('macOS', '通用版 · DMG', 'macos-universal.dmg'),
  ('macOS', '通用版 · ZIP', 'macos-universal.zip'),
  ('Windows', '便携版 · ZIP', 'windows-x64-portable.zip'),
  ('Windows', '安装版 · EXE', 'windows-x64-setup.exe'),
];

// Same ordering as _archiveNotes64 in journal.dart, assets/releases.json at 9e67030e1.
const _releaseSizes64 = [
  [
    '119.54',
    '103.05',
    '134.23',
    '54.17',
    '53.87',
    '68.78',
    '125.62',
    '110.48',
    '109.58',
    '79.75',
  ],
  [
    '117.43',
    '100.86',
    '132.06',
    '52.71',
    '52.44',
    '67.28',
    '123.55',
    '108.51',
    '108.19',
    '78.62',
  ],
  [
    '122.80',
    '106.20',
    '137.41',
    '57.95',
    '57.69',
    '72.57',
    '127.77',
    '113.68',
    '113.50',
    '83.86',
  ],
  [
    '122.80',
    '106.20',
    '137.41',
    '57.95',
    '57.69',
    '72.57',
    '126.33',
    '113.68',
    '113.50',
    '83.85',
  ],
];

const _releaseContext64 = [
  '同版本的修正版使用独立标签 v5.8.0+5152。还调整了抖音和虎牙的聊天帧解码，减轻消息积压。',
  '补齐 Android 三种架构的 RTP 解复用支持，保留屏幕共享和文件选择的兼容处理。',
  '恢复默认音频设备的自动探测。已经手动指定输出设备的设置仍会保留。',
  '改善多画面搜索时的键盘焦点，并修复部分直播间链接解析和画质选择。',
];

extension _ReleaseWorkspace64 on _Frame {
  String get _releaseSystem => switch (b.profile) {
    'windows' || 'miniwin' => 'Windows',
    'mac' => 'macOS',
    'linux' => 'Linux',
    'ios' || 'iosland' => 'iPhone',
    'ipad' => 'iPad',
    _ => 'Android',
  };
  bool get _ipa => _releaseSystem == 'iPhone' || _releaseSystem == 'iPad';
  List<int> get _releaseChoices => switch (_releaseSystem) {
    'Windows' => const [9, 8],
    'macOS' => const [6, 7],
    'Linux' => const [5],
    'iPhone' || 'iPad' => const [4, 3],
    _ => const [0, 1, 2],
  };
  T _releaseValue<T>(String id, T fallback) {
    final value = values[id] ?? widget.visit?.tasks[id];
    return value is T ? value : fallback;
  }

  void _releaseSave(String id, Object value) => update(() {
    values[id] = value;
    widget.visit?.tasks[id] = value;
  });

  Widget _releaseLayout(
    BuildContext context,
    String title,
    bool split,
    Widget side,
    Widget body,
  ) {
    final t64 = PureLiveTokens64.of(context);
    final margin = b.width < 360 ? 12.0 : inset;
    Widget pane(Widget content, {bool main = false}) => SingleChildScrollView(
      primary: false,
      controller: main ? subpageScroll : null,
      padding: EdgeInsets.fromLTRB(margin, b.height < 460 ? 4 : 8, margin, 24),
      child: content,
    );
    final tools = zoneHost(1, side);
    return frame(
      context,
      title,
      Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: split ? 1184 : 720),
          child: split
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: math.min(b.width * .398, 392),
                      child: pane(tools),
                    ),
                    VerticalDivider(
                      width: 1,
                      thickness: 0.75,
                      color: t64.hairline,
                    ),
                    Expanded(child: pane(body, main: true)),
                  ],
                )
              : pane(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [tools, body],
                  ),
                  main: true,
                ),
        ),
      ),
      hasToolRegion: true,
    );
  }

  Widget _releaseText(String value, {bool muted = false}) => Text(
    value,
    style: TextStyle(
      color: muted ? colors.onSurfaceVariant : colors.onSurface,
      fontSize: muted ? 13 : 14,
      height: 1.55,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    ),
  );

  void _archiveFiles(BuildContext context, int selected) {
    final entry = _archiveNotes64[selected];
    final local = _releaseChoices;
    final systems = {
      _releaseFiles64[local.first].$1,
      for (final file in _releaseFiles64) file.$1,
    };
    surface<void>(
      context,
      PanelMode64.tools,
      '发行文件',
      (ctx) {
        final t64 = PureLiveTokens64.of(ctx);
        return Column(
          children: [
            const PanelTitle64('发行文件'),
            Expanded(
              child: ListView(
                key: const ValueKey('archive-file-list'),
                primary: false,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                children: [
                  _s64TabText(
                    'v' + entry.$1 + ' · 构建 ' + entry.$2,
                    bold: true,
                    size: 16,
                    lines: 2,
                    color: t64.ink,
                  ),
                  const SizedBox(height: 6),
                  _releaseText('归档中有 10 个安装包。这里仅列出文件信息，不会获取或运行旧版。', muted: true),
                  for (final system in systems) ...[
                    _s64Heading(ctx, system),
                    _s64Group(ctx, [
                      for (final (i, file) in _releaseFiles64.indexed)
                        if (file.$1 == system)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    txt(
                                      file.$2,
                                      bold: true,
                                      lines: 2,
                                      color: t64.ink,
                                    ),
                                    _s64Pill(
                                      ctx,
                                      _releaseSizes64[selected][i] + ' MB',
                                      bg: t64.surfaceSecondary,
                                      fg: t64.inkMuted,
                                      borderColor: t64.hairline,
                                      fontSize: 11,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                _releaseText(
                                  'PureLive-' +
                                      entry.$1 +
                                      '-' +
                                      entry.$2 +
                                      '-' +
                                      file.$3,
                                  muted: true,
                                ),
                              ],
                            ),
                          ),
                    ]),
                  ],
                ],
              ),
            ),
          ],
        );
      },
      width: 468,
    );
  }

  Widget releaseHistory(BuildContext context) {
    final t64 = PureLiveTokens64.of(context);
    final scale = widget.fontScale * b.scale;
    final compact = b.height < 460;
    // A short landscape phone otherwise fits just the list, with its selected
    // entry and details on opposite ends of a shared scroll view.
    final split =
        b.width >= 840 && scale <= 1.5 ||
        compact && b.width >= 780 && scale <= 1.15;
    final selected = _releaseValue('archiveSelected', 0);
    final reverse = _releaseValue('archiveAscending', false);
    final order = List.generate(_archiveNotes64.length, (i) => i);
    final anchor = values.putIfAbsent(
      'archiveDetailAnchor',
      () => GlobalKey(),
    ) as GlobalKey;
    void sort() => _releaseSave('archiveAscending', !reverse);
    void check() => fire('route.VersionPage');
    void choose(int index) {
      _releaseSave('archiveSelected', selected == index ? -1 : index);
      if (split && subpageScroll.hasClients) subpageScroll.jumpTo(0);
      if (!split && index != selected) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final target = anchor.currentContext;
          if (mounted && target != null && subpageScroll.hasClients) {
            final bounds = target.findRenderObject();
            if (bounds is RenderBox && bounds.hasSize) {
              subpageScroll.position.ensureVisible(
                bounds,
                alignmentPolicy:
                    bounds.size.height >
                        subpageScroll.position.viewportDimension
                    ? ScrollPositionAlignmentPolicy.explicit
                    : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
              );
            }
          }
        });
      }
    }

    Widget detail(int index) {
      final entry = _archiveNotes64[index];
      void files() => _archiveFiles(context, index);
      const id = 'release:detailFiles';
      addBit(id, '发行文件', Icons.folder_open_rounded, files);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _s64Heading(context, 'v' + entry.$1 + ' · 更新内容'),
          _s64Group(context, [
            Padding(
              padding: const EdgeInsets.all(15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _releaseText(entry.$4),
                  const SizedBox(height: 7),
                  _releaseText(_releaseContext64[index], muted: true),
                ],
              ),
            ),
            if (!separated(id))
              inlineBit(
                id,
                ListTile(
                  key: const ValueKey(id),
                  leading: Icon(
                    Icons.folder_open_rounded,
                    size: 21,
                    color: t64.accent,
                  ),
                  title: const Text('发行文件'),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: t64.inkSubtle,
                  ),
                  onTap: files,
                ),
              ),
          ]),
        ],
      );
    }

    Widget row(int i) {
      final picked = i == selected;
      final entry = _archiveNotes64[i];
      return Semantics(
        selected: picked,
        child: ListTile(
          key: ValueKey('archive-entry-$i'),
          selected: picked,
          selectedTileColor: t64.accentSoft,
          dense: b.desktop || b.height < 720 || density == 2,
          minVerticalPadding: compact ? 5 : null,
          leading: Icon(
            picked ? Icons.article_outlined : Icons.history_rounded,
            size: 20,
            color: picked ? t64.accent : t64.inkMuted,
          ),
          title: _s64TabText(
            'PureLive ' + entry.$1,
            bold: true,
            size: 15,
            lines: 2,
            color: picked ? t64.onAccentSoft : t64.ink,
          ),
          subtitle: _s64TabText(
            entry.$3 + '   ·   构建 ' + entry.$2,
            size: 12,
            lines: 3,
            color: t64.inkMuted,
          ),
          trailing: Icon(
            picked ? Icons.check_rounded : Icons.chevron_right_rounded,
            size: 19,
            color: picked ? t64.accent : t64.inkSubtle,
          ),
          onTap: () => choose(i),
        ),
      );
    }

    final select = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _s64Heading(
                context,
                '历史版本 · 离线摘录',
                padding: const EdgeInsets.symmetric(vertical: 6),
              ),
            ),
            individual(
              'release:order',
              '按日期排序',
              Icons.sort_rounded,
              sort,
              IconButton(
                key: const ValueKey('release:order'),
                onPressed: sort,
                tooltip: reverse ? '切换到最新在前' : '切换到最早在前',
                icon: Icon(
                  reverse
                      ? Icons.arrow_upward_rounded
                      : Icons.arrow_downward_rounded,
                  size: 20,
                  color: reverse ? t64.accent : t64.inkMuted,
                ),
              ),
              active: reverse,
            ),
            if (compact)
              individual(
                'release:check',
                '检查更新',
                Icons.update_rounded,
                check,
                IconButton(
                  key: const ValueKey('release:check'),
                  tooltip: '检查更新',
                  icon: Icon(
                    Icons.update_rounded,
                    size: 20,
                    color: t64.inkMuted,
                  ),
                  onPressed: check,
                ),
              ),
          ],
        ),
        _s64Group(context, [
          for (final i in reverse ? order.reversed : order) row(i),
        ]),
        if (!compact) ...[
          const SizedBox(height: 10),
          individual(
            'release:check',
            '检查更新',
            Icons.update_rounded,
            check,
            OutlinedButton.icon(
              key: const ValueKey('release:check'),
              onPressed: check,
              icon: const Icon(Icons.update_rounded, size: 19),
              label: const Text('检查更新'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 46),
                side: BorderSide(
                  color: t64.cardHairline,
                  width: t64.borderWidth,
                ),
                shape: SurfaceScale64.squircle(SurfaceScale64.control),
              ),
            ),
          ),
        ],
      ],
    );
    final content = selected < 0
        ? Padding(
            padding: const EdgeInsets.only(top: 20),
            child: _releaseText('选择一个版本，查看更新内容与发行文件。', muted: true),
          )
        : KeyedSubtree(key: anchor, child: detail(selected));
    return _releaseLayout(context, '版本历史', split, select, content);
  }
}
