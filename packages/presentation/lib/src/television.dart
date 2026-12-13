part of '../astra_presentation.dart';

const _layoutNames = {'auto':'自动识别','phone':'手机','tv':'电视'};
const _tvInk = Color(0xfff3f6ff);
const _tvSoft = Color(0xffb8c3d8);
const _tvPanel = Color(0xff1c2331);
Color _tvActiveColor(BuildContext context) {
  final seed=HSLColor.fromColor(Theme.of(context).colorScheme.primary);
  return seed.withLightness(.30).withSaturation(seed.saturation.clamp(.30,.72).toDouble()).toColor();
}

/// One label style for all settings levels. Selection and focus are independent.
class _TvRow extends StatefulWidget {
  const _TvRow(
    this.label,
    this.act, {
    super.key,
    this.icon,
    this.compact = false,
    this.held,
    this.leading,
    this.value,
    this.autofocus = false,
    this.selected = false,
    this.toggled,
    this.focus,
  });
  final String label;
  final IconData? icon;
  final bool compact;
  final Widget? leading;
  final String? value;
  final bool autofocus, selected;
  final bool? toggled;
  final VoidCallback act;
  final VoidCallback? held;
  final FocusNode? focus;
  @override
  State<_TvRow> createState() => _TvRowState();
}

class _TvRowState extends State<_TvRow> {
  bool focused = false;
  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    final text=(theme.listTileTheme.titleTextStyle??theme.textTheme.titleMedium??const TextStyle())
        .copyWith(color:_tvInk);
    final secondary=text.copyWith(color:_tvSoft,fontWeight:FontWeight.w400);
    final measured=MediaQuery.textScalerOf(context).scale(text.fontSize??19);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
      child: AstraFocusScale(focused,child:Semantics(toggled:widget.toggled,child:Focus(
        skipTraversal:true,canRequestFocus:false,onKeyEvent:(_,event) {
          if(widget.toggled!=null && event is KeyRepeatEvent &&
              const {LogicalKeyboardKey.select,LogicalKeyboardKey.enter,
                LogicalKeyboardKey.numpadEnter,LogicalKeyboardKey.space}.contains(event.logicalKey)) {
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },child:Material(
        clipBehavior: Clip.antiAlias,
        borderOnForeground:true,
        color: focused || widget.selected ? _tvActiveColor(context) : _tvPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: focused ? _tvInk : Colors.transparent,
            width: 2.5,strokeAlign:BorderSide.strokeAlignInside,
          ),
        ),
        child: InkWell(
          borderRadius:BorderRadius.circular(10),
          onTap: widget.act,
          onLongPress:widget.held,
          focusNode: widget.focus,
          autofocus: widget.autofocus,
          onFocusChange: (v) {
            setState(() => focused = v);
            if (v) WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && focused) Scrollable.ensureVisible(context,alignment:.5);
            });
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight:widget.compact ? 48 : 58),
            child: widget.compact ? Tooltip(message:widget.label,child:Center(
              child:Icon(widget.icon,size:23,color:_tvInk,semanticLabel:widget.label))) : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
              child: LayoutBuilder(builder:(ctx,box) {
                final hasValue=widget.toggled==null && widget.value!=null;
                final stacked=hasValue && box.maxWidth<measured*23;
                final label=Text(widget.label,style:text,maxLines:2,overflow:TextOverflow.ellipsis);
                final value=hasValue?Text(widget.value!,style:secondary,
                    textAlign:stacked?TextAlign.start:TextAlign.end,
                    maxLines:stacked?2:1,overflow:TextOverflow.ellipsis):null;
                return Row(children:[
                  if (widget.leading!=null) ...[widget.leading!,const SizedBox(width:10)],
                  if (widget.icon!=null && box.maxWidth>=measured*6) ...[
                    Icon(widget.icon,size:21,color:_tvInk),
                    const SizedBox(width:12),
                  ],
                  Expanded(flex:3,child:stacked?Column(
                    crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,
                    children:[label,const SizedBox(height:4),value!]):label),
                  if (widget.toggled!=null) ...[
                    const SizedBox(width:8),
                    Icon(widget.toggled!?Icons.toggle_on:Icons.toggle_off,
                        size:32,color:widget.toggled!?_tvInk:_tvSoft),
                  ] else if (value!=null && !stacked) ...[
                    const SizedBox(width:12),Expanded(flex:2,child:value),
                  ],
                ]);
              }),
            ),
          ),
        ),
      )))),
    );
  }
}

class _TvAppearance extends InheritedWidget {
  const _TvAppearance(this.s,this.scene,this.physical,Widget child):super(child:child);
  final Services s;
  final WallpaperScene? scene;
  final bool physical;
  @override
  bool updateShouldNotify(_TvAppearance old)=>old.scene!=scene || physical!=old.physical;
}

class _TvLayout extends StatelessWidget {
  const _TvLayout(this.title,this.body);
  final String title;
  final Widget body;
  @override
  Widget build(BuildContext context) {
    final style=context.dependOnInheritedWidgetOfExactType<_TvAppearance>();
    final scene=style?.scene;
    final palette=Theme.of(context).colorScheme;
    final compact=MediaQuery.sizeOf(context).width<700;
    final short=MediaQuery.sizeOf(context).height<410;
    final text=palette.onSurface;
    return Scaffold(backgroundColor:palette.surface,body:Stack(fit:StackFit.expand,children:[
      if (scene!=null) _WallpaperLayer(style!.s,scene),
      SafeArea(child:Padding(
        padding:EdgeInsets.symmetric(horizontal:compact?10:38,vertical:short?5:12),
        child:Column(children:[
          Row(children:[
            if (style?.physical!=true) ExcludeFocus(child:BackButton(color:text)),
            Expanded(child:Text(title,maxLines:1,overflow:TextOverflow.ellipsis,
              style:TextStyle(color:text,fontSize:compact?20:26,fontWeight:FontWeight.bold))),
            const SizedBox(width:12),
            Text(MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.now(),
                alwaysUse24HourFormat:true),style:TextStyle(color:text,fontSize:17)),
          ]),
          SizedBox(height:short?4:12),
          Expanded(child:body),
          if (!short) Padding(padding:const EdgeInsets.only(top:12),
            child:Text('方向键移动      确认打开或切换      返回上一级',
              maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:text,fontSize:15))),
        ]))),
    ]));
  }
}

/// One settings route. Only the navigator handles Back, including after a choice.
class _TvSettings extends StatefulWidget {
  const _TvSettings(this.services,this.work,this.timer,this.pickTheme,this.onUpdate);
  final FollowWork work;
  final Future<void> Function(BuildContext) pickTheme;
  final _ExitCountdown timer;
  final Services services;
  final VoidCallback onUpdate;
  @override
  State<_TvSettings> createState() => _TvSettingsState();
}

class _TvSettingsState extends State<_TvSettings> {
  Services get s => widget.services;
  Library get store => s.library;
  final groups = const [
    (Icons.grid_view_rounded, '外观与界面'),
    (Icons.push_pin_outlined, '导航与平台'),
    (Icons.play_circle_outline, '播放与声音'),
    (Icons.subtitles_outlined, '弹幕设置'),
    (Icons.sync, '备份与同步'),
    (Icons.info_outline, '系统与诊断'),
  ];
  final first = FocusNode();
  final rail = List.generate(6, (_) => FocusNode());
  int selected = 0;
  @override
  void dispose() {
    first.dispose();
    for (final n in rail) {
      n.dispose();
    }
    super.dispose();
  }

  void changed() {
    if (!mounted) return;
    setState(() {});
    widget.onUpdate();
  }

  Future<void> choose(
    String title,
    List<(String, String)> options,
    String key,
    String initial,
  ) async {
    final current = store.preference(key) as String? ?? initial;
    if (key == 'defaultSource') {
      final sites = _SiteOrder(s).visible.where((site) => options.any((o) => o.$1 == site.id)).toList();
      final choice = await _tvSources(context,sites,current,title:title);
      if (choice != null && mounted) {
        store.setPreference(key,choice);
        changed();
      }
      return;
    }
    final selectedIndex=options.indexWhere((entry)=>entry.$1==current);
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xff151b28),
        child: SizedBox(
          width: 570,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                    color: _tvInk,
                  ),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final option in options)
                        _TvRow(
                          option.$2,
                          () => Navigator.pop(ctx, option.$1),
                          selected: current == option.$1,
                          autofocus: options[selectedIndex<0?0:selectedIndex] == option,

                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (choice != null && mounted) {
      store.setPreference(key, choice);
      changed();
    }
  }

  Widget toggle(String key, String label, bool fallback, {bool top = false}) {
    final checked = store.preference(key) as bool? ?? fallback;
    return _TvRow(
      ClientWords.of(context,label),
      () {
        store.setPreference(key, !checked);
        if (const {'hardware','useHardStopOnExit','tvNativeSurfaceView'}.contains(key)) s.discardStandby();
        changed();
      },
      value: checked ? '开' : '关',toggled:checked,
      focus: top ? first : null,
    );
  }

  int get _scale=>(_metric(store,'textScaleFactor')*100).round();
  String _scalePercent()=>_scale.toString()+'%';

  Future<void> _readingSize() async {
    final current=_scale;
    final options={for (int i=50;i<=200;i+=5) i,current}.toList()..sort();
    final answer=await _systemChoice(context,true,'文字大小',
      [for (final n in options) n.toString()+'%'+(n==100?' · 默认':'')],
      selected:options.indexOf(current),info:'跟随系统无障碍缩放，调整后同时用于所有菜单。');
    if (!mounted || answer==null || current==options[answer]) return;
    store.setPreference('textScaleFactor',options[answer]/100);
    changed();
  }

  bool _iconsOnly(BuildContext context) {
    final size=MediaQuery.sizeOf(context);
    final label=Theme.of(context).listTileTheme.titleTextStyle?.fontSize??19;
    return size.width<700 || size.width*.235<MediaQuery.textScalerOf(context).scale(label)*6.2+53;
  }

  List<Widget> lines() {
    switch (selected) {
      case 0:
        return [
          _TvRow(ClientWords.of(context,'界面模式'),() async {
            await choose('界面模式',[for (final entry in _layoutNames.entries) (entry.key,entry.value)],
              'uiMode',store.interfaceChoice);
            if (mounted && !s.televisionLayout) Navigator.pop(context);
          },value:_layoutNames[store.interfaceChoice],focus:first),
          _TvRow(ClientWords.of(context,'语言'),() async {
            if (await _chooseLanguage(context,store,true)) changed();
          },value:_currentLanguage(context,store)),
          _TvRow(ClientWords.of(context,'主题模式'),()=>choose('主题模式',
              [for(final pair in _modes.entries) (pair.key,pair.value)],
              'themeMode',_themeChoice(store)),value:_modes[_themeChoice(store)]),
          _TvRow(ClientWords.of(context,'主题色'),() async {
            await widget.pickTheme(context);
            if (mounted) changed();
          },leading:Icon(Icons.circle,color:Theme.of(context).colorScheme.primary),
            value:store.preference('enableDynamicTheme')==true?'跟随系统':
              '#'+_tint(store.preference('themeColorSwitch'),const Color(0xff2e6fe0))
                  .toARGB32().toRadixString(16).substring(2).toUpperCase()),
          _TvRow('文字大小',_readingSize,value:_scalePercent(),icon:Icons.format_size),
          toggle('pureBlackTheme','深色模式使用纯黑背景',false),
          toggle('showSplashPage','显示启动画面',true),
          _TvRow('加载样式',() async { if (await _activityPicker(context,s)) changed(); },
            value:AstraActivityStyle.labels[AstraActivityStyle.resolve(store.preference('loadingStyle'))]),
          if (_displayRateFor(s).enabled) ...[
            _rateMode(context,s,true,changed),
            _matchRate(context,s,true,changed),
          ],
          toggle('tvFocusZoom','聚焦时放大',true),
          toggle('tvMenuAlwaysExpanded','侧栏始终展开',false),
          toggle('enableMultiView','显示多画面入口',true),
          _TvRow('导航显示',()=>Navigator.push(context,MaterialPageRoute<void>(
            builder:(_)=>_TvRailEditor(s,changed))),icon:Icons.view_sidebar_outlined),
          _TvRow(ClientWords.of(context,'背景设置'), () async {
            final saved=await Navigator.push<bool>(context,MaterialPageRoute(
                builder:(_)=>_BackgroundPage(s)));
            if(saved==true) changed();
          }),
          _TvRow('房间卡片',() async {if (await _editCards(context,s)) changed();},
            icon:Icons.grid_view),
        ];
      case 1:
        final order=_SiteOrder(s);
        final catalog=order.visible;
        final key=order.preferred;
        return [
          _TvRow(
            '首选直播平台',
            () => choose(
              '首选直播平台',
              [for (final row in catalog) (row.id, row.title)],
              'defaultSource',
              'bilibili',
            ),
            focus: first,
            value:
                catalog.where((e) => e.id == key).firstOrNull?.title ?? '选择平台',
          ),
          _TvRow('平台显示与排序',() async {
            await _platformList(context,s);
            changed();
          },value:catalog.length.toString()+' 个平台'),
          toggle('showUnplayableInDiscover','显示受限和轮播房间',false),
          _TvRow(ClientWords.of(context,'观看数据与排行口径'),()=>_audienceOptions(context,s,changed)),
          _TvRow(ClientWords.of(context,'Twitch 语言筛选'),()=>_twitchFilter(context,store,changed,tv:true),
              value:_languageCaption(store)),
          _TvRow(ClientWords.of(context,'平台账号'),() => s.manageAccounts(context),icon:Icons.manage_accounts_outlined),
          _TvRow(ClientWords.of(context,'IPTV 设置'), () async {
            await s.manageTv(context);
            changed();
          }),
          toggle('detectClipboardRooms', '识别剪贴板直播链接', false),
          if (s.recorder.owner) _ExitControl(widget.timer,tv:true,
              homeOnly:s.desktop==null && s.operatingSystem!='android'),
        ];
      case 2:
        return [
          toggle('hardware', '优先硬件解码', true, top: true),
          toggle('useHardStopOnExit','退出直播间时彻底释放播放器',false),
          toggle('bilibiliPreferRaw','B 站优先平台提供的原画源',false),
          _TvRow('播放信息显示',()=>_hudOptions(context,s)),
          ..._playbackMemory(context,store,true,changed),
          _fitControl(context,store,true,(_)=>changed()),
          toggle('globalVolumeMute','进房静音',false),
          _TvRow('全局音量增益',() async {
            const steps=[0,3,6,9,12];
            final index=await _systemChoice(context,true,'全局音量增益',
                [for(final db in steps) _decibels(db)],info:'独立设置过增益的房间不受影响。');
            if(!mounted || index==null) return;
            store.setPreference('volumeBoostDb',steps[index]);
            changed();
          },value:_decibels(RoomAudio(store).globalTrim)),
          toggle('livePlayRewind','直播回退（下次进房生效）',false),
          if(s.diskRewind && store.preference('livePlayRewind')==true)
            _TvRow('单场缓存预算',() async {
              await _rewindLimit(context,s);
              changed();
            },value:(store.preference('livePlayRewindMiB')??1024).toString()+' MiB'),
          if (s.television)
            toggle('tvNativeSurfaceView', '原生视频输出（下次进房生效）', false),
          toggle('keepOn', '播放时保持屏幕常亮', true),
          toggle('autoRecover', '播放失败时自动恢复', true),
          _TvRow(
            '优先视频编码',
            () => choose(
              '优先视频编码',
              [for (final e in videoCodecs.entries) (e.key, e.value)],
              'preferredVideoCodec',
              store.playbackCodec,
            ),
            value:videoCodecs[store.playbackCodec]!,
          ),
          toggle('mirror', '默认水平镜像', false),
          toggle('detailedLines', '显示详细线路信息', false),
          if(s.alerts!=null)
            _TvRow(ClientWords.of(context,'开播提醒'),()=>Navigator.push(context,MaterialPageRoute<void>(
                builder:(_)=>_AlertsPage(s))),icon:Icons.notifications_active_outlined),
          if(store is TagLibrary) _TvRow('标签管理',()=>_manageLabels(context,s,widget.work),icon:Icons.label_outline),
          _TvRow('观看计划',() => _watchPlans(context,s),icon:Icons.event_available_outlined),
          _TvRow('自动换台与轮播',() async {
            await _autoSettings(context,s);
            if (mounted) changed();
          },icon:Icons.switch_video_outlined),
          _TvRow(ClientWords.of(context,'本地互动'),() => _localTools(context,s),icon:Icons.auto_awesome_outlined),
          _TvRow(ClientWords.of(context,'弹幕屏蔽'),() => Navigator.push(context,MaterialPageRoute<void>(
            builder:(_) => _Shield(s))),icon:Icons.shield_outlined),
        ];
      case 3:
        final controls=_chatControls(context,store,changed,tv:true,initial:first);
        return [
          controls.first,
          _TvRow(ClientWords.of(context,'弹幕渲染'),() async {
            await Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>_TvChatDrawing(s)));
            if (mounted) changed();
          },icon:Icons.tune),
          ..._renderOptions(context,s,changed,tv:true),
          ...controls.skip(1),
          ..._giftRows(context,store,changed,tv:true),
          _TvRow('弹幕样式模板',() async {
            if (await _chooseLook(context,s)) changed();
          }),
          _TvRow(ClientWords.of(context,'弹幕屏蔽'),()=>Navigator.push(context,MaterialPageRoute<void>(
            builder:(_)=>_Shield(s))),icon:Icons.shield_outlined),
          toggle('youtubeShowAllChat','YouTube 显示全部聊天',false),
        ];
      case 4:
        return [
          _TvRow('播放遥控',() => s.showRemote(context),icon:Icons.settings_remote_outlined,focus:first),
          _TvRow('批量管理关注',() async {
            if(await _organize(context,s) && mounted) changed();
          },icon:Icons.playlist_add_check),
          _TvRow('导入与备份', () async {
            await s.transfer(context);
            changed();
          }),
        ];
      default:
        return [
          _TvRow(ClientWords.of(context,'在线更新'),()=>_versions(context,s),focus:first,icon:Icons.system_update_alt),
          _TvRow(ClientWords.of(context,'版本历史'),()=>_versions(context,s,history:true),icon:Icons.history),
          if (s.covers is ManagedCovers)
            _TvRow('图片缓存与刷新',()=>_cachePage(context,s,changed),icon:Icons.storage),
          if (store is WatchJournal)
            _TvRow('观看历史上限',() async {
              if (await _historyCapacity(context,s) && mounted) changed();
            },value:_historyLimitLabel(store),icon:Icons.history),
          _TvRow('网络与代理',()=>_networkSettings(context,s),icon:Icons.dns_outlined),
          _TvRow(ClientWords.of(context,'日志管理'),()=>_diagnostics(context,s),icon:Icons.receipt_long_outlined),
          _TvRow(ClientWords.of(context,'本地配置预览'),()=>_diagnostics(context,s,config:true),icon:Icons.data_object),
          _TvRow(
            '关于 PureLive',
            () => showAboutDialog(
              context: context,
              applicationName: 'PureLive Astra',
              applicationVersion: '6.3.0-dev.1',
            ),
            value: '6.3.0 开发版',
          ),
        ];
    }
  }

  void _chooseGroup(int index) {
    setState(() => selected=index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && selected == index && first.context != null) {
        first.requestFocus();
        Scrollable.ensureVisible(first.context!,alignment:0);
      }
    });
  }

  @override
  Widget build(BuildContext context) => _TvLayout(
    ClientWords.of(context,selected == 0 ? '设置' : groups[selected].$2),
    Row(
      children: [
        SizedBox(
          width:_iconsOnly(context)?64:MediaQuery.sizeOf(context).width*.235,
          child: Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,e) {
            final i = rail.indexWhere((node) => node.hasFocus);
            if (i < 0 || e is KeyUpEvent) return KeyEventResult.ignored;
            if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
              if (e is KeyDownEvent) _chooseGroup(i);
              return KeyEventResult.handled;
            }
            if (e.logicalKey == LogicalKeyboardKey.arrowUp && i == 0 ||
                e.logicalKey == LogicalKeyboardKey.arrowDown && i == rail.length-1) return KeyEventResult.handled;
            return KeyEventResult.ignored;
          },child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            for (final e in groups.indexed)
              _TvRow(ClientWords.of(context,e.$2.$2),() => _chooseGroup(e.$1),icon:e.$2.$1,
                compact:_iconsOnly(context),
                selected:selected == e.$1,autofocus:e.$1 == 0,focus:rail[e.$1]),
          ]))),
        ),
        const SizedBox(width: 23),
        Expanded(
          child: Focus(
            onKeyEvent: (_, e) {
              if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
              if (e.logicalKey == LogicalKeyboardKey.arrowUp && first.hasFocus) {
                final target = first.context;
                if (target != null) unawaited(Scrollable.ensureVisible(target,alignment:0));
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
                rail[selected].requestFocus();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: SingleChildScrollView(key:ValueKey(selected),child:Column(
              crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:lines())),
          ),
        ),
      ],
    ),
  );
}

class TelevisionLists extends StatelessWidget {
  const TelevisionLists({
    super.key,
    required this.items,
    required this.current,
    required this.onImport,
    required this.actions,
    this.toggles=const {},
    this.busy=false,
    required this.summary,
    required this.onSelect,
    required this.onDelete,
  });
  final Map<String, String> items;
  final String? current;
  final ValueChanged<bool> onImport;
  final Map<String, VoidCallback> actions;
  final Map<String,({String label,bool active,VoidCallback flip})> toggles;
  final bool busy;
  final String summary;
  final ValueChanged<String> onSelect, onDelete;
  @override
  Widget build(BuildContext context) => _TvLayout(
    'IPTV 设置  ·  ' + summary,
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: MediaQuery.sizeOf(context).width * .34,
          child: ListView(
            children: [
              _TvRow(
                '从链接导入',
                () => onImport(true),
                icon: Icons.link,
                autofocus: true,
              ),
              _TvRow('从文件导入', () => onImport(false), icon: Icons.file_open),
              for(final e in toggles.entries)
                _TvRow(e.value.label,() {if(!busy) e.value.flip();},
                  key:ValueKey(e.key),value:e.value.active?'开':'关',toggled:e.value.active),
              for (final e in actions.entries) _TvRow(e.key, () {if(!busy) e.value();},
                  key:ValueKey(e.key.split(' · ').first)),
            ],
          ),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: items.isEmpty
              ? const Center(
                  child: Text(
                    '支持 M3U 和 TXT 播放列表',
                    style: TextStyle(color: _tvSoft, fontSize: 18),
                  ),
                )
              : ListView(
                  children: [
                    for (final pair in items.entries)
                      Row(
                        children: [
                          Expanded(
                            child: _TvRow(
                              pair.value,
                              () => onSelect(pair.key),
                              value: current == pair.key ? '当前列表' : '切换',
                              selected: current == pair.key,
                            ),
                          ),
                          SizedBox(
                            width: 105,
                            child: _TvRow('移除', () => onDelete(pair.key)),
                          ),
                        ],
                      ),
                  ],
                ),
        ),
      ],
    ),
  );
}

/// Select with the D-pad, without introducing a text field or software keyboard.
/// Current selection is a check mark. Initial focus always starts in view.
Future<String?> _tvSources(BuildContext context,List<Source> choices,String current,
    {String title = '全部平台'}) => showDialog<String>(context:context,builder:(ctx) {
  final scale = MediaQuery.textScalerOf(ctx).scale(18)/18;
  return Dialog(insetPadding:const EdgeInsets.all(18),backgroundColor:const Color(0xff151b28),
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:900,maxHeight:620),
      child:Padding(padding:const EdgeInsets.all(16),child:Column(
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Padding(padding:const EdgeInsets.fromLTRB(6,4,6,12),
            child:Text(title,style:const TextStyle(color:_tvInk,fontWeight:FontWeight.w700,fontSize:22))),
          Expanded(child:LayoutBuilder(builder:(_,bounds) {
            final cols = (bounds.maxWidth/(194*scale)).floor().clamp(1,4);
            return GridView.builder(
              padding:const EdgeInsets.all(4),itemCount:choices.length,
              gridDelegate:SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount:cols,
                crossAxisSpacing:5,mainAxisExtent:math.max(76.0,54*scale+34)),
              itemBuilder:(_,index) {
                final site = choices[index];
                return Focus(canRequestFocus:false,skipTraversal:true,onKeyEvent:(_,e) {
                  if (e is KeyUpEvent) return KeyEventResult.ignored;
                  final key = e.logicalKey;
                  if (key == LogicalKeyboardKey.arrowUp && index < cols ||
                      key == LogicalKeyboardKey.arrowLeft && index%cols == 0 ||
                      key == LogicalKeyboardKey.arrowRight && (index%cols == cols-1 || index == choices.length-1)) {
                    return KeyEventResult.handled;
                  }
                  return KeyEventResult.ignored;
                },child:_TvRow(site.title,() => Navigator.pop(ctx,site.id),
                  autofocus:index == 0,selected:current == site.id,
                  leading:_SiteBadge(site),icon:site.id == current ? Icons.check : null));
              });
          })),
          Align(alignment:Alignment.centerRight,child:TextButton(onPressed:() => Navigator.pop(ctx),
              child:const AstraText('取消',style:TextStyle(color:_tvInk)))),
        ]))));
});

Future<int?> _tvThemePalette(BuildContext context,int current) {
  const swatches=<int,String>{
    0xff2e6fe0:'海蓝',0xff14829a:'青空',0xff7456d1:'紫藤',0xff007b68:'薄荷',
    0xffbc4352:'珊瑚',0xffb85d24:'暖橙',0xffb47b15:'琥珀',0xff364e9b:'靛蓝',
    0xff307471:'松石',0xffa34076:'玫红',0xff65738b:'银灰',0xff464865:'暮色',
  };
  final colors={if (!swatches.containsKey(current)) current:'当前色',...swatches};
  return showDialog<int>(context:context,builder:(ctx)=>Dialog(
    backgroundColor:const Color(0xff131b29),insetPadding:const EdgeInsets.all(18),
    child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:850),
      child:SingleChildScrollView(padding:const EdgeInsets.all(18),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          Padding(padding:const EdgeInsets.only(bottom:12),child:AstraText('主题色',
            style:Theme.of(ctx).textTheme.titleLarge?.copyWith(color:_tvInk))),
          LayoutBuilder(builder:(context,box) {
            final unit=MediaQuery.textScalerOf(context).scale(19);
            final count=(box.maxWidth/(105+unit*4)).floor().clamp(1,4);
            return Wrap(spacing:8,runSpacing:2,children:[
              for (final entry in colors.entries) SizedBox(width:(box.maxWidth-8*(count-1))/count,
                child:_TvRow(entry.value,()=>Navigator.pop(ctx,entry.key),
                  autofocus:entry.key==current,selected:entry.key==current,
                  leading:Container(width:30,height:30,decoration:BoxDecoration(
                    color:Color(entry.key),borderRadius:BorderRadius.circular(7),
                    border:Border.all(color:Colors.white54)),
                    child:entry.key==current?const Icon(Icons.check,size:22,color:Colors.white):null))),
            ]);
          }),
          const SizedBox(height:12),
          Wrap(alignment:WrapAlignment.end,spacing:12,children:[
            TextButton(onPressed:()=>Navigator.pop(ctx,0),child:const Text('自定义色值',style:TextStyle(color:_tvInk))),
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消',style:TextStyle(color:_tvInk))),
          ]),
        ])))));
}
