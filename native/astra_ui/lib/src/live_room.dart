import 'translation_tokens.dart';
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
            child: const AstraText('查看回放'),
          ),
        bookmark(),
        icon(AstraIcons.roomMenu, RoomAction.more, '房间菜单', overlay: false),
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
        if (full && landscape && indicators != null) ...[
          const SizedBox(width: 8),
          Flexible(child: indicators!),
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
              AstraIcons.prefs,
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
      SizedBox.square(
        dimension: 44,
        child: IconButton(
          tooltip:ClientWords.of(context,hint),
          icon: Icon(icon, color: Colors.white, size: 22),
          onPressed: () => onAction(action),
        ),
      );
  static const _caption=TextStyle(color:Colors.white,fontSize:13,fontWeight:FontWeight.w600);
  static final _resolution=RegExp(r'(?:\d{3,4}[pPiI](?:\s?\d{2,3})?|[248][kK])');
  static final _original=RegExp(r'^原画\s*(?=\d)');
  Widget picker(String label,String value,RoomAction action,IconData fallback) =>
    LayoutBuilder(builder:(context,box) {
      final title=ClientWords.of(context,label)+' · '+(action==RoomAction.quality?quality:line);
      final scale=MediaQuery.textScalerOf(context).scale(13);
      final glyph=box.maxWidth<54 || box.maxWidth<scale*3+10 || scale>26;
      return Tooltip(message:title,child:Semantics(
        label:title,button:true,enabled:pickersEnabled,expanded:activeAction==action,
        child:Material(
          color:activeAction==action?Colors.black87:Colors.black45,
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(10),
              side:BorderSide(color:activeAction==action?Colors.white:Colors.white30)),
          child:InkWell(
            key:ValueKey(action==RoomAction.quality?'live-quality':'live-line'),
            borderRadius:BorderRadius.circular(10),
            onTap:pickersEnabled?()=>onAction(action):null,
            child:SizedBox(height:44,child:Padding(
              padding:const EdgeInsets.symmetric(horizontal:5),
              child:ExcludeSemantics(child:glyph ?
                Icon(fallback,color:Colors.white,size:20) :
                Row(mainAxisAlignment:MainAxisAlignment.center,children:[
                  Flexible(child:Text(value,maxLines:1,overflow:TextOverflow.ellipsis,
                      style:_caption)),
                  if(box.maxWidth>=106) const Icon(Icons.expand_more,color:Colors.white,size:16),
                ]))),
            ),
          ),
        ),
      ));
    });

  Widget _selectors({required bool overflowRefresh,required bool overflowChat}) =>
      LayoutBuilder(builder:(ctx,space) {
    final extra=overflowRefresh || overflowChat;
    if (mergedPicker!=null && !extra) return mergedPicker!;
    // Do not shrink the two tap targets below 44 logical pixels. In a
    // narrow full-screen player the extra send action has its own slot.
    if (extra || space.maxWidth<2*44+5) {
      final toggle=showChat?'隐藏弹幕':'显示弹幕';
      final title=[ClientWords.of(ctx,'画质与线路'),quality,line,
          if (overflowRefresh) ClientWords.of(ctx,'刷新'),
          if (overflowChat) ClientWords.of(ctx,toggle)].join(' · ');
      final active=activeAction==RoomAction.quality || activeAction==RoomAction.lines;
      return PopupMenuButton<RoomAction>(
        key:const ValueKey('live-compact-stream'),tooltip:title,enabled:pickersEnabled || extra,
        onOpened:onMenuOpen,onCanceled:onMenuCancel,onSelected:onAction,itemBuilder:(menu)=>[
          for (final choice in [
            (RoomAction.quality,'画质',quality,AstraIcons.quality),
            (RoomAction.lines,'线路',line,AstraIcons.line),
            if (overflowRefresh) (RoomAction.refresh,'刷新','',AstraIcons.refresh),
            if (overflowChat) (RoomAction.toggleChat,toggle,'',showChat?AstraIcons.danActive:AstraIcons.dan),
          ]) PopupMenuItem<RoomAction>(value:choice.$1,
            enabled:pickersEnabled || choice.$1==RoomAction.refresh || choice.$1==RoomAction.toggleChat,
            child:Row(children:[
              Icon(choice.$4,size:20),const SizedBox(width:10),
              Flexible(child:Text(ClientWords.of(menu,choice.$2)+(choice.$3.isEmpty?'':' · '+choice.$3),
                  maxLines:2,overflow:TextOverflow.ellipsis)),
            ])),
        ],
        child:Container(height:44,alignment:Alignment.center,
          decoration:BoxDecoration(color:active?Colors.black87:Colors.black45,
            borderRadius:BorderRadius.circular(10),border:Border.all(color:active?Colors.white:Colors.white30)),
          child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
            Icon(switch(activeAction) {
              RoomAction.lines=>AstraIcons.lineActive,
              RoomAction.quality=>AstraIcons.qualityActive,
              _=>AstraIcons.quality,
            },size:20,color:Colors.white),
            const Icon(Icons.expand_more,size:16,color:Colors.white),
          ])),
      );
    }
    // Keep a full resolution and frame rate before spending space on a
    // long marketing label. The line still gets its own 44px target.
    final available=space.maxWidth-5;
    final short=space.maxWidth<145?quality.replaceFirst(_original,''):quality;
    final resolution=_resolution.firstMatch(short)?.group(0);
    final scale=MediaQuery.textScalerOf(ctx);
    var displayed=short;
    var width=available/2;
    if (resolution!=null && scale.scale(13)<=26) {
      final painter=TextPainter(
          text:TextSpan(text:resolution,style:DefaultTextStyle.of(ctx).style.merge(_caption)),
          textDirection:Directionality.of(ctx),textScaler:scale,maxLines:1)..layout();
      final requiredWidth=painter.width.ceilToDouble()+12;
      painter.dispose();
      if (requiredWidth>width || width<106 && short!=resolution) {
        displayed=resolution;
        width=requiredWidth.clamp(width,available-44).toDouble();
      }
    }
    return Row(children:[
      SizedBox(width:width,child:picker('画质',displayed,RoomAction.quality,
          activeAction==RoomAction.quality?AstraIcons.qualityActive:AstraIcons.quality)),
      const SizedBox(width:5),
      Expanded(child:picker('线路',line,RoomAction.lines,
          activeAction==RoomAction.lines?AstraIcons.lineActive:AstraIcons.line)),
    ]);
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder:(context,c) {
    final width=c.maxWidth;
    if(width<240) {
      return SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(width:240,
        child:LiveControlBar(quality:quality,line:line,paused:paused,full:full,
            activeAction:activeAction,showTranslateButton:showTranslateButton,translationActive:translationActive,translationTooltip:translationTooltip,
            onAction:onAction,showChat:showChat,showPickers:showPickers,pickersEnabled:pickersEnabled,mergedPicker:mergedPicker,onMenuOpen:onMenuOpen,onMenuCancel:onMenuCancel)));
    }
    final pick=showPickers || full;
    final quick=full && width>=650 && MediaQuery.textScalerOf(context).scale(14)<=21;
    final showAudio=width>=540;
    // Four fixed controls, plus local compose in full screen. Only fold
    // actions into the menu when the last target would fall below 44px.
    final minimum=8+5+44*(full?7:6);
    final showRefresh=!pick || width>=minimum;
    final toggle=!pick || width>=minimum-44;
    // Reserve all fixed hit targets and both selector labels first.
    final budget = 8 + 5 + 44 * (3 + (showRefresh?1:0) + (toggle?1:0) +
        (showAudio?1:0) + (full && !quick?1:0)) + (quick?132:0) + (pick?210:0);
    final showCc = showTranslateButton && width >= budget + 44;
    return DecoratedBox(decoration:const BoxDecoration(gradient:LinearGradient(
        begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[Colors.transparent,Colors.black87])),
      child:Padding(padding:const EdgeInsets.symmetric(horizontal:4,vertical:4),child:Row(children:[
        control(context,paused?AstraIcons.play:AstraIcons.playActive,RoomAction.playPause,paused?'播放':'暂停'),
        if(showRefresh) control(context,activeAction==RoomAction.refresh
            ? AstraIcons.refreshActive : AstraIcons.refresh,RoomAction.refresh,'刷新'),
        if(toggle) control(context,showChat?AstraIcons.danActive:AstraIcons.dan,RoomAction.toggleChat,showChat?'隐藏弹幕':'显示弹幕'),
        control(context,activeAction==RoomAction.chatSettings
            ? AstraIcons.tuneActive : AstraIcons.tune,RoomAction.chatSettings,'弹幕设置'),
              if (showCc)
                SizedBox.square(
                  dimension: 44,
                  child: GestureDetector(
                    onLongPress: () => onAction(RoomAction.translateMenu),
                    onSecondaryTap: () => onAction(RoomAction.translateMenu),
                    child: IconButton(
                      key: const ValueKey('live-translate-cc'),
                      tooltip: translationTooltip ?? '字幕翻译',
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
        if(full && !quick) control(context,AstraIcons.sendActive,RoomAction.compose,'发送本地弹幕'),
        if(showAudio) control(context,AstraIcons.soundActive,RoomAction.volume,'音量'),
        if(pick) Expanded(flex:2,child:Align(alignment:Alignment.centerRight,
          child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:264),
            child:Padding(padding:const EdgeInsets.only(left:5),child:_selectors(
                overflowRefresh:!showRefresh,overflowChat:!toggle)),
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
  const LocalMessageBar({super.key,required this.onSend,this.onTools})
      : _submit=null,initialDraft='',onDraftChanged=null,autofocus=false;

  /// The owner commits synchronously and returns a localized error on failure.
  /// A dismissed sheet may pass the draft on to the next layout of this room.
  const LocalMessageBar.checked({super.key,required String? Function(String) onSend,
      this.onTools,this.initialDraft='',this.onDraftChanged,this.autofocus=false})
      : _submit=onSend,onSend=onSend;

  final VoidCallback? onTools;
  final ValueChanged<String> onSend;
  final String? Function(String)? _submit;
  final String initialDraft;
  final ValueChanged<String>? onDraftChanged;
  final bool autofocus;
  @override
  State<LocalMessageBar> createState() => _LocalMessageBarState();
}

class _LocalMessageBarState extends State<LocalMessageBar> {
  late final controller=TextEditingController.fromValue(TextEditingValue(
    text:widget.initialDraft,selection:TextSelection.collapsed(offset:widget.initialDraft.length)));
  final _inputFocus = FocusNode(debugLabel: 'Local comment');
  String? _problem;
  bool _sending=false;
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
    child: Row(
      children: [
        Expanded(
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
              label:const LocalMessageVisibility(),
              prefixIcon: widget.onTools == null
                  ? const Icon(AstraIcons.localTools, size:19)
                  : ListenableBuilder(listenable:_inputFocus, builder:(ctx,_) =>
                      IconButton(tooltip:ClientWords.of(ctx,'本地互动'),onPressed:widget.onTools,
                        icon:Icon(_inputFocus.hasFocus?AstraIcons.localToolsActive:AstraIcons.localTools,size:20))),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (context, value, _) {
            final ready = canSubmitLocalMessage(value);
            return IconButton.filled(
              tooltip: ClientWords.of(context, '发送本地弹幕'),
              style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: ready ? send : null,
              icon: Icon(ready ? AstraIcons.sendActive : AstraIcons.send),
            );
          },
        ),
      ],
    ),
  );
}
