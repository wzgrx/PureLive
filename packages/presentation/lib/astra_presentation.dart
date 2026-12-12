import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:astra_application/astra_application.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:purelive_astra_ui/purelive_astra_ui.dart';

part 'src/flight.dart';
part 'src/wall.dart';
part 'src/record.dart';
part 'src/guide.dart';
part 'src/television.dart';
part 'src/room.dart';
part 'src/directory.dart';

class Services {
  const Services({
    required this.catalog,
    this.chat = const {},
    required this.library,
    required this.guide,
    required this.player,
    required this.recorder,
    required this.exportFile,
    this.software,
    required this.display,
    required this.openFile,
    required this.transfer,
    required this.manageTv,
    required this.categories,
    required this.area,
    required this.wallpaper,
    required this.pickWallpaper,
    this.television = false,
  });
  final Catalog catalog;
  final Recorder recorder;
  final Future<String?> Function(Uri) exportFile;
  final Map<String, LiveChat> chat;
  final Library library;
  final Guide guide;
  final Decoder Function() player;
  final Decoder Function()? software;
  final Widget Function(Decoder, BoxFit) display;
  final Future<Room?> Function() openFile;
  final Future<void> Function(BuildContext) manageTv, transfer;
  final Future<Map<String, String>> Function() categories;
  final Future<List<Room>> Function(String, int) area;
  final ImageProvider? Function() wallpaper;
  final Future<bool> Function() pickWallpaper;
  final bool television;
}

void notice(BuildContext context, String text) {
  if (context.mounted)
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
}

Future<String?> ask(
  BuildContext context,
  String title,
  String hint, {
  String? initial,
}) async {
  var value = initial ?? '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextFormField(
        initialValue: value,
        autofocus: true,
        decoration: InputDecoration(hintText: hint),
        onChanged: (v) => value = v,
        onFieldSubmitted: (v) => Navigator.pop(ctx, v.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, value.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

class PureClient extends StatefulWidget {
  const PureClient(this.services, {super.key, this.initial});
  final Services services;
  final Room? initial;
  @override
  State<PureClient> createState() => _ClientState();
}

class _ClientState extends State<PureClient> {
  Services get s => widget.services;
  Library get store => s.library;
  int tab = 0;
  late ImageProvider? background = s.wallpaper();
  late bool tv = store.preference('tvMode') as bool? ?? s.television;
  final navigator = GlobalKey<NavigatorState>();
  @override
  void initState() {
    super.initState();
    if (widget.initial != null)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) open(widget.initial!);
      });
  }

  Future<void> open(Room room) async {
    await navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _RoomScreen(s, room)),
    );
    if (mounted) setState(() {});
  }

  void select(int i) {
    if (tv && i == 6) {
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => _TvSettings(s, () {
            if (mounted)
              setState(() {
                tv = store.preference('tvMode') as bool? ?? s.television;
                background = s.wallpaper();
              });
          }),
        ),
      );
      return;
    }
    if (i == 7) {
      navigator.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => _Wall(s)),
      );
      return;
    }
    if (i == 4) {
      search();
      return;
    }
    setState(() => tab = i);
  }

  Future<void> search() async {
    await navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => _Browser(s, open, search: true)),
    );
    if (mounted) setState(() {});
  }

  Future<bool> tag(
    BuildContext context,
    Set<String> ids, {
    required bool remove,
  }) async {
    final value = await ask(context, remove ? '移除标签' : '添加标签', '输入标签名');
    if (value == null || value.isEmpty) return false;
    try {
      store.setTags(ids, value, remove: remove);
      if (mounted) setState(() {});
      return true;
    } catch (_) {
      if (context.mounted) notice(context, '保存标签失败');
      return false;
    }
  }

  void menu(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            leading: const Icon(Icons.grid_view),
            title: const Text('多画面'),
            onTap: () {
              Navigator.pop(ctx);
              navigator.currentState!.push(
                MaterialPageRoute<void>(builder: (_) => _Wall(s)),
              );
            },
          ),
          for (final row in [
            (Icons.search, '搜索或粘贴链接', 4),
            (Icons.history, '观看历史', 5),
            (Icons.settings_outlined, '设置', 6),
          ])
            ListTile(
              leading: Icon(row.$1),
              title: Text(row.$2),
              onTap: () {
                Navigator.pop(ctx);
                select(row.$3);
              },
            ),
          ListTile(
            leading: const Icon(Icons.folder_open),
            title: const Text('打开本地视频'),
            onTap: () {
              Navigator.pop(ctx);
              pick(context);
            },
          ),
        ],
      ),
    );
  }

  Future<void> pick(BuildContext ctx) async {
    try {
      final file = await s.openFile();
      if (file != null && mounted) await open(file);
    } catch (_) {
      if (ctx.mounted) notice(ctx, '无法打开所选文件');
    }
  }

  FollowRoom card(Room r) {
    final labels = store.tagsFor(r.id);
    return FollowRoom(
      id: r.id.key,
      host: r.name,
      title: [if (labels.isNotEmpty) labels.join(' · '), r.title].join('  '),
      platform:
          s.catalog.all.where((v) => v.id == r.id.source).firstOrNull?.title ??
          r.id.source,
      lane: switch (r.status) {
        Broadcast.offline || Broadcast.unknown => FollowLane.offline,
        Broadcast.replay => FollowLane.recorded,
        _ => FollowLane.live,
      },
      cover: _image(r.cover),
      avatar: _image(r.avatar),
      elapsed: r.started == null ? null : DateTime.now().difference(r.started!),
    );
  }

  Future<void> refresh() async {
    final jobs = store.favorites
        .where((v) => v.id.source == 'bilibili')
        .iterator;
    var skipped = 0;
    await Future.wait(
      List.generate(3, (_) async {
        while (mounted && jobs.moveNext()) {
          final room = jobs.current;
          try {
            final next = await s.catalog
                .lookup(room.id.source, Capability.playback)
                .resolve(room);
            if (!mounted) break;
            if (store.follows(room.id) && next.room.id == room.id)
              store.refreshRoom(next.room);
          } on Failure catch (e) {
            if (!mounted) break;
            if (e.kind == Problem.offline) {
              store.refreshRoom(
                Room.read({...room.toJson(), 'broadcast': 'offline'}),
              );
            } else {
              skipped++;
            }
          } catch (_) {
            skipped++;
          }
        }
      }),
    );
    if (!mounted) return;
    setState(() {});
    if (skipped > 0) notice(navigator.currentContext!, '有 $skipped 个房间暂时无法刷新');
  }

  Widget settings(BuildContext ctx) {
    Widget flag(
      String key,
      String label,
      IconData icon, {
      bool defaultValue = false,
    }) => SwitchListTile(
      title: Text(label),
      secondary: Icon(icon),
      value: store.preference(key) as bool? ?? defaultValue,
      onChanged: (b) => setState(() {
        if (key == 'tvMode') tv = b;
        store.setPreference(key, b);
      }),
    );
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        flag('useDark', '深色模式', Icons.dark_mode_outlined, defaultValue: true),
        flag('tvMode', '电视模式', Icons.tv, defaultValue: s.television),
        flag('detailedLines', '显示详细线路信息', Icons.route),
        flag('showElapsed', '关注卡片显示已播时长', Icons.timer_outlined),
        flag('scrollHost', '主播名滚动', Icons.title),
        flag('autoRecover', '播放失败时自动恢复', Icons.sync, defaultValue: true),
        ListTile(
          leading: const Icon(Icons.video_settings),
          title: const Text('优先视频编码'),
          trailing: DropdownButton<String>(
            value:
                videoCodecs.containsKey(store.preference('preferredVideoCodec'))
                ? store.preference('preferredVideoCodec') as String
                : 'auto',
            items: [
              for (final codec in videoCodecs.entries)
                DropdownMenuItem(value: codec.key, child: Text(codec.value)),
            ],
            onChanged: (v) {
              if (v != null)
                setState(() => store.setPreference('preferredVideoCodec', v));
            },
          ),
        ),
        flag('hardware', '优先硬件解码（下次进房生效）', Icons.memory, defaultValue: true),
        ListTile(
          leading: const Icon(Icons.wallpaper),
          title: const Text('选择背景图片'),
          onTap: () async {
            try {
              if (await s.pickWallpaper() && mounted)
                setState(() => background = s.wallpaper());
            } catch (_) {
              if (ctx.mounted) notice(ctx, '未能读取背景图片');
            }
          },
        ),
        if (background != null)
          ListTile(
            leading: const Icon(Icons.layers_clear),
            title: const Text('恢复纯色背景'),
            onTap: () => setState(() {
              store.setPreference('wallpaper', null);
              background = null;
            }),
          ),
        ListTile(
          leading: const Icon(Icons.playlist_play),
          title: const Text('IPTV 播放列表'),
          onTap: () async {
            await s.manageTv(ctx);
            if (mounted) setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.swap_vert),
          title: const Text('导入与备份'),
          onTap: () async {
            await s.transfer(ctx);
            if (mounted) setState(() {});
          },
        ),
      ],
    );
  }

  Widget bar(
    BuildContext ctx,
    String title,
    Widget child, {
    List<Widget> actions = const [],
  }) => Column(
    children: [
      SizedBox(
        height: 58,
        child: Row(
          children: [
            if (tab > 3)
              IconButton(
                tooltip: '返回关注',
                onPressed: () => select(0),
                icon: const Icon(Icons.arrow_back),
              )
            else
              const SizedBox(width: 16),
            Expanded(
              child: Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            ),
            ...actions,
            IconButton(
              tooltip: '菜单',
              onPressed: () => menu(ctx),
              icon: const Icon(Icons.more_horiz),
            ),
          ],
        ),
      ),
      Expanded(child: child),
    ],
  );
  Widget body(BuildContext ctx, ValueChanged<bool> bulk) {
    switch (tab) {
      case 1:
        return bar(ctx, '热门', _Browser(s, open));
      case 2:
        return bar(ctx, '分区', _Categories(s, open));
      case 3:
        return bar(
          ctx,
          '录制中心',
          _Records(s, open, () => select(1)),
          actions: [
            IconButton(
              tooltip: '打开本地视频',
              icon: const Icon(Icons.folder_open),
              onPressed: () => pick(ctx),
            ),
            IconButton(
              tooltip: '录制设置',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => _recordSettings(ctx, s),
            ),
          ],
        );
      case 5:
        final list = store.history;
        return bar(
          ctx,
          '观看历史',
          list.isEmpty
              ? const Center(child: Text('暂无观看记录'))
              : _RoomList(list, open),
          actions: [
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: '清空历史',
              onPressed: list.isEmpty
                  ? null
                  : () async {
                      final yes = await showDialog<bool>(
                        context: ctx,
                        builder: (c) => AlertDialog(
                          title: const Text('清空观看记录？'),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c),
                              child: const Text('取消'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('清空'),
                            ),
                          ],
                        ),
                      );
                      if (yes == true && mounted) setState(store.clearHistory);
                    },
            ),
          ],
        );
      case 6:
        return bar(ctx, '设置', settings(ctx));
      default:
        final rooms = store.favorites;
        final byKey = {for (final r in rooms) r.id.key: r};
        return FollowingView(
          rooms: rooms.map(card).toList(),
          onSearch: search,
          onOpen: (r) => open(byKey[r.id]!),
          onRefresh: refresh,
          onTags: (ids, {required remove}) => tag(ctx, ids, remove: remove),
          onBulkChanged: bulk,
          onMenu: () => menu(ctx),
          showElapsed: store.preference('showElapsed') == true,
          scrollHost: store.preference('scrollHost') == true,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = store.preference('useDark') != false;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff315ec7),
      brightness: dark ? Brightness.dark : Brightness.light,
    );
    final theme = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      listTileTheme: ListTileThemeData(
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: tv ? 20 : 16,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    return MaterialApp(
      navigatorKey: navigator,
      title: 'PureLive Astra',
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: Builder(
        builder: (ctx) => PopScope(
          canPop: tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && tab != 0) select(0);
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: scheme.surface),
              if (background != null)
                RepaintBoundary(
                  child: Image(
                    image: background!,
                    fit: BoxFit.cover,
                    opacity: const AlwaysStoppedAnimation(.27),
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => const SizedBox.expand(),
                  ),
                ),
              Theme(
                data: background == null
                    ? theme
                    : theme.copyWith(
                        scaffoldBackgroundColor: Colors.transparent,
                      ),
                child: Builder(
                  builder: (c) {
                    final size = MediaQuery.sizeOf(c);
                    if (tv && size.width >= 640) {
                      return Scaffold(
                        body: SafeArea(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 20, 8),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: size.width >= 1000 ? 185 : 154,
                                  child: ListView(
                                    children: [
                                      for (final e in const [
                                        (Icons.favorite_border, '关注'),
                                        (
                                          Icons.local_fire_department_outlined,
                                          '热门',
                                        ),
                                        (Icons.grid_view, '分区'),
                                        (Icons.album_outlined, '录制中心'),
                                        (Icons.search, '搜索'),
                                        (Icons.history, '历史'),
                                        (Icons.settings, '设置'),
                                        (Icons.view_quilt_outlined, '多画面'),
                                      ].indexed)
                                        _TvRow(
                                          e.$2.$2,
                                          () => select(e.$1),
                                          icon: e.$2.$1,
                                          autofocus: e.$1 == 0,
                                          selected: tab == e.$1,
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 18),
                                Expanded(child: body(c, (_) {})),
                              ],
                            ),
                          ),
                        ),
                      );
                    }
                    if (tab > 3 &&
                        size.width < 600 &&
                        size.height >= size.width)
                      return Scaffold(body: SafeArea(child: body(c, (_) {})));
                    return AstraHomeShell(
                      index: tab,
                      onSelect: select,
                      body: body,
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

ImageProvider? _image(Uri? link) =>
    link != null &&
        ['https', 'http'].contains(link.scheme) &&
        link.host.isNotEmpty
    ? ResizeImage.resizeIfNeeded(480, null, NetworkImage(link.toString()))
    : null;
