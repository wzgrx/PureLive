import 'visual_elements.dart';
import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';

/// Stable identifier passed to the host after the user confirms a room link.
/// Parsing is local only. Redirects and short links belong to the host.
class RoomAddress {
  const RoomAddress(this.platform, this.room);
  final String platform, room;
  static final _web = RegExp(
    r'https?://[^\s\u3000<>，。！？]+',
    caseSensitive: false,
  );
  static const _providers = {
    'live.bilibili.com': '哔哩哔哩',
    'douyu.com': '斗鱼',
    'www.douyu.com': '斗鱼',
    'huya.com': '虎牙',
    'www.huya.com': '虎牙',
    'live.douyin.com': '抖音',
    'live.kuaishou.com': '快手',
  };
  static bool containsUrl(String text) => _web.hasMatch(text);
  static RoomAddress? parse(String text) {
    final match = _web.firstMatch(text);
    if (match == null) return null;
    final uri = Uri.tryParse(match[0]!);
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        (uri.hasPort && uri.port != (uri.scheme == 'https' ? 443 : 80)))
      return null;
    final platform = _providers[uri.host];
    if (platform == null) return null;
    final format = platform == '快手'
        ? RegExp(r'^/u/([\w-]+)/?$')
        : RegExp(r'^/([\w-]+)/?$');
    final room = format.firstMatch(uri.path)?[1];
    if (room == null ||
        room.length > 64 ||
        (platform == '哔哩哔哩' && !RegExp(r'^\d+$').hasMatch(room)))
      return null;
    return RoomAddress(platform, room);
  }
}

class SearchHit {
  const SearchHit({
    required this.id,
    required this.title,
    required this.host,
    required this.platform,
    this.live = true,
    this.tags = const [],
    this.avatar,
    this.thumbnail,
  });
  final String id, title, host, platform;
  final List<String> tags;
  final bool live;
  final ImageProvider? avatar, thumbnail;
}

enum SearchPhase {
  main,
  recent,
  loading,
  empty,
  error,
  people,
  results,
  link,
  badLink,
}

/// This panel filters caller-supplied results. No network or clipboard access.
/// The parent owns navigation, persisted history, images and account state.
class AstraSearchPanel extends StatefulWidget {
  const AstraSearchPanel({
    super.key,
    required this.hits,
    required this.platforms,
    required this.onBack,
    required this.onVisit,
    required this.onOpenRoom,
    required this.onHistory,
    required this.onFollow,
    required this.onRecent,
    this.onCancel,
    this.onRetry,
    this.onPaste,
    this.following = const {},
    this.recents = const [],
    this.watched = const [],
    this.phase = SearchPhase.main,
    this.query = '',
  });
  final List<SearchHit> hits, watched;
  final List<String> platforms, recents;
  final Set<String> following;
  final SearchPhase phase;
  final String query;
  final ValueChanged<RoomAddress> onOpenRoom;
  final ValueChanged<SearchHit> onVisit;
  final ValueChanged<List<String>> onRecent;
  final void Function(SearchHit hit, bool follow) onFollow;
  final VoidCallback onBack, onHistory;
  final VoidCallback? onCancel;
  final ValueChanged<String>? onRetry;
  final Future<String?> Function()? onPaste;
  @override
  State<AstraSearchPanel> createState() => _AstraSearchPanelState();
}

class _AstraSearchPanelState extends State<AstraSearchPanel> {
  late final word = TextEditingController(text: widget.query);
  final keyboard = FocusNode();
  late SearchPhase phase = widget.phase;
  late bool people = phase == SearchPhase.people;
  late String submitted = widget.query.trim();
  late final followed = {...widget.following};
  late final history = [...widget.recents];
  String? site;
  bool offline = true, newest = false;
  int editVersion = 0;
  @override
  void didUpdateWidget(AstraSearchPanel old) {
    super.didUpdateWidget(old);
    if (widget.phase != old.phase || widget.query != old.query) {
      editVersion++;
      phase = widget.phase;
      submitted = word.text = widget.query;
      if (phase == SearchPhase.people) people = true;
    }
    if (!widget.platforms.contains(site)) site = null;
    if (widget.following != old.following)
      followed
        ..clear()
        ..addAll(widget.following);
    if (widget.recents != old.recents)
      history
        ..clear()
        ..addAll(widget.recents);
  }

  @override
  void dispose() {
    keyboard.dispose();
    word.dispose();
    super.dispose();
  }

  void edit() {
    keyboard.requestFocus();
    word.selection = TextSelection(
      baseOffset: 0,
      extentOffset: word.text.length,
    );
  }

  void submit([String? value]) {
    editVersion++;
    final q = (value ?? word.text).trim();
    word.text = q;
    final link = RoomAddress.containsUrl(q);
    setState(() {
      submitted = q;
      if (q.isEmpty)
        phase = SearchPhase.main;
      else if (link)
        phase = RoomAddress.parse(q) == null
            ? SearchPhase.badLink
            : SearchPhase.link;
      else {
        phase = SearchPhase.results;
        history
          ..remove(q)
          ..insert(0, q);
        if (history.length > 8) history.length = 8;
      }
    });
    if (q.isEmpty)
      edit();
    else
      keyboard.unfocus();
    if (!link && q.isNotEmpty) widget.onRecent(List.unmodifiable(history));
  }

  void cancel() {
    editVersion++;
    setState(() => phase = SearchPhase.main);
    widget.onCancel?.call();
    edit();
  }

  Future<void> paste() async {
    final stamp = ++editVersion;
    edit();
    final text = await widget.onPaste?.call();
    if (!mounted || editVersion != stamp || text == null || text.trim().isEmpty)
      return;
    word.text = text.trim();
    if (RoomAddress.containsUrl(word.text)) submit();
  }

  Future<void> clearHistory() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('清除最近搜索？'),
        content: const Text('保留观看记录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const AstraText('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('清除搜索记录'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(history.clear);
    widget.onRecent(const []);
  }

  void change(VoidCallback fn) {
    setState(() {
      fn();
      if (phase == SearchPhase.empty && submitted.isNotEmpty)
        phase = SearchPhase.results;
    });
  }

  Widget line(String text, {bool bold = false, double size = 14}) => Text(
    text,
    overflow: TextOverflow.ellipsis,
    maxLines: 1,
    style: TextStyle(
      fontSize: size,
      fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
    ),
  );
  Widget input() {
    final short = MediaQuery.sizeOf(context).width < 355;
    return Row(
      children: [
        IconButton(
          tooltip: ClientWords.of(context,'返回'),
          onPressed: widget.onBack,
          icon: const Icon(Icons.arrow_back),
        ),
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: word,
            builder: (context, value, _) => TextField(
              controller: word,
              focusNode: keyboard,
              textInputAction: TextInputAction.search,
              onChanged: (_) => editVersion++,
              onSubmitted: (_) =>
                  phase == SearchPhase.loading ? cancel() : submit(),
              style: TextStyle(fontSize: short ? 13 : 14),
              decoration: InputDecoration(
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(32),
                ),
                prefixIcon: const Icon(AstraIcons.search, size: 19),
                prefixIconConstraints: const BoxConstraints(minWidth: 32),
                hintText:ClientWords.of(context,short?'主播、房间或链接':'主播、直播间或粘贴链接'),
                hintMaxLines: 1,
                suffixIcon: value.text.isEmpty
                    ? IconButton(
                        tooltip: ClientWords.of(context,'粘贴直播链接'),
                        onPressed: paste,
                        icon: const Icon(
                          Icons.content_paste_outlined,
                          size: 18,
                        ),
                      )
                    : IconButton(
                        tooltip: ClientWords.of(context,'清除关键词'),
                        onPressed: () {
                          if (phase == SearchPhase.loading)
                            widget.onCancel?.call();
                          submit('');
                        },
                        icon: const Icon(Icons.cancel_outlined, size: 18),
                      ),
              ),
            ),
          ),
        ),
        TextButton(
          key: const ValueKey('query-submit'),
          onPressed: phase == SearchPhase.loading ? cancel : () => submit(),
          child: Text(phase == SearchPhase.loading ? '取消' : '搜索'),
        ),
      ],
    );
  }

  Widget filters(bool compact) {
    final tone = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
      children: [
        for (final host in [false, true])
          Semantics(
            selected: people == host,
            child: TextButton(
              onPressed: () => change(() => people = host),
              style: TextButton.styleFrom(
                minimumSize: const Size(52, 44),
                padding: const EdgeInsets.symmetric(horizontal: 9),
                foregroundColor: people == host
                    ? tone.onSecondaryContainer
                    : tone.onSurface,
                backgroundColor: people == host
                    ? tone.secondaryContainer
                    : null,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(host ? '主播' : '直播间'),
            ),
          ),
        if (!compact) const Spacer(),
        PopupMenuButton<int>(
          tooltip: ClientWords.of(context,'搜索范围'),
          onSelected: (i) =>
              change(() => site = i < 0 ? null : widget.platforms[i]),
          itemBuilder: (_) => [
            const PopupMenuItem(value: -1, child: AstraText('全部平台')),
            for (int i = 0; i < widget.platforms.length; i++)
              PopupMenuItem(value: i, child: Text(widget.platforms[i])),
          ],
          child: SizedBox(
            width: 112,
            height: 48,
            child: Row(
              children: [
                const Icon(Icons.expand_more, size: 19),
                Expanded(child: line(site ?? '全部平台')),
              ],
            ),
          ),
        ),
        PopupMenuButton<int>(
          tooltip: ClientWords.of(context,'筛选与排序'),
          icon: const Icon(AstraIcons.adjust),
          onSelected: (i) => change(() {
            if (i == 0) {
              offline = !offline;
            } else {
              newest = !newest;
            }
          }),
          itemBuilder: (_) => [
            PopupMenuItem(value: 0, child: Text(offline ? '仅看直播' : '包含未开播')),
            PopupMenuItem(value: 1, child: Text(newest ? '按综合排序' : '按最新排序')),
          ],
        ),
      ],
    );
  }

  Widget result(SearchHit item, {bool host = false}) {
    final selected = followed.contains(item.id);
    return InkWell(
      onTap: () => widget.onVisit(item),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: Theme.of(context).dividerColor),
          ),
        ),
        child: Row(
          children: [
            if (host)
              CircleAvatar(
                backgroundImage: item.avatar,
                child: item.avatar == null ? const Icon(Icons.person) : null,
              )
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: SizedBox(
                  width: 88,
                  height: 50,
                  child: item.thumbnail == null
                      ? const ColoredBox(
                          color: Colors.blueGrey,
                          child: Icon(Icons.live_tv, color: Colors.white),
                        )
                      : Image(image: item.thumbnail!, fit: BoxFit.cover),
                ),
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  line(host ? item.host : item.title, bold: true),
                  line(
                    [
                      if (!host) item.host,
                      item.platform,
                      if (!item.live) '未开播' else if (host) '直播中',
                    ].join(' · '),
                    size: 12,
                  ),
                ],
              ),
            ),
            if (host)
              TextButton.icon(
                onPressed: () {
                  setState(() {
                    if (selected) {
                      followed.remove(item.id);
                    } else {
                      followed.add(item.id);
                    }
                  });
                  widget.onFollow(item, !selected);
                },
                icon: Icon(
                  selected ? AstraIcons.heartActive : AstraIcons.heart,
                  size: 16,
                ),
                label: Text(selected ? '已关注' : '关注'),
              )
            else
              const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
  }

  Widget collection(List<SearchHit> rows, {bool host = false}) => LayoutBuilder(
    builder: (_, c) {
      final paired = c.maxWidth >= 650;
      return Wrap(
        spacing: 20,
        children: [
          for (final row in rows)
            SizedBox(
              width: paired ? (c.maxWidth - 20) / 2 : c.maxWidth,
              child: result(row, host: host),
            ),
        ],
      );
    },
  );
  Widget recents() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (history.isNotEmpty) ...[
        Row(
          children: [
            Expanded(child: line('最近搜索', bold: true)),
            TextButton(onPressed: clearHistory, child: const AstraText('清除')),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final query in history)
              ActionChip(label: line(query), onPressed: () => submit(query)),
          ],
        ),
        const SizedBox(height: 12),
      ],
      Row(
        children: [
          Expanded(child: line('看过的直播间', bold: true)),
          TextButton.icon(
            onPressed: widget.onHistory,
            icon: const Icon(AstraIcons.recent, size: 18),
            label: const Text('全部记录'),
          ),
        ],
      ),
      collection(widget.watched.take(4).toList()),
    ],
  );
  Widget notice(
    IconData icon,
    String title,
    String description, {
    String? action,
    VoidCallback? run,
  }) {
    final symbol = AstraStateMark(icon);
    final button = action == null
        ? null
        : FilledButton.tonal(onPressed: run, child: Text(action));
    return LayoutBuilder(
      builder: (context, c) {
        final flat = c.maxHeight < 320 && c.maxWidth >= 510;
        final message = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: flat
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.center,
          children: [
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: flat ? TextAlign.start : TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 5),
            Text(
              description,
              textAlign: flat ? TextAlign.start : TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
        return Center(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 510),
              child: flat
                  ? Row(
                      children: [
                        symbol,
                        const SizedBox(width: 16),
                        Expanded(child: message),
                        if (button != null) button,
                      ],
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        symbol,
                        const SizedBox(height: 14),
                        message,
                        if (button != null) ...[
                          const SizedBox(height: 12),
                          button,
                        ],
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget content() {
    switch (phase) {
      case SearchPhase.main:
        return notice(
          AstraIcons.search,
          '搜索直播间和主播',
          '输入关键词，或粘贴直播链接直接找房间。',
          action: '查看最近搜索',
          run: () => setState(() => phase = SearchPhase.recent),
        );
      case SearchPhase.recent:
        return SingleChildScrollView(child: recents());
      case SearchPhase.loading:
        return notice(Icons.sync, '正在搜索“$submitted”', '可取消本次搜索，保留已输入的内容。');
      case SearchPhase.error:
        return notice(
          AstraIcons.loadError,
          '搜索服务连接失败',
          '请检查网络，稍后再试。',
          action: '重新搜索',
          run: () {
            if (widget.onRetry == null) {
              submit();
            } else {
              widget.onRetry!(word.text.trim());
            }
          },
        );
      case SearchPhase.link:
        final address = RoomAddress.parse(submitted);
        if (address != null)
          return notice(
            Icons.link,
            '已识别直播间链接',
            '${address.platform} · ${address.room}',
            action: '进入直播间',
            run: () => widget.onOpenRoom(address),
          );
        return invalid();
      case SearchPhase.badLink:
        return invalid();
      case SearchPhase.people:
      case SearchPhase.empty:
      case SearchPhase.results:
        final q = submitted.toLowerCase();
        final rows = phase == SearchPhase.empty
            ? <SearchHit>[]
            : widget.hits
                  .where(
                    (h) =>
                        (site == null || site == h.platform) &&
                        (offline || h.live) &&
                        [
                          h.id,
                          h.title,
                          h.host,
                          ...h.tags,
                        ].any((x) => x.toLowerCase().contains(q)),
                  )
                  .toList();
        final kind = people ? '主播' : '直播间';
        if (rows.isEmpty)
          return notice(
            AstraIcons.emptySearch,
            '没有找到相关$kind',
            '更换关键词或调整平台范围。',
            action: '修改关键词',
            run: edit,
          );
        return SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(
                height: 46,
                child: Row(
                  children: [
                    Expanded(
                      child: line(
                        '相关$kind · ' + rows.length.toString(),
                        bold: true,
                      ),
                    ),
                    Flexible(
                      child: line(
                        [
                          offline ? '包含未开播' : '仅看直播',
                          newest ? '最新' : '综合',
                        ].join(' · '),
                        size: 12,
                      ),
                    ),
                  ],
                ),
              ),
              collection(newest ? rows.reversed.toList() : rows, host: people),
            ],
          ),
        );
    }
  }

  Widget invalid() => notice(
    Icons.link_off,
    '暂未识别这个链接',
    '检查地址或输入房间号。',
    action: '修改关键词',
    run: edit,
  );
  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1060),
      child: LayoutBuilder(
        builder: (context, c) {
          final compact = c.maxHeight < 500 && c.maxWidth >= 640;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                child: compact
                    ? Row(
                        children: [
                          Expanded(child: input()),
                          filters(true),
                        ],
                      )
                    : Column(children: [input(), filters(false)]),
              ),
              const Divider(height: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 6, 13, 10),
                  child: content(),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
