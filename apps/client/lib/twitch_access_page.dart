part of 'main.dart';

/// Device approval is separate from the website sign-in used by playback.
/// Show only the short code on this device. The QR opens a fixed public
/// address; the viewer confirms the account and enters the code at Twitch.
class _TwitchAccessPage extends StatefulWidget {
  const _TwitchAccessPage(this.host);
  final Host host;
  @override
  State<_TwitchAccessPage> createState()=>_TwitchAccessPageState();
}

class _TwitchAccessPageState extends State<_TwitchAccessPage> with WidgetsBindingObserver {
  late final access=widget.host.twitchAccess;
  final _client=TextEditingController(text:TwitchReadAccess.configuredApp);
  final _codeFocus=FocusNode();
  StreamSubscription<bool>? _changes;
  Timer? _next;
  int _revision=0;
  bool _visible=true,_working=false,_waiting=false;
  TwitchPairing? _code;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state=WidgetsBinding.instance.lifecycleState;
    _visible=state==null || state==AppLifecycleState.resumed;
    _changes=access.changes.listen((rejected){
      if (!mounted) return;
      _forgetCode();
      setState((){
        _error=rejected?'Twitch 弹幕授权已失效，已切回访客模式':null;
      });
    });
    if (access.saved && access.login==null) unawaited(_check());
  }

  Future<void> _check() async {
    final revision=_revision;
    String? problem;
    try { await access.resume(); await access.prepare(); }
    catch (_) { problem='Twitch 弹幕授权暂不可用'; }
    if (mounted && _revision==revision) setState(()=>_error=problem);
  }

  void _forgetCode() {
    _revision++;
    _next?.cancel();
    _code=null;
    _waiting=false;
    _working=false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || _visible==(state==AppLifecycleState.resumed)) return;
    _next?.cancel();
    setState(()=>_visible=state==AppLifecycleState.resumed);
    // The viewer may leave to approve in a browser. Retain the outstanding
    // device request but do not continue to poll while the UI is hidden.
    if (_visible && _code!=null && !_waiting) _schedule();
  }

  @override
  void dispose() {
    _forgetCode();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_changes?.cancel());
    _codeFocus.dispose();
    _client.dispose();
    super.dispose();
  }

  bool _current(int revision)=>mounted && _revision==revision &&
      !widget.host.mirror.occupied && ModalRoute.of(context)?.isCurrent==true;

  void _report(Object failure) {
    _forgetCode();
    setState(()=>_error=failure is Failure?failure.description:'Twitch 弹幕授权暂不可用');
  }

  Future<void> _begin() async {
    if (_working) return;
    if (widget.host.mirror.occupied) { _report(const Failure(Problem.cancelled,'请先结束屏幕共享'));return; }
    FocusScope.of(context).unfocus();
    _forgetCode();
    final revision=_revision;
    setState((){_working=true;_error=null;});
    try {
      final result=await access.begin(_client.text.trim());
      if (!mounted || revision!=_revision) return;
      if (!_current(revision)) {setState(_forgetCode);return;}
      setState((){_working=false;_code=result;});
      WidgetsBinding.instance.addPostFrameCallback((_){
        if (_current(revision)) _codeFocus.requestFocus();
      });
      _schedule();
    } catch (error) {
      if (mounted && _revision==revision) _report(error);
    }
  }

  void _schedule() {
    _next?.cancel();
    final code=_code;
    if (code==null || !_visible || _waiting) return;
    final revision=_revision;
    _next=Timer(code.delay,() async {
      if (!mounted || revision!=_revision || !_visible) return;
      if (!_current(revision)) {setState(_forgetCode);return;}
      _waiting=true;
      try {
        final completed=await access.poll(code,()=>_current(revision));
        if (!mounted || revision!=_revision) return;
        _waiting=false;
        if (completed) {setState(_forgetCode);return;}
        _schedule();
      } catch (error) {
        if (mounted && _revision==revision) _report(error);
      }
    });
  }

  Future<void> _open() async {
    if (!_visible || !_current(_revision)) return;
    try {
      if (await launchUrl(TwitchReadAccess.activation,mode:LaunchMode.externalApplication)) return;
    } catch (_) { /* The printed URL and QR remain usable on TVs. */ }
    if (mounted) notice(context,TwitchReadAccess.activation.toString());
  }

  Future<void> _remove() async {
    final confirmed=await showDialog<bool>(context:context,builder:(dialog)=>AlertDialog(
      title:const AstraText('移除本机弹幕授权'),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(dialog,false),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(dialog,true),child:const AstraText('移除本机弹幕授权')),
      ],
    ));
    if (!mounted || confirmed!=true) return;
    setState(_forgetCode);
    try { await access.disconnect(); }
    catch (error) { if (mounted) _report(error); }
  }

  @override
  Widget build(BuildContext context) {
    final colors=Theme.of(context).colorScheme;
    final type=Theme.of(context).textTheme;
    final wide=MediaQuery.sizeOf(context).width>=760;
    final login=access.login;
    final saved=access.saved;
    final code=_code;
    final shown=_visible && !widget.host.mirror.occupied;
    final label=login!=null?'弹幕已授权':saved?'弹幕授权待核对':'当前为访客模式';
    final needsId=TwitchReadAccess.configuredApp.isEmpty;
    final details=Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        _accountBrand(SignInSite.get('twitch'),size:38),
        const SizedBox(width:14),
        Expanded(child:Semantics(liveRegion:true,child:Text(
          ClientWords.of(context,label)+(login!=null && shown?' · '+login:''),
          style:type.titleMedium))),
      ]),
      const SizedBox(height:12),
      Text(ClientWords.of(context,'只读取聊天，以访客身份也能观看。网页播放登录单独管理。'),
        style:type.bodyMedium?.copyWith(color:colors.onSurfaceVariant)),
      const SizedBox(height:20),
      if (_error case final issue?) Padding(padding:const EdgeInsets.only(bottom:12),
        child:Semantics(liveRegion:true,child:Text(ClientWords.of(context,issue),
          style:TextStyle(color:colors.error)))),
      if (!shown)
        const Icon(Icons.visibility_off_outlined,size:36)
      else if (code!=null) ...[
        const AstraText('在 Twitch 输入此码，仅供本机使用'),
        const SizedBox(height:10),
        Semantics(liveRegion:true,label:code.code.split('').join(' '),excludeSemantics:true,
          child:DecoratedBox(decoration:BoxDecoration(color:colors.surfaceContainerHigh,
            borderRadius:BorderRadius.circular(16)),child:Padding(padding:const EdgeInsets.all(16),
              child:FittedBox(fit:BoxFit.scaleDown,child:Text(code.code,
                textDirection:TextDirection.ltr,style:type.headlineMedium?.copyWith(
                  fontWeight:FontWeight.w700,letterSpacing:3,fontFeatures:const [ui.FontFeature.tabularFigures()])))))),
        const SizedBox(height:12),
        Text(TwitchReadAccess.activation.toString(),textDirection:TextDirection.ltr,textAlign:TextAlign.center),
        const SizedBox(height:12),
        FilledButton.icon(focusNode:_codeFocus,onPressed:_open,icon:const Icon(Icons.open_in_browser),
          label:const AstraText('打开 Twitch 授权页')),
        const SizedBox(height:8),
        const AstraText('只请求读取聊天，不会发送弹幕。'),
        TextButton(onPressed:()=>setState(_forgetCode),child:const AstraText('取消')),
      ] else if (_working) ...[
        const Center(child:AstraActivity(size:32)),
        TextButton(autofocus:true,onPressed:()=>setState(_forgetCode),child:const AstraText('取消')),
      ] else ...[
        if (login==null && needsId) ...[
          TextField(controller:_client,autocorrect:false,enableSuggestions:false,
            maxLength:128,textInputAction:TextInputAction.done,onSubmitted:(_)=>_begin(),
            decoration:InputDecoration(labelText:ClientWords.of(context,'Twitch 公开应用 ID'))),
          const AstraText('此版本未预设应用 ID。可使用自己注册的 Twitch 公开客户端，或继续以访客身份观看。'),
          const SizedBox(height:12),
        ],
        if (login==null && saved) OutlinedButton.icon(onPressed:_check,
          icon:const Icon(AstraIcons.refresh),label:const AstraText('重试')),
        if (login==null) FilledButton.icon(autofocus:!needsId,icon:const Icon(Icons.qr_code),
          onPressed:_begin,label:AstraText(_error==null?'获取授权码':'重新获取授权码')),
        if (saved) TextButton(autofocus:login!=null,onPressed:_remove,
          child:Text(ClientWords.of(context,'移除本机弹幕授权'),style:TextStyle(color:colors.error))),
      ],
    ]);
    final qr=shown && code!=null?Semantics(image:true,label:TwitchReadAccess.activation.toString(),
      child:ColoredBox(color:Colors.white,child:Padding(padding:const EdgeInsets.all(14),
        child:SizedBox.square(dimension:wide?190:140,
          child:CustomPaint(painter:_PairImage(TwitchReadAccess.activation.toString())))))):null;
    return Scaffold(appBar:AppBar(title:const AstraText('Twitch 弹幕授权')),body:SafeArea(
      child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),child:
        ConstrainedBox(constraints:BoxConstraints(maxWidth:wide && qr!=null?760:480),
          child:wide && qr!=null?Row(children:[qr,const SizedBox(width:32),Expanded(child:details)]):
            Column(mainAxisSize:MainAxisSize.min,children:[details,if (qr!=null) qr]))))));
  }
}
