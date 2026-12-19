part of 'main.dart';

/// The host creates a short-lived window per sign-in. Only explicit
/// confirmation copies that window's site session into encrypted storage.
class _OfficialLogin extends StatefulWidget {
  const _OfficialLogin(this.site,this.book,this.revision);
  final SignInSite site;
  final AccountBook book;
  final int revision;
  static final _linux = File(File(Platform.resolvedExecutable).parent.path + '/astra-account');
  static bool get available => Platform.isAndroid || Platform.isMacOS || Platform.isIOS ||
      Platform.isWindows || (Platform.isLinux && _linux.existsSync());
  @override
  State<_OfficialLogin> createState() => _OfficialLoginState();
}

class _OfficialLoginState extends State<_OfficialLogin> {
  MethodChannel? port;
  Process? linux;
  web.WebViewEnvironment? windows;
  web.InAppWebViewController? browser;
  Directory? area;
  String? warning;
  bool busy = false;
  SignInSite get site => widget.site;

  bool _matches(Uri? url) {
    if (url == null || url.scheme != 'https' || url.userInfo.isNotEmpty || url.port != 443) return false;
    final base = site.page.host.split('.').skip(1).join('.');
    return url.host == base || url.host.endsWith('.'+base);
  }

  @override
  void initState() {
    super.initState();
    if (Platform.isWindows) unawaited(_initWindows());
    if (Platform.isLinux) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_submit());
    });
  }

  Future<void> _initWindows() async {
    Directory? scratch;
    try {
      scratch = await Directory.systemTemp.createTemp('purelive-login-');
      final env = await web.WebViewEnvironment.create(
          settings:web.WebViewEnvironmentSettings(userDataFolder:scratch.path));
      if (!mounted) { await _clean(env,scratch); return; }
      setState(() { area=scratch; windows=env; });
    } catch (_) {
      if (scratch != null) await _clean(null,scratch);
      if (mounted) setState(() => warning='WebView2 初始化失败，请返回使用其他登录方式');
    }
  }

  static Future<void> _clean(web.WebViewEnvironment? env,Directory scratch) async {
    if (env != null) {
      try { await web.CookieManager.instance(webViewEnvironment:env).deleteAllCookies(); } catch (_) {}
      try { await env.dispose(); } catch (_) {}
    }
    for (int i=1; i<=4; i++) {
      try {
        if (!await scratch.exists()) return;
        final parent = await Directory.systemTemp.resolveSymbolicLinks();
        final concrete = Directory(await scratch.resolveSymbolicLinks());
        final basename = concrete.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (concrete.parent.path != parent || !RegExp(r'^purelive-login-[a-zA-Z0-9]+$').hasMatch(basename) ||
            await FileSystemEntity.type(scratch.path,followLinks:false) != FileSystemEntityType.directory) return;
        await concrete.delete(recursive:true);
        return;
      } catch (_) { await Future<void>.delayed(Duration(milliseconds:350*i)); }
    }
  }

  @override
  void dispose() {
    linux?.kill();
    final scratch = area;
    if (scratch != null) unawaited(_clean(windows,scratch));
    super.dispose();
  }

  Future<String?> _linuxSession() async {
    final child = await Process.start(_OfficialLogin._linux.path,[site.id],runInShell:false);
    if (!mounted) { child.kill(); return null; }
    linux = child;
    unawaited(child.stderr.drain<void>());
    unawaited(child.stdin.close());
    final bytes = BytesBuilder(copy:false);
    try {
      await for (final packet in child.stdout) {
        if (bytes.length + packet.length > 32768) {
          child.kill();
          throw const Failure(Problem.malformed,'返回的登录资料过长');
        }
        bytes.add(packet);
      }
      final code = await child.exitCode;
      if (code == 1) return null;
      if (code != 0) throw const Failure(Problem.unavailable,'请安装 WebKitGTK 或使用其他登录方式');
      return utf8.decode(bytes.takeBytes());
    } finally { linux = null; }
  }

  Future<String?> _session() async {
    if (Platform.isLinux) return _linuxSession();
    if (!Platform.isWindows) return await port?.invokeMethod<String>('confirm');
    final active = browser, env = windows;
    if (env == null || active == null || !_matches(await active.getUrl())) return null;
    final manager = web.CookieManager.instance(webViewEnvironment:env);
    final url = site.id == 'bilibili' ? 'https://api.bilibili.com/' : site.page.origin + '/';
    final rows = await manager.getCookies(url:web.WebUri(url),webViewController:active);
    return AccountBook.cookieHeader({for (final c in rows)
      if (c.value != null && c.value.toString().isNotEmpty) c.name:c.value.toString()});
  }

  Future<void> _submit() async {
    if (busy) return;
    setState(() { busy=true; warning=null; });
    bool active() => mounted && ModalRoute.of(context)?.isCurrent == true;
    try {
      final fields = await _session();
      if (!active()) return;
      if (fields == null && Platform.isLinux) { Navigator.pop(context,false); return; }
      if (fields == null || fields.isEmpty) throw const Failure(Problem.login,'请先在平台完成登录');
      await widget.book.submit(site.id,fields,revisionAt:widget.revision,current:active);
      if (active()) Navigator.pop(context,true);
    } catch (e) {
      if (mounted) setState(() {
        warning = e is Failure ? e.description : '暂未取得登录状态。请确认已完成登录，或返回手动填写。';
      });
    } finally { if (mounted) setState(() => busy=false); }
  }

  Future<void> _reload() async {
    try {
      if (Platform.isWindows) {
        await browser?.loadUrl(urlRequest:web.URLRequest(url:web.WebUri.uri(site.page)));
      } else {
        await port?.invokeMethod<void>('reload');
      }
    } catch (_) {
      if (mounted) setState(() => warning='页面暂不可用，请返回后重试');
    }
  }

  Widget _surface() {
    final parameters = {'site':site.id};
    void ready(int id) { port = MethodChannel('astra/account/' + id.toString()); }
    const codec = StandardMessageCodec();
    if (Platform.isAndroid) return AndroidView(viewType:'astra/account',onPlatformViewCreated:ready,
      creationParams:parameters,creationParamsCodec:codec);
    if (Platform.isIOS) return UiKitView(viewType:'astra/account',onPlatformViewCreated:ready,
      creationParams:parameters,creationParamsCodec:codec);
    if (Platform.isMacOS) return AppKitView(viewType:'astra/account',onPlatformViewCreated:ready,
      creationParams:parameters,creationParamsCodec:codec);
    if (Platform.isWindows) {
      if (windows == null) return Center(child:warning == null ? const CircularProgressIndicator() :
          const Icon(Icons.error_outline));
      return web.InAppWebView(
        webViewEnvironment:windows,
        initialUrlRequest:web.URLRequest(url:web.WebUri.uri(site.page)),
        initialSettings:web.InAppWebViewSettings(
          javaScriptCanOpenWindowsAutomatically:false,mediaPlaybackRequiresUserGesture:true,
          useShouldOverrideUrlLoading:true,supportMultipleWindows:false,
        ),
        onWebViewCreated:(controller) => browser=controller,
        shouldOverrideUrlLoading:(_,action) async =>
          _matches(action.request.url) ? web.NavigationActionPolicy.ALLOW : web.NavigationActionPolicy.CANCEL,
      );
    }
    return const Center(child:Text('请在打开的独立窗口中登录并确认保存。'));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar:AppBar(title:Text(site.title + '网页登录'),actions:[
      if (!Platform.isLinux) IconButton(onPressed:busy ? null : _reload,icon:const Icon(AstraIcons.refresh),tooltip:'重新加载'),
    ]),
    body:SafeArea(child:Column(children:[
      ListTile(dense:true,leading:const Icon(Icons.lock_outline),title:Text(site.page.host),
        subtitle:Text(warning ?? '确认后将此平台的登录状态保存到当前设备。')),
      if (busy) const LinearProgressIndicator(),
      Expanded(child:_surface()),
      Padding(padding:const EdgeInsets.all(12),child:FilledButton(
        onPressed:busy ? null : _submit,child:Text(Platform.isLinux ? '重新打开登录页' : '已登录，保存到本机'))),
    ])),
  );
}
