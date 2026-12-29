import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

/// No file system handle is exposed. Each command is a request to the host.
/// Restore always routes to a preview. A confirmed deletion names a file ID.
enum BackupAction {
  webDav,
  nearby,
  scanTv,
  tvAddress,
  create,
  restore,
  exportFollowing,
  importFollowing,
  chooseFolder,
  resetFolder,
  revealFolder,
  refresh,
  delete,
}

class BackupRecord {
  const BackupRecord(
    this.id,
    this.name,
    this.details, {
    this.followingOnly = false,
  });
  final String id, name, details;
  final bool followingOnly;
}

class BackupPanel extends StatefulWidget {
  const BackupPanel({
    super.key,
    required this.onBack,
    required this.onCommand,
    required this.files,
    this.folder = '默认目录',
    this.allowScan = false,
    this.canReveal = false,
    this.customFolder = false,
    this.readFailed = false,
    this.restoring = false,
    this.twoColumns = false,
    this.side,
    this.initialPage = 0,
  });
  final VoidCallback onBack;
  final Future<void> Function(BackupAction action, BackupRecord? file)
  onCommand;
  final List<BackupRecord>? files;
  final String folder;
  final bool allowScan,
      canReveal,
      customFolder,
      readFailed,
      restoring,
      twoColumns;
  final Widget? side;
  final int initialPage;
  @override
  State<BackupPanel> createState() => _BackupPanelState();
}

class _BackupPanelState extends State<BackupPanel> {
  bool waiting = false, menu = false;
  final scroll = ScrollController();
  final local = GlobalKey(), history = GlobalKey();
  bool get locked => waiting || widget.restoring;
  @override
  void initState() {
    super.initState();
    if (widget.initialPage > 0)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !scroll.hasClients) return;
        final short = MediaQuery.sizeOf(context).height < 480;
        final anchor =
            (short && widget.initialPage == 1 ? local : history).currentContext;
        if (anchor != null) Scrollable.ensureVisible(anchor);
      });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> issue(BackupAction action, [BackupRecord? file]) async {
    if (locked || menu) return;
    if (file != null && file.followingOnly && action == BackupAction.restore)
      action = BackupAction.importFollowing;
    setState(() => waiting = true);
    try {
      await widget.onCommand(action, file);
    } finally {
      if (mounted) setState(() => waiting = false);
    }
  }

  Future<void> more(BackupRecord file, BuildContext anchor) async {
    if (menu || locked) return;
    menu = true;
    final previous = widget.folder;
    BackupAction? choice;
    try {
      final box = anchor.findRenderObject()! as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject()!
              as RenderBox;
      final pos = RelativeRect.fromRect(
        box.localToGlobal(Offset.zero, ancestor: overlay) & box.size,
        Offset.zero & overlay.size,
      );
      choice = await showMenu<BackupAction>(
        context: context,
        position: pos,
        items: [
          if (!file.followingOnly)
            const PopupMenuItem(
              value: BackupAction.restore,
              child: Text('预览完整备份'),
            ),
          const PopupMenuItem(
            value: BackupAction.importFollowing,
            child: AstraText('仅恢复关注'),
          ),
          const PopupMenuItem(value: BackupAction.delete, child: Text('删除备份')),
        ],
      );
      if (choice == BackupAction.delete && mounted) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('删除此备份？'),
            content: Text(file.name),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const AstraText('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('确认删除'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
      }
    } finally {
      menu = false;
    }
    if (!mounted ||
        choice == null ||
        widget.folder != previous ||
        !(widget.files?.contains(file) ?? false))
      return;
    await issue(choice, file);
  }

  Widget heading(String text, {String? count, Key? anchor}) => Padding(
    key: anchor,
    padding: const EdgeInsets.fromLTRB(4, 11, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (count != null)
          Text(count, style: Theme.of(context).textTheme.bodySmall),
      ],
    ),
  );
  Widget group(List<Widget> items) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    borderRadius: BorderRadius.circular(14),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (final row in items) ...[
          if (row != items.first)
            const Divider(height: 1, indent: 10, endIndent: 10),
          row,
        ],
      ],
    ),
  );
  Widget row(
    IconData icon,
    String title,
    String hint,
    BackupAction action, {
    BackupRecord? file,
  }) => Builder(
    builder: (context) {
      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          if (hint.isNotEmpty)
            Text(hint, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
      final main = InkWell(
        key: ValueKey('backup-' + (file?.id ?? action.name)),
        onTap: locked ? null : () => issue(action, file),
        onLongPress: file == null ? null : () => more(file, context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 55),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 10),
              Expanded(child: text),
              if (file == null) const Icon(Icons.chevron_right, size: 17),
            ],
          ),
        ),
      );
      if (file == null) return main;
      return GestureDetector(
        onSecondaryTap: () => more(file, context),
        child: Row(
          children: [
            Expanded(child: main),
            IconButton(
              tooltip: file.name + '的更多操作',
              onPressed: locked ? null : () => more(file, context),
              icon: const Icon(Icons.more_vert),
            ),
          ],
        ),
      );
    },
  );
  Widget actions() => Column(
    children: [
      heading('云端和其他设备'),
      group([
        row(
          Icons.cloud_outlined,
          'WebDAV',
          '云端备份、恢复与自动备份',
          BackupAction.webDav,
        ),
        row(AstraIcons.cast, '设备同步', '在同一局域网内收发数据', BackupAction.nearby),
        row(
          Icons.tv,
          '同步到电视',
          widget.allowScan ? '扫描电视上的二维码' : '输入电视上的同步地址',
          widget.allowScan ? BackupAction.scanTv : BackupAction.tvAddress,
        ),
      ]),
      heading('本地备份', anchor: local),
      group([
        row(
          Icons.note_add_outlined,
          '创建备份',
          '选择关注、观看记录和设置等内容',
          BackupAction.create,
        ),
        row(AstraIcons.recent, '恢复备份', '先预览文件，再选择恢复范围', BackupAction.restore),
        row(
          AstraIcons.heart,
          '仅导出关注',
          '保存关注的房间和分组',
          BackupAction.exportFollowing,
        ),
        row(
          Icons.upload_outlined,
          '仅导入关注',
          '保留本机其他设置',
          BackupAction.importFollowing,
        ),
      ]),
    ],
  );
  Widget files() {
    final list = widget.files;
    return Column(
      children: [
        heading('保存位置'),
        group([
          row(
            Icons.folder_outlined,
            '备份目录',
            widget.folder,
            BackupAction.chooseFolder,
          ),
          if (widget.customFolder)
            row(
              Icons.restore,
              '恢复默认目录',
              '保留其他目录中的文件',
              BackupAction.resetFolder,
            ),
          if (widget.canReveal)
            row(Icons.folder_open, '打开所在文件夹', '', BackupAction.revealFolder),
        ]),
        heading(
          '目录中的备份',
          anchor: history,
          count: widget.readFailed || list == null
              ? null
              : list.length.toString() + ' 份',
        ),
        if (widget.readFailed)
          group([
            row(AstraIcons.refresh, '读取失败，重试', '请检查目录是否可用', BackupAction.refresh),
          ])
        else if (list == null)
          const LinearProgressIndicator()
        else if (list.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('此目录还没有备份'))
        else
          group([
            for (final item in list)
              row(
                item.followingOnly
                    ? AstraIcons.heart
                    : Icons.folder_zip_outlined,
                item.name,
                (item.followingOnly ? '仅关注' : '完整') + ' · ' + item.details,
                item.followingOnly
                    ? BackupAction.importFollowing
                    : BackupAction.restore,
                file: item,
              ),
          ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (widget.side != null) widget.side!,
      Expanded(
        child: Column(
          children: [
            Row(
              children: [
                if (widget.side == null)
                  IconButton(
                    tooltip: '返回',
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back),
                  )
                else
                  const SizedBox(width: 14),
                const Expanded(
                  child: AstraText(
                    '备份与恢复',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                IconButton(
                  tooltip: '刷新本地列表',
                  onPressed: locked ? null : () => issue(BackupAction.refresh),
                  icon: const Icon(AstraIcons.refresh),
                ),
              ],
            ),
            if (locked) const LinearProgressIndicator(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final pair = c.maxWidth >= 600 && widget.twoColumns;
                  return RefreshIndicator(
                    onRefresh: () => issue(BackupAction.refresh),
                    child: SingleChildScrollView(
                      controller: scroll,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(13, 0, 13, 18),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: pair ? 1000 : 800,
                          ),
                          child: pair
                              ? Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(child: actions()),
                                    const SizedBox(width: 14),
                                    Expanded(child: files()),
                                  ],
                                )
                              : Column(children: [actions(), files()]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
