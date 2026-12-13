part of '../astra_presentation.dart';

Future<void> _openDesktop(BuildContext context,Services s,{Room? room}) async {
  try {
    await s.desktop?.newWindow(room:room);
  } catch(error) {
    if (context.mounted) notice(context,error is Failure?error.description:'独立播放窗口启动失败');
  }
}

extension _DesktopControls on _ClientState {
  Future<CloseChoice> _closeDesktop(bool explicit) async {
    final desktop=s.desktop;
    if (desktop==null || !mounted) return CloseChoice.cancel;
    if (desktop.secondary) return CloseChoice.exit;
    final recording=s.recorder.tasks.where((t)=>t.running).length;
    final converting=s.recorder.converting.isNotEmpty;
    final remembered=store.preference('dontAskExit')==true;
    final hide=store.preference('exitChoose')=='minimize';
    if (remembered && hide && !explicit) return CloseChoice.minimize;
    if (recording==0 && !converting && (remembered || explicit)) return CloseChoice.exit;
    desktop.show();
    final current=navigator.currentState?.overlay?.context;
    if (current==null || !current.mounted) return CloseChoice.cancel;
    bool remember=false;
    final value=await showDialog<CloseChoice>(context:current,builder:(ctx)=>StatefulBuilder(
      builder:(c,change)=>AlertDialog(
        scrollable:true,title:Text(converting?'正在转换录制文件':recording>0?'正在录制 $recording 路直播':'关闭 PureLive'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(converting?'请等待转码结束后再退出，最小化可继续处理。':recording>0?
              '退出将停止录制并保存已接收的内容。最小化时录制会继续。':'选择关闭窗口时的操作。'),
          if (!explicit && recording==0 && !converting)
            CheckboxListTile(contentPadding:EdgeInsets.zero,title:const Text('记住选择'),
              value:remember,onChanged:(v)=>change(()=>remember=v==true)),
        ]),
        actions:[
          TextButton(autofocus:recording>0 || converting,onPressed:()=>Navigator.pop(ctx,CloseChoice.cancel),
              child:const AstraText('取消')),
          TextButton(onPressed:()=>Navigator.pop(ctx,CloseChoice.minimize),
              child:Text(desktop.traySupported?'最小化到托盘':'最小化')),
          if (!converting) FilledButton(onPressed:()=>Navigator.pop(ctx,CloseChoice.exit),
              child:Text(recording>0?'停止录制并退出':'退出')),
        ],
      )));
    if (remember && value!=null && value!=CloseChoice.cancel && mounted) {
      store.setPreference('exitChoose',value==CloseChoice.minimize?'minimize':'exit');
      store.setPreference('dontAskExit',true);
    }
    return value??CloseChoice.cancel;
  }

  List<Widget> _desktopPreferences(BuildContext ctx) {
    final desktop=s.desktop!;
    final tray=desktop.traySupported?'最小化到托盘':'最小化';
    final choices=['每次询问',tray,'退出应用'];
    final index=store.preference('dontAskExit')!=true?0:store.preference('exitChoose')=='minimize'?1:2;
    Widget change(String key,String text,bool fallback,IconData icon) => SwitchListTile(
      secondary:Icon(icon),title:Text(text),value:store.preference(key) as bool? ?? fallback,
      onChanged:(value) {
        if (key=='windowsPipAlwaysOnTop') { desktop.pin(value); } else {store.setPreference(key,value);}
        if (mounted) setState((){});
      });
    return [
      if (!desktop.secondary && s.recorder.owner) _LoginLaunchRow(desktop),
      ListTile(leading:const Icon(Icons.close),title:const AstraText('关闭窗口时'),
        subtitle:Text(choices[index]),trailing:const Icon(Icons.chevron_right),onTap:() async {
          final selected=await _systemChoice(ctx,false,'关闭窗口时',choices);
          if (selected==null || !mounted) return;
          store.setPreference('dontAskExit',selected!=0);
          if (selected!=0) store.setPreference('exitChoose',selected==1?'minimize':'exit');
          setState((){});
        }),
      if (desktop.supportsMenuIcon)
        SwitchListTile(secondary:const Icon(Icons.dock_outlined),title:const Text('显示菜单栏图标'),
          value:desktop.traySupported,onChanged:(value){
            if (!desktop.setMenuIcon(value)) notice(ctx,'菜单栏图标暂不可用');
            if (mounted) setState((){});
          }),
      change('enableNewWindowPlay','允许新建独立播放窗口',true,Icons.open_in_new),
      change('desktopPauseWhenMinimized','最小化时暂停播放',false,Icons.pause_circle_outline),
      change('rememberWindowGeometry','记住窗口位置和大小',true,Icons.desktop_windows_outlined),
      if (store.preference('rememberWindowGeometry')==false)
        ListTile(leading:const Icon(Icons.aspect_ratio),title:const Text('启动窗口尺寸'),
          subtitle:Text((store.preference('window_width') as num? ?? 1280).round().toString()+' × '+
            (store.preference('window_height') as num? ?? 720).round().toString()),
          onTap:() async {
            const options=[(960,540),(1280,720),(1440,900),(1600,900),(1920,1080)];
            final choice=await _systemChoice(ctx,false,'启动窗口尺寸',
              [for(final p in options) p.$1.toString()+' × '+p.$2.toString()],
              info:'下次启动生效，超出显示器工作区会自动缩小。');
            if (choice==null || !mounted) return;
            store.setPreference('window_width',options[choice].$1);
            store.setPreference('window_height',options[choice].$2);
            setState((){});
          }),
      ListTile(leading:const Icon(Icons.picture_in_picture),title:const Text('小窗默认大小'),
        subtitle:Text(const {'small':'小','medium':'中','large':'大'}[store.preference('floatWindowSize')]??'中'),
        onTap:() async {
          final choice=await _systemChoice(ctx,false,'小窗默认大小',['小','中','大'],
            info:'仅在没有已记住的位置时使用。');
          if (choice==null || !mounted) return;
          store.setPreference('floatWindowSize',const ['small','medium','large'][choice]);
          setState((){});
        }),
      change('rememberPipPosition','记住上次的小窗位置',true,Icons.picture_in_picture_outlined),
      ListTile(leading:const Icon(Icons.settings_backup_restore),title:const Text('重置小窗位置与大小'),
        onTap:() {
          for(final k in ['windows_pip_x','windows_pip_y','windows_pip_width','windows_pip_height',
              'windows_pip_display_id']) {store.setPreference(k,null);}
          notice(ctx,'下次打开小窗时使用默认位置和大小');
        }),
      change('windowsPipAlwaysOnTop','小窗始终置顶',false,Icons.push_pin_outlined),
      const ListTile(leading:Icon(Icons.keyboard_alt_outlined),title:Text('播放器快捷键'),
        subtitle:Text('中键或 F11 切换系统全屏，右键或 F 切换窗口内全屏。Esc 返回，M 静音。')),
    ];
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
          color:Colors.white,icon:Icon(session.stage==Stage.playing?Icons.pause:Icons.play_arrow)),
        IconButton(tooltip:muted?'取消静音':'静音',color:Colors.white,onPressed:_toggleSilence,
          icon:Icon(muted?Icons.volume_off:Icons.volume_up)),
        IconButton(tooltip:top?'取消置顶':'置顶',color:Colors.white,
          onPressed:(){host.pin(!top);if(mounted) setState((){});},
          icon:Icon(top?Icons.push_pin:Icons.push_pin_outlined)),
        IconButton(tooltip:'还原窗口',color:Colors.white,onPressed:host.restoreVideo,
          icon:const Icon(Icons.open_in_full)),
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
  final line=info.lines[index];
  try {
    final choices=await desktop.mediaPrograms();
    if (!context.mounted) return;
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
    if(session.info!=info || session.selected!=index) {
      notice(context,'播放线路已改变，请重新选择');
      return;
    }
    await desktop.openMediaProgram(path,line);
    if(!context.mounted) return;
    if(session.info==info && session.selected==index && session.stage==Stage.playing) {
      await session.toggle();
    }
    if(context.mounted) notice(context,'已提交给外部播放器，可在本页继续播放');
  } catch(e) {
    if(context.mounted) notice(context,e is Failure?e.description:'外部播放器启动失败');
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
