import 'visual_elements.dart';
import 'media_icons.dart';
import 'words.dart';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'live_room.dart';

/// Source shape and chat availability are independent. Hosts should derive
/// them from the current media and adapter, not the name of the service.
enum StationShape { landscape, portrait, voice }

enum StationChannel { live, local, guest, guide }

enum StationCommand {
  importGuide,
  reloadGuide,
  showGuide,
  connectChat,
  playbackSettings,
}

class PlatformStation extends StatefulWidget {
  const PlatformStation({
    super.key,
    required this.name,
    required this.title,
    required this.presenter,
    required this.shape,
    required this.channel,
    required this.video,
    required this.state,
    required this.onAction,
    required this.onCommand,
    required this.onLocalMessage,
    this.logo,
    this.portraitBackdrop,
    this.avatar,
    this.canReplay = false,
    this.television = false,
    this.following = false,
    this.showOverlay = true,
    this.quality = '原画 1080P60',
    this.line = '线路 1',
    this.clock = '',
    this.messages = const [],
    this.highlights = const [],
    this.programs = const [],
    this.danmaku,
    this.clockIndicator,
  });
  final String name, title, presenter, quality, line, clock;
  final ImageProvider? logo, portraitBackdrop, avatar;
  final LiveState state;
  final StationShape shape;
  final StationChannel channel;
  final Widget video;
  final Widget? danmaku, clockIndicator;
  final bool canReplay, television, following, showOverlay;
  final List<Widget> messages, highlights, programs;
  final ValueChanged<RoomAction> onAction;
  final ValueChanged<StationCommand> onCommand;
  final ValueChanged<String> onLocalMessage;
  @override
  State<PlatformStation> createState() => _PlatformStationState();
}

class _PlatformStationState extends State<PlatformStation> {
  bool marked = false, locked = false, hidden = false;
  final videoKey = GlobalKey();
  bool get guide => widget.channel == StationChannel.guide;
  bool get voice => widget.shape == StationShape.voice;
  bool get loading => widget.state == LiveState.loading;
  bool get failed => widget.state == LiveState.error;
  bool get paused => widget.state == LiveState.paused;
  bool get busy => loading || failed;
  bool get remote => widget.channel == StationChannel.live;
  String get source => guide
      ? '频道源'
      : voice
      ? '原声'
      : widget.quality;
  void run(RoomAction a) => widget.onAction(a);
  void command(StationCommand a) => widget.onCommand(a);
  @override
  void didUpdateWidget(PlatformStation old) {
    super.didUpdateWidget(old);
    if (old.channel != widget.channel || old.name != widget.name) {
      marked = false;
      locked = false;
      hidden = false;
    }
    if (busy) {
      locked = false;
      hidden = false;
    }
  }

  Widget _line(String t, {double size = 14, Color? color, bool bold = false}) =>
      Text(
        t,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: bold ? FontWeight.w600 : null,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
  Widget _icon(
    IconData icon,
    String label,
    VoidCallback tap, {
    bool light = true,
  }) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      onPressed: tap,
      icon: Icon(icon, size: 22, color: light ? Colors.white : null),
      tooltip: label,
    ),
  );
  Widget _logo(double width) => widget.logo == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(right: 6),
          child: AstraSiteMark(widget.logo!, size: width),
        );
  Widget _header(bool wide) => Row(
    children: [
      _icon(Icons.arrow_back, '返回', () => run(RoomAction.back), light: false),
      CircleAvatar(radius: 16, backgroundImage: widget.avatar),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _line(widget.title, bold: true, size: 15),
            Row(
              children: [
                _logo(15),
                Expanded(
                  child: _line(
                    '${widget.name} · ${widget.presenter}',
                    size: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      if (wide && widget.canReplay)
        TextButton(
          onPressed: () => run(RoomAction.replay),
          child: const AstraText('查看回放'),
        ),
      FilledButton.tonalIcon(
        onPressed: () => run(RoomAction.follow),
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        icon: Icon(
          widget.following ? AstraIcons.heartActive : AstraIcons.heart,
          size: 17,
        ),
        label: Text(widget.following ? '已关注' : '关注'),
      ),
      _icon(AstraIcons.roomMenu, '房间菜单', () => run(RoomAction.more), light: false),
    ],
  );
  Widget _empty(
    IconData glyph,
    String text,
    String description, {
    Widget? action,
  }) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(glyph, size: 25, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 6),
          Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 5),
          Text(
            description,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
  Widget _guide() => Column(
    children: [
      Row(
        children: [
          const SizedBox(width: 12),
          const Icon(Icons.schedule, size: 18),
          const SizedBox(width: 8),
          const Expanded(child: AstraText('节目单')),
          _icon(
            AstraIcons.refresh,
            '更新节目单',
            () => command(StationCommand.reloadGuide),
            light: false,
          ),
        ],
      ),
      const Divider(height: 1),
      Expanded(
        child: widget.programs.isNotEmpty
            ? ListView(children: widget.programs)
            : _empty(
                Icons.calendar_month_outlined,
                '还没有节目单',
                '导入后即可查看频道播出时间。',
                action: FilledButton.tonalIcon(
                  onPressed: () => command(StationCommand.importGuide),
                  icon: const Icon(Icons.add),
                  label: const AstraText('导入节目单'),
                ),
              ),
      ),
    ],
  );
  Widget _noChat() {
    if (marked) return _empty(Icons.chat_outlined, '暂无醒目留言', '只保留本场收到的留言。');
    if (widget.channel == StationChannel.local)
      return _empty(
        Icons.speaker_notes_off_outlined,
        '本房间仅支持本地弹幕',
        '发送后仅在本机显示。',
      );
    if (widget.channel == StationChannel.guest)
      return _empty(
        Icons.chat_bubble_outline,
        '平台弹幕暂不可用',
        '可继续观看或发送本地弹幕。',
        action: TextButton.icon(
          onPressed: () => command(StationCommand.connectChat),
          icon: const Icon(AstraIcons.refresh),
          label: const Text('重连弹幕'),
        ),
      );
    return loading
        ? _empty(Icons.chat_bubble_outline, '等待弹幕接入', '直播画面和弹幕分别连接。')
        : _empty(Icons.chat_bubble_outline, '暂无新弹幕', '本地消息会保留在当前房间。');
  }

  Widget _panel() {
    if (guide) return _guide();
    final entries = marked ? widget.highlights : widget.messages;
    Widget tab(String name, bool value) => TextButton(
      onPressed: () => setState(() => marked = value),
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: value == marked
            ? null
            : Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      child: _line(name, bold: value == marked),
    );
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [tab('弹幕列表', false), if (remote) tab('醒目留言', true)],
                ),
              ),
            ),
            _icon(
              AstraIcons.prefs,
              '弹幕设置',
              () => run(RoomAction.chatSettings),
              light: false,
            ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: entries.isEmpty
              ? _noChat()
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: entries.length,
                  itemBuilder: (c, i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: entries[entries.length - i - 1],
                  ),
                ),
        ),
        LocalMessageBar(onSend: widget.onLocalMessage),
      ],
    );
  }

  Widget _media(bool full) {
    if (voice)
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            radius: .85,
            colors: [Color(0xff293458), Color(0xff0b1020)],
          ),
        ),
        child: busy
            ? const SizedBox()
            : Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: full || widget.television ? 34 : 23,
                      backgroundImage: widget.avatar,
                    ),
                    _line(
                      widget.presenter,
                      color: Colors.white,
                      size: 16,
                      bold: true,
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          AstraIcons.listenActive,
                          color: Colors.white70,
                          size: 16,
                        ),
                        const SizedBox(width: 5),
                        _line(
                          paused ? '已暂停' : '语音直播',
                          color: Colors.white70,
                          size: 13,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
      );
    final portrait = widget.shape == StationShape.portrait;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (portrait && widget.portraitBackdrop != null)
          ClipRect(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Image(
                image: widget.portraitBackdrop!,
                fit: BoxFit.cover,
                opacity: const AlwaysStoppedAnimation(.32),
              ),
            ),
          ),
        Center(
          child: AspectRatio(
            aspectRatio: portrait ? 9 / 16 : 16 / 9,
            child: KeyedSubtree(key: videoKey, child: widget.video),
          ),
        ),
      ],
    );
  }

  Widget _title(bool full, bool landscape) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black54, Colors.transparent],
        ),
      ),
      child: Row(
        children: [
          if (full) ...[
            _icon(Icons.arrow_back, '退出全屏', () => run(RoomAction.full)),
            _logo(20),
            if (landscape) ...[
              _line(widget.name, color: Colors.white, size: 13),
              const SizedBox(width: 9),
            ],
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: _line(widget.title, color: Colors.white, bold: true),
                  ),
                  if (landscape && widget.clockIndicator != null) ...[
                    const SizedBox(width: 6),
                    widget.clockIndicator!,
                  ],
                ],
              ),
            ),
          ] else
            const Spacer(),
          if (!voice)
            _icon(AstraIcons.listen, '仅音频', () => run(RoomAction.audio)),
          _icon(AstraIcons.cast, '投屏', () => run(RoomAction.cast)),
          if (!voice)
            _icon(
              AstraIcons.pip,
              '小窗',
              () => run(RoomAction.minimize),
            ),
          if (full) _icon(AstraIcons.roomMenu, '房间菜单', () => run(RoomAction.more)),
        ],
      ),
    );
  }

  Widget _controls(bool full) {
    if (!guide)
      return LiveControlBar(
        quality: source,
        line: widget.line,
        paused: paused,
        full: full,
        onAction: run,
        showChat: widget.showOverlay,
      );
    return ColoredBox(
      color: Colors.black54,
      child: Row(
        children: [
          _icon(
            paused ? AstraIcons.play : AstraIcons.playActive,
            paused ? '播放' : '暂停',
            () => run(RoomAction.playPause),
          ),
          _icon(AstraIcons.refresh, '刷新', () => run(RoomAction.refresh)),
          _icon(Icons.schedule, '节目单', () => command(StationCommand.showGuide)),
          const Spacer(),
          TextButton(
            onPressed: () => run(RoomAction.lines),
            child: _line('频道源', color: Colors.white),
          ),
          _icon(
            full ? AstraIcons.fullActive : AstraIcons.full,
            '全屏',
            () => run(RoomAction.full),
          ),
        ],
      ),
    );
  }

  Widget _notice(bool full) {
    final label = failed
        ? (guide
              ? '当前频道播放失败'
              : voice
              ? '音频播放失败'
              : '当前线路播放失败')
        : (guide
              ? '正在连接频道'
              : voice
              ? '正在连接音频'
              : '正在连接直播源');
    return ColoredBox(
      color: const Color(0xd8030710),
      child: Stack(
        children: [
          if (full && !widget.television)
            Positioned(
              left: 6,
              top: 6,
              child: _icon(Icons.arrow_back, '返回', () => run(RoomAction.back)),
            ),
          Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    failed ? Icons.wifi_off : Icons.sync,
                    color: Colors.white,
                    size: widget.television ? 40 : 26,
                  ),
                  const SizedBox(height: 9),
                  _line(
                    label,
                    color: Colors.white,
                    size: widget.television ? 24 : 15,
                    bold: true,
                  ),
                  if (failed && !widget.television) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      children: [
                        FilledButton.icon(
                          onPressed: () => run(RoomAction.retry),
                          icon: const Icon(AstraIcons.refresh),
                          label: const AstraText('重试'),
                        ),
                        FilledButton.tonalIcon(
                          onPressed: () => run(RoomAction.lines),
                          icon: const Icon(AstraIcons.line),
                          label: Text(guide ? '更换频道源' : '换线路'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tv() {
    Widget button(
      String label,
      IconData icon,
      VoidCallback fn, {
      bool first = false,
    }) => FilledButton.icon(
      autofocus: first,
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(110, 56)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (v) => v.contains(WidgetState.focused)
              ? const Color(0xffd9e6ff)
              : const Color(0xed191e2c),
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (v) => v.contains(WidgetState.focused)
              ? const Color(0xff0c244a)
              : Colors.white,
        ),
        side: WidgetStateProperty.resolveWith(
          (v) => BorderSide(
            color: v.contains(WidgetState.focused)
                ? const Color(0xff5189ee)
                : Colors.white30,
            width: 2,
          ),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      onPressed: fn,
      icon: Icon(icon),
      label: _line(label, size: 20, bold: true),
    );
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(52, 28, 52, 40),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.black87, Colors.transparent],
            ),
          ),
          child: Row(
            children: [
              _logo(32),
              _line(widget.name, color: Colors.white, size: 20),
              const SizedBox(width: 20),
              Expanded(
                child: _line(
                  widget.title,
                  color: Colors.white,
                  size: 24,
                  bold: true,
                ),
              ),
              _line(widget.clock, color: Colors.white, size: 23),
            ],
          ),
        ),
        const Spacer(),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(52, 66, 52, 30),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Colors.black87, Colors.black],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.state == LiveState.main)
                Padding(
                  padding: const EdgeInsets.only(bottom: 15),
                  child: _line(
                    widget.presenter +
                        '   ' +
                        (guide
                            ? '正在播放'
                            : voice
                            ? '语音直播'
                            : '正在直播'),
                    color: Colors.white,
                    size: 23,
                    bold: true,
                  ),
                ),
              FocusTraversalGroup(
                child: Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  children: [
                    if (loading)
                      button(
                        '返回',
                        Icons.arrow_back,
                        () => run(RoomAction.back),
                        first: true,
                      )
                    else if (failed) ...[
                      button(
                        '重试',
                        AstraIcons.refresh,
                        () => run(RoomAction.retry),
                        first: true,
                      ),
                      button(
                        guide ? '更换频道源' : '换线路',
                        AstraIcons.line,
                        () => run(RoomAction.lines),
                      ),
                    ] else ...[
                      button(
                        paused ? '播放' : '暂停',
                        paused ? AstraIcons.play : AstraIcons.playActive,
                        () => run(RoomAction.playPause),
                        first: true,
                      ),
                      button(
                        source,
                        Icons.expand_more,
                        () =>
                            run(guide ? RoomAction.lines : RoomAction.quality),
                      ),
                      if (guide)
                        button(
                          '节目单',
                          Icons.calendar_month,
                          () => command(StationCommand.showGuide),
                        )
                      else if (voice)
                        button(
                          '声音',
                          AstraIcons.soundActive,
                          () => run(RoomAction.volume),
                        )
                      else
                        button(
                          '弹幕设置',
                          Icons.chat_bubble_outline,
                          () => run(RoomAction.chatSettings),
                        ),
                      button(
                        '播放设置',
                        AstraIcons.prefs,
                        () => command(StationCommand.playbackSettings),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              _line('方向键选择    确认执行    返回退出', size: 16, color: Colors.white),
            ],
          ),
        ),
      ],
    );
  }

  Widget _player(bool full, bool landscape) {
    return ColoredBox(
      color: const Color(0xff06090f),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _media(full),
          if (!widget.television && !busy)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!locked) setState(() => hidden = !hidden);
              },
            ),
          if (!busy &&
              !paused &&
              !voice &&
              !guide &&
              widget.showOverlay &&
              widget.danmaku != null)
            Positioned(
              top: 0,
              bottom: 0,
              left: 12,
              right: full ? 67 : 18,
              child: IgnorePointer(
                child: Align(
                  alignment: const Alignment(.63, -.36),
                  child: widget.danmaku,
                ),
              ),
            ),
          if (busy) _notice(full),
          if (widget.television)
            _tv()
          else if (!busy && !hidden) ...[
            if (!locked) ...[
              Align(
                alignment: Alignment.topCenter,
                child: _title(full, landscape),
              ),
              if (paused)
                Center(
                  child: _icon(
                    AstraIcons.play,
                    '继续播放',
                    () => run(RoomAction.playPause),
                  ),
                ),
              Positioned(left: 0, right: 0, bottom: 0, child: _controls(full)),
            ],
            if (full)
              Positioned(
                right: 12,
                top: 0,
                bottom: 0,
                child: Center(
                  child: Material(
                    color: Colors.black54,
                    shape: const CircleBorder(),
                    child: _icon(
                      locked ? AstraIcons.lockActive : AstraIcons.lock,
                      locked ? '解锁' : '锁定控制栏',
                      () {
                        setState(() => locked = !locked);
                        run(locked ? RoomAction.lock : RoomAction.unlock);
                      },
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext c) => SafeArea(
    child: LayoutBuilder(
      builder: (c, b) {
        final wide = b.maxWidth >= 700,
            full = widget.television || widget.state == LiveState.full;
        final player = _player(full, b.maxWidth > b.maxHeight);
        if (full) return player;
        return Column(
          children: [
            _header(wide && b.maxHeight > 500),
            if (wide)
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: player),
                    SizedBox(
                      width: (b.maxWidth * .30).clamp(295.0, 395.0),
                      child: _panel(),
                    ),
                  ],
                ),
              )
            else ...[
              AspectRatio(aspectRatio: 16 / 9, child: player),
              Expanded(child: _panel()),
            ],
          ],
        );
      },
    ),
  );
}
