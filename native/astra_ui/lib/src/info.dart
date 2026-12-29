import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

enum ProductCommand { copyBuild, check, history, project, licenses, notice }

class ProductInfoPanel extends StatelessWidget {
  const ProductInfoPanel({
    super.key,
    required this.name,
    required this.buildLabel,
    required this.logo,
    required this.automatic,
    required this.onAutomatic,
    required this.onAction,
    required this.onBack,
    this.preview = false,
    this.projectHost = '',
    this.revealProject = false,
  });
  final String name, buildLabel, projectHost;
  final bool preview, automatic, revealProject;
  final Widget logo;
  final ValueChanged<bool> onAutomatic;
  final ValueChanged<ProductCommand> onAction;
  final VoidCallback onBack;
  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).colorScheme;
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(3, 9, 3, 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: palette.primary,
        ),
      ),
    );
    Widget box(List<Widget> entries) => Material(
      color: palette.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: palette.outlineVariant),
      ),
      child: Column(
        children: [
          for (final child in entries) ...[
            if (entries.first != child)
              const Divider(height: 1, indent: 12, endIndent: 12),
            child,
          ],
        ],
      ),
    );
    Widget row(
      IconData image,
      String title,
      String hint,
      ProductCommand? command,
    ) => InkWell(
      onTap: command != null
          ? () => onAction(command)
          : () => onAutomatic(!automatic),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        child: Row(
          children: [
            Icon(image, color: palette.primary, size: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  if (hint.isNotEmpty)
                    Text(hint, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
            if (command == null)
              Switch(value: automatic, onChanged: onAutomatic)
            else
              Icon(
                command == ProductCommand.project
                    ? Icons.open_in_new
                    : Icons.chevron_right,
                size: 18,
              ),
          ],
        ),
      ),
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
            const Expanded(
              child: AstraText(
                '关于',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            if (preview)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text('设计预览', style: TextStyle(color: palette.primary)),
              ),
          ],
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final split =
                  c.maxWidth >= 660 &&
                  MediaQuery.textScalerOf(context).scale(14) < 22;
              final icon = SizedBox.square(
                dimension: 76,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: logo,
                ),
              );
              final titles = Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: split
                    ? CrossAxisAlignment.center
                    : CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    buildLabel,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TextButton.icon(
                    onPressed: () => onAction(ProductCommand.copyBuild),
                    icon: const Icon(Icons.copy, size: 16),
                    label: const Text('复制版本信息'),
                  ),
                ],
              );
              final updates = Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header('版本与更新'),
                  box([
                    row(AstraIcons.refresh, '自动检查更新', '启动应用时检查', null),
                    row(
                      Icons.download_outlined,
                      '检查更新',
                      '查看适用于本机的版本',
                      ProductCommand.check,
                    ),
                    row(
                      AstraIcons.recent,
                      '版本历史',
                      '查看说明和发布文件',
                      ProductCommand.history,
                    ),
                  ]),
                  header('项目'),
                  box([
                    row(
                      Icons.code,
                      '项目主页',
                      projectHost,
                      ProductCommand.project,
                    ),
                    row(
                      Icons.description_outlined,
                      '开源许可',
                      '',
                      ProductCommand.licenses,
                    ),
                    row(Icons.info_outline, '项目声明', '', ProductCommand.notice),
                  ]),
                ],
              );
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 960),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    child: split
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                flex: 3,
                                child: ListView(
                                  padding: const EdgeInsets.only(top: 32),
                                  children: [
                                    Center(child: icon),
                                    const SizedBox(height: 12),
                                    titles,
                                  ],
                                ),
                              ),
                              const SizedBox(width: 20),
                              Expanded(
                                flex: 7,
                                child: ListView(
                                  reverse: revealProject,
                                  children: [updates],
                                ),
                              ),
                            ],
                          )
                        : ListView(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            children: [
                              Row(
                                children: [
                                  icon,
                                  const SizedBox(width: 17),
                                  Expanded(child: titles),
                                ],
                              ),
                              updates,
                            ],
                          ),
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

@immutable
class ReleaseEntry {
  const ReleaseEntry({
    required this.version,
    required this.notes,
    required this.date,
    this.build,
    this.files = const [],
  });
  final String version, notes, date;
  final int? build;
  final List<({String name, String size})> files;
  String get detail => date + (build == null ? '' : ' · 构建 $build');
  bool matches(String text) {
    final q = text.trim().toLowerCase().replaceFirst(RegExp(r'^v(?=\d)'), '');
    if (q.isEmpty) return true;
    return version.toLowerCase().contains(q) || (build!=null && build.toString().contains(q)) ||
        date.contains(q) || notes.toLowerCase().contains(q) ||
        files.any((f)=>f.name.toLowerCase().contains(q));
  }
}

class ReleaseIndexPanel extends StatefulWidget {
  const ReleaseIndexPanel({
    super.key,
    required this.entries,
    required this.onBack,
    required this.onRefresh,
    required this.onSource,
    required this.onFile,
    this.offline = false,
    this.loading = false,
    this.failed = false,
  });
  final List<ReleaseEntry> entries;
  final bool offline, failed, loading;
  final VoidCallback onBack, onRefresh;
  final ValueChanged<ReleaseEntry> onSource;
  final void Function(ReleaseEntry entry, int index) onFile;
  @override
  State<ReleaseIndexPanel> createState() => _ReleaseIndexPanelState();
}

class _ReleaseIndexPanelState extends State<ReleaseIndexPanel> {
  final search = TextEditingController();
  final focus = FocusNode();
  final indexController = ScrollController();
  String query = '';
  ReleaseEntry? selected;
  @override
  void dispose() {
    search.dispose();
    focus.dispose();
    indexController.dispose();
    super.dispose();
  }

  void filter(String value) {
    if (indexController.hasClients) indexController.jumpTo(0);
    setState(() {
      query = value;
      selected = null;
    });
  }

  void clear() {
    search.clear();
    filter('');
    focus.requestFocus();
  }

  Widget details(ReleaseEntry entry, {bool pop = false}) {
    bool files=false;
    return StatefulBuilder(key:ValueKey(entry),builder:(ctx,refresh)=>Column(
    children: [
      Row(
        children: [
          if (pop)
            IconButton(
              tooltip: '返回列表',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back),
            ),
          Expanded(
            child: Text(
              'v' + entry.version,
              style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: '查看发布来源',
            onPressed: () => widget.onSource(entry),
            icon: const Icon(Icons.link),
          ),
        ],
      ),
      if(entry.files.isNotEmpty) Wrap(spacing:8,runSpacing:4,children:[
        ChoiceChip(selected:!files,label:const AstraText('更新说明'),onSelected:(_)=>refresh(()=>files=false)),
        ChoiceChip(selected:files,label:const AstraText('下载文件'),onSelected:(_)=>refresh(()=>files=true)),
      ]),
      Expanded(
        child: ListView(
          key: ValueKey((entry,files)),
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Text(
              '发布于 ' + entry.detail,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            const SizedBox(height:10),
            if(!files)
            SelectionArea(
              child: Text(
                entry.notes
                    .replaceFirst(RegExp(r'^# Pure Live[^\n]*\n*'), '')
                    .trim(),
                style: const TextStyle(height: 1.65),
              ),
            ),
            if (files && entry.files.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                '发布文件 · ' + entry.files.length.toString(),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              for (int i = 0; i < entry.files.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.folder_zip_outlined),
                  title: Text(
                    entry.files[i].name.isEmpty ? '未命名文件' : entry.files[i].name,
                  ),
                  subtitle: Text(entry.files[i].size),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onFile(entry, i),
                ),
            ],
          ],
        ),
      ),
    ],
  ));
  }
  Future<void> choose(ReleaseEntry entry, bool split) async {
    setState(() => selected = entry);
    if (!split)
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog.fullscreen(
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: details(entry, pop: true),
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final list = query.isEmpty
        ? widget.entries
        : widget.entries.where((r) => r.matches(query)).toList();
    final active = list.contains(selected) ? selected : list.firstOrNull;
    return Column(
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '返回',
              onPressed: widget.onBack,
              icon: const Icon(Icons.arrow_back),
            ),
            const Expanded(
              child: AstraText(
                '版本历史',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              tooltip: '刷新历史',
              onPressed: widget.loading ? null : widget.onRefresh,
              icon: const Icon(AstraIcons.refresh),
            ),
          ],
        ),
        if (widget.loading) const LinearProgressIndicator(),
        if (widget.failed)
          Row(
            children: [
              const Expanded(child: Text('刷新失败，已保留本地记录。')),
              TextButton(onPressed: widget.onRefresh, child: const AstraText('重试')),
            ],
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final split =
                  c.maxWidth >= 840 &&
                  c.maxHeight >= 450 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 24;
              final doubleColumn =
                  !split &&
                  c.maxWidth >= 650 &&
                  c.maxHeight < 450 &&
                  MediaQuery.textScalerOf(context).scale(16) <= 20;
              final constrained = split
                  ? c.maxWidth.clamp(265.0, 330.0)
                  : c.maxWidth;
              Widget row(int i) {
                final item = list[i], chosen = split && active == item;
                return ListTile(
                  key: ValueKey(
                    'release-' + item.version + '-' + item.build.toString(),
                  ),
                  selected: chosen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  selectedTileColor: Theme.of(context)
                      .colorScheme
                      .secondaryContainer,
                  title: Wrap(
                    spacing: 9,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'v' + item.version,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (item == widget.entries.first && widget.offline)
                        Text(
                          '存档最新',
                          style: TextStyle(
                            fontSize: 11,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                    ],
                  ),
                  subtitle: Text(
                    item.detail,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  trailing: split
                      ? null
                      : const Icon(Icons.chevron_right, size: 18),
                  onTap: () => choose(item, split),
                );
              }

              final index = Column(
                children: [
                  TextField(
                    controller: search,
                    focusNode: focus,
                    onChanged: filter,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) {
                      if (active != null) choose(active, split);
                    },
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                      ),
                      hintText: split ? '版本、构建或内容' : '查版本号、构建号或更新内容',
                      prefixIcon: const Icon(AstraIcons.search, size: 19),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除搜索',
                              onPressed: clear,
                              icon: const Icon(Icons.cancel_outlined, size: 18),
                            ),
                    ),
                  ),
                  SizedBox(
                    height: 38,
                    child: Row(
                      children: [
                        Expanded(child: Text(widget.offline ? '历史归档' : '发布记录')),
                        Text(list.length.toString() + ' 条'),
                      ],
                    ),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? Center(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    widget.loading
                                        ? '读取中'
                                        : widget.entries.isEmpty
                                        ? '暂无历史记录'
                                        : '没有匹配的版本',
                                  ),
                                  if (query.isNotEmpty)
                                    TextButton(
                                      onPressed: clear,
                                      child: const AstraText('清除搜索'),
                                    ),
                                ],
                              ),
                            ),
                          )
                        : Material(
                            borderRadius: BorderRadius.circular(14),
                            color: Theme.of(context)
                                .colorScheme
                                .surfaceContainerLow,
                            clipBehavior: Clip.antiAlias,
                            child: ListView.builder(
                              controller: indexController,
                              itemCount: doubleColumn
                                  ? (list.length + 1) ~/ 2
                                  : list.length,
                              itemBuilder: (_, i) => doubleColumn
                                  ? Row(
                                      children: [
                                        Expanded(child: row(2 * i)),
                                        Expanded(
                                          child: 2 * i + 1 < list.length
                                              ? row(2 * i + 1)
                                              : const SizedBox(),
                                        ),
                                      ],
                                    )
                                  : row(i),
                            ),
                          ),
                  ),
                ],
              );
              return Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1250),
                  child: Row(
                    children: [
                      SizedBox(
                        width: constrained.clamp(0.0, 1250.0),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: index,
                        ),
                      ),
                      if (split) ...[
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: active == null
                                ? const Center(child: Text('选择版本查看说明'))
                                : details(active),
                          ),
                        ),
                      ],
                    ],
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
