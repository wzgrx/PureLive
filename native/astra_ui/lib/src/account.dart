import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

import 'following.dart';

enum AccountBookmark { mine, signIn, manage }

enum AccountDestination { backup, sync, webdav, platforms }

/// The three former cloud routes stay addressable even without an account.
/// The host owns backup IO, platform authentication and external links.
class LegacyAccountPanel extends StatelessWidget {
  const LegacyAccountPanel({
    super.key,
    required this.origin,
    required this.onBack,
    required this.onOpen,
    this.onLegacy,
  });
  final VoidCallback? onLegacy;
  final AccountBookmark origin;
  final VoidCallback onBack;
  final ValueChanged<AccountDestination> onOpen;
  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    final sign = origin == AccountBookmark.signIn;
    final label = switch (origin) {
      AccountBookmark.mine => '我的数据',
      AccountBookmark.signIn => '账号与登录',
      AccountBookmark.manage => '旧版数据迁移',
    };
    final help = switch (origin) {
      AccountBookmark.mine => '关注、观看历史和设置保存在本机。换设备前，请先备份。',
      AccountBookmark.signIn => '观看直播无需 PureLive 账号。请在「平台账号」中登录相应的直播平台。',
      AccountBookmark.manage => '旧版云端数据不会自动迁移。新版本的关注、历史和设置保存在本机。',
    };
    final notice = Material(
      color: palette.primaryContainer.withValues(alpha: .38),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_off, size: 22, color: palette.primary),
                const SizedBox(width: 9),
                Expanded(
                  child: AstraText(
                    '云端账号已停用',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: palette.primary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9),
            Text(help, style: const TextStyle(fontSize: 14, height: 1.55)),
            const Divider(height: 22),
            const Text(
              '找回旧版数据',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(height: 3),
            Text(
              '若旧版仍可访问，在「我的」将云端配置下载到本机并导出备份，再到新版「备份与恢复」导入文件。',
              style: TextStyle(
                fontSize: 13,
                color: palette.onSurfaceVariant,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
    Widget link(
      IconData icon,
      String title,
      String desc,
      AccountDestination target, {
      bool legacy=false,
    }) => InkWell(
      key: legacy?const ValueKey('legacy-database'):ValueKey(target),
      onTap: legacy && onLegacy!=null?onLegacy:()=>onOpen(target),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            children: [
              Icon(icon, color: palette.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      desc,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 18),
            ],
          ),
        ),
      ),
    );
    Widget group(String title, List<Widget> rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.primary,
            ),
          ),
        ),
        Material(
          color: palette.surfaceContainerLow,
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(15),
          child: Column(
            children: [
              for (final x in rows.indexed) ...[
                if (x.$1 > 0)
                  const Divider(height: 1, indent: 12, endIndent: 12),
                x.$2,
              ],
            ],
          ),
        ),
      ],
    );
    final platform = group('直播平台', [
      link(
        Icons.person_outline,
        '平台账号',
        '管理哔哩哔哩、斗鱼等平台的登录状态',
        AccountDestination.platforms,
      ),
    ]);
    final transfer = group('同步与备份', [
      link(
        Icons.inventory_2_outlined,
        origin==AccountBookmark.manage?'从备份文件恢复':'备份与恢复',
        origin==AccountBookmark.manage?'核对数量后合并':'导出本机数据或导入备份文件',
        AccountDestination.backup,
      ),
      if(origin==AccountBookmark.manage)
        link(Icons.storage_outlined,'读取旧版数据库副本','可选合并回放与视频进度、播放器偏好和歌单',
          AccountDestination.backup,legacy:true),
      link(AstraIcons.cast, '设备同步', '在同一局域网内收发配置', AccountDestination.sync),
      link(
        Icons.cloud_outlined,
        'WebDAV',
        '使用自己的网盘备份和恢复',
        AccountDestination.webdav,
      ),
    ]);
    final options = Column(
      children: sign ? [platform, transfer] : [transfer, platform],
    );
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: onBack,
              icon: const Icon(Icons.arrow_back),
            ),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (c, b) {
              final wide =
                  b.maxWidth >= 720 &&
                  MediaQuery.textScalerOf(c).scale(14) < 19;
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  wide ? 24 : 13,
                  wide && b.maxHeight > 420 ? 20 : 4,
                  wide ? 24 : 13,
                  18,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 940),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 4, child: notice),
                              const SizedBox(width: 20),
                              Expanded(flex: 5, child: options),
                            ],
                          )
                        : Column(children: [notice, options]),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

enum FollowCandidateStatus {
  ready('可关注'),
  existing('已关注'),
  duplicate('重复'),
  unknown('待选平台'),
  failed('识别失败');

  const FollowCandidateStatus(this.label);
  final String label;
}

@immutable
class FollowCandidate {
  const FollowCandidate({
    required this.key,
    required this.room,
    required this.number,
    this.status = FollowCandidateStatus.ready,
    this.selected = false,
  });
  final String key, number;
  final FollowRoom room;
  final FollowCandidateStatus status;
  final bool selected;
  bool get ready => status == FollowCandidateStatus.ready;
}

/// Keys identify input lines, so two identical URLs can have different states.
class FollowImportPanel extends StatefulWidget {
  const FollowImportPanel({
    super.key,
    required this.entries,
    required this.source,
    required this.onEdit,
    required this.onBack,
    required this.onResolve,
    required this.onCommit,
    this.showTail = false,
  });
  final List<FollowCandidate> entries;
  final String source;
  final VoidCallback onEdit, onBack;
  final ValueChanged<FollowCandidate> onResolve;
  final Future<bool> Function(Set<String> keys) onCommit;
  final bool showTail;
  @override
  State<FollowImportPanel> createState() => _FollowImportPanelState();
}

class _FollowImportPanelState extends State<FollowImportPanel> {
  final query = TextEditingController();
  final scroll = ScrollController();
  final selected = <String>{};
  bool busy = false, failed = false;
  @override
  void initState() {
    super.initState();
    reset();
    if (widget.showTail)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients)
          scroll.jumpTo(scroll.position.maxScrollExtent);
      });
  }

  void reset() {
    query.clear();
    failed = false;
    selected
      ..clear()
      ..addAll(
        widget.entries.where((r) => r.ready && r.selected).map((r) => r.key),
      );
  }

  @override
  void didUpdateWidget(FollowImportPanel old) {
    super.didUpdateWidget(old);
    if (widget.source != old.source) {
      reset();
      return;
    }
    selected.retainAll(widget.entries.where((r) => r.ready).map((r) => r.key));
  }

  @override
  void dispose() {
    query.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> commit() async {
    if (busy || selected.isEmpty) return;
    final chosen = Set<String>.unmodifiable(selected), source = widget.source;
    setState(() {
      busy = true;
      failed = false;
    });
    var ok = false;
    try {
      ok = await widget.onCommit(chosen);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      busy = false;
      if (widget.source == source) {
        failed = !ok;
        if (ok) selected.removeAll(chosen);
      }
    });
  }

  void flip(FollowCandidate entry) {
    if (!entry.ready || busy) return;
    if (!selected.add(entry.key)) selected.remove(entry.key);
  }

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final pal = Theme.of(context).colorScheme;
    final search = query.text.trim().toLowerCase();
    final visible = widget.entries
        .where(
          (r) => [
            r.number,
            r.room.host,
            r.room.platform,
          ].any((word) => word.toLowerCase().contains(search)),
        )
        .toList();
    final hidden = selected
        .difference(visible.map((r) => r.key).toSet())
        .length;
    final ready = visible.where((r) => r.ready);
    void clear() {
      setState(query.clear);
    }

    final source = Row(
      children: [
        Icon(Icons.description_outlined, color: pal.primary, size: 21),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.source,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                '共 ${widget.entries.length} 项',
                style: TextStyle(color: pal.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: busy ? null : widget.onEdit,
          child: const AstraText('修改来源'),
        ),
      ],
    );
    final input = TextField(
      controller: query,
      onChanged: (_) {
        setState(() {});
        if (scroll.hasClients) scroll.jumpTo(0);
      },
      decoration: InputDecoration(
        prefixIcon: const Icon(AstraIcons.search, size: 19),
        hintText: '筛选主播、平台或房间号',
        hintStyle: const TextStyle(fontSize: 13),
        suffixIcon: query.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空筛选',
                icon: const Icon(Icons.cancel_outlined, size: 18),
                onPressed: clear,
              ),
        filled: true,
        isDense: true,
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
    final controls = Wrap(
      children: [
        TextButton(
          onPressed: busy || ready.isEmpty
              ? null
              : () => setState(() => selected.addAll(ready.map((r) => r.key))),
          child: const AstraText('全选当前'),
        ),
        TextButton(
          onPressed: busy || ready.isEmpty
              ? null
              : () => setState(() => ready.forEach(flip)),
          child: const AstraText('反选'),
        ),
      ],
    );
    Widget candidate(FollowCandidate e) {
      final chosen = selected.contains(e.key),
          canResolve = e.status == FollowCandidateStatus.unknown;
      final text = e.ready
          ? '${e.room.platform} · 可关注'
          : canResolve
          ? '待选平台'
          : e.room.platform;
      return MergeSemantics(
        child: Semantics(
          checked: e.ready ? chosen : null,
          enabled: !busy && (e.ready || canResolve),
          child: InkWell(
            key: ValueKey('candidate-${e.key}'),
            onTap: busy
                ? null
                : e.ready
                ? () => setState(() => flip(e))
                : canResolve
                ? () => widget.onResolve(e)
                : null,
            child: Container(
              constraints: const BoxConstraints(minHeight: 62),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: pal.outlineVariant, width: .5),
                ),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundImage: e.room.avatar,
                    radius: 16,
                    child: e.room.avatar == null
                        ? const Icon(Icons.person_outline, size: 18)
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${e.room.host} · ${e.number}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          text,
                          style: TextStyle(
                            color: pal.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 5),
                  if (e.ready)
                    Icon(
                      chosen ? Icons.check_circle : Icons.circle_outlined,
                      color: chosen ? pal.primary : pal.onSurfaceVariant,
                      size: 22,
                    )
                  else
                    Text(
                      canResolve ? '选平台' : e.status.label,
                      style: TextStyle(
                        fontSize: 12,
                        color: canResolve ? pal.primary : pal.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final footer = Wrap(
      alignment: WrapAlignment.spaceBetween,
      runSpacing: 2,
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '已选 ${selected.length} 项',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            if (hidden > 0)
              Text(
                '含未显示的 $hidden 项',
                style: TextStyle(color: pal.onSurfaceVariant, fontSize: 12),
              ),
            if (failed)
              Text(
                '合并失败，已保留选择',
                style: TextStyle(color: pal.error, fontSize: 12),
              ),
          ],
        ),
        FilledButton(
          onPressed: busy || selected.isEmpty ? null : commit,
          child: Text(busy ? '合并中…' : '合并关注'),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final wide = bounds.maxWidth >= 680 && textScale < 1.4,
            low = bounds.maxHeight < 460 && wide && textScale <= 1.1;
        final filter = wide
            ? Row(
                children: [
                  Expanded(child: input),
                  controls,
                ],
              )
            : Column(
                children: [
                  input,
                  Align(alignment: Alignment.centerRight, child: controls),
                ],
              );
        final toolbar = low
            ? Row(
                children: [
                  Expanded(flex: 4, child: source),
                  const SizedBox(width: 10),
                  Expanded(flex: 6, child: filter),
                ],
              )
            : Column(children: [source, filter]);
        final columns = wide ? 2 : 1;
        return Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: '返回',
                  onPressed: busy ? null : widget.onBack,
                  icon: const Icon(Icons.arrow_back),
                ),
                const Expanded(
                  child: AstraText(
                    '批量关注',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
                  ),
                ),
              ],
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1020),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: low ? 24 : 12),
                    child: LayoutBuilder(
                      builder: (c, space) {
                        final small = space.maxHeight < 200 || textScale > 1.4;
                        final rows = (visible.length / columns).ceil();
                        final list = ListView.builder(
                          controller: scroll,
                          itemCount: (rows == 0 ? 1 : rows) + (small ? 1 : 0),
                          itemBuilder: (ctx, index) {
                            if (small && index == 0) return toolbar;
                            if (rows == 0)
                              return Column(
                                children: [
                                  const SizedBox(height: 20),
                                  const Text('没有匹配的房间'),
                                  TextButton(
                                    onPressed: clear,
                                    child: const AstraText('清空筛选'),
                                  ),
                                ],
                              );
                            final index0 = (index - (small ? 1 : 0)) * columns;
                            return Material(
                              color: pal.surfaceContainerLow,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (
                                    int i = index0;
                                    i < index0 + columns;
                                    i++
                                  )
                                    Expanded(
                                      child: i < visible.length
                                          ? candidate(visible[i])
                                          : const SizedBox.shrink(),
                                    ),
                                ],
                              ),
                            );
                          },
                        );
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!small) ...[toolbar, const SizedBox(height: 6)],
                            Expanded(child: list),
                            const Divider(height: 1),
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                maxHeight: space.maxHeight * .48,
                              ),
                              child: SingleChildScrollView(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: low ? 0 : 6,
                                  ),
                                  child: footer,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
