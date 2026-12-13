part of 'main.dart';

/// A local, silent movie. Separate from the remote-control command surface.
class _ScreenMovie extends ChangeNotifier {
  _ScreenMovie(this.store,this.permission) {
    _channel.setMethodCallHandler((call) async {
      if (call.method=='state' && call.arguments is String) _state(call.arguments as String);
    });
    unawaited(sync());
  }
  final RoomStore store;
  final Future<void> Function() permission;
  static const _channel=MethodChannel('astra/screen_movie');
  static const labels={'full':'完整提示','compact':'仅停止按钮','hidden':'只在录屏页和系统通知中显示'};
  String get hint {
    final key=store.preference('screenCaptureHint');
    return key is String && labels.containsKey(key)?key:'full';
  }
  bool _disposed=false;
  String phase='idle';
  String message='';
  int _revision=0;
  Timer? _expire;
  bool get active=>const {'choosing','starting','recording','saving'}.contains(phase);
  bool get canStop=>phase=='recording' || phase=='starting';

  Future<void> sync() async {
    final version=_revision;
    try {
      final native=await _channel.invokeMethod<String>('state');
      if (version==_revision && native!=null && native!=phase) _state(native);
    } catch (_) {
      if (version==_revision) _state('unsupported');
    }
  }

  void _state(String value) {
    if (_disposed) return;
    _revision++;
    _expire?.cancel();
    phase=value;
    message=switch (value) {
      'choosing'=>'请在本机系统窗口中选择分享范围',
      'starting'=>'正在启动录屏',
      'recording'=>'正在录制屏幕 · 无声',
      'saving'=>'正在停止并保存',
      'saved'=>'录屏已保存至 Movies/PureLive',
      'savedLocal'=>'录屏已保存至应用专属 Movies 文件夹',
      'cancelled'=>'已取消本次录屏',
      'notifications'=>'请在系统设置中允许本机录屏通知',
      'failed'=>'本次录屏未保存，请检查设备支持和可用空间',
      'unsupported'=>'本机暂不支持录屏',
      _=>'',
    };
    if (!active && message.isNotEmpty && phase!='unsupported') {
      _expire=Timer(const Duration(seconds:5),()=>_state('idle'));
    }
    notifyListeners();
  }

  Future<void> start(BuildContext context) async {
    if (active) return;
    final agreed=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('录制本机屏幕？'),
      content:const Text('系统会让你选择录制范围。屏幕中的消息和个人信息可能被录入。只在本机保存无声 MP4，离开应用前台后结束。可在系统通知中随时停止。'),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('选择录制范围')),
      ]));
    if (agreed!=true || active || _disposed || !context.mounted) return;
    _state('choosing');
    try {
      // Let the capture channel check its own notification group after the
      // shared Android permission dialog. Live alerts may be muted separately.
      await permission();
      if (_disposed) return;
      if (!context.mounted || ModalRoute.of(context)?.isCurrent!=true) {
        _state('cancelled');
        return;
      }
      await _channel.invokeMethod<void>('start');
    } on PlatformException catch (error) {
      _state(error.code=='notifications'?'notifications':'failed');
    } catch (_) { _state('failed'); }
  }

  Future<void> stop() async {
    if (!canStop) return;
    try {
      await _channel.invokeMethod<void>('stop');
      await sync();
    } catch (_) {
      if (_disposed) return;
      message='请从系统录屏通知停止';
      notifyListeners();
    }
  }

  Future<void> chooseHint(BuildContext context) async {
    final mode=await showModalBottomSheet<String>(context:context,useSafeArea:true,
      isScrollControlled:true,constraints:const BoxConstraints(maxWidth:560),
      builder:(ctx)=>SingleChildScrollView(padding:const EdgeInsets.fromLTRB(16,10,16,20),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Expanded(child:Text('录屏提示',style:Theme.of(ctx).textTheme.titleLarge)),
            IconButton(tooltip:ClientWords.of(ctx,'关闭'),onPressed:()=>Navigator.pop(ctx),
              icon:const Icon(Icons.close)),
          ]),
          const Padding(padding:EdgeInsets.only(bottom:12),
            child:Text('只调整应用内的提示。系统通知和停止按钮始终保留。')),
          for (final entry in labels.entries)
            ListTile(selected:hint==entry.key,autofocus:hint==entry.key,
              shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
              selectedTileColor:Theme.of(ctx).colorScheme.secondaryContainer,
              title:Text(entry.value),trailing:hint==entry.key?const Icon(Icons.check):null,
              onTap:()=>Navigator.pop(ctx,entry.key)),
        ])));
    if (mode==null || _disposed) return;
    try {
      store.setPreference('screenCaptureHint',mode);
      notifyListeners();
    } catch (_) {
      if (context.mounted) notice(context,'录屏提示保存失败');
    }
  }

  Widget panel()=>ListenableBuilder(listenable:this,builder:(context,_)=>Column(children:[
    const Divider(),
    ListTile(
      leading:Icon(canStop?Icons.stop_circle:Icons.screen_share_outlined,
        color:canStop?Theme.of(context).colorScheme.error:null),
      title:Text(canStop?'停止并保存本机录屏':'本机屏幕录像'),
      subtitle:Text(message.isEmpty?'仅画面，文件保存在本机。每次需在本机授权。':message),
      onTap:canStop?stop:active || phase=='unsupported'?null:()=>start(context)),
    ListTile(leading:const Icon(Icons.notifications_outlined),title:const Text('录屏提示'),
      subtitle:Text(labels[hint]!),trailing:const Icon(Icons.chevron_right),
      onTap:()=>chooseHint(context)),
  ]));

  Widget overlay(Widget child)=>Stack(fit:StackFit.expand,children:[
    child,
    ListenableBuilder(listenable:this,builder:(context,_) {
      if (message.isEmpty || phase=='unsupported' || phase=='cancelled' ||
          (phase=='recording' && hint=='hidden')) return const SizedBox.shrink();
      final compact=phase=='recording' && hint=='compact';
      final palette=Theme.of(context).colorScheme;
      return SafeArea(child:Align(alignment:Alignment.topCenter,child:Padding(
        padding:const EdgeInsets.fromLTRB(12,8,12,0),
        child:Material(elevation:6,color:palette.surfaceContainerHigh,
          borderRadius:BorderRadius.circular(24),
          child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),child:Row(
            mainAxisSize:MainAxisSize.min,children:[
              if (!compact) Flexible(child:Padding(
                padding:EdgeInsets.fromLTRB(16,10,canStop?4:16,10),
                child:Semantics(liveRegion:true,child:Text(message,maxLines:3,
                  overflow:TextOverflow.ellipsis,style:TextStyle(color:palette.onSurface))))),
              if (canStop) IconButton(tooltip:'停止并保存录屏',onPressed:stop,
                color:palette.error,icon:const Icon(Icons.stop_circle)),
            ]))))));
    }),
  ]);

  @override
  void dispose() {
    _expire?.cancel();
    _revision++;
    _disposed=true;
    _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
