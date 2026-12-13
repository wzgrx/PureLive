import 'words.dart';
import 'package:material_ui/material_ui.dart';

import 'live_room.dart'
    show LocalMessageBar, RoomAction, LiveRoomSurface, LiveState;

enum ArchiveCollection { videos, douyu, huya, replays }

enum ArchivePhase { main, paused, loading, empty, error, full, clean, seek }

class ArchiveItem {
  const ArchiveItem({
    required this.id,
    required this.title,
    required this.author,
    required this.date,
    required this.duration,
    this.watched = Duration.zero,
    this.image,
    this.category = '',
  });
  final String id, title, author, category;
  final ImageProvider? image;
  final DateTime date;
  final Duration duration, watched;
}

String _clock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return (d.inHours > 0 ? '${d.inHours}:' : '') +
      two(d.inMinutes % 60) +
      ':' +
      two(d.inSeconds % 60);
}

String _day(ArchiveItem i) => '${i.date.month} 月 ${i.date.day} 日';
Widget _text(String t, {double size = 14, bool bold = false, Color? color}) =>
    Text(
      t,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: size,
        fontWeight: bold ? FontWeight.w600 : null,
        color: color,
      ),
    );
Widget _art(ArchiveItem i) => AspectRatio(
  aspectRatio: 16 / 9,
  child: ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: i.image == null
        ? const ColoredBox(
            color: Colors.black12,
            child: Icon(Icons.movie_outlined),
          )
        : Image(image: i.image!, fit: BoxFit.cover),
  ),
);
Widget _action(
  String name,
  IconData icon,
  VoidCallback tap, {
  bool light = false,
}) => SizedBox.square(
  dimension: 44,
  child: IconButton(
    tooltip: name,
    icon: Icon(icon, size: 21, color: light ? Colors.white : null),
    onPressed: tap,
  ),
);
typedef ArchiveSource = ({String id, String name, ImageProvider? image});

/// The host owns source availability and paging. Use a stable cursor and stop
/// when the same page is returned. Empty results and network errors are distinct.
class ArchiveShelf extends StatefulWidget {
  const ArchiveShelf({
    super.key,
    required this.collection,
    required this.items,
    required this.sources,
    required this.onOpen,
    required this.onBack,
    required this.onSource,
    required this.onRefresh,
    required this.onCreator,
    this.onNext,
    this.cursor,
    this.catalogTools,
    this.artwork,
    this.orderLabel,
    this.errorText,
    this.onClear,
    this.phase = ArchivePhase.main,
    this.today,
  });
  final ArchiveCollection collection;
  final List<ArchiveItem> items;
  final List<ArchiveSource> sources;
  final ArchivePhase phase;
  final VoidCallback onBack, onRefresh;
  final ValueChanged<ArchiveItem> onOpen;
  final ValueChanged<String> onSource, onCreator;
  final Future<void> Function(String cursor)? onNext;
  final String? cursor;
  final Widget? catalogTools;
  final Widget Function(ArchiveItem)? artwork;
  final String? orderLabel,errorText;
  final VoidCallback? onClear;
  final DateTime? today;
  @override
  State<ArchiveShelf> createState() => _ArchiveShelfState();
}

class _ArchiveShelfState extends State<ArchiveShelf> {
  final query = TextEditingController(), creator = TextEditingController();
  int source = 0, category = 0, period = 0, batch = 0;
  bool reverse = false,
      all = false,
      dates = false,
      lookup = false,
      busy = false,
      failed = false;
  String? requested;
  DateTimeRange? custom;
  static const periods = [
    '全部日期',
    '今天',
    '昨天',
    '近 3 天',
    '近 7 天',
    '近 30 天',
    '近 90 天',
    '近一年',
    '自定义',
  ];
  static const categories = ['热门', '旅行', '生活'];
  bool get catalog => widget.collection == ArchiveCollection.videos;
  @override
  void dispose() {
    query.dispose();
    creator.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ArchiveShelf old) {
    super.didUpdateWidget(old);
    if (source >= widget.sources.length) source = 0;
    if (widget.cursor != old.cursor) {
      failed = false;
      requested = null;
    }
  }

  Future<void> loadMore() async {
    final cursor = widget.cursor;
    if (cursor == null ||
        widget.onNext == null ||
        busy ||
        cursor == requested ||
        failed)
      return;
    requested = cursor;
    setState(() => busy = true);
    try {
      await widget.onNext!(cursor);
    } catch (_) {
      if (mounted && requested == cursor) {
        failed = true;
        requested = null;
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> setPeriod(int value) async {
    if (value == 8) {
      final now = widget.today ?? DateTime.now();
      final v = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: now,
        initialDateRange: custom,
      );
      if (!mounted || v == null) return;
      custom = v;
    }
    setState(() {
      period = value;
      dates = false;
    });
  }

  void reset() {
    category = period = batch = 0;
    reverse = dates = lookup = false;
    custom = null;
    query.clear();
  }

  List<ArchiveItem> get filtered {
    if (widget.catalogTools != null) return widget.items;
    final q = query.text.trim().toLowerCase(),
        now = widget.today ?? DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final items = widget.items.where((item) {
      if (!('${item.title} ${item.author}'.toLowerCase().contains(q)))
        return false;
      if (catalog)
        return category == 0 || item.category == categories[category];
      if (period == 0) return true;
      final d = item.date, day = DateTime.utc(d.year, d.month, d.day);
      if (period == 8) {
        final date = DateTime(d.year, d.month, d.day);
        return !date.isBefore(custom!.start) && !date.isAfter(custom!.end);
      }
      final age = today.difference(day).inDays;
      return period == 2
          ? age == 1
          : age >= 0 && age < const [0, 1, 2, 3, 7, 30, 90, 365][period];
    }).toList();
    if (!catalog) items.sort((a, b) => b.date.compareTo(a.date));
    if (batch > 0 && items.isNotEmpty) {
      final n = batch * 4 % items.length;
      items.addAll(items.take(n).toList());
      items.removeRange(0, n);
    }
    return reverse ? items.reversed.toList() : items;
  }

  Widget chip(
    String text,
    bool selected,
    VoidCallback tap, {
    ImageProvider? logo,
  }) => Semantics(
    selected: selected,
    child: TextButton(
      onPressed: tap,
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        backgroundColor: selected
            ? Theme.of(context).colorScheme.primaryContainer
            : Theme.of(context).colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (logo != null) ...[
            Image(image: logo, height: 18, width: 18),
            const SizedBox(width: 5),
          ],
          _text(text, size: 13),
        ],
      ),
    ),
  );
  Widget controls(BuildContext c, double width) {
    final narrow = width < 720, slots = width < 355 ? 2 : 3;
    final choose = catalog || widget.collection == ArchiveCollection.replays;
    final ids = List.generate(widget.sources.length, (i) => i);
    final limited = narrow && !all && ids.length > slots;
    final visible = limited
        ? (source < slots ? ids.take(slots) : [source, ...ids.take(slots - 1)])
        : ids;
    final sites = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final i in visible)
          chip(widget.sources[i].name, i == source, () {
            setState(() {
              source = i;
              reset();
              all = false;
              requested = null;
            });
            widget.onSource(widget.sources[i].id);
          }, logo: widget.sources[i].image),
        if (narrow && ids.length > slots)
          _action(
            all ? '收起平台' : '更多平台',
            all ? Icons.expand_less : Icons.expand_more,
            () => setState(() => all = !all),
          ),
      ],
    );
    final search = TextField(
      controller: query,
      decoration: InputDecoration(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        isDense: true,
        hintText: catalog ? '筛选标题或作者' : '筛选回放标题或主播',
        hintStyle: const TextStyle(fontSize: 14),
        prefixIcon: const Icon(Icons.search, size: 19),
        suffixIcon: _action(
          '清空关键词',
          Icons.cancel_outlined,
          () => setState(query.clear),
        ),
      ),
      onChanged: (_) => setState(() {}),
    );
    final swap = TextButton.icon(
      onPressed: () => setState(() {
        lookup = !lookup;
        dates = false;
      }),
      label: const Text('更换主播'),
      icon: const Icon(Icons.search, size: 16),
    );
    final actions = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (catalog) ...[
          for (final (i, t) in categories.indexed)
            chip(t, category == i, () => setState(() => category = i)),
          _action('换一批', Icons.refresh, () => setState(() => batch++)),
        ] else ...[
          chip(
            periods[period],
            true,
            () => setState(() {
              dates = !dates;
              lookup = false;
            }),
          ),
          if (choose) swap,
        ],
        _action(
          '排序',
          reverse ? Icons.arrow_upward : Icons.sort,
          () => setState(() => reverse = !reverse),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (choose)
          sites
        else
          Row(
            children: [
              if (widget.sources.isNotEmpty) ...[
                if (widget.sources.first.image != null)
                  Image(
                    image: widget.sources.first.image!,
                    width: 20,
                    height: 20,
                  ),
                const SizedBox(width: 6),
                _text(widget.sources.first.name, bold: true),
              ],
              const SizedBox(width: 6),
              Expanded(
                child: _text(widget.items.firstOrNull?.author ?? '选择主播'),
              ),
              swap,
            ],
          ),
        const SizedBox(height: 6),
        if (narrow || MediaQuery.textScalerOf(c).scale(14) > 18) ...[
          search,
          actions,
        ] else
          Row(
            children: [
              Expanded(child: search),
              const SizedBox(width: 12),
              actions,
            ],
          ),
        if (dates)
          Wrap(
            spacing: 5,
            children: [
              for (final (i, t) in periods.indexed)
                chip(t, period == i, () => setPeriod(i)),
            ],
          ),
        if (lookup)
          TextField(
            controller: creator,
            onSubmitted: (s) {
              if (s.trim().isNotEmpty) widget.onCreator(s.trim());
            },
            decoration: InputDecoration(
              hintText: '房间号或主播主页',
              suffixIcon: TextButton(
                onPressed: () {
                  if (creator.text.trim().isNotEmpty)
                    widget.onCreator(creator.text.trim());
                },
                child: const Text('查询'),
              ),
            ),
          ),
      ],
    );
  }

  String? _focusedItem;
  Widget card(BuildContext c, ArchiveItem item) {
    final progress = item.watched > Duration.zero && (!catalog || widget.catalogTools != null);
    return InkWell(
      key:ValueKey(item.id),
      onTap: () => widget.onOpen(item),
      onFocusChange:(active) {
        if (!mounted || !active && _focusedItem != item.id) return;
        setState(()=>_focusedItem=active ? item.id : null);
      },
      child: DecoratedBox(
        position:DecorationPosition.foreground,
        decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(10),
          border:_focusedItem==item.id ? Border.all(color:Theme.of(c).colorScheme.primary,width:3) : null,
        ),
        child:Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              widget.artwork?.call(item) ?? _art(item),
              if (item.duration > Duration.zero)
                Positioned(
                right: 5,
                bottom: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                    child: _text(
                      _clock(item.duration),
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              if (progress && item.duration.inSeconds > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(
                    value: (item.watched.inSeconds / item.duration.inSeconds)
                        .clamp(0.0, 1.0),
                    minHeight: 3,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          _text(item.title, bold: true),
          _text(
            catalog
                ? item.author
                : _day(item) +
                      ' · ' +
                      (progress
                          ? '已看 ' + _clock(item.watched)
                          : '${item.date.hour}:${item.date.minute.toString().padLeft(2, '0')}'),
            size: 12,
            color: Theme.of(c).colorScheme.onSurfaceVariant,
          ),
        ],
      )),
    );
  }

  @override
  Widget build(BuildContext c) {
    final title = const [
      '热门视频',
      '斗鱼视频',
      '虎牙回放',
      '直播回放',
    ][widget.collection.index];
    final items = filtered,
        loading = widget.phase == ArchivePhase.loading,
        bad = widget.phase == ArchivePhase.error;
    final no = items.isEmpty || widget.phase == ArchivePhase.empty;
    final w = MediaQuery.sizeOf(c).width;
    final cols = w < 290 ? 1 : w < 560
        ? 2
        : w < 885
        ? 3
        : w < 1120
        ? 4
        : w < 1380
        ? 5
        : 6;
    final compact = MediaQuery.sizeOf(c).height < 450;
    final extra = MediaQuery.textScalerOf(c).scale(14);
    final color = Theme.of(c).colorScheme;
    return Column(
      children: [
        Row(
          children: [
            _action('返回', Icons.arrow_back, widget.onBack),
            Expanded(child: _text(title, size: 17, bold: true)),
            _action('刷新列表', Icons.refresh, widget.onRefresh),
          ],
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (event.depth == 0 &&
                  event is ScrollUpdateNotification &&
                  event.metrics.extentAfter < 260 &&
                  !loading &&
                  !bad &&
                  !no)
                loadMore();
              return false;
            },
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  sliver: SliverToBoxAdapter(child: widget.catalogTools ?? controls(c, w)),
                ),
                if (!loading && (no || bad))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.only(top: compact ? 10 : 76),
                      child: Column(
                        children: [
                          if (!compact)
                            Icon(
                              bad
                                  ? Icons.wifi_off
                                  : Icons.video_library_outlined,
                              color: color.primary,
                              size: 30,
                            ),
                          Text(
                            bad
                                ? (catalog ? '视频列表加载失败' : '回放加载失败')
                                : catalog
                                ? '没有匹配的视频'
                                : '未找到符合条件的回放',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            bad
                                ? widget.errorText ?? '检查网络后重试，保留当前筛选。'
                                : catalog
                                ? '换个分类或清空关键词。'
                                : '试试全部日期或更短的关键词。',
                            style: const TextStyle(fontSize: 13),
                          ),
                          FilledButton.tonal(
                            onPressed: () {
                              if (!bad && widget.onClear != null) {
                                widget.onClear!();
                                return;
                              }
                              if (!bad) setState(reset);
                              if (bad || widget.phase == ArchivePhase.empty)
                                widget.onRefresh();
                            },
                            child: Text(bad ? '重试' : '清空筛选'),
                          ),
                          if (!bad && widget.cursor!=null && widget.onNext!=null)
                            TextButton(onPressed:busy?null:() {
                              failed=false;
                              loadMore();
                            },child:Text(failed?'重试加载更多':'在下一批中继续筛选')),
                        ],
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 9),
                      child: Row(
                        children: [
                          Expanded(
                            child: _text(
                              loading
                                  ? (catalog ? '正在加载视频' : '正在加载回放')
                                  : catalog
                                  ? '共 ${items.length} 个视频'
                                  : '已加载 ${widget.items.length} 条 · 符合 ${items.length} 条',
                              size: 12,
                            ),
                          ),
                          if (!loading)
                            Flexible(child:_text(
                              catalog
                                  ? widget.orderLabel ?? (reverse ? '倒序' : '默认排序')
                                  : (reverse ? '最早在前' : '最近在前'),
                              size: 12,
                            )),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    sliver: SliverLayoutBuilder(
                      builder: (c, b) {
                        final width =
                            (b.crossAxisExtent - (cols - 1) * 10) / cols;
                        return SliverGrid.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: cols,
                                mainAxisExtent: width * 9 / 16 + extra * 3.4 + 11,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                              ),
                          itemCount: loading ? cols * 2 : items.length,
                          itemBuilder: (c, i) => loading
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    AspectRatio(
                                      aspectRatio: 16 / 9,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: color.surfaceContainerHighest,
                                          borderRadius: BorderRadius.circular(
                                            11,
                                          ),
                                        ),
                                      ),
                                    ),
                                    for (final ratio in [.84, .56])
                                      Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Container(
                                          width: width * ratio,
                                          height: 9,
                                          color: color.surfaceContainerLow,
                                        ),
                                      ),
                                  ],
                                )
                              : card(c, items[i]),
                        );
                      },
                    ),
                  ),
                  if (!loading)
                    SliverToBoxAdapter(
                      child: Center(
                        child: failed
                            ? TextButton(
                                onPressed: () {
                                  failed = false;
                                  loadMore();
                                },
                                child: Text(widget.errorText == null ? '重试加载更多' : widget.errorText!+' · 重试'),
                              )
                            : widget.onNext != null &&
                                  widget.cursor != null &&
                                  !busy &&
                                  requested != widget.cursor
                            ? TextButton(
                                onPressed: loadMore,
                                child: const AstraText('加载更多'),
                              )
                            : Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(busy ? '正在加载' : '已显示全部内容'),
                              ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Surface only. Keep the video and decoder in the host as the sidebar changes.
class ArchivePlayback extends StatefulWidget {
  const ArchivePlayback({
    super.key,
    required this.items,
    required this.video,
    required this.onAction,
    required this.onEpisode,
    required this.onSeek,
    required this.onRate,
    required this.onQuality,
    required this.onLocal,
    required this.position,
    this.index = 0,
    this.avatar,
    this.messages = const [],
    this.phase = ArchivePhase.main,
    this.following = false,
    this.speed = 1,
    this.quality = '1080P',
    this.qualities = const ['原画 1080P60', '1080P', '720P', '自动'],
  }) : assert(index >= 0);
  final List<ArchiveItem> items;
  final Widget video;
  final Widget? avatar;
  final List<Widget> messages;
  final int index;
  final Duration position;
  final ArchivePhase phase;
  final bool following;
  final String quality;
  final List<String> qualities;
  final double speed;
  final ValueChanged<RoomAction> onAction;
  final ValueChanged<ArchiveItem> onEpisode;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onRate;
  final ValueChanged<String> onQuality, onLocal;
  static const rates = <double>[
    .25,
    .5,
    .75,
    1,
    1.25,
    1.5,
    1.75,
    2,
    2.5,
    3,
    3.5,
    4,
  ];
  @override
  State<ArchivePlayback> createState() => _ArchivePlaybackState();
}

class _ArchivePlaybackState extends State<ArchivePlayback> {
  final videoKey = GlobalKey();
  bool hidden = false, comments = false;
  double? pending;
  String get status => switch (widget.phase) {
    ArchivePhase.error => '播放失败',
    ArchivePhase.loading => '缓冲中',
    ArchivePhase.paused => '已暂停',
    _ => '正在播放',
  };
  @override
  void initState() {
    super.initState();
    hidden = widget.phase == ArchivePhase.clean;
  }

  @override
  void didUpdateWidget(ArchivePlayback old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index || old.phase != widget.phase) {
      pending = null;
      hidden = widget.phase == ArchivePhase.clean;
    }
  }

  Widget episodes({bool pop = false}) => ListView.builder(
    padding: const EdgeInsets.all(10),
    itemCount: widget.items.length,
    itemBuilder: (c, i) {
      final item = widget.items[i], active = i == widget.index;
      return Material(
        color: active
            ? Theme.of(c).colorScheme.primaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: () {
            if (pop) Navigator.pop(c);
            widget.onEpisode(item);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(
              children: [
                SizedBox(width: 80, child: _art(item)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _text(item.title, bold: true),
                      const SizedBox(height: 4),
                      _text(
                        active
                            ? '$status · ${_clock(widget.position)}'
                            : _day(item),
                        size: 12,
                      ),
                    ],
                  ),
                ),
                if (active) const Icon(Icons.play_arrow, size: 17),
              ],
            ),
          ),
        ),
      );
    },
  );
  void scenes() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (c) => Column(
      children: [
        Row(
          children: [
            const SizedBox(width: 16),
            const Expanded(child: Text('选择回放')),
            _action('关闭', Icons.close, () => Navigator.pop(c)),
          ],
        ),
        Expanded(child: episodes(pop: true)),
      ],
    ),
  );
  Widget sidebar() => Column(
    children: [
      Row(
        children: [
          for (final (i, label) in const ['回放选集', '弹幕列表'].indexed)
            Expanded(
              child: TextButton(
                onPressed: () => setState(() => comments = i == 1),
                child: _text(
                  label,
                  bold: (i == 1) == comments,
                  color: ((i == 1) == comments)
                      ? null
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          _action(
            '弹幕设置',
            Icons.settings_outlined,
            () => widget.onAction(RoomAction.chatSettings),
          ),
        ],
      ),
      if (!comments)
        Expanded(child: episodes())
      else ...[
        Expanded(
          child: widget.messages.isEmpty
              ? const Center(child: Text('暂无回放弹幕'))
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: widget.messages,
                ),
        ),
        LocalMessageBar(onSend: widget.onLocal),
      ],
    ],
  );
  void menu(bool rate) => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (c) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(rate ? '播放倍速' : '播放画质')),
              _action('关闭', Icons.close, () => Navigator.pop(c)),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: rate
                ? [
                    for (final v in ArchivePlayback.rates)
                      ChoiceChip(
                        label: Text(
                          '${v.toString().replaceFirst(RegExp(r'\.0$'), '')}×',
                        ),
                        selected: v == widget.speed,
                        onSelected: (_) {
                          Navigator.pop(c);
                          widget.onRate(v);
                        },
                      ),
                  ]
                : [
                    for (final q in widget.qualities)
                      ChoiceChip(
                        label: Text(q),
                        selected: q == widget.quality,
                        onSelected: (_) {
                          Navigator.pop(c);
                          widget.onQuality(q);
                        },
                      ),
                  ],
          ),
        ],
      ),
    ),
  );
  Widget controls(ArchiveItem item, bool full) {
    final duration = item.duration.inSeconds,
        paused = widget.phase == ArchivePhase.paused;
    final current = (pending ?? widget.position.inSeconds.toDouble()).clamp(
      0.0,
      duration.toDouble(),
    );
    void jump(int n) => widget.onSeek(
      Duration(seconds: (current.toInt() + n).clamp(0, duration)),
    );
    void act(RoomAction a) => widget.onAction(a);
    Widget quick(String title, VoidCallback tap, double width) => SizedBox(
      width: width,
      height: 44,
      child: TextButton(
        onPressed: tap,
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          foregroundColor: Colors.white,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(title, maxLines: 1),
        ),
      ),
    );
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Colors.black87, Colors.black],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Row(
              children: [
                _text(
                  _clock(Duration(seconds: current.round())),
                  size: 12,
                  color: Colors.white,
                ),
                Expanded(
                  child: SizedBox(
                    height: 34,
                    child: Slider(
                      value: current,
                      max: duration > 0 ? duration.toDouble() : 1.0,
                      onChanged: duration > 0
                          ? (v) => setState(() => pending = v)
                          : null,
                      onChangeEnd: (v) {
                        setState(() => pending = null);
                        widget.onSeek(Duration(seconds: v.round()));
                      },
                      semanticFormatterCallback: (v) =>
                          _clock(Duration(seconds: v.round())),
                    ),
                  ),
                ),
                _text(_clock(item.duration), size: 12, color: Colors.white),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (c, b) => Row(
              children: [
                _action(
                  paused ? '继续播放' : '暂停',
                  paused ? Icons.play_arrow : Icons.pause,
                  () => act(RoomAction.playPause),
                  light: true,
                ),
                if (b.maxWidth >= 294) ...[
                  quick('−10', () => jump(-10), 44),
                  quick('+10', () => jump(10), 44),
                ],
                const Spacer(),
                quick(
                  '${widget.speed.toString().replaceFirst(RegExp(r'\.0$'), '')}×',
                  () => menu(true),
                  46,
                ),
                if (widget.qualities.isNotEmpty)
                  quick(
                    widget.quality,
                    () => menu(false),
                    b.maxWidth >= 390 ? 92 : 56,
                  ),
                _action(
                  full ? '退出全屏' : '全屏',
                  full ? Icons.fullscreen_exit : Icons.fullscreen,
                  () => act(RoomAction.full),
                  light: true,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget video(ArchiveItem item, bool full) {
    final bad = widget.phase == ArchivePhase.error,
        load = widget.phase == ArchivePhase.loading;
    final overlay = widget.phase == ArchivePhase.seek || pending != null;
    void act(RoomAction a) => widget.onAction(a);
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: () {
              if (!bad && !load) setState(() => hidden = !hidden);
            },
            behavior: HitTestBehavior.opaque,
            child: Center(
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: KeyedSubtree(key: videoKey, child: widget.video),
              ),
            ),
          ),
          if (bad || load) ...[
            ColoredBox(
              color: Colors.black54,
              child: Center(
                child: bad
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _text('回放播放失败', bold: true, color: Colors.white),
                          FilledButton(
                            onPressed: () => act(RoomAction.retry),
                            child: const AstraText('重试'),
                          ),
                        ],
                      )
                    : _text('正在缓冲回放', color: Colors.white),
              ),
            ),
            if (full)
              Align(
                alignment: Alignment.topLeft,
                child: _action(
                  '返回',
                  Icons.arrow_back,
                  () => act(RoomAction.back),
                  light: true,
                ),
              ),
          ] else if (!hidden) ...[
            Align(
              alignment: Alignment.topCenter,
              child: ColoredBox(
                color: Colors.black38,
                child: Row(
                  children: [
                    if (full)
                      _action(
                        '退出全屏',
                        Icons.arrow_back,
                        () => act(RoomAction.full),
                        light: true,
                      )
                    else
                      const SizedBox(width: 12),
                    Expanded(
                      child: _text(
                        full ? item.title : '回放',
                        color: Colors.white,
                      ),
                    ),
                    _action(
                      '小窗',
                      Icons.picture_in_picture_alt,
                      () => act(RoomAction.minimize),
                      light: true,
                    ),
                    _action('选集', Icons.grid_view, scenes, light: true),
                  ],
                ),
              ),
            ),
            if (overlay)
              Center(
                child: IgnorePointer(
                  child: Material(
                    color: Colors.black87,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: _text(
                        _clock(
                              pending == null
                                  ? widget.position
                                  : Duration(seconds: pending!.round()),
                            ) +
                            ' / ' +
                            _clock(item.duration),
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              )
            else if (widget.phase == ArchivePhase.paused)
              Center(
                child: CircleAvatar(
                  backgroundColor: Colors.black54,
                  child: _action(
                    '播放',
                    Icons.play_arrow,
                    () => act(RoomAction.playPause),
                    light: true,
                  ),
                ),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: controls(item, full),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    final size = MediaQuery.sizeOf(c),
        wide = size.width >= 760 && size.height >= 500;
    final full =
        widget.phase == ArchivePhase.full ||
        widget.phase == ArchivePhase.clean ||
        size.height < 500 && size.width > size.height;
    if (widget.index >= widget.items.length)
      return Center(
        child: TextButton(
          onPressed: () => widget.onAction(RoomAction.back),
          child: const Text('暂无回放，返回目录'),
        ),
      );
    final item = widget.items[widget.index], player = video(item, full);
    if (full) return player;
    final head = LiveRoomSurface(
      state: LiveState.main,
      title: item.title,
      host: item.author + ' · 直播回放',
      video: widget.video,
      avatar: widget.avatar,
      following: widget.following,
      onAction: widget.onAction,
      onLocalMessage: widget.onLocal,
    );
    return Column(
      children: [
        Row(
          children: [
            head.icon(Icons.arrow_back, RoomAction.back, '返回', overlay: false),
            if (widget.avatar != null) ...[
              SizedBox.square(dimension: 32, child: widget.avatar),
              const SizedBox(width: 7),
            ],
            head.titleBlock(),
            head.bookmark(),
            const SizedBox(width: 8),
          ],
        ),
        if (wide)
          Expanded(
            child: Row(
              children: [
                Expanded(child: player),
                SizedBox(
                  width: (size.width * .30).clamp(310.0, 405.0),
                  child: sidebar(),
                ),
              ],
            ),
          )
        else ...[
          AspectRatio(aspectRatio: 16 / 9, child: player),
          Expanded(child: sidebar()),
        ],
      ],
    );
  }
}
