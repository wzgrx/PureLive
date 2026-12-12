part of '../astra_presentation.dart';

class _RoomScreen extends StatefulWidget {
  const _RoomScreen(this.s, this.initial);
  final Services s;
  final Room initial;
  @override
  State<_RoomScreen> createState() => _Playing();
}

class _Playing extends State<_RoomScreen> {
  final input = StreamController<String>.broadcast();
  final messages = <String>[];
  late final session = WatchSession(
    widget.s.catalog,
    widget.s.library,
    widget.s.player,
    () {
      if (mounted) setState(() {});
    },
  );
  Room get room => session.room ?? widget.initial;
  bool full = false, locked = false, controls = true, leaving = false;
  late bool chat = widget.s.library.preference('localOverlay') != false;
  double volume = 100;
  late double font = (widget.s.library.preference('overlaySize') as num? ?? 16)
      .toDouble()
      .clamp(12, 36);
  late double speed =
      (widget.s.library.preference('overlaySpeed') as num? ?? 95)
          .toDouble()
          .clamp(40, 280);
  BoxFit fit = BoxFit.contain;
  bool mirror = false;
  @override
  void initState() {
    super.initState();
    mirror = widget.s.library.preference('mirror') == true;
    if (widget.s.library.preference('tvMode') == true ||
        (widget.s.television &&
            widget.s.library.preference('tvMode') != false)) {
      font =
          double.tryParse(
            widget.s.library.preference('tvFont')?.toString() ?? '20',
          ) ??
          20;
      speed =
          double.tryParse(
            widget.s.library.preference('tvSpeed')?.toString() ?? '95',
          ) ??
          95;
    }
    session.enter(widget.initial);
  }

  @override
  void dispose() {
    unawaited(session.dispose());
    input.close();
    super.dispose();
  }

  void follow() {
    final lib = widget.s.library;
    lib.favorite(room, !lib.follows(room.id));
    setState(() {});
  }

  void back() {
    if (leaving) return;
    if (locked) {
      setState(() => locked = false);
      return;
    }
    if (full) {
      setState(() {
        full = false;
        controls = true;
      });
      return;
    }
    leaving = true;
    Navigator.pop(context);
  }

  void send(String value) {
    final v = value.trim();
    if (v.isEmpty) return;
    if (v.runes.length > 180) {
      notice(context, '弹幕最长 180 字');
      return;
    }
    setState(() {
      if (messages.length >= 300) messages.removeAt(0);
      messages.add(v);
    });
    if (chat) input.add(v);
  }

  void menu(RoomAction action) async {
    switch (action) {
      case RoomAction.playPause:
        await session.toggle();
        return;
      case RoomAction.refresh:
      case RoomAction.retry:
        await session.retry();
        return;
      case RoomAction.full:
        setState(() => full = !full);
        return;
      case RoomAction.toggleChat:
        setState(() => chat = !chat);
        widget.s.library.setPreference('localOverlay', chat);
        return;
      case RoomAction.quality:
      case RoomAction.lines:
        final info = session.info;
        if (info == null) return;
        final selected = await showModalBottomSheet<int>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => ListView.builder(
            shrinkWrap: true,
            itemCount: info.lines.length,
            itemBuilder: (ctx, i) {
              final item = info.lines[i];
              return ListTile(
                title: Text(item.quality + ' · 线路 ' + (i + 1).toString()),
                subtitle: widget.s.library.preference('detailedLines') != true
                    ? null
                    : Text(
                        [
                          item.label,
                          item.codec,
                        ].where((v) => v.isNotEmpty).join(' · '),
                      ),
                selected: i == session.selected,
                trailing: i == session.selected
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, i),
              );
            },
          ),
        );
        if (selected != null && mounted) await session.choose(selected);
        return;
      case RoomAction.compose:
        await showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (ctx) => SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: LocalMessageBar(
                onSend: (text) {
                  send(text);
                  Navigator.pop(ctx);
                },
              ),
            ),
          ),
        );
        return;
      case RoomAction.chatSettings:
      case RoomAction.more:
        final local = action == RoomAction.chatSettings;
        await showModalBottomSheet<void>(
          context: context,
          useSafeArea: true,
          showDragHandle: true,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, redraw) {
              void update(VoidCallback op) {
                setState(op);
                redraw(() {});
              }

              return ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  Text(
                    local ? '本地弹幕' : '播放设置',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  if (local) ...[
                    ListTile(
                      title: const Text('字号'),
                      trailing: Text(font.round().toString()),
                    ),
                    Slider(
                      value: font,
                      min: 12,
                      max: 36,
                      divisions: 24,
                      onChanged: (v) => update(() => font = v),
                      onChangeEnd: (v) =>
                          widget.s.library.setPreference('overlaySize', v),
                    ),
                    ListTile(
                      title: const Text('速度'),
                      trailing: Text(speed.round().toString() + ' 像素/秒'),
                    ),
                    Slider(
                      value: speed,
                      min: 40,
                      max: 280,
                      onChanged: (v) => update(() => speed = v),
                      onChangeEnd: (v) =>
                          widget.s.library.setPreference('overlaySpeed', v),
                    ),
                  ] else ...[
                    ListTile(
                      title: const Text('音量'),
                      trailing: Text(volume.round().toString() + '%'),
                    ),
                    Slider(
                      value: volume,
                      max: 150,
                      onChanged: (v) {
                        update(() => volume = v);
                        session.active?.volume(v);
                      },
                    ),
                    SwitchListTile(
                      title: const Text('水平镜像'),
                      value: mirror,
                      onChanged: (v) => update(() => mirror = v),
                    ),
                    ListTile(
                      title: const Text('画面比例'),
                      trailing: DropdownButton<BoxFit>(
                        value: fit,
                        items: [
                          for (final v in const {
                            BoxFit.contain: '适应',
                            BoxFit.cover: '裁剪',
                            BoxFit.fill: '拉伸',
                          }.entries)
                            DropdownMenuItem(
                              value: v.key,
                              child: Text(v.value),
                            ),
                        ],
                        onChanged: (v) => update(() => fit = v!),
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        );
        return;
      default:
        return;
    }
  }

  Widget bar(bool cinema) {
    final lines = session.info?.lines;
    final current = lines == null ? null : lines[session.selected];
    return LiveControlBar(
      quality: current?.quality ?? '画质',
      line: '线路 ' + (session.selected + 1).toString(),
      paused: session.stage == Stage.paused,
      full: cinema,
      showChat: chat,
      onAction: menu,
    );
  }

  Widget video(bool cinema) {
    final player = session.active;
    final connecting =
        session.stage == Stage.resolving || session.stage == Stage.buffering;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (player != null)
            Transform.flip(flipX: mirror, child: widget.s.display(player, fit)),
          if (chat)
            _FlightCanvas(input: input.stream, size: font, speed: speed),
          GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(() => controls = !controls),
            onDoubleTap: locked ? null : session.toggle,
          ),
          if (connecting)
            const Center(child: CircularProgressIndicator(color: Colors.white)),
          if (session.stage == Stage.failed)
            Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      session.problem!.description,
                      style: const TextStyle(color: Colors.white),
                      textAlign: TextAlign.center,
                    ),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: session.retry,
                          child: const Text('重试'),
                        ),
                        if (session.info != null)
                          TextButton(
                            onPressed: () => menu(RoomAction.lines),
                            child: const Text('换线路'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          if (controls && !locked) ...[
            Align(
              alignment: Alignment.topCenter,
              child: Row(
                children: [
                  if (cinema)
                    IconButton(
                      color: Colors.white,
                      tooltip: '返回',
                      icon: const Icon(Icons.arrow_back),
                      onPressed: back,
                    ),
                  Expanded(
                    child: cinema
                        ? Text(
                            room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white),
                          )
                        : const SizedBox.shrink(),
                  ),
                  if (cinema)
                    IconButton(
                      color: Colors.white,
                      tooltip: '关注',
                      onPressed: follow,
                      icon: Icon(
                        widget.s.library.follows(room.id)
                            ? Icons.favorite
                            : Icons.favorite_border,
                      ),
                    ),
                  if (cinema)
                    IconButton(
                      color: Colors.white,
                      tooltip: '锁定',
                      onPressed: () => setState(() => locked = true),
                      icon: const Icon(Icons.lock_open),
                    ),
                  IconButton(
                    color: Colors.white,
                    tooltip: '播放设置',
                    onPressed: () => menu(RoomAction.more),
                    icon: const Icon(Icons.more_horiz),
                  ),
                ],
              ),
            ),
            if (!connecting && session.stage != Stage.failed)
              Align(
                alignment: Alignment.bottomCenter,
                child: SizedBox(height: 56, child: bar(cinema)),
              ),
          ],
          if (locked)
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                color: Colors.white,
                tooltip: '解锁',
                icon: const Icon(Icons.lock),
                onPressed: () => setState(() => locked = false),
              ),
            ),
        ],
      ),
    );
  }

  Widget panel() => Column(
    children: [
      const ListTile(title: Text('本地弹幕'), subtitle: Text('仅自己可见')),
      Expanded(
        child: ListView.builder(
          reverse: true,
          itemCount: messages.length,
          itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 16),
            child: Text(messages[messages.length - i - 1]),
          ),
        ),
      ),
      LocalMessageBar(onSend: send),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final cinema =
        full ||
        size.height < 440 ||
        (widget.s.television && widget.s.library.preference('tvMode') != false);
    final wide = size.width >= 780;
    final followed = widget.s.library.follows(room.id);
    return PopScope(
      canPop: !locked && !full,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) back();
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(
            LogicalKeyboardKey.escape,
            includeRepeats: false,
          ): back,
          const SingleActivator(
            LogicalKeyboardKey.keyF,
            includeRepeats: false,
          ): () {
            if (!locked &&
                FocusManager.instance.primaryFocus?.context
                        ?.findAncestorStateOfType<EditableTextState>() ==
                    null)
              menu(RoomAction.full);
          },
        },
        child: Scaffold(
          appBar: cinema
              ? null
              : AppBar(
                  leading: BackButton(onPressed: back),
                  title: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  actions: [
                    IconButton(
                      onPressed: follow,
                      tooltip: followed ? '取消关注' : '关注',
                      icon: Icon(
                        followed ? Icons.favorite : Icons.favorite_border,
                      ),
                    ),
                  ],
                ),
          backgroundColor: cinema ? Colors.black : null,
          body: SafeArea(
            child: cinema
                ? video(true)
                : wide
                ? Row(
                    children: [
                      Expanded(child: video(false)),
                      SizedBox(width: 320, child: panel()),
                    ],
                  )
                : LayoutBuilder(
                    builder: (context, c) {
                      final available = c.maxHeight - 154;
                      return Column(
                        children: [
                          if (available > 84)
                            SizedBox(
                              height: math.min(available, c.maxWidth * 9 / 16),
                              child: video(false),
                            ),
                          Expanded(child: panel()),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}
