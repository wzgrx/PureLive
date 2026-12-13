part of 'main.dart';

extension _MirrorViews on _ScreenLink {
  void _showVideo(_MirrorCall call) {
    if (!_owns(call) || !call.navigator.mounted) throw const Failure(Problem.cancelled,'共享页面已关闭');
    final route=MaterialPageRoute<void>(fullscreenDialog:true,builder:(_)=>_IncomingScreen(this,call));
    call.route=route;
    unawaited(call.navigator.push(route).whenComplete(() {
      if (_owns(call)) unawaited(stop());
    }));
  }

  String _hint() {
    final value=host.store.preference('screenCaptureHint');
    return value=='compact'?'compact':value=='hidden'?'hidden':'full';
  }

  Future<void> configure(BuildContext context) async {
    final choice=await showModalBottomSheet<String>(context:context,useSafeArea:true,
      isScrollControlled:true,showDragHandle:true,constraints:const BoxConstraints(maxWidth:560),
      builder:(ctx)=>SingleChildScrollView(padding:const EdgeInsets.fromLTRB(16,0,16,24),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
          Row(children:[
            Expanded(child:Text('屏幕共享提示',style:Theme.of(ctx).textTheme.titleLarge)),
            IconButton(tooltip:ClientWords.of(ctx,'关闭'),onPressed:()=>Navigator.pop(ctx),icon:const Icon(Icons.close)),
          ]),
          const Padding(padding:EdgeInsets.only(bottom:12),
            child:Text('系统指示和停止入口始终保留。桌面端至少保留停止按钮，Android 本机录屏也使用此偏好。')),
          for (final option in const {'full':'完整提示','compact':'常驻停止按钮','hidden':'隐藏应用内提示'}.entries)
            ListTile(title:Text(option.value),selected:_hint()==option.key,autofocus:_hint()==option.key,
              selectedTileColor:Theme.of(ctx).colorScheme.secondaryContainer,
              shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
              trailing:_hint()==option.key?const Icon(Icons.check):null,
              onTap:()=>Navigator.pop(ctx,option.key)),
        ])));
    if (choice==null || !context.mounted || _disposed) return;
    try {
      host.store.setPreference('screenCaptureHint',choice);
      _refresh();
      host.movie?.refreshHint();
    } catch (_) { notice(context,'共享提示设置未保存'); }
  }

  Widget decorate(Widget child)=>Stack(fit:StackFit.expand,children:[
    child,
    ListenableBuilder(listenable:this,builder:(context,_) {
      final call=current;
      if (call==null || !call.sending || choosing) return const SizedBox.shrink();
      final hint=_hint();
      if (call.connected && hint=='hidden' && (Platform.isAndroid || Platform.isIOS)) {
        return const SizedBox.shrink();
      }
      final small=call.connected && hint!='full';
      final colors=Theme.of(context).colorScheme;
      return SafeArea(child:Align(alignment:Alignment.topCenter,child:Padding(
        padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
        child:Material(elevation:5,borderRadius:BorderRadius.circular(24),color:colors.surfaceContainerHigh,
          child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:440),child:Row(
            mainAxisSize:MainAxisSize.min,children:[
              if (!small) Flexible(child:Padding(padding:const EdgeInsets.fromLTRB(16,8,4,8),
                child:Semantics(liveRegion:true,child:Text(call.connected?'正在共享屏幕 · '+call.name:
                  call.armed?'等待对端查看画面':'正在连接镜像',maxLines:2,overflow:TextOverflow.ellipsis)))),
              IconButton(tooltip:'停止共享',icon:const Icon(Icons.stop_circle),color:colors.error,
                onPressed:()=>unawaited(stop())),
            ]))))));
    }),
  ]);
}

class _IncomingScreen extends StatelessWidget {
  const _IncomingScreen(this.link,this.call);
  final _ScreenLink link;
  final _MirrorCall call;
  @override
  Widget build(BuildContext context)=>Scaffold(backgroundColor:Colors.black,body:SafeArea(
    child:ListenableBuilder(listenable:link,builder:(context,_) {
      final renderer=call.renderer;
      if (!link._owns(call) || renderer==null) return const SizedBox.expand();
      return Column(children:[
        Material(color:const Color(0xff171b23),child:Padding(
          padding:const EdgeInsets.fromLTRB(16,6,10,6),
          child:Row(children:[
            const Icon(Icons.cast_connected,color:Colors.white),
            const SizedBox(width:12),
            Expanded(child:Text(call.name,style:const TextStyle(color:Colors.white),
              maxLines:1,overflow:TextOverflow.ellipsis)),
            FilledButton(autofocus:true,style:FilledButton.styleFrom(backgroundColor:const Color(0xffb52636)),
              onPressed:()=>unawaited(link.stop()),child:const Text('停止接收')),
          ]))),
        Expanded(child:Stack(fit:StackFit.expand,children:[
          rtc.RTCVideoView(renderer),
          if (!call.painted) const Center(child:Column(mainAxisSize:MainAxisSize.min,children:[
            CircularProgressIndicator(),SizedBox(height:16),
            Text('正在连接镜像画面…',style:TextStyle(color:Colors.white)),
          ])),
        ])),
      ]);
    })));
}

extension _HandsetMirror on _HandsetPageState {
  Widget _mirrorOptions(BuildContext context) {
    final call=link.current;
    final client=this.client;
    if (link.occupied) {
      final description=link.closing?'正在结束共享':link.choosing?'等待本机授权':
          call?.armed==true?'请在另一台设备选择连接，等待时间为一分钟':
          call?.connected==true?'画面已连接，仅传视频':'正在连接镜像画面…';
      return Card(child:Padding(padding:const EdgeInsets.symmetric(vertical:8),
        child:Column(children:[
          ListTile(leading:const Icon(Icons.cast_connected),
            title:Text(call?.name??'屏幕共享'),subtitle:Text(description)),
          FilledButton.icon(autofocus:true,onPressed:call==null?null:()=>unawaited(link.stop()),
            icon:const Icon(Icons.stop_circle_outlined),label:const Text('结束本次共享')),
        ])));
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if (link.status.isNotEmpty) Semantics(liveRegion:true,child:Padding(
        padding:const EdgeInsets.all(10),child:Text(link.status))),
      if (client==null && remote.devices.isNotEmpty) ...[
        Text('屏幕共享',style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:6),
        const Text('请与对端核对设备标识。一次只允许一台设备接收或发送画面。'),
        for (final device in remote.devices)
          Card(child:Column(children:[
            ListTile(leading:const Icon(Icons.devices),title:Text(device.title)),
            Wrap(spacing:8,runSpacing:4,children:[
              TextButton.icon(icon:const Icon(Icons.screen_share_outlined),label:const Text('共享本机画面'),
                onPressed:pending?null:()=>link.begin(context,sending:true,device:device)),
              TextButton.icon(icon:const Icon(Icons.tv),label:const Text('允许接收镜像'),
                onPressed:pending?null:()=>link.begin(context,sending:false,device:device)),
            ]),
          ])),
      ],
      if (client!=null && client.deviceLabel.isNotEmpty)
        ListTile(leading:const Icon(Icons.cast),title:Text('本机标识 · '+client.deviceLabel),
          subtitle:Text(offered=='view'?'对方邀请你查看画面':offered=='push'?'对方已允许接收本机画面':
            '等待对方在播放遥控中选择共享方向')),
      if (client!=null && offered!=null)
        FilledButton.icon(icon:Icon(offered=='view'?Icons.tv:Icons.screen_share_outlined),
          label:Text(offered=='view'?'查看对方画面':'选择本机画面并共享'),
          onPressed:pending?null:()=>link.begin(context,sending:offered=='push',client:client)),
      ListTile(leading:const Icon(Icons.notifications_outlined),title:const Text('屏幕共享提示'),
        subtitle:Text(switch(link._hint()){'compact'=>'常驻停止按钮','hidden'=>'隐藏应用内提示',_=>'完整提示'}),
        trailing:const Icon(Icons.chevron_right),onTap:()=>link.configure(context)),
    ]);
  }
}
