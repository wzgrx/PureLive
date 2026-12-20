import 'visual_elements.dart';
import 'media_icons.dart';
import 'words.dart';
import 'activity.dart';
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
    this.bookmark,
    this.artwork,
    this.orderLabel,
    this.errorText,
    this.onClear,
    this.hasCatalogFilter=true,
    this.loadedCount,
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
  final ({Duration watched,int? part})? Function(ArchiveItem item)? bookmark;
  final Widget Function(ArchiveItem)? artwork;
  final String? orderLabel,errorText;
  final VoidCallback? onClear;
  final bool hasCatalogFilter;
  final int? loadedCount;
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
    '近 365 天',
    '今年',
    '去年全年',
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
    if (value == periods.length-1) {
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
    creator.clear();
  }

  List<ArchiveItem> get filtered {
    if (widget.catalogTools != null) return widget.items;
    final q = query.text.trim().toLowerCase(),
        now = widget.today ?? DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final words=q.split(RegExp(r'\s+')).where((s)=>s.isNotEmpty).toList();
    final items = widget.items.where((item) {
      final haystack=(item.title+' '+item.author).toLowerCase();
      if (!words.every(haystack.contains))
        return false;
      if (catalog)
        return category == 0 || item.category == categories[category];
      if (period == 0) return true;
      final d = item.date, day = DateTime.utc(d.year, d.month, d.day);
      if (period==8) return d.year==now.year && !day.isAfter(today);
      if (period==9) return d.year==now.year-1;
      if (period == periods.length-1) {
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
            AstraSiteMark(logo, size: 18),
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
    final huya=widget.collection==ArchiveCollection.huya ||
        !catalog && source<widget.sources.length && widget.sources[source].id=='huya';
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
        prefixIcon: const Icon(AstraIcons.search, size: 19),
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
      label: const AstraText('更换主播'),
      icon: const Icon(AstraIcons.search, size: 16),
    );
    final actions = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (catalog) ...[
          for (final (i, t) in categories.indexed)
            chip(t, category == i, () => setState(() => category = i)),
          _action('换一批', AstraIcons.refresh, () => setState(() => batch++)),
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
              hintText:huya?'房间号、主页链接或 UID 123':'房间号或主播主页',
              hintMaxLines:2,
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
    final mark=widget.bookmark?.call(item);
    final watched=mark?.watched??item.watched;
    final progress=watched>Duration.zero && (!catalog || widget.catalogTools!=null);
    final part=mark?.part;
    final resume=catalog && progress;
    final total=item.duration>Duration.zero;
    final stamp=resume?ClientWords.of(c,part==null?'上次看到 {time}':'上次看到第 {part} 段 · {time}',
        args:{'time':_clock(watched),if (part!=null) 'part':part}):'';
    final caption=resume && total?stamp+' / '+_clock(item.duration):resume?stamp:_clock(item.duration);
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
              if (total || resume)
                Positioned(left:5,right:5,bottom:5,
                  child:Align(alignment:Alignment.bottomRight,
                    child:DecoratedBox(decoration:BoxDecoration(color:Colors.black87,
                        borderRadius:BorderRadius.circular(5)),
                      child:Padding(padding:const EdgeInsets.symmetric(horizontal:5,vertical:2),
                        child:Text(caption,maxLines:1,overflow:TextOverflow.ellipsis,
                          style:const TextStyle(fontSize:12,color:Colors.white)))))),
              if (progress && item.duration.inSeconds > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: LinearProgressIndicator(
                    value: (watched.inMilliseconds / item.duration.inMilliseconds)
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
                          ? '已看 ' + _clock(watched)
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
    final indices={if (!loading) for (var i=0;i<items.length;i++) items[i].id:i};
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
            _action('刷新列表', AstraIcons.refresh, widget.onRefresh),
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
                          AstraText(
                            bad
                                ? (catalog ? '视频列表加载失败' : '回放加载失败')
                                : catalog
                                ? '没有匹配的视频'
                                : '未找到符合条件的回放',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            bad
                                ? widget.errorText ?? ClientWords.of(c,'检查网络后重试，保留当前筛选。')
                                : catalog
                                ? ClientWords.of(c,'换个分类或清空关键词。')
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
                            child: AstraText(bad ? '重试' : catalog && !widget.hasCatalogFilter ? '刷新当前分类' : '清空筛选'),
                          ),
                          if (!bad && widget.cursor!=null && widget.onNext!=null)
                            TextButton(onPressed:busy?null:() {
                              failed=false;
                              loadMore();
                            },child:AstraText(failed?'重试加载更多':'在下一批中继续筛选')),
                        ],
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 9),
                      child: catalog ? Wrap(
                        alignment:WrapAlignment.spaceBetween,spacing:12,runSpacing:4,children:[
                          if (loading) const AstraText('正在加载视频',style:TextStyle(fontSize:12))
                          else ...[
                            AstraText('已加载 {count} 个视频 · 符合 {matched} 个',
                                args:{'count':widget.loadedCount??widget.items.length,'matched':items.length},
                                style:const TextStyle(fontSize:12)),
                            Text(widget.orderLabel??ClientWords.of(c,reverse?'最早在前':'默认顺序'),
                                style:const TextStyle(fontSize:12)),
                          ],
                        ]) : Row(children:[
                          Expanded(child:_text(loading?'正在加载回放':
                              '已加载 '+widget.items.length.toString()+' 条 · 符合 '+items.length.toString()+' 条',size:12)),
                          if (!loading) Flexible(child:AstraText(reverse?'最早在前':'最近在前',
                              style:const TextStyle(fontSize:12))),
                        ]),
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
                          findChildIndexCallback:(key)=>key is ValueKey<String>?indices[key.value]:null,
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
                                child: Text(widget.errorText == null ? ClientWords.of(c,'重试加载更多') : widget.errorText!+' · '+ClientWords.of(c,'重试')),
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
    this.onVideoText,
    this.commentsOnly=false,
    this.commentsEnabled=true,
    this.caption='',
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
    this.internalQualities=const {},
    this.unavailableQualities=const {},
    this.cancelEpisodeLoad,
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
  final Set<String> internalQualities;
  final Set<String> unavailableQualities;
  final VoidCallback? cancelEpisodeLoad;
  final double speed;
  final ValueChanged<RoomAction> onAction;
  final ValueChanged<ArchiveItem> onEpisode;
  final ValueChanged<Duration> onSeek;
  final VoidCallback? onVideoText;
  final bool commentsOnly,commentsEnabled;
  final String caption;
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
  double? _pressX;
  double _when=0;
  String _seekLabel(Duration duration) {
    final seconds=pending?.round()??widget.position.inSeconds;
    final diff=seconds-_when.round();
    if (pending==null) return '定位至 '+_clock(widget.position)+' / '+_clock(duration);
    return '定位至 '+_clock(Duration(seconds:seconds))+
        (diff==0?'':' · '+(diff>0?'+':'−')+_clock(Duration(seconds:diff.abs())));
  }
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
      _pressX=null;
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
                if (active) const Icon(AstraIcons.play, size: 17),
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
            AstraIcons.prefs,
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
                        label:widget.internalQualities.contains(q) || widget.unavailableQualities.contains(q)
                            ?Column(mainAxisSize:MainAxisSize.min,children:[
                              Text(q),
                              Text(ClientWords.of(c,widget.unavailableQualities.contains(q)?
                                  '平台未开放此画质':'此画质仅支持应用内播放'),
                                  textAlign:TextAlign.center,style:Theme.of(c).textTheme.labelSmall),
                            ])
                            :Text(q),
                        selected: q == widget.quality,
                        onSelected: widget.unavailableQualities.contains(q)?null:(_) {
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
                      onChangeStart:(_)=>_when=widget.position.inSeconds.toDouble(),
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
                  paused ? AstraIcons.play : AstraIcons.playActive,
                  () => act(RoomAction.playPause),
                  light: true,
                ),
                if (b.maxWidth >= (widget.onVideoText==null?306:350)) ...[
                  _action('后退 10 秒',AstraIcons.rewind,()=>jump(-10),light:true),
                  _action('快进 10 秒',AstraIcons.seekAhead,()=>jump(10),light:true),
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
                if (widget.onVideoText case final show?)
                  _action(widget.commentsOnly?'视频弹幕':'字幕与视频弹幕',
                    widget.commentsOnly?(widget.commentsEnabled?AstraIcons.danActive:AstraIcons.dan)
                      :(widget.caption.isEmpty?AstraIcons.captions:AstraIcons.captionsActive),
                    show,light:true),
                _action(
                  full ? '退出全屏' : '全屏',
                  full ? AstraIcons.fullActive : AstraIcons.full,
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
            onHorizontalDragStart:bad||load||item.duration.inSeconds<=0?null:(event){
              _pressX=event.localPosition.dx;
              _when=widget.position.inSeconds.toDouble();
              setState(()=>hidden=false);
            },
            onHorizontalDragUpdate:bad||load||item.duration.inSeconds<=0?null:(event){
              final width=videoKey.currentContext?.size?.width??0;
              if (width<=0 || _pressX==null) return;
              final duration=item.duration.inSeconds;
              final offset=((event.localPosition.dx-_pressX!)/width).clamp(-1.0,1.0);
              setState(()=>pending=(_when+duration.clamp(0,120)*offset).clamp(0.0,duration.toDouble()).toDouble());
            },
            onHorizontalDragCancel:(){
              if (_pressX!=null) setState((){ _pressX=null;pending=null; });
            },
            onHorizontalDragEnd:(_){
              if (_pressX==null) return;
              final target=pending?.round();
              setState((){ _pressX=null;pending=null; });
              if (target!=null && target!=_when.round()) widget.onSeek(Duration(seconds:target));
            },
            behavior: HitTestBehavior.opaque,
            child: Center(
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: KeyedSubtree(key: videoKey, child: widget.video),
              ),
            ),
          ),
          if (!bad && !load && !overlay && !widget.commentsOnly && widget.caption.isNotEmpty)
            IgnorePointer(child:Align(alignment:Alignment.bottomCenter,
              child:Padding(padding:EdgeInsets.fromLTRB(14,0,14,hidden?14:90),
                child:DecoratedBox(decoration:BoxDecoration(
                  color:const Color(0xba05070b),borderRadius:BorderRadius.circular(6)),
                  child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:4),
                    child:Text(widget.caption,maxLines:2,overflow:TextOverflow.ellipsis,
                      textAlign:TextAlign.center,style:const TextStyle(color:Colors.white))))))),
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
                      AstraIcons.pip,
                      () => act(RoomAction.minimize),
                      light: true,
                    ),
                    if (widget.cancelEpisodeLoad case final cancel?)
                      SizedBox.square(dimension:44,child:IconButton(onPressed:cancel,
                          tooltip:ClientWords.of(context,'正在读取分集，点击取消'),
                          icon:const AstraActivity(size:20,color:Colors.white)))
                    else _action('选集', AstraIcons.episodes, scenes, light: true),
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
                        _seekLabel(item.duration),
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
                    AstraIcons.play,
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
