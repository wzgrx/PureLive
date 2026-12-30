import 'package:purelive_astra_ui/stream_controls_64.dart';
import 'dart:math' as math;
import 'room64/surface.dart';
import 'components/discussion.dart';
import 'components/playback_status.dart';
import 'translation_tokens.dart';
import 'design64/interaction_64.dart';
import 'design64/tokens_64.dart';
import 'tokens/surface_scale.dart';
import 'media_icons.dart';
import 'words.dart';
import 'package:material_ui/material_ui.dart';
import 'activity.dart';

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
  translate,
  translateMenu,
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
    this.captionOverlay,
    this.showTranslateButton = false,
    this.translationActive = false,
    this.translationTooltip,
  });
  final LiveState state;
  final String title, host, quality, line;
  final Widget video;
  final Widget? danmaku, avatar, indicators, captionOverlay;
  final bool showTranslateButton, translationActive;
  final String? translationTooltip;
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
    icon: Icon(following ? AstraIcons.heartActive : AstraIcons.heart, size: 16),
    label: Text(following ? '已关注' : '关注'),
    style: FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 11),
      minimumSize: const Size(48, 44),
    ),
    onPressed: () => onAction(RoomAction.follow),
  );
  Widget header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          icon(Icons.arrow_back, RoomAction.back, '返回', overlay: false),
          if (avatar != null) ...[
            SizedBox.square(dimension: 32, child: avatar),
            const SizedBox(width: 7),
          ],
          titleBlock(),
          TextButton(
            onPressed: () => onAction(RoomAction.replay),
            child: const AstraText('查看回放'),
          ),
          bookmark(),
          icon(AstraIcons.roomMenu, RoomAction.more, '房间菜单', overlay: false),
        ],
      ),
    );
  }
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
                            AstraIcons.playActive,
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
                AstraIcons.full,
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
    showTranslateButton: showTranslateButton && !vertical,
    translationActive: translationActive,
    translationTooltip: translationTooltip,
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
        if (!full) const Spacer(),
        if (full && landscape && showHighlights)
          icon(Icons.chat_bubble_outline, RoomAction.history, '醒目留言记录'),
        icon(AstraIcons.listen, RoomAction.audio, '仅音频'),
        icon(AstraIcons.cast, RoomAction.cast, '投屏'),
        icon(AstraIcons.pip, RoomAction.minimize, '小窗'),
        if (full) icon(AstraIcons.roomMenu, RoomAction.more, '房间菜单'),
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
                    child:AstraActivity(color:Colors.white,size:25),
                  )
                else
                  const Icon(AstraIcons.loadError, color: Colors.white, size: 25),
                const SizedBox(height: 9),
                AstraText(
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
                        icon: const Icon(AstraIcons.refresh),
                        label: const AstraText('重试'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => onAction(RoomAction.lines),
                        icon: const Icon(AstraIcons.line),
                        label: const AstraText('换线路'),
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
  Widget screen(bool full, bool landscape) => LayoutBuilder(builder:(context,bounds) {
    final status=full && landscape && !locked && !loading && !error && indicators!=null
        ? PlaybackStatusLayout.resolve(viewport:bounds.biggest,safe:EdgeInsets.zero,
            scaler:MediaQuery.textScalerOf(context),controls:!quiet,seekable:false,
            fontSizes:{Alignment.topLeft:11})
        : PlaybackStatusLayout.hidden;
    return _screenLayers(full,landscape,status);
  });

  Widget _screenLayers(bool full,bool landscape,PlaybackStatusLayout status,{bool embedded=false}) => ColoredBox(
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
            top: full ? (status.clearance.top>60 ? status.clearance.top : 60) : 46,
            bottom: vertical ? 145 : 55,
            child: IgnorePointer(child: danmaku!),
          ),
        if (status.visible)
          PlaybackStatusLayer(layout:status,content:{
            Alignment.topLeft:DefaultTextStyle(
              style:const TextStyle(fontSize:11,height:PlaybackStatusLayout.lineHeight,
                  color:Colors.white,fontWeight:FontWeight.w600),
              child:indicators!,
            ),
          }),
        if (!loading && !error && captionOverlay != null)
          Positioned.fill(child: captionOverlay!),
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
        if (!embedded && !loading && !error && !quiet) ...[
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
                  icon: const Icon(AstraIcons.play, size: 34),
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
                      ? icon(AstraIcons.lockActive, RoomAction.unlock, '解锁')
                      : icon(AstraIcons.lock, RoomAction.lock, '锁定控制栏'),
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
    return LiveDiscussionPanel(
      messagesLabel: ClientWords.of(context, '弹幕列表'),
      onMessages: () => onAction(RoomAction.messages),
      onHighlights: () => onAction(RoomAction.highlights),
      count: highlights.length,
      featured: featured,
      settings: DiscussionAction('弹幕列表设置', const Icon(AstraIcons.prefs, size: 21),
          () => onAction(RoomAction.chatSettings)),
      notice: featured ? banner(
        '本场 ' + entries.length.toString() + ' 条', '本场记录', RoomAction.history,
      ) : null,
      messages: entries.isEmpty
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
      retry: state == LiveState.lost
          ? banner('弹幕连接中断', '重新连接', RoomAction.reconnect) : null,
      composer: LocalMessageBar(onSend: onLocalMessage),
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
    if (!wide) {
      return PortraitRoom64(
        title:title, host:host, avatar:avatar, following:following,audience:const Text('热度 18.6 万   已播 1:32:18'),
        video:_screenLayers(false,false,PlaybackStatusLayout.hidden,embedded:true),
        discussion:panel(context), quality:quality,line:line,dan:showChat,
        paused:paused,translate:translationActive,visible:!quiet,ready:!loading&&!error,
        onBack:()=>onAction(RoomAction.back), onMore:()=>onAction(RoomAction.more),
        actions:{ for (final entry in const {
          'play':RoomAction.playPause,'full':RoomAction.full,'reload':RoomAction.refresh,
          'listen':RoomAction.audio,'pip':RoomAction.minimize,'cast':RoomAction.cast,
          'follow':RoomAction.follow,'tune':RoomAction.chatSettings,'dan':RoomAction.toggleChat,
          'quality':RoomAction.quality,'line':RoomAction.lines,'cap':RoomAction.translateMenu,
          'recent':RoomAction.history,'style':RoomAction.compose,
        }.entries)entry.key:()=>onAction(entry.value)},
      );
    }
    return Material(child:SafeArea(child:Column(children:[
      header(context),
      Expanded(child:Row(children:[
        Expanded(child:screen(false,landscape)),
        SizedBox(width:(size.width*.30).clamp(320.0,405.0),child:panel(context)),
      ])),
    ])));
  }
}

// Do not clip a secondary field into an orphan separator, or an audience
// notice into a phrase which no longer tells the user who can see a post.
bool _fitsLine(BuildContext context, String text, TextStyle style, double width) {
  final line = TextPainter(
    text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout(maxWidth: width);
  final fits = !line.didExceedMaxLines && line.width <= width;
  line.dispose();
  return fits;
}

/// The preview and player give this widget the space between Back and More.
/// Measure the actual localized action before reserving room for the avatar.
class LiveRoomHeading extends StatelessWidget {
  const LiveRoomHeading({
    super.key,
    required this.title,
    required this.host,
    required this.following,
    required this.onFollow,
    this.avatar, this.showFollow=true,this.leftFollow=false,this.compact=false,this.wrapFollow,this.trailing,
  });

  final String title, host;
  final Widget? avatar;
  final bool following;
  final VoidCallback onFollow;
  final bool showFollow,leftFollow,compact;
  final Widget? trailing;
  final Widget Function(Widget)? wrapFollow;

  static double toolbarHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final rows = (scaler.scale(16) + scaler.scale(12)) * 1.35 + 18;
    return rows < 60 ? 60 : rows.ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = PureLiveTokens64.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final label = ClientWords.of(context, following ? '已关注' : '关注');
    final action = ClientWords.of(context, following ? '取消关注' : '关注');
    final style = theme.textTheme.labelLarge!.copyWith(
      fontSize: 13, height: 1.2, fontWeight: FontWeight.w600,
    );
    return LayoutBuilder(builder: (context, box) {
      final measure = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final pillWidth = measure.width.ceilToDouble() + 46;
      measure.dispose();
      // Keep at least five title glyphs. Drop the portrait before the
      // action label, and keep the icon's touch target even at large scales.
      final textRoom = scaler.scale(16) * 5 + 8 + (trailing == null ? 0 : 120);
      final showLabel = !compact && box.maxWidth >= textRoom + pillWidth;
      final actionWidth = !showFollow ? 0.0 : showLabel ? pillWidth : 48.0;
      final spare = box.maxWidth - textRoom - actionWidth;
      final portrait = spare >= 44 ? 36.0 : spare >= 34 ? 28.0 : 0.0;
      final foreground = following ? tokens.inkMuted : tokens.onAccentSoft;
      final button = Semantics(
          toggled: following, button: true, label: action, onTap: onFollow,
          excludeSemantics: true,
          child: Tooltip(message: action, child: SizedBox(
            width: actionWidth,
            height: 48,
            child: Center(child:SizedBox(width:actionWidth, child:FilledButton(
              onPressed: onFollow,
              style: FilledButton.styleFrom(
                foregroundColor: foreground,
                backgroundColor: following ? tokens.surfaceSecondary : tokens.accentSoft,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 36),
                maximumSize: const Size(double.infinity, 48),
                tapTargetSize: MaterialTapTargetSize.padded,
                side: BorderSide(
                  color: following
                      ? tokens.cardHairline
                      : tokens.accent.withValues(alpha: 0.28),
                  width: tokens.borderWidth,
                ),
                shape: const StadiumBorder(),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(following ? AstraIcons.heartActive : AstraIcons.heart, size: 17, color: foreground),
                if (showLabel) ...[
                  const SizedBox(width: 5),
                  Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: style.copyWith(color: foreground))),
                ],
              ]),
            ))),
          )),
        );
      final follow = wrapFollow?.call(button) ?? button;
      return Row(children: [
        if(showFollow && leftFollow)...[follow,const SizedBox(width:8)],
        Expanded(child: RoomIdentity64(
          avatar: avatar != null && portrait > 0
              ? ExcludeSemantics(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: tokens.cardHairline, width: 0.8),
                    ),
                    child: SizedBox.square(dimension: portrait, child: avatar),
                  ),
                )
              : null,
          gap: portrait == 36 ? 8 : 6,
          details: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: tokens.ink)),
            if (host.isNotEmpty) ...[
              const SizedBox(height: 1),
              LayoutBuilder(builder: (ctx, constraints) {
                final style = theme.textTheme.bodySmall!.copyWith(
                  fontSize: 12,
                  height: 1.3,
                  color: tokens.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                );
                final split = host.lastIndexOf(' · ');
                final compact = split > 0 && !_fitsLine(ctx, host, style, constraints.maxWidth);
                return Text(compact ? host.substring(0, split) : host,
                  semanticsLabel: host, maxLines: 1,
                  overflow: TextOverflow.ellipsis, style: style);
              }),
            ],
          ],
        ),
        )),
        if (trailing != null) trailing!,
        if(showFollow && !leftFollow)...[const SizedBox(width:8),follow],
      ]);
    });
  }
}

typedef LiveStreamOption = ({String name, String details, bool current, bool enabled});

/// The player and Studio supply their own frozen choices and commit handlers.
/// The reset action uses -1, while closing the panel never makes a choice.
class LiveStreamPicker extends StatelessWidget {
  const LiveStreamPicker({
    super.key,
    required this.title,
    required this.options,
    required this.onSelect,
    required this.onClose,
    this.resetLabel,
  });

  final String title;
  final List<LiveStreamOption> options;
  final ValueChanged<int> onSelect;
  final VoidCallback onClose;
  final String? resetLabel;

  // The caller measures the usable region inside system insets. On phones
  // it is a ceiling, not a request to fill the gap below the video.
  static Widget frame({
    required bool side,
    required double width,
    required double maxHeight,
    required Widget child,
  }) => Align(
    alignment: side ? Alignment.centerRight : Alignment.bottomCenter,
    child: ConstrainedBox(
      key: const ValueKey('live-stream-sheet'),
      constraints: BoxConstraints(
        minWidth: width, maxWidth: width,
        minHeight: side ? maxHeight : 0, maxHeight: maxHeight,
      ),
      child: Material(
        clipBehavior: Clip.antiAlias,
        borderRadius: side ? BorderRadius.zero : const BorderRadius.vertical(top: Radius.circular(20)),
        child: child,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = PureLiveTokens64.of(context);
    final selected = options.indexWhere((item) => item.current && item.enabled);
    final focus = selected < 0 ? options.indexWhere((item) => item.enabled) : selected;
    final titleBar = Padding(
      padding: const EdgeInsets.fromLTRB(22, 6, 8, 2),
      child: Row(children: [
        Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(color: tokens.ink, fontWeight: FontWeight.w700))),
        IconButton(tooltip: ClientWords.of(context, '关闭'), autofocus: focus < 0,
          onPressed: onClose, icon: const Icon(Icons.close)),
      ]),
    );
    final choices = Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Material(color: tokens.surface, child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, item) in options.indexed)
            ListTile(
              autofocus: index == focus,
              selected: item.current,
              enabled: item.enabled,
              onTap: item.enabled ? () => onSelect(index) : null,
              shape: SurfaceScale64.squircle(
                12,
                side: item.current
                    ? BorderSide(color: tokens.accent.withValues(alpha: 0.34), width: tokens.borderWidth)
                    : BorderSide.none,
              ),
              selectedTileColor: tokens.accentSoft,
              selectedColor: tokens.onAccentSoft,
              title: Text(item.name, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
              subtitle: item.details.isEmpty ? null : Text(item.details, style: TextStyle(color: tokens.inkMuted)),
              trailing: !item.enabled ? const Icon(AstraIcons.lock)
                  : item.current ? Icon(Icons.check_rounded, color: tokens.accent) : null,
            ),
          if (resetLabel != null) ...[
            Divider(color: tokens.hairline, thickness: tokens.borderWidth),
            ListTile(leading: const Icon(Icons.restart_alt), title: Text(resetLabel!),
              onTap: () => onSelect(-1)),
          ],
        ],
      )),
    );
    return Material(color: tokens.surface, child: LayoutBuilder(builder: (context, box) {
      // Keep Close reachable when the list scrolls. Very short windows
      // and large accessibility text need the entire panel to scroll.
      final titleSize = MediaQuery.textScalerOf(context).scale(theme.textTheme.titleMedium?.fontSize ?? 16);
      final pin = box.maxHeight >= 108 + titleSize * 3.5;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        if (pin) titleBar,
        Flexible(child: SingleChildScrollView(
          primary: false,
          child: pin ? choices : Column(mainAxisSize: MainAxisSize.min, children: [titleBar, choices]),
        )),
      ]);
    }));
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
    this.showPickers = true,
    this.mergedPicker,
    this.pickersEnabled=true,
    this.onMenuOpen,this.onMenuCancel,
    this.activeAction,
    this.showTranslateButton = false,
    this.translationActive = false,
    this.translationTooltip,
  });
  final String quality, line;
  final bool paused, full, showChat,showPickers,pickersEnabled;
  final bool showTranslateButton, translationActive;
  final String? translationTooltip;
  final RoomAction? activeAction;
  final Widget? mergedPicker;
  final VoidCallback? onMenuOpen,onMenuCancel;
  final ValueChanged<RoomAction> onAction;
  Widget control(BuildContext context,IconData icon,RoomAction action,String hint) =>
      Semantics(
        toggled:action==RoomAction.toggleChat ? showChat : null,
        child:SizedBox.square(
          dimension: 44,
          child: IconButton(
            key:ValueKey('live-control-${action.name}'),
            tooltip:ClientWords.of(context,hint),
            icon: Icon(icon, color: Colors.white, size: 22),
            onPressed: () => onAction(action),
          ),
        ),
      );
  static const _caption=TextStyle(
    color:Colors.white,
    fontSize:13,
    fontWeight:FontWeight.w600,
    fontFeatures:[FontFeature.tabularFigures()],
  );
  static final _resolution=RegExp(r'(?:\d{3,4}[pPiI](?:\s?\d{2,3})?|[248][kK])');
  static final _original=RegExp(r'^原画\s*(?=\d)');
  double _labelWidth(BuildContext context,String value) {
    final painter=TextPainter(
      text:TextSpan(text:value,style:DefaultTextStyle.of(context).style.merge(_caption)),
      textDirection:Directionality.of(context),textScaler:MediaQuery.textScalerOf(context),
      maxLines:1,
    )..layout();
    final width=painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  Widget picker(String label,String value,RoomAction action,IconData fallback,double textWidth) =>
    LayoutBuilder(builder:(context,box) {
      final prefix=ClientWords.of(context,label);
      final original=action==RoomAction.quality?quality:line;
      final title=original.startsWith(prefix)?original:'$prefix · $original';
      final scale=MediaQuery.textScalerOf(context).scale(13);
      final glyph=value.isEmpty || textWidth+10>box.maxWidth || scale>26;
      final arrow=!glyph && box.maxWidth>=106 && textWidth+26<=box.maxWidth;
      return Tooltip(message:title,excludeFromSemantics:true,child:Semantics(
        label:title,button:true,enabled:pickersEnabled,expanded:activeAction==action,
        child:Material(
          color:activeAction==action?const Color(0xD40C1018):const Color(0x9E0E121B),
          shape:SurfaceScale64.squircle(
            10,
            side:BorderSide(
              color:activeAction==action
                  ? Colors.white.withValues(alpha: 0.85)
                  : Colors.white.withValues(alpha: 0.24),
              width: activeAction==action ? 1.0 : 0.65,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child:InkWell(
            key:ValueKey(action==RoomAction.quality?'live-quality':'live-line'),
            onTap:pickersEnabled?()=>onAction(action):null,
            child:SizedBox(height:44,child:Padding(
              padding:const EdgeInsets.symmetric(horizontal:5),
              child:ExcludeSemantics(child:glyph ?
                Icon(fallback,color:Colors.white,size:20) :
                Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                  Flexible(child:Text(value,maxLines:1,overflow:TextOverflow.ellipsis,
                      style:_caption)),
                  if(arrow) const Icon(Icons.expand_more,color:Colors.white,size:16),
                ]))),
            ),
          ),
        ),
      ));
    });

  Widget _selectors({required bool pick,required bool overflowRefresh,required bool overflowChat,
      required bool overflowSettings,required bool overflowCompose}) =>
      LayoutBuilder(builder:(ctx,space) {
    final extra=overflowRefresh || overflowChat || overflowSettings || overflowCompose;
    if (mergedPicker!=null && !extra) return mergedPicker!;
    // Keep the split targets at least 44 logical pixels wide. A compact
    // menu also hosts any controls that do not fit beside the transport.
    if (extra || space.maxWidth<2*44+5) {
      final toggle=showChat?'隐藏弹幕':'显示弹幕';
      final title=[if (pick) ...[ClientWords.of(ctx,'画质与线路'),quality,line]
          else ClientWords.of(ctx,'更多操作'),
          if (overflowRefresh) ClientWords.of(ctx,'刷新'),
          if (overflowChat) ClientWords.of(ctx,toggle),
          if (overflowSettings) ClientWords.of(ctx,'弹幕设置'),
          if (overflowCompose) ClientWords.of(ctx,'发送本地弹幕')].join(' · ');
      final active=activeAction==RoomAction.quality || activeAction==RoomAction.lines;
      final resolution=_resolution.firstMatch(quality)?.group(0);
      final compact=pick && !extra && MediaQuery.textScalerOf(ctx).scale(13)<=26
          ? [quality,if(resolution!=null) resolution].where((text)=>
              text.isNotEmpty && _labelWidth(ctx,text)+26<=space.maxWidth).firstOrNull : null;
      return PopupMenuButton<RoomAction>(
        key:const ValueKey('live-compact-stream'),tooltip:title,enabled:pickersEnabled || extra,
        onOpened:onMenuOpen,onCanceled:onMenuCancel,onSelected:onAction,itemBuilder:(menu)=>[
          for (final choice in [
            if (pick) (RoomAction.quality,'画质',quality,AstraIcons.quality),
            if (pick) (RoomAction.lines,'线路',line,AstraIcons.line),
            if (overflowRefresh) (RoomAction.refresh,'刷新','',AstraIcons.refresh),
            if (overflowChat) (RoomAction.toggleChat,toggle,'',showChat?AstraIcons.danActive:AstraIcons.dan),
            if (overflowSettings) (RoomAction.chatSettings,'弹幕设置','',AstraIcons.tune),
            if (overflowCompose) (RoomAction.compose,'发送本地弹幕','',AstraIcons.sendActive),
          ]) PopupMenuItem<RoomAction>(value:choice.$1,
            enabled:pickersEnabled || choice.$1!=RoomAction.quality && choice.$1!=RoomAction.lines,
            child:Row(children:[
              Icon(choice.$4,size:20),const SizedBox(width:10),
              Flexible(child:Text(ClientWords.of(menu,choice.$2)+(choice.$3.isEmpty?'':' · '+choice.$3),
                  maxLines:2,overflow:TextOverflow.ellipsis)),
            ])),
        ],
        child:Container(height:44,alignment:Alignment.center,
          decoration:ShapeDecoration(
            color:active?const Color(0xD40C1018):const Color(0x9E0E121B),
            shape:SurfaceScale64.squircle(
              10,
              side:BorderSide(
                color:active
                    ? Colors.white.withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: 0.24),
                width: active ? 1.0 : 0.65,
              ),
            ),
          ),
          child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
            if (compact!=null)
              Flexible(child:Text(compact,style:_caption,maxLines:1,overflow:TextOverflow.ellipsis))
            else if (!pick) const Icon(Icons.more_horiz,size:22,color:Colors.white)
            else Icon(switch(activeAction) {
              RoomAction.lines=>AstraIcons.lineActive,
              RoomAction.quality=>AstraIcons.qualityActive,
              _=>AstraIcons.quality,
            },size:20,color:Colors.white),
            if (pick) const Icon(Icons.expand_more,size:16,color:Colors.white),
          ])),
      );
    }
    // Keep a full resolution and frame rate before spending space on a
    // long marketing label. The line still gets its own 44px target.
    final available=space.maxWidth-5;
    final short=quality.replaceFirst(_original,'');
    final resolution=_resolution.firstMatch(short)?.group(0);
    final lineWidth=_labelWidth(ctx,line);
    final lineReserve=(lineWidth+12).clamp(44.0,available-44).toDouble();
    var displayed=quality;
    var qualityWidth=_labelWidth(ctx,quality);
    for (final alternative in {short,if(resolution!=null) resolution}) {
      if (qualityWidth+12<=available-lineReserve) break;
      if (alternative==displayed) continue;
      displayed=alternative;
      qualityWidth=_labelWidth(ctx,displayed);
    }
    final qualityReserve=(qualityWidth+12).clamp(44.0,available-44).toDouble();
    // A label that needs an icon fallback should not starve the other
    // selector. When both fit, divide the spare room as evenly as possible.
    final half=available/2;
    final double width;
    if (qualityWidth+12>available-44) {
      width=lineWidth+12>available-44 ? half : (available-lineReserve).clamp(44.0,half).toDouble();
    } else if (qualityReserve+lineReserve>available) {
      width=qualityReserve;
    } else {
      width=half.clamp(qualityReserve,available-lineReserve).toDouble();
    }
    return Row(children:[
      SizedBox(width:width,child:picker('画质',displayed,RoomAction.quality,
          activeAction==RoomAction.quality?AstraIcons.qualityActive:AstraIcons.quality,qualityWidth)),
      const SizedBox(width:5),
      Expanded(child:picker('线路',line,RoomAction.lines,
          activeAction==RoomAction.lines?AstraIcons.lineActive:AstraIcons.line,lineWidth)),
    ]);
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(context,c) {
    final width=c.maxWidth;
    // Keep play and fullscreen at the edges even in a very narrow desktop
    // tile. Only a viewport smaller than three targets requires scrolling.
    const smallest=8.0+5+44*3;
    if(width<smallest) {
      return SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(width:smallest,
        child:LiveControlBar(quality:quality,line:line,paused:paused,full:full,
            activeAction:activeAction,showTranslateButton:showTranslateButton,translationActive:translationActive,translationTooltip:translationTooltip,
            onAction:onAction,showChat:showChat,showPickers:showPickers,pickersEnabled:pickersEnabled,mergedPicker:mergedPicker,onMenuOpen:onMenuOpen,onMenuCancel:onMenuCancel)));
    }
    final pick=showPickers || full;
    final quick=full && width>=650 && MediaQuery.textScalerOf(context).scale(14)<=21;
    final showAudio=width>=540;
    // Once a menu is needed it must have its own target. With the
    // selectors outside the video, never introduce a second stream picker.
    final settings=width>=smallest+44;
    final compose=full && width>=smallest+88;
    final minimum=pick ? smallest+44*(full?4:3) : 8.0+44*5;
    final showRefresh=width>=minimum;
    final toggle=width>=(pick ? minimum-44 : minimum);
    final menu=pick || !showRefresh;
    // Reserve all fixed hit targets and both selector labels first.
    final budget = 8 + 5 + 44 * (3 + (showRefresh?1:0) + (toggle?1:0) +
        (showAudio?1:0) + (full && !quick?1:0)) + (quick?132:0) + (pick?210:menu?44:0);
    final showCc = showTranslateButton && width >= budget + 44;
    return DecoratedBox(decoration:const BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,
        stops:[0.0,0.42,1.0],
        colors:[Colors.transparent,Color(0x52060910),Color(0xCC060910)])),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:4,vertical:4),child:Row(children:[
        control(context,paused?AstraIcons.play:AstraIcons.playActive,RoomAction.playPause,paused?'播放':'暂停'),
        if(showRefresh) control(context,activeAction==RoomAction.refresh
            ? AstraIcons.refreshActive : AstraIcons.refresh,RoomAction.refresh,'刷新'),
        if(toggle) control(context,showChat?AstraIcons.danActive:AstraIcons.dan,RoomAction.toggleChat,showChat?'隐藏弹幕':'显示弹幕'),
        if(settings) control(context,activeAction==RoomAction.chatSettings
            ? AstraIcons.tuneActive : AstraIcons.tune,RoomAction.chatSettings,'弹幕设置'),
              if (showCc)
                SizedBox.square(
                  dimension: 44,
                  child: GestureDetector(
                    onLongPress: () => onAction(RoomAction.translateMenu),
                    onSecondaryTap: () => onAction(RoomAction.translateMenu),
                    child: IconButton(
                      key: const ValueKey('live-translate-cc'),
                      tooltip: translationTooltip ?? ClientWords.of(context,'字幕翻译'),
                      onPressed: () => onAction(RoomAction.translate),
                      icon: StudioTranslateIcon(
                        StudioTranslateGlyph.translateCaption,
                        size: 24,
                        active: translationActive,
                        onVideo: true,
                      ),
                    ),
                  ),
                ),
        if(quick)
          Flexible(child:TextButton.icon(
            style:TextButton.styleFrom(foregroundColor:Colors.white,backgroundColor:Colors.black54),
            onPressed:()=>onAction(RoomAction.compose),icon:const Icon(AstraIcons.sendActive,size:18),
            label:const AstraText('发本地弹幕',maxLines:1,overflow:TextOverflow.ellipsis))),
        if(compose && !quick) control(context,AstraIcons.sendActive,RoomAction.compose,'发送本地弹幕'),
        if(showAudio) control(context,AstraIcons.soundActive,RoomAction.volume,'音量'),
        if(menu) Expanded(flex:2,child:Align(alignment:Alignment.centerRight,
          child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:264),
            child:Padding(padding:const EdgeInsets.only(left:5),child:_selectors(
                pick:pick,overflowRefresh:!showRefresh,overflowChat:!toggle,
                overflowSettings:!settings,overflowCompose:full && !compose)),
          ),
        )) else const Spacer(),
        control(context,full?AstraIcons.fullActive:AstraIcons.full,RoomAction.full,full?'收起全屏':'全屏'),
      ])));
  });
}

bool canSubmitLocalMessage(TextEditingValue value) =>
    value.text.trim().isNotEmpty &&
    (!value.composing.isValid || value.composing.isCollapsed);

/// A short, floating audience label stays visible while typing. Keep the
/// full instruction for screen readers, even when the chat is not empty.
class LocalMessageVisibility extends StatelessWidget {
  const LocalMessageVisibility({super.key});

  @override
  Widget build(BuildContext context) => Text(
    ClientWords.of(context,'仅自己可见'),
    semanticsLabel:ClientWords.of(context,'本地弹幕，仅自己可见'),
    softWrap:true,
  );
}

class LocalMessageBar extends StatefulWidget {
  const LocalMessageBar({super.key,required this.onSend,this.onTools,this.sendSlot,this.compactLabel=false})
      : _submit=null,initialDraft='',onDraftChanged=null,autofocus=false;

  /// The owner commits synchronously and returns a localized error on failure.
  /// A dismissed sheet may pass the draft on to the next layout of this room.
  const LocalMessageBar.checked({super.key,required String? Function(String) onSend,this.sendSlot,
      this.onTools,this.initialDraft='',this.onDraftChanged,this.autofocus=false,this.compactLabel=false})
      : _submit=onSend,onSend=onSend;

  final VoidCallback? onTools;
  final ValueChanged<String> onSend;
  final String? Function(String)? _submit;
  final String initialDraft;
  final ValueChanged<String>? onDraftChanged;
  final bool autofocus;
  @override
  State<LocalMessageBar> createState() => LocalMessageBarState();
  final Widget Function(Widget)? sendSlot;
  final bool compactLabel;
}

class LocalMessageBarState extends State<LocalMessageBar> {
  late final controller=TextEditingController.fromValue(TextEditingValue(
    text:widget.initialDraft,selection:TextSelection.collapsed(offset:widget.initialDraft.length)));
  final _inputFocus = FocusNode(debugLabel: 'Local comment');
  String? _problem;
  bool _sending=false;
  void insertPhrase(String text){
    if(!mounted||_sending)return;
    final selection=controller.selection;
    if(selection.isValid){
      controller.value=controller.value.replaced(TextRange(start:selection.start,end:selection.end),text);
      controller.selection=TextSelection.collapsed(offset:selection.start+text.length);
    }else{
      controller.value=TextEditingValue(text:controller.text+text,selection:TextSelection.collapsed(offset:controller.text.length+text.length));
    }
    widget.onDraftChanged?.call(controller.text);
  }
  void send() {
    if (_sending || !canSubmitLocalMessage(controller.value)) return;
    final value=controller.text.trim();
    final commit=widget._submit;
    _sending=true;
    try {
      if (commit==null) {
        widget.onSend(value);
      } else {
        final problem=commit(value);
        if (!mounted) return;
        if (problem!=null) {
          setState(()=>_problem=problem);
          _inputFocus.requestFocus();
          return;
        }
      }
      if (!mounted) return;
      controller.clear();
      widget.onDraftChanged?.call('');
      if (_problem!=null) setState(()=>_problem=null);
    } finally {
      _sending=false;
    }
  }

  @override
  void dispose() {
    _inputFocus.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope=Room64Scope.of(context);
    final p=scope?.plan;
    final tokens=PureLiveTokens64.of(context);
    final interaction=InteractionConfig64.of(context);
    final left=p!=null && p.options.containsKey('left')
        ? p.flag('left')
        : (p?.flag('left')==true || interaction.leftHandArc);
    final embedded=scope!=null;
    final sendButton=ValueListenableBuilder<TextEditingValue>(

          valueListenable: controller,
          builder: (context, value, _) {
            final ready = canSubmitLocalMessage(value);
            return IconButton.filled(
              key: const ValueKey('local-composer-send'),
              tooltip: ClientWords.of(context, '发送本地弹幕'),
              style: IconButton.styleFrom(
                fixedSize: const Size.square(42),
                minimumSize: const Size.square(42),
                visualDensity: VisualDensity.standard,
                tapTargetSize: MaterialTapTargetSize.padded,
                backgroundColor: tokens.accent,
                foregroundColor: tokens.onAccent,
                disabledBackgroundColor: embedded
                    ? tokens.accentSoft
                    : Color.alphaBlend(
                        tokens.accent.withValues(alpha: .72),
                        tokens.surface,
                      ),
                disabledForegroundColor: embedded
                    ? tokens.onAccentSoft
                    : tokens.onAccent,
                iconSize:p?.flag('sendCompact')==true?18:22,
              ),
              onPressed: ready ? () {
                Haptics64.tick(context);
                send();
              } : null,
              icon: Icon(ready || embedded ? AstraIcons.sendActive : AstraIcons.send),
            );
          },
        );
    final input= Expanded(
          child: TextField(
            controller: controller,
            focusNode: _inputFocus,
            autofocus:widget.autofocus,
            textInputAction: TextInputAction.send,
            onChanged:(text) {
              widget.onDraftChanged?.call(text);
              if (_problem!=null) setState(()=>_problem=null);
            },
            onSubmitted: (_) => send(),
            maxLength: 120,
            decoration: InputDecoration(
              counterText: '',
              isDense: true,
              errorText:_problem,
              errorMaxLines:2,
              filled: true,
              fillColor: embedded?tokens.surfaceSecondary:tokens.surface,
              prefixIconColor: tokens.accent,
              contentPadding: const EdgeInsets.symmetric(horizontal:16,vertical:12),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(
                  color: embedded
                      ? tokens.hairline.withValues(alpha: tokens.isOled ? .9 : .55)
                      : tokens.hairline,
                  width: tokens.borderWidth,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
                borderSide: BorderSide(color: tokens.accent, width: 1.4),
              ),
              label: ListenableBuilder(
                listenable: Listenable.merge([_inputFocus, controller]),
                builder: (ctx, _) {
                  if (widget.compactLabel || _inputFocus.hasFocus || controller.text.isNotEmpty ||
                      MediaQuery.textScalerOf(ctx).scale(14) > 17) {
                    return const LocalMessageVisibility();
                  }
                  return LayoutBuilder(builder: (context, constraints) {
                    final text = ClientWords.of(context, '本地弹幕，仅自己可见');
                    final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant);
                    if (!_fitsLine(context, text, style, constraints.maxWidth)) {
                      return const LocalMessageVisibility();
                    }
                    return Text(text, maxLines: 1, style: style);
                  });
                },
              ),
              prefixIcon:embedded ? p!.rows[6].length==1&&p.rows[6].first=='style'&&!p.flag('toolsRight')?scope.lane(6,width:48):null : widget.onTools==null
                  ? const Icon(AstraIcons.localTools,size:19)
                  : IconButton(tooltip:ClientWords.of(context,'本地互动'),onPressed:widget.onTools,icon:const Icon(AstraIcons.localTools,size:20)),
              suffixIcon:embedded && p!.rows[6].length==1&&p.rows[6].first=='style'&&p.flag('toolsRight')?scope.lane(6,width:48):null,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
          ),
        );
    final row=Row(textDirection:left?TextDirection.rtl:TextDirection.ltr,children:[
      input, const SizedBox(width:9), widget.sendSlot?.call(sendButton)??scope?.field('send',sendButton)??sendButton,
    ]);
    final content=Padding(padding:const EdgeInsets.fromLTRB(12,6,12,8),child:row);
    if(!embedded)return content;
    final extra=p!.rows[6].where((t)=>t!='style');
    return scope.target(6,Column(mainAxisSize:MainAxisSize.min,children:[
       if(extra.isNotEmpty)DecoratedBox(
         decoration: BoxDecoration(
           color: tokens.surfaceSecondary,
           border: Border(
             bottom: BorderSide(color: tokens.hairline, width: tokens.borderWidth),
           ),
         ),
         child: LayoutBuilder(builder:(ctx,b)=>Align(
           alignment:p.flag('toolsRight')?Alignment.centerRight:Alignment.centerLeft,
           child:scope.lane(6,width:math.min(b.maxWidth,p.rows[6].length*48.0)),
         )),
       ),
       content,
    ]));
  }
}
