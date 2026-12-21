part of 'main.dart';

/// Each retry starts at the failed step. Earlier steps keep their live handles.
Future<void> _startupStep(String step,Future<void> Function() start) async {
  try {
    await start();
  } catch (error,trace) {
    final type=error.runtimeType.toString();
    final message=error is FileSystemException
        ?'请检查可用空间与应用目录的读写权限。'
        :error is FormatException && error.message=='该资料库由更新版本创建'
        ?'资料库版本较新，请使用与它兼容的客户端。'
        :step=='打开本地资料库'?'请检查可用空间，稍后重试。':'请重试，若持续失败可导出启动诊断。';
    // Only package-relative source locations. Never serialize raw exceptions,
    // arguments, account data, directories or user-provided media links.
    final frames=RegExp(r'package:(?:astra(?:_[a-z_]+)?|purelive[a-z_]*)/[a-zA-Z0-9_/]+\.dart:\d+(?::\d+)?')
        .allMatches(trace.toString()).take(8).map((m)=>m[0]!).toList();
    final record=<String,Object>{
      'step':step,'system':Platform.operatingSystem,'errorType':type,
      'utc':DateTime.now().toUtc().toIso8601String(),'locations':frames,
    };
    runApp(MaterialApp(
      theme:ThemeData(colorSchemeSeed:const Color(0xff167ee1),useMaterial3:true),
      darkTheme:ThemeData(colorSchemeSeed:const Color(0xff549afe),brightness:Brightness.dark,useMaterial3:true),
      home:_LaunchProblem(key:UniqueKey(),step:step,message:message,record:record,
          retry:()=>_startupStep(step,start)),
    ));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(DesktopShell.presentContent(false));
    });
  }
}

class _LaunchProblem extends StatefulWidget {
  const _LaunchProblem({super.key,required this.step,required this.message,required this.record,required this.retry});
  final String step,message;
  final Map<String,Object> record;
  final Future<void> Function() retry;
  @override
  State<_LaunchProblem> createState()=>_LaunchProblemState();
}

class _LaunchProblemState extends State<_LaunchProblem> {
  bool busy=false;
  String? result;
  Future<void> _run(bool saveLog) async {
    if (busy) return;
    setState(() { busy=true;result=null; });
    try {
      if (!saveLog) {
        await widget.retry();
        return;
      }
      final data={...widget.record};
      try {
        final package=await PackageInfo.fromPlatform().timeout(const Duration(seconds:2));
        data['version']=_installedVersion(package)+'+'+package.buildNumber;
      } catch (_) { /* Package metadata is optional at startup. */ }
      if (!mounted) return;
      final content=const JsonEncoder.withIndent('  ').convert(data);
      final file=await FilePicker.saveFile(fileName:'PureLive-startup.json',
          bytes:Uint8List.fromList(utf8.encode(content)));
      result=file==null?'已取消导出':'已保存启动诊断';
    } catch (_) {
      result=saveLog?'诊断文件未保存，请检查保存位置。':'启动仍未完成，请稍后再试。';
    } finally {
      if (mounted) setState(()=>busy=false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    return Scaffold(body:SafeArea(child:Center(child:SingleChildScrollView(
        padding:const EdgeInsets.symmetric(horizontal:24,vertical:18),
        child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:460),
          child:Column(mainAxisSize:MainAxisSize.min,children:[
            const AstraStateMark(AstraIcons.loadError,size:56),
            const SizedBox(height:20),
            Text('PureLive 启动失败',textAlign:TextAlign.center,style:theme.textTheme.headlineSmall),
            const SizedBox(height:10),
            Text(widget.step+'时发生错误。'+widget.message,textAlign:TextAlign.center),
            const SizedBox(height:20),
            Wrap(alignment:WrapAlignment.center,spacing:12,runSpacing:8,children:[
              FilledButton.icon(autofocus:true,onPressed:busy?null:()=>_run(false),
                icon:const Icon(AstraIcons.refresh,size:20),label:const AstraText('重试')),
              OutlinedButton(onPressed:busy?null:()=>_run(true),child:const AstraText('导出日志')),
            ]),
            const SizedBox(height:14),
            Semantics(liveRegion:true,child:Text(result??'诊断仅含版本、系统类型、时间、失败阶段、错误类型和代码位置。',
              textAlign:TextAlign.center,style:theme.textTheme.bodySmall)),
          ]))))));
  }
}
