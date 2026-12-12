part of '../astra_presentation.dart';

class _Wall extends StatefulWidget {
  const _Wall(this.services);
  final Services services;
  @override
  State<_Wall> createState() => _WallState();
}

class _WallState extends State<_Wall> {
  Services get s => widget.services;
  Library get store => s.library;
  final _advances = <String,AutoAdvance>{};

  AutoAdvance _makeAdvance(String identity) {
    var key = identity;
    late final AutoAdvance advance;
    advance = AutoAdvance(s.catalog,store,
      canMove:() => mounted && ModalRoute.of(context)?.isCurrent == true &&
          visible.contains(key) && !(rotating && slotsToRotate.contains(selection.slots.indexOf(key))),
      occupied:(room) => selection.slots.contains(room.id.key),
      replace:(room) {
        if (!mounted || selection.slots.contains(room.id.key)) return;
        final index = selection.slots.indexOf(key);
        if (index < 0 || index >= selection.count) return;
        if (_advances[key] != advance) return;
        _advances.remove(key);
        final previous = key;
        key = room.id.key;
        rooms[key] = room;
        mixer.setLevel(key,mixer.level(previous));
        _advances[key] = advance;
        final slots = [...selection.slots]..[index] = key;
        // Do not move focus or transfer the current audio owner.
        setState(() => selection = selection.copy(slots:slots));
        sync();
      },
      exhausted:() { if (mounted) notice(context,'本格没有可接替的在播房间'); },
    );
    return advance;
  }

  void _observe() {
    final keys = visible.toSet();
    for (final key in _advances.keys.where((k) => !keys.contains(k)).toList()) {
      _advances.remove(key)?.dispose();
    }
    for (final key in keys) {
      final session = mixer[key];
      if (session == null) continue;
      _advances.putIfAbsent(key,() => _makeAdvance(key)).observe(session);
    }
  }

  late final Mixer mixer = Mixer(s.catalog, store, s.player, () {
    if (mounted) {
      setState(() {});
      updateScreen();
      _observe();
    }
  }, software: s.software);
  void updateScreen() => s.window.active(
    this,
    on: visible.any((id) => mixer[id]?.stage == Stage.playing),
    auto: false,
    awake: store.preference('keepOn') != false,
  );
  final rooms = <String, Room>{};
  final groups = <String, List<String>>{};
  late ViewingSelection selection;
  final focus = FocusNode(debugLabel: '多画面');
  Timer? hide, rotation;
  bool hidden = false;
  int? previousSound;
  int fetch = 0;
  String? filter;
  String currentGroup = '关注';
  late bool mix = store.preference('mixAudio') == true,
      labels = store.preference('wallLabels') != false,
      vertical = store.preference('wallVertical') == true,
      fill = store.preference('wallFill') == true;
  late int period = (store.preference('wallPeriod') as int? ?? 60).clamp(
    15,
    3600,
  );
  bool rotating = false;
  final slotsToRotate = <int>{0};
  final lastIndex = <int, int>{};
  double brightness = 1;
  String? get selected => selection.slots[selection.active];
  Iterable<String> get visible =>
      selection.slots.take(selection.count).whereType<String>();
  void group(String name, List<Room> list) {
    groups[name] = [for (final r in list) r.id.key];
    for (final room in list) {
      rooms[room.id.key] = room;
    }
  }

  @override
  void initState() {
    super.initState();
    group('关注', store.favorites);
    group('轮播列表', RoomQueue(store).read());
    group('历史记录', store.history);
    group('热门', []);
    group('网络电视', s.guide.channels);
    final layout =
        MatrixLayout.values
            .where((v) => v.name == store.preference('wallLayout'))
            .firstOrNull ??
        MatrixLayout.grid;
    selection = ViewingSelection(
      slots: List.filled(4, null),
      sound: -1,
      layout: layout,
    );
  }

  @override
  void dispose() {
    hide?.cancel();
    rotation?.cancel();
    focus.dispose();
    s.window.active(this, on: false, auto: false, awake: false);
    for (final advance in _advances.values) { advance.dispose(); }
    _advances.clear();
    unawaited(mixer.dispose());
    super.dispose();
  }

  void sync() {
    _observe();
    updateScreen();
    final audio = selection.sound;
    unawaited(
      mixer.reconcile(visible.map((key) => rooms[key]!), {
        for (final id in visible)
          id: audio < 0 || (!mix && id != selection.slots[audio])
              ? 0
              : mixer.level(id),
      }),
    );
  }

  void change(ViewingSelection next) {
    if (!mounted) return;
    if (next.layout != selection.layout)
      store.setPreference('wallLayout', next.layout.name);
    if (next.layout != selection.layout &&
        next.sound < 0 &&
        selection.sound >= 0) {
      final index = next.slots
          .take(next.count)
          .toList()
          .indexWhere((v) => v != null);
      if (index >= 0) next = next.copy(sound: index);
    }
    if (visible.isEmpty &&
        next.slots[next.active] != null &&
        next.sound == -1) {
      next = next.copy(sound: next.active);
    }
    setState(() => selection = next);
    sync();
    wake();
  }

  void wake() {
    if (hidden) setState(() => hidden = false);
    hide?.cancel();
    if (selection.full)
      hide = Timer(const Duration(seconds: 4), () {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          setState(() => hidden = true);
          focus.requestFocus();
        }
      });
  }

  void mute() {
    if (selection.sound >= 0) {
      previousSound = selection.sound;
      change(selection.copy(sound: -1));
      return;
    }
    final before = previousSound;
    int candidate =
        before != null &&
            before < selection.count &&
            selection.slots[before] != null
        ? before
        : selection.slots
              .take(selection.count)
              .toList()
              .indexWhere((v) => v != null);
    if (candidate >= 0) change(selection.copy(sound: candidate));
  }

  Future<void> browse(String name, {String? source}) async {
    currentGroup = name;
    final token = ++fetch;
    try {
      if (name == '热门') {
        final provider = s.catalog.lookup(
          source ?? filter ?? 'bilibili',
          Capability.directory,
        );
        filter = provider.id;
        final list = await provider.browse();
        if (!mounted || fetch != token) return;
        group(name, list);
      } else if (name == '网络电视') {
        await s.guide.ensureChannels();
        if (!mounted || token != fetch) return;
        group(name, s.guide.channels);
      } else if (name == '历史记录') {
        group(name, store.history);
      } else if (name == '轮播列表') {
        group(name,RoomQueue(store).read());
      } else if (name == '关注') {
        group(name, store.favorites);
      }
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted && token == fetch) notice(context, '频道读取失败，点来源可重试');
    }
  }

  void fromInput(String input) {
    final room = s.catalog.identify(input.trim());
    if (room == null) return;
    rooms[room.id.key] = room;
    change(selection.replace(room.id.key));
  }

  void back() {
    if (selection.full) {
      change(selection.copy(full: false));
    } else {
      Navigator.pop(context);
    }
  }

  KeyEventResult onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        FocusManager.instance.primaryFocus?.context
                ?.findAncestorWidgetOfExactType<EditableText>() !=
            null)
      return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      back();
    } else if (key == LogicalKeyboardKey.keyM) {
      mute();
    } else if (key == LogicalKeyboardKey.keyF ||
        key == LogicalKeyboardKey.f11) {
      change(selection.copy(full: !selection.full));
    } else if (hidden) {
      wake();
    } else if (key == LogicalKeyboardKey.contextMenu) {
      settings();
    } else {
      wake();
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void configureRotation() {
    rotation?.cancel();
    if (!rotating) return;
    rotation = Timer.periodic(Duration(seconds: period), (_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final candidates = (groups[currentGroup] ?? [])
          .where((id) => rooms[id]?.status != Broadcast.offline)
          .toList();
      if (candidates.isEmpty) return;
      if (store.preference('roomRotationOrder') == 'shuffled') candidates.shuffle();
      var next = selection;
      for (final slot in slotsToRotate) {
        if (slot >= selection.count) continue;
        final current = selection.slots[slot];
        if (current != null && mixer[current]?.stage == Stage.paused) continue;
        final start =
            lastIndex[slot] ?? candidates.indexOf(selection.slots[slot] ?? '');
        for (var i = 1; i <= candidates.length; i++) {
          final idx = (start + i) % candidates.length;
          if (next.slots.contains(candidates[idx])) continue;
          lastIndex[slot] = idx;
          next = next.copy(active: slot).replace(candidates[idx]);
          break;
        }
      }
      if (next != selection) {
        setState(() => selection = next.copy(active: selection.active));
        sync();
      }
    });
  }

  Future<void> settings([int? index]) async {
    if (index != null) change(selection.select(index));
    final id = selected;
    final session = id == null ? null : mixer[id];
    hide?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, draw) {
          void edit(VoidCallback action) {
            setState(action);
            draw(() {});
            sync();
          }

          Widget option(
            String key,
            String label,
            bool checked,
            ValueChanged<bool> f,
          ) => SwitchListTile(
            title: Text(label),
            value: checked,
            onChanged: (v) => edit(() {
              f(v);
              store.setPreference(key, v);
            }),
          );
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * .78,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.live_tv),
                  title: Text(
                    '第 ' + (selection.active + 1).toString() + ' 格换台',
                  ),
                  subtitle: Text(id == null ? '尚未选台' : rooms[id]!.name),
                  onTap: () {
                    Navigator.pop(ctx);
                    change(selection.copy(full: false));
                  },
                ),
                if (session != null) ...[
                  _RecordAction(s, session, row: true),
                  ListTile(
                    leading: const Icon(Icons.refresh),
                    title: const Text('重新连接'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _advances[id]?.reset();
                      unawaited(session.retry());
                    },
                  ),
                  if ((session.info?.lines.length ?? 0) > 1)
                    ListTile(
                      title: const Text('线路'),
                      trailing: DropdownButton<int>(
                        value: session.selected,
                        items: [
                          for (final (i, line) in session.info!.lines.indexed)
                            DropdownMenuItem(
                              value: i,
                              child: Text(
                                '线路 ' +
                                    (i + 1).toString() +
                                    ' · ' +
                                    line.quality,
                              ),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            Navigator.pop(ctx);
                            session.choose(v);
                          }
                        },
                      ),
                    ),
                  ListTile(
                    title: Text(
                      '本格音量  ' + mixer.level(id!).round().toString() + '%',
                    ),
                    subtitle: Slider(
                      value: mixer.level(id),
                      max: 100,
                      onChanged: (v) => edit(() => mixer.setLevel(id, v)),
                    ),
                  ),
                ],
                option('mixAudio', '同时播放各格声音', mix, (v) => mix = v),
                option('wallLabels', '显示格号和主播名', labels, (v) => labels = v),
                option('wallVertical', '从上到下排列', vertical, (v) => vertical = v),
                option('wallFill', '铺满画面', fill, (v) => fill = v),
                ListTile(
                  title: const Text('画面亮度'),
                  subtitle: Slider(
                    value: brightness,
                    min: .25,
                    max: 1,
                    onChanged: (v) => edit(() => brightness = v),
                  ),
                ),
                ListTile(
                  title: const Text('热门来源'),
                  trailing: DropdownButton<String>(
                    value: filter ?? 'bilibili',
                    items: [
                      for (final site in s.catalog.all)
                        if (site.capabilities.contains(Capability.directory) &&
                            site.id != 'iptv')
                          DropdownMenuItem(
                            value: site.id,
                            child: Text(site.title),
                          ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      edit(() => filter = v);
                      if (currentGroup == '热门') browse('热门', source: v);
                    },
                  ),
                ),
                ListTile(
                  title:const Text('播放失败自动换台'),
                  subtitle:const Text('仅替换故障格子，保留声音与焦点'),
                  onTap:() async {
                    Navigator.pop(ctx);
                    for (final control in _advances.values) { control.reset(); }
                    await _autoSettings(context,s);
                    if (!mounted) return;
                    group('轮播列表',RoomQueue(store).read());
                    _observe();
                    setState(() {});
                  },
                ),
                SwitchListTile(
                  title: const Text('定时轮播'),
                  subtitle: Text('使用当前来源 · ' + currentGroup),
                  value: rotating,
                  onChanged: (v) => edit(() {
                    rotating = v;
                    if (v && slotsToRotate.isEmpty)
                      slotsToRotate.add(selection.active);
                    configureRotation();
                  }),
                ),
                if (rotating) ...[
                  ListTile(
                    title: const Text('轮播间隔'),
                    trailing: DropdownButton<int>(
                      value: period,
                      items: [
                        for (final n in {15, 30, 60, 120, 300, 600, period})
                          DropdownMenuItem(
                            value: n,
                            child: Text(n.toString() + ' 秒'),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null)
                          edit(() {
                            period = v;
                            store.setPreference('wallPeriod', v);
                            configureRotation();
                          });
                      },
                    ),
                  ),
                  for (int i = 0; i < selection.count; i++)
                    CheckboxListTile(
                      title: Text('第 ' + (i + 1).toString() + ' 格参与轮播'),
                      value: slotsToRotate.contains(i),
                      onChanged: (v) => edit(() {
                        if (v == true) {
                          slotsToRotate.add(i);
                        } else {
                          slotsToRotate.remove(i);
                        }
                      }),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
    if (mounted) { wake(); _observe(); }
  }

  Widget video(String id, bool audible) {
    final session = mixer[id];
    final device = session?.active;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (device != null)
            s.display(device, fill ? BoxFit.cover : BoxFit.contain),
          if (session?.stage == Stage.failed)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  session?.problem?.description ?? '长按重试',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
              ),
            )
          else if (session?.stage != Stage.playing &&
              session?.stage != Stage.paused)
            const Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          if (brightness < 1)
            ColoredBox(color: Colors.black.withValues(alpha: 1 - brightness)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !selection.full,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && selection.full) back();
    },
    child: Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: onKey,
      child: Listener(
        onPointerDown: (_) => wake(),
        onPointerHover: (_) => wake(),
        child: MouseRegion(
          cursor: hidden ? SystemMouseCursors.none : MouseCursor.defer,
          child: MultiRoomPanel(
            value: selection,
            onChange: change,
            video: video,
            sources: groups,
            catalogue: [
              for (final r in rooms.values)
                Channel(
                  r.id.key,
                  r.name,
                  r.title.isEmpty ? r.name : r.title,
                  preview: _image(r.cover),
                  description: r.id.source == 'direct' ? r.name : r.id.value,
                  live: r.status == Broadcast.live,
                ),
            ],
            onBack: back,
            onSettings: settings,
            onSlotMenu: settings,
            onSource: browse,
            onLink: fromInput,
            immersive: hidden,
            mixed: mix,
            vertical: vertical,
            obscureLabels: !labels,
          ),
        ),
      ),
    ),
  );
}
