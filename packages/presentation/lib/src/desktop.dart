part of '../astra_presentation.dart';

Future<void> _openDesktop(BuildContext context,Services s,{Room? room}) async {
  try {
    await s.desktop?.newWindow(room:room);
  } catch(error) {
    if (context.mounted) notice(context,error is Failure?error.description:'独立播放窗口启动失败');
  }
}

extension _DesktopControls on _ClientState {
  Json _closeSettings()=>{for (final key in const ['dontAskExit','exitChoose']) key:store.preference(key)};

  Future<CloseChoice> _closeDesktop(bool explicit) async {
    if (!mounted) return CloseChoice.cancel;
    final desktop=s.desktop;
    if (desktop==null) return CloseChoice.cancel;
    final feedback=desktop is DesktopCloseFeedback?desktop as DesktopCloseFeedback:null;
    feedback?.closeApplied=null;
    if (desktop.secondary) return CloseChoice.exit;
    final recorder=s.recorder,library=store;
    final recording=recorder.activeRecordingCount;
    final converting=recorder.converting.isNotEmpty;
    final before=_closeSettings();
    final remembered=before['dontAskExit']==true;
    final hide=before['exitChoose']=='minimize';
    // Hiding the window ends an incoming mirror session. Never let a
    // preference for background live recording silently stop its movie.
    if (remembered && hide && !explicit && recorder.mirrorWriter==null) {
      return CloseChoice.minimize;
    }
    if (recording==0 && !converting && (remembered || explicit)) return CloseChoice.exit;
    if (desktop.miniature) desktop.restoreVideo();
    desktop.show();
    final current=navigator.currentState?.overlay?.context;
    if (current==null || !current.mounted) return CloseChoice.cancel;
    var canRemember=!explicit && recording==0 && !converting;
    var remember=false,answered=false;
    // A conversion can finish while this dialog is open. Ignore progress
    // ticks, and never carry a checked box into a recording confirmation.
    final changes=recorder.changes.map((_)=>
        (recorder.activeRecordingCount,recorder.converting.isNotEmpty,recorder.mirrorWriter)).distinct();
    final value=await showDialog<CloseChoice>(context:current,builder:(ctx)=>
      StreamBuilder<(int,bool,Object?)>(stream:changes,builder:(c,_) {
        final count=recorder.activeRecordingCount,busy=recorder.converting.isNotEmpty;
        final mirror=recorder.mirrorWriter!=null;
        final live=count-(mirror?1:0);
        if (count>0 || busy) canRemember=false;
        void choose(CloseChoice action) {
          if (answered || !ctx.mounted || ModalRoute.of(ctx)?.isCurrent!=true) return;
          if (action==CloseChoice.exit && recorder.converting.isNotEmpty) return;
          answered=true;
          Navigator.pop(ctx,action);
        }
        final compact=MediaQuery.sizeOf(c).height<400;
        return AlertDialog(
          scrollable:true,
          insetPadding:compact?const EdgeInsets.symmetric(horizontal:16,vertical:10):null,
          titlePadding:compact?const EdgeInsets.fromLTRB(20,14,20,0):null,
          contentPadding:compact?const EdgeInsets.fromLTRB(20,10,20,12):null,
          actionsPadding:compact?const EdgeInsets.fromLTRB(12,0,12,10):null,
          title:busy?const AstraText('正在转封装'):count>0
              ?Text('${ClientWords.of(c,'录制中')} · $count')
              :const AstraText('退出 PureLive？'),
          content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
            if (busy) const AstraText('请等待转码结束后再退出，最小化可继续处理。'),
            if (mirror) const AstraText('最小化或退出会结束镜像录像，并尝试保存至录制中心。'),
            if (live>0 && !busy) const AstraText('退出会停止直播录制并保存已接收的内容。最小化时直播录制会继续。'),
            if (!busy && count==0) AstraText(library.preference('desktopPauseWhenMinimized')==true?
                '最小化会暂停播放，恢复窗口时继续。退出会关闭应用。':'最小化后继续播放，退出会停止播放并关闭应用。'),
            if (canRemember) StatefulBuilder(builder:(_,change)=>CheckboxListTile(
              contentPadding:EdgeInsets.zero,title:const AstraText('记住选择'),
              value:remember,onChanged:(v)=>change(()=>remember=v==true))),
          ]),
          actions:[Wrap(alignment:WrapAlignment.end,spacing:8,children:[
            TextButton(autofocus:count>0 || busy,onPressed:()=>choose(CloseChoice.cancel),
                child:const AstraText('取消')),
            TextButton(onPressed:()=>choose(CloseChoice.minimize),
                child:AstraText(desktop.traySupported?'最小化到托盘':'最小化')),
            if (!busy) FilledButton(
                style:count>0?FilledButton.styleFrom(backgroundColor:Theme.of(c).colorScheme.error,
                    foregroundColor:Theme.of(c).colorScheme.onError):null,
                onPressed:()=>choose(CloseChoice.exit),
                child:AstraText(count>0?'停止录制并退出':'退出')),
          ])],
        );
      }));
    if (!mounted || !identical(s.desktop,desktop)) return CloseChoice.cancel;
    if (canRemember && remember && value!=null && value!=CloseChoice.cancel &&
        !recorder.recordingOrConverting) {
      final Json desired={'exitChoose':value==CloseChoice.minimize?'minimize':'exit','dontAskExit':true};
      var attempted=false,committed=false;
      void applied(CloseChoice action) {
        // A rejected native exit may follow a successful pre-exit flush.
        // Roll back only our own write, preserving newer settings elsewhere.
        if (action==CloseChoice.cancel) {
          attempted=true;
          if (!committed || value!=CloseChoice.exit) return;
          committed=false;
          try { replacePreferenceGroup(library,desired,before); }
          catch (_) { if (mounted && current.mounted) notice(current,ClientWords.of(current,'关闭偏好未保存')); }
          if (mounted) _updateView((){});
          return;
        }
        if (attempted || action!=value) return;
        attempted=true;
        try { committed=replacePreferenceGroup(library,before,desired); }
        catch (_) { committed=false; }
        if (!committed && mounted && current.mounted) notice(current,ClientWords.of(current,'关闭偏好未保存，本次选择仍然生效'));
        if (committed && action==CloseChoice.minimize && mounted) _updateView((){});
      }
      if (feedback==null) {
        applied(value);
      } else {
        feedback.closeApplied=applied;
      }
    }
    return value??CloseChoice.cancel;
  }

  Future<void> _windowSize(BuildContext ctx,DesktopHost desktop) async {
    final expected=<String,Object?>{for (final k in const ['window_width','window_height','rememberWindowGeometry'])
        k:store.preference(k)};
    final picked=await showDialog<DesktopSize>(context:ctx,
        builder:(_)=>_WindowSizeEditor(DesktopSizing.initial(store)));
    if (!mounted || !ctx.mounted || picked==null) return;
    try {
      if (!replacePreferenceGroup(store,expected,{
        'window_width':picked.width.toDouble(),'window_height':picked.height.toDouble(),
        'rememberWindowGeometry':false,
      })) {
        notice(ctx,'窗口设置已变更，请重新选择');
        return;
      }
    } catch (_) {notice(ctx,'窗口大小未保存');return;}
    _updateView((){});
    DesktopSize? applied;
    try { applied=await desktop.resizeWindow(picked); } catch (_) { /* Fixed size is saved for next launch. */ }
    if (!mounted || !ctx.mounted) return;
    notice(ctx,applied==null?'已保存启动尺寸，当前窗口暂未调整':
      applied==picked?'已应用 '+_sizeLabel(picked):'已保存 '+_sizeLabel(picked)+'，当前工作区实际为 '+_sizeLabel(applied));
  }

  List<Widget> _desktopPreferences(BuildContext ctx) {
    final desktop=s.desktop!;
    final tray=desktop.traySupported?'最小化到托盘':'最小化';
    final choices=['每次询问',tray,'退出应用'];
    final expected=_closeSettings();
    final index=expected['dontAskExit']!=true?0:expected['exitChoose']=='minimize'?1:2;
    Widget change(String key,String text,bool fallback,IconData icon) => SwitchListTile(
      secondary:Icon(icon),title:Text(text),value:store.preference(key) as bool? ?? fallback,
      onChanged:(value) {
        if (key=='windowsPipAlwaysOnTop') { desktop.pin(value); } else {store.setPreference(key,value);}
        if (mounted) _updateView((){});
      });
    return [
      if (!desktop.secondary && s.recorder.owner) _LoginLaunchRow(desktop),
      if (!desktop.secondary) ListTile(leading:const Icon(Icons.close),title:const AstraText('关闭窗口时'),
        subtitle:Text(choices[index]),trailing:const Icon(Icons.chevron_right),onTap:() async {
          final selected=await _systemChoice(ctx,false,ClientWords.of(ctx,'关闭窗口时'),choices,selected:index,
            info:'最小化时应用保持运行，录制仍会继续。退出时会检查正在录制和转换的任务。');
          if (selected==null || !mounted || !ctx.mounted) return;
          try {
            if (!replacePreferenceGroup(store,expected,{'dontAskExit':selected!=0,
              if (selected!=0) 'exitChoose':selected==1?'minimize':'exit'})) {
              notice(ctx,'窗口设置已变更，请重新选择');
              _updateView((){});
              return;
            }
          } catch (_) { if (ctx.mounted) notice(ctx,ClientWords.of(ctx,'关闭偏好未保存'));return; }
          _updateView((){});
        }),
      if (desktop.supportsMenuIcon)
        SwitchListTile(secondary:const Icon(Icons.dock_outlined),title:const Text('显示菜单栏图标'),
          value:desktop.traySupported,onChanged:(value){
            if (!desktop.setMenuIcon(value)) notice(ctx,'菜单栏图标暂不可用');
            if (mounted) _updateView((){});
          }),
      change('enableNewWindowPlay','允许新建独立播放窗口',true,Icons.open_in_new),
      change('desktopPauseWhenMinimized','最小化时暂停播放',false,Icons.pause_circle_outline),
      change('rememberWindowGeometry','记住窗口位置和大小',true,Icons.desktop_windows_outlined),
      if (!desktop.secondary)
        ListTile(leading:const Icon(AstraIcons.fit),title:const Text('启动窗口尺寸'),
          subtitle:Text((store.preference('rememberWindowGeometry')==false?'固定为 ':'当前记忆上次窗口 · 预设 ')+
              _sizeLabel(DesktopSizing.initial(store))),
          onTap:()=>_windowSize(ctx,desktop)),
      ListTile(leading:const Icon(AstraIcons.pip),title:const Text('小窗默认大小'),
        subtitle:Text(const {'small':'小','medium':'中 · 推荐','large':'大'}[store.preference('floatWindowSize')]??'中 · 推荐'),
        onTap:() async {
          const sizes=['small','medium','large'];
          final saved=sizes.indexOf(store.preference('floatWindowSize')?.toString()??'');
          final choice=await _systemChoice(ctx,false,ClientWords.of(ctx,'小窗大小'),['小 · 320 × 180','中 · 432 × 243（推荐）','大 · 576 × 324'],
            selected:saved<0?1:saved,info:'更换大小保留已记住的位置。超出工作区的部分会自动收回。');
          if (choice==null || !mounted) return;
          try { desktop.resizeMiniature(sizes[choice]); }
          catch (_) { if (ctx.mounted) notice(ctx,'小窗大小未能应用，请重试'); }
          if (mounted) _updateView((){});
        }),
      change('rememberPipPosition','记住上次的小窗位置',true,AstraIcons.pip),
      ListTile(leading:const Icon(Icons.settings_backup_restore),title:const Text('重置小窗位置与大小'),
        onTap:() async {
          final answer=await _systemChoice(ctx,false,'重置小窗位置与大小？',['取消','重置小窗'],
            selected:0,info:'只清除已记住的小窗位置和尺寸。下次开启时使用所选默认大小，主窗口和置顶偏好保留。');
          if (answer!=1 || !mounted || !ctx.mounted) return;
          try { desktop.resetMiniature();notice(ctx,'下次打开小窗时使用默认位置和大小'); }
          catch (_) {notice(ctx,'重置小窗未完成');}
        }),
      change('windowsPipAlwaysOnTop','小窗始终置顶',false,Icons.push_pin_outlined),
      ListTile(leading:const Icon(Icons.keyboard_alt_outlined),title:const Text('播放器快捷键'),
        subtitle:const Text('查看单间与多画面的按键及鼠标操作'),
        onTap:()=>_desktopCommands(ctx)),
    ];
  }
}

Future<void> _desktopCommands(BuildContext context)=>showDialog<void>(
  context:context,builder:(ctx) {
    Widget row(String title,String key)=>Padding(padding:const EdgeInsets.symmetric(vertical:6),
      child:Row(children:[Expanded(child:Text(title)),const SizedBox(width:12),
        Flexible(child:Align(alignment:Alignment.centerRight,child:Text(key,textAlign:TextAlign.end,
          style:const TextStyle(fontWeight:FontWeight.w600))))]));
    return AlertDialog(title:const Text('播放器快捷键'),scrollable:true,
      content:SizedBox(width:410,child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Text('单间 · 焦点在画面上时'),
        row('播放或暂停','Space'),row('刷新','R'),row('音量','↑ / ↓'),
        row('播放器全屏','F / 鼠标右键'),row('系统全屏','F11 / 鼠标中键'),
        row('静音','M'),row('回放快退或快进','← / →'),
        const Divider(),const AstraText('多画面'),
        row('全屏','F / F11'),row('沉浸模式','I'),row('静音','M'),
        const Divider(),row('返回上一级','Esc'),
        const Text('输入时优先处理文字，弹窗内使用当前菜单的按键。'),
      ])),
      actions:[TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭'))]);
  });

String _sizeLabel(DesktopSize v)=>v.width.toString()+' × '+v.height.toString();

class _WindowSizeEditor extends StatefulWidget {
  const _WindowSizeEditor(this.initial);
  final DesktopSize initial;
  @override
  State<_WindowSizeEditor> createState()=>_WindowSizeEditorState();
}

class _WindowSizeEditorState extends State<_WindowSizeEditor> {
  late final width=TextEditingController(text:widget.initial.width.toString());
  late final height=TextEditingController(text:widget.initial.height.toString());

  @override
  void dispose() {
    width.dispose();
    height.dispose();
    super.dispose();
  }

  void _preset(DesktopSize next) => setState((){
    width.text=next.width.toString();
    height.text=next.height.toString();
  });

  @override
  Widget build(BuildContext context) {
    final current=(width:int.tryParse(width.text)??0,height:int.tryParse(height.text)??0);
    final valid=DesktopSizing.accepts(current);
    void accept() { if(valid) Navigator.pop(context,current); }
    Widget field(TextEditingController c,String label,int low)=>TextField(
      controller:c,keyboardType:TextInputType.number,
      inputFormatters:[FilteringTextInputFormatter.digitsOnly,LengthLimitingTextInputFormatter(5)],
      textInputAction:c==width?TextInputAction.next:TextInputAction.done,
      onChanged:(_)=>setState((){}),
      onSubmitted:c==height?(_)=>accept():null,
      decoration:InputDecoration(labelText:label,border:const OutlineInputBorder(),
        helperText:low.toString()+' – '+DesktopSizing.maximum.toString()),
    );
    return AlertDialog(scrollable:true,title:const Text('启动窗口尺寸'),
      content:SizedBox(width:480,
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
          Wrap(spacing:8,runSpacing:5,children:[for (final p in DesktopSizing.presets)
            ChoiceChip(label:Text(_sizeLabel(p)+(p.width==1280?' · 默认':'')),selected:current==p,
              onSelected:(_)=>_preset(p))]),
          const SizedBox(height:18),
          LayoutBuilder(builder:(ctx,box) {
            final w=field(width,'宽度',DesktopSizing.minWidth), h=field(height,'高度',DesktopSizing.minHeight);
            if (box.maxWidth<320 || MediaQuery.textScalerOf(ctx).scale(14)>21) {
              return Column(children:[w,const SizedBox(height:14),h]);
            }
            return Row(children:[Expanded(child:w),const SizedBox(width:12),Expanded(child:h)]);
          }),
          const SizedBox(height:12),
          Text(valid?'应用后使用固定尺寸，并停止记忆上次窗口。窗口会按当前显示器工作区缩放。':
            '请填写范围内的宽度和高度。',style:TextStyle(
              color:valid?null:Theme.of(context).colorScheme.error)),
        ])),
      actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const AstraText('取消')),
        FilledButton(onPressed:valid?accept:null,child:const AstraText('应用'))]);
  }
}

extension _DesktopVideo on _Playing {
  Future<void> _systemVideo() async {
    final desktop=widget.s.desktop;
    if (desktop==null || locked || leaving) return;
    try {
      await desktop.toggleSystem();
      if (mounted) _reveal();
    } catch (_) {
      if (mounted) notice(context,'未能切换系统全屏');
    }
  }

  Widget _miniActions() {
    final host=widget.s.desktop!;
    final top=widget.s.library.preference('windowsPipAlwaysOnTop')==true;
    return Material(color:Colors.black54,borderRadius:BorderRadius.circular(10),
      child:SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(
      mainAxisSize:MainAxisSize.min,children:[
        IconButton(tooltip:session.stage==Stage.playing?'暂停':'播放',onPressed:_toggleMedia,
          color:Colors.white,icon:Icon(session.stage==Stage.playing?AstraIcons.playActive:AstraIcons.play)),
        IconButton(tooltip:muted?'取消静音':'静音',color:Colors.white,onPressed:_toggleSilence,
          icon:Icon(muted?AstraIcons.sound:AstraIcons.soundActive)),
        IconButton(tooltip:top?'取消置顶':'置顶',color:Colors.white,
          onPressed:(){host.pin(!top);if(mounted) _updateView((){});},
          icon:Icon(top?Icons.push_pin:Icons.push_pin_outlined)),
        IconButton(tooltip:'还原窗口',color:Colors.white,onPressed:host.restoreVideo,
          icon:const Icon(AstraIcons.full)),
      ])));
  }
}

bool _typing() {
  final owner=FocusManager.instance.primaryFocus;
  if (owner==null) return false;
  for (final node in [owner,...owner.ancestors]) {
    final target=node.context;
    if (target==null || !target.mounted) continue;
    final field=target.widget is EditableText ? target.widget as EditableText :
        target.findAncestorWidgetOfExactType<EditableText>();
    if (field!=null) return !field.readOnly;
  }
  return false;
}

class _PlayerKeys extends StatefulWidget {
  const _PlayerKeys(this.desktop,this.child);
  final DesktopHost? desktop;
  final Widget child;
  @override
  State<_PlayerKeys> createState()=>_PlayerKeysState();
}

class _PlayerKeysState extends State<_PlayerKeys> {
  bool current=false,pending=false;
  @override
  void initState() {
    super.initState();
    if (widget.desktop!=null) FocusManager.instance.addListener(_sync);
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    current=ModalRoute.isCurrentOf(context)==true;
    _sync();
  }
  void _sync() {
    if (!mounted || widget.desktop==null) return;
    if (!current) { widget.desktop?.playbackKeys(this,false); return; }
    final binding=WidgetsBinding.instance;
    if (binding.schedulerPhase==SchedulerPhase.persistentCallbacks) {
      if (pending) return;
      pending=true;
      binding.addPostFrameCallback((_) {
        pending=false;
        if (mounted && current) _sync();
      });
      return;
    }
    widget.desktop?.playbackKeys(this,!_typing());
  }
  @override
  void deactivate() {
    current=false;
    widget.desktop?.playbackKeys(this,false);
    super.deactivate();
  }
  @override
  void dispose() {
    FocusManager.instance.removeListener(_sync);
    widget.desktop?.playbackKeys(this,false);
    super.dispose();
  }
  @override
  Widget build(BuildContext context)=>widget.child;
}

Future<void> _externalPlayer(BuildContext context,Services services,WatchSession session) async {
  final desktop=services.desktop;
  final info=session.info, index=session.selected;
  if (desktop==null || info==null || index<0 || index>=info.lines.length) return;
  if (info.videoFiles!=null) {
    notice(context,ClientWords.of(context,'此画质仅支持应用内播放'));
    return;
  }
  final line=info.lines[index];
  final account=session.viewerRevision(info.room.id);
  bool current()=>context.mounted && session.info==info && session.selected==index &&
      account==session.viewerRevision(info.room.id);
  while (current()) {
  try {
    final choices=await desktop.mediaPrograms();
    if (!current()) return;
    var path=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(
      title:const Text('在外部播放器中打开'),
      children:[
        const Padding(padding:EdgeInsets.fromLTRB(22,0,22,8),
          child:Text('将当前媒体地址交给所选程序，外部窗口独立控制。请仅选择信任的本机播放器。')),
        for (final app in choices)
          ListTile(
            title:Text(app.toLowerCase().endsWith('vlc.exe') || app.toLowerCase().endsWith('/vlc')?'VLC':'mpv'),
            subtitle:Text(app,maxLines:2,overflow:TextOverflow.ellipsis),
            leading:const Icon(Icons.open_in_new),onTap:()=>Navigator.pop(ctx,app)),
        ListTile(leading:const Icon(Icons.folder_open),title:const Text('选择其他 mpv 或 VLC 路径'),
            onTap:()=>Navigator.pop(ctx,'')),
        SimpleDialogOption(onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
      ],
    ));
    if(path==null || !context.mounted) return;
    if(path.isEmpty) path=await desktop.chooseMediaProgram();
    if(path==null || !context.mounted) return;
    if(!current()) {
      notice(context,ClientWords.of(context,'播放线路已改变，请重新选择'));
      return;
    }
    final external=line.audioFile==null?line:(await info.independentVideo()).lines.first;
    if (!current()) return;
    await desktop.openMediaProgram(path,external);
    if(!context.mounted) return;
    if(session.info==info && session.selected==index && session.stage==Stage.playing) {
      await session.toggle();
    }
    if(context.mounted) notice(context,'已提交给外部播放器，可在本页继续播放');
    return;
  } catch(e) {
    if (!current()) return;
    final retry=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('未能打开外部播放器'),
      content:Text((e is Failure?ClientWords.of(ctx,e.description):'请检查所选播放器是否可用。')+'\n当前直播间已保留。'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const AstraText('关闭')),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('重选应用')),
        FilledButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('继续播放')),
      ]));
    if (!current() || retry==null) return;
    if (!retry) {
      if (session.stage==Stage.paused) await session.toggle();
      return;
    }
  }
  }
}

class _LoginLaunchRow extends StatefulWidget {
  const _LoginLaunchRow(this.desktop);
  final DesktopHost desktop;
  @override
  State<_LoginLaunchRow> createState()=>_LoginLaunchState();
}

class _LoginLaunchState extends State<_LoginLaunchRow> {
  late final AppLifecycleListener _lifecycle;
  bool? _enabled;
  @override
  void initState() {
    super.initState();
    _enabled=widget.desktop.launchAtLogin;
    _lifecycle=AppLifecycleListener(onResume:_read);
  }
  void _read() {
    if (!mounted) return;
    setState(()=>_enabled=widget.desktop.launchAtLogin);
  }
  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }
  void _apply(bool value) {
    try {
      widget.desktop.changeLoginLaunch(value);
    } on Failure catch (e) {
      notice(context,e.description);
    } finally {
      _read();
    }
  }
  @override
  Widget build(BuildContext context)=>SwitchListTile(
    title:const AstraText('开机自动启动'),
    subtitle:Text(_enabled==null?'当前系统暂不支持管理登录启动':'登录系统后打开 PureLive Astra，仅对此设备生效'),
    secondary:const Icon(Icons.power_settings_new),
    value:_enabled==true,onChanged:_enabled==null?null:_apply);
}
