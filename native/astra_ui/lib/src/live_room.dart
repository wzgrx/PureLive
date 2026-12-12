import 'package:material_ui/material_ui.dart';

enum LiveState {
  main,
  paused,
  full,
  loading,
  error,
  clean,
  vertical,
  highlighted,
  lost,
  pip,
  lock,
}

enum RoomAction {
  back,
  follow,
  more,
  replay,
  playPause,
  refresh,
  audio,
  cast,
  minimize,
  volume,
  toggleChat,
  chatSettings,
  quality,
  full,
  lock,
  unlock,
  showControls,
  reconnect,
  retry,
  lines,
  messages,
  highlights,
  history,
  compose,
  restore,
  closeMini,
}

/// A presentation layer only. The host owns the stream, routing and room session.
/// The video widget keeps its identity when transport state changes.
class LiveRoomSurface extends StatelessWidget {
  const LiveRoomSurface({
    super.key,
    required this.state,
    required this.title,
    required this.host,
    required this.video,
    required this.onAction,
    required this.onLocalMessage,
    this.quality = '原画 1080P60',
    this.line = '线路 1',
    this.messages = const [],
    this.highlights = const [],
    this.danmaku,
    this.avatar,
    this.showHighlights = true,
    this.showChat = true,
    this.following = false,
    this.indicators,
    this.dockedPage,
  });
  final LiveState state;
  final String title, host, quality, line;
  final Widget video;
  final Widget? danmaku, avatar, indicators;
  final bool showHighlights, showChat, following;
  final List<Widget> messages, highlights;
  final ValueChanged<RoomAction> onAction;
  final ValueChanged<String> onLocalMessage;
  final Widget Function(Widget player)? dockedPage;
  bool get paused => state == LiveState.paused;
  bool get locked => state == LiveState.lock;
  bool get vertical => state == LiveState.vertical;
  bool get quiet => state == LiveState.clean;
  bool get loading => state == LiveState.loading;
  bool get error => state == LiveState.error;
  bool get featured => state == LiveState.highlighted;
  Widget icon(
    IconData glyph,
    RoomAction action,
    String hint, {
    bool overlay = true,
  }) => SizedBox.square(
    dimension: 44,
    child: IconButton(
      tooltip: hint,
      icon: Icon(glyph, size: 22),
      color: overlay ? Colors.white : null,
      onPressed: () => onAction(action),
    ),
  );
  Widget titleBlock({bool light = false}) => Expanded(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: light ? Colors.white : null,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          host,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: light ? Colors.white : null, fontSize: 12),
        ),
      ],
    ),
  );
  Widget bookmark() => FilledButton.tonalIcon(
    icon: Icon(following ? Icons.favorite : Icons.favorite_border, size: 16),
    label: Text(following ? '已关注' : '关注'),
    style: FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 11),
      minimumSize: const Size(48, 44),
    ),
    onPressed: () => onAction(RoomAction.follow),
  );
  Widget header(bool wide) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        icon(Icons.arrow_back, RoomAction.back, '返回', overlay: false),
        if (avatar != null) ...[
          SizedBox.square(dimension: 32, child: avatar),
          const SizedBox(width: 7),
        ],
        titleBlock(),
        if (wide)
          TextButton(
            onPressed: () => onAction(RoomAction.replay),
            child: const Text('查看回放'),
          ),
        bookmark(),
        icon(Icons.grid_view, RoomAction.more, '房间菜单', overlay: false),
      ],
    ),
  );
  Widget mini() {
    final player = Material(
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: LayoutBuilder(
          builder: (ctx, c) => Row(
            children: [
              SizedBox(
                width: (c.maxWidth * .32).clamp(80.0, 190.0),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      video,
                      Center(
                        child: ColoredBox(
                          color: Colors.black38,
                          child: icon(
                            Icons.pause,
                            RoomAction.playPause,
                            '暂停小窗',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              titleBlock(),
              icon(
                Icons.fullscreen,
                RoomAction.restore,
                '返回直播间',
                overlay: false,
              ),
              icon(Icons.close, RoomAction.closeMini, '关闭小窗', overlay: false),
            ],
          ),
        ),
      ),
    );
    return dockedPage?.call(player) ??
        SafeArea(
          child: Align(alignment: Alignment.topCenter, child: player),
        );
  }

  Widget transport(bool full) => LiveControlBar(
    quality: quality,
    line: line,
    paused: paused,
    full: full,
    onAction: onAction,
    showChat: showChat,
  );
  Widget allTools(bool full, bool landscape) => DecoratedBox(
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
          icon(Icons.arrow_back, RoomAction.back, '退出全屏'),
          Flexible(
            child: Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        if (full && landscape && indicators != null) ...[
          const SizedBox(width: 8),
          Flexible(child: indicators!),
        ],
        if (!full) const Spacer(),
        if (full && landscape && showHighlights)
          icon(Icons.chat_bubble_outline, RoomAction.history, '醒目留言记录'),
        icon(Icons.headphones, RoomAction.audio, '仅音频'),
        icon(Icons.cast, RoomAction.cast, '投屏'),
        icon(Icons.picture_in_picture_alt, RoomAction.minimize, '小窗'),
        if (full) icon(Icons.grid_view, RoomAction.more, '房间菜单'),
      ],
    ),
  );
  Widget mask(bool full) => ColoredBox(
    color: Colors.black87,
    child: Stack(
      children: [
        if (full)
          Positioned(
            top: 8,
            left: 8,
            child: icon(Icons.arrow_back, RoomAction.back, '退出全屏'),
          ),
        Center(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading)
                  const SizedBox.square(
                    dimension: 25,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                else
                  const Icon(Icons.wifi_off, color: Colors.white, size: 25),
                const SizedBox(height: 9),
                Text(
                  loading ? '正在连接直播源' : '当前线路播放失败',
                  style: const TextStyle(color: Colors.white),
                ),
                if (error) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 12,
                    children: [
                      FilledButton.icon(
                        onPressed: () => onAction(RoomAction.retry),
                        icon: const Icon(Icons.refresh),
                        label: const Text('重试'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => onAction(RoomAction.lines),
                        icon: const Icon(Icons.route),
                        label: const Text('换线路'),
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
  Widget screen(bool full, bool landscape) => ColoredBox(
    color: Colors.black,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: AspectRatio(
            aspectRatio: vertical ? 9 / 16 : 16 / 9,
            child: video,
          ),
        ),
        if (!quiet &&
            !loading &&
            !error &&
            !paused &&
            showChat &&
            danmaku != null)
          Positioned.fill(
            right: full ? 72 : 4,
            top: full ? 60 : 46,
            bottom: vertical ? 145 : 55,
            child: IgnorePointer(child: danmaku!),
          ),
        if (quiet)
          Semantics(
            label: '显示播放工具',
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onAction(RoomAction.showControls),
            ),
          ),
        if (loading || error) mask(full),
        if (!loading && !error && !quiet) ...[
          if (!locked) ...[
            Align(
              alignment: Alignment.topCenter,
              child: allTools(full, landscape),
            ),
            if (paused)
              Center(
                child: IconButton.filledTonal(
                  tooltip: '继续播放',
                  onPressed: () => onAction(RoomAction.playPause),
                  icon: const Icon(Icons.play_arrow, size: 34),
                ),
              ),
            if (vertical)
              Positioned(
                bottom: 76,
                left: 0,
                right: 0,
                child: ColoredBox(
                  color: Colors.black54,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [titleBlock(light: true), bookmark()]),
                  ),
                ),
              ),
            Positioned(
              bottom: full ? 10 : 0,
              left: 0,
              right: 0,
              child: transport(full),
            ),
          ],
          if (full)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: locked
                      ? icon(Icons.lock, RoomAction.unlock, '解锁')
                      : icon(Icons.lock_open, RoomAction.lock, '锁定控制栏'),
                ),
              ),
            ),
        ],
      ],
    ),
  );
  Widget panel(BuildContext context) {
    final entries = featured ? highlights : messages;
    final palette = Theme.of(context).colorScheme;
    Widget tab(String text, RoomAction action, bool active) => Semantics(
      selected: active,
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: active ? palette.primary : palette.onSurfaceVariant,
          minimumSize: const Size(44, 46),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: () => onAction(action),
        child: Text(text),
      ),
    );
    Widget banner(String text, String button, RoomAction action) => ColoredBox(
      color: palette.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            TextButton(onPressed: () => onAction(action), child: Text(button)),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    tab('弹幕列表', RoomAction.messages, !featured),
                    tab('醒目留言', RoomAction.highlights, featured),
                  ],
                ),
              ),
            ),
            icon(
              Icons.settings_outlined,
              RoomAction.chatSettings,
              '弹幕列表设置',
              overlay: false,
            ),
          ],
        ),
        if (featured)
          banner(
            '本场 ' + entries.length.toString() + ' 条',
            '本场记录',
            RoomAction.history,
          ),
        Expanded(
          child: entries.isEmpty
              ? Center(
                  child: Text(
                    loading
                        ? '等待弹幕接入'
                        : featured
                        ? '暂无醒目留言'
                        : '暂无弹幕',
                  ),
                )
              : ListView.builder(
                  reverse: !featured,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 10,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: entries[featured ? i : entries.length - 1 - i],
                  ),
                ),
        ),
        if (state == LiveState.lost)
          banner('弹幕连接中断', '重新连接', RoomAction.reconnect),
        LocalMessageBar(onSend: onLocalMessage),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (state == LiveState.pip) return mini();
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final full =
        state == LiveState.full ||
        quiet ||
        locked ||
        vertical ||
        (landscape && size.height < 500);
    final wide = size.width >= 760 && size.height >= 500;
    if (full)
      return ColoredBox(
        color: Colors.black,
        child: SafeArea(child: screen(true, landscape)),
      );
    return Material(
      child: SafeArea(
        child: Column(
          children: [
            header(wide),
            if (wide)
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: screen(false, landscape)),
                    SizedBox(
                      width: (size.width * .30).clamp(320.0, 405.0),
                      child: panel(context),
                    ),
                  ],
                ),
              )
            else ...[
              AspectRatio(aspectRatio: 16 / 9, child: screen(false, landscape)),
              Expanded(child: panel(context)),
            ],
          ],
        ),
      ),
    );
  }
}

class LiveControlBar extends StatelessWidget {
  const LiveControlBar({
    super.key,
    required this.quality,
    required this.line,
    required this.paused,
    required this.full,
    required this.onAction,
    this.showChat = true,
  });
  final String quality, line;
  final bool paused, full, showChat;
  final ValueChanged<RoomAction> onAction;
  Widget control(IconData icon, RoomAction action, String hint) =>
      SizedBox.square(
        dimension: 44,
        child: IconButton(
          tooltip: hint,
          icon: Icon(icon, color: Colors.white, size: 22),
          onPressed: () => onAction(action),
        ),
      );
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final large = c.maxWidth >= 540;
      final detailed = large && line.isNotEmpty
          ? quality + ' · ' + line
          : quality;
      final short = c.maxWidth < 345
          ? '画质'
          : c.maxWidth < 385
          ? quality.split(' ').last
          : detailed;
      final compact = c.maxWidth < 308;
      final quick = full && c.maxWidth >= 600;
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black87],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: Row(
            children: [
              control(
                paused ? Icons.play_arrow : Icons.pause,
                RoomAction.playPause,
                paused ? '播放' : '暂停',
              ),
              if (!compact) control(Icons.refresh, RoomAction.refresh, '刷新'),
              if (c.maxWidth >= 255)
                control(
                  showChat ? Icons.subtitles : Icons.subtitles_off,
                  RoomAction.toggleChat,
                  '弹幕开关',
                ),
              control(Icons.tune, RoomAction.chatSettings, '弹幕设置'),
              const SizedBox(width: 6),
              if (quick)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.black54,
                      ),
                      onPressed: () => onAction(RoomAction.compose),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text(
                        '发本地弹幕',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              if (large) control(Icons.volume_up, RoomAction.volume, '音量'),
              Expanded(
                flex: quick ? 1 : 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Tooltip(
                    message: detailed,
                    child: InkWell(
                      key: const ValueKey('live-quality'),
                      onTap: () => onAction(RoomAction.quality),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        constraints: const BoxConstraints(
                          minHeight: 44,
                          minWidth: 44,
                          maxWidth: 186,
                        ),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            color: Colors.black54,
                            border: Border.all(color: Colors.white30),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 7,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    short,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                const Icon(
                                  Icons.expand_more,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              control(
                full ? Icons.fullscreen_exit : Icons.fullscreen,
                RoomAction.full,
                full ? '收起全屏' : '全屏',
              ),
            ],
          ),
        ),
      );
    },
  );
}

class LocalMessageBar extends StatefulWidget {
  const LocalMessageBar({super.key, required this.onSend,this.onTools});
  final VoidCallback? onTools;
  final ValueChanged<String> onSend;
  @override
  State<LocalMessageBar> createState() => _LocalMessageBarState();
}

class _LocalMessageBarState extends State<LocalMessageBar> {
  final controller = TextEditingController();
  void send() {
    final value = controller.text.trim();
    if (value.isEmpty ||
        controller.value.composing.isValid &&
            !controller.value.composing.isCollapsed)
      return;
    widget.onSend(value);
    controller.clear();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => send(),
            maxLength: 120,
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              hintMaxLines: 1,
              hintText: '本地弹幕，仅自己可见',
              prefixIcon: widget.onTools == null
                  ? const Icon(Icons.auto_awesome_outlined, size:19)
                  : IconButton(tooltip:'本地互动',onPressed:widget.onTools,
                      icon:const Icon(Icons.auto_awesome_outlined,size:20)),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        IconButton.filled(
          tooltip: '发送本地弹幕',
          style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          onPressed: send,
          icon: const Icon(Icons.send_rounded),
        ),
      ],
    ),
  );
}
