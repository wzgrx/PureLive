part of 'main.dart';

// User actions only. Never request a permission from background refresh,
// startup, a receiver's polling timer or a pending operation on another route.
bool _localPrompt=false;

Future<bool> _allowLocalDevices(BuildContext context,String purpose) async {
  if (!context.mounted) return false;
  if (!Platform.isAndroid) return true;
  final route=ModalRoute.of(context);
  if (_localPrompt || route?.isCurrent==false ||
      WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) return false;
  // A system prompt may make this activity inactive without hiding it.
  // Leaving the app, on the other hand, ends the initiating action.
  var left=false;
  void invalidate() { left=true; }
  bool current()=>!left && context.mounted && route?.isCurrent!=false &&
      identical(route,ModalRoute.of(context)) &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;
  final visibility=AppLifecycleListener(onHide:invalidate,onPause:invalidate,onDetach:invalidate);
  const channel=MethodChannel('astra/host');
  _localPrompt=true;
  try {
    final status=await channel.invokeMethod<String>('requestLocalNetwork');
    if (left || !context.mounted || status=='cancelled') return false;
    // A permission result may arrive while the Activity is still inactive.
    if (WidgetsBinding.instance.lifecycleState!=AppLifecycleState.resumed) {
      final resumed=Completer<void>();
      final listener=AppLifecycleListener(onResume:(){
        if(!resumed.isCompleted) resumed.complete();
      });
      try {
        await resumed.future.timeout(const Duration(seconds:4));
      } on TimeoutException {
        return false;
      } finally {
        listener.dispose();
      }
    }
    if (!context.mounted || !current()) return false;
    if (status=='allowed') return true;
    if (status=='busy') {
      notice(context,'请先处理系统中的其他权限提示，再重试');
      return false;
    }
    if (status!='denied') {
      notice(context,'暂未取得本地网络访问状态，请稍后重试');
      return false;
    }
    final settings=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      scrollable:true,title:const Text('尚未允许访问本地网络'),
      content:Text(purpose+'需要连接同一局域网中的设备。可在系统应用权限中开启附近设备或本地网络访问，返回后再次选择此功能。仍可继续观看公网直播。'),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('稍后')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('去设置')),
      ]));
    if (settings==true && context.mounted && current()) {
      final opened=await channel.invokeMethod<bool>('openLocalNetworkSettings');
      if (opened!=true && context.mounted && current()) notice(context,'请在系统设置的应用权限中手动开启');
    }
  } on PlatformException {
    if (context.mounted && current()) notice(context,'读取系统权限失败，请稍后重试');
  } on MissingPluginException {
    if (context.mounted && current()) notice(context,'当前客户端缺少本地网络权限入口');
  } finally {
    visibility.dispose();
    _localPrompt=false;
  }
  return false;
}
