part of 'main.dart';

Future<Room?> _searchBrowser(BuildContext context,Catalog catalog,String id,Uri uri) async {
  final site=catalog.lookup(id,Capability.search);
  final available=Platform.isIOS || Platform.isAndroid || Platform.isMacOS ||
      Platform.isWindows && await _webRuntimePresent();
  if(!context.mounted) return null;
  return Navigator.of(context).push<Room>(MaterialPageRoute(
    builder:(_)=>_SearchBrowser(site,uri,available)));
}

Future<bool> _webRuntimePresent() async {
  try {
    final version=await web.WebViewEnvironment.getAvailableVersion();
    return version!=null && version.isNotEmpty;
  } catch (_) { return false; }
}

class _SearchBrowser extends StatefulWidget {
  const _SearchBrowser(this.site,this.uri,this.available);
  final Source site;
  final Uri uri;
  final bool available;
  @override
  State<_SearchBrowser> createState()=>_SearchBrowserState();
}

class _SearchBrowserState extends State<_SearchBrowser> {
  web.InAppWebViewController? browser;
  int generation=0;
  bool loading=true,failed=false;
  Room? candidate;

  bool _allowed(Uri? url) {
    if(url==null || url.scheme!='https' || url.userInfo.isNotEmpty || url.hasPort) return false;
    final domain=switch(widget.site.id) {
      'bilibili'=>'bilibili.com','douyin'=>'douyin.com','kuaishou'=>'kuaishou.com',
      'niconico'=>'nicovideo.jp','kilakila'=>'kilakila.cn',
      'soop'=>'sooplive.com',_=>widget.uri.host.replaceFirst(RegExp(r'^www\.'),''),
    };
    return url.host==domain || url.host.endsWith('.'+domain);
  }

  Room? _recognize(Uri? url) {
    if(url==null || !_allowed(url) ||
        url.host==widget.uri.host && url.path==widget.uri.path) return null;
    final first=url.pathSegments.firstOrNull?.toLowerCase()??'';
    if(first.isEmpty || first.startsWith('search-') ||
        const {'search','login','register','account','directory','settings','aboutus'}.contains(first)) {
      return null;
    }
    try {
      final room=widget.site.recognize(url.toString());
      return room?.id.source==widget.site.id?room:null;
    } catch (_) { return null; }
  }

  void _track(int epoch,Uri? url,{bool? busy}) {
    if(!mounted || epoch!=generation || failed) return;
    final room=_recognize(url);
    if(room?.id==candidate?.id && (busy==null || busy==loading)) return;
    setState(() {
      candidate=room;
      if(busy!=null) loading=busy;
    });
  }

  void _error(int epoch) {
    if(!mounted || epoch!=generation || failed) return;
    setState(() {
      browser=null;
      candidate=null;
      failed=true;
      loading=false;
    });
  }

  void _restart()=>setState(() {
    generation++;
    browser=null;
    candidate=null;
    failed=false;
    loading=true;
  });

  Future<void> _back() async {
    final controller=browser;
    try {
      if(controller!=null && await controller.canGoBack()) {
        if(mounted && browser==controller) await controller.goBack();
        return;
      }
    } catch (_) { /* Keep the route closable even if the web process exited. */ }
    if(mounted && browser==controller) Navigator.pop(context);
  }

  Future<void> _outside() async {
    try {
      if(await launchUrl(widget.uri,mode:LaunchMode.externalApplication)) return;
    } catch (_) { /* Offer a visible failure below. */ }
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:Text('系统浏览器打开失败，请返回应用搜索')));
  }

  Widget _surface(int epoch) {
    if(!widget.available || failed) {
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.language,size:40),
          const SizedBox(height:12),
          Text(failed?'网页加载失败':Platform.isWindows?'未检测到 WebView2 运行环境':'当前客户端请使用系统浏览器',
            style:Theme.of(context).textTheme.titleMedium,textAlign:TextAlign.center),
          const SizedBox(height:8),
          const Text('也可在浏览器中复制直播间地址，回到搜索栏粘贴打开。',textAlign:TextAlign.center),
          const SizedBox(height:16),
          Wrap(alignment:WrapAlignment.center,spacing:10,children:[
            if(widget.available) FilledButton(onPressed:_restart,child:const Text('重试')),
            OutlinedButton(onPressed:_outside,child:const Text('在浏览器中打开')),
          ]),
        ])));
    }
    return web.InAppWebView(key:ValueKey(epoch),
      initialUrlRequest:web.URLRequest(url:web.WebUri.uri(widget.uri)),
      initialSettings:web.InAppWebViewSettings(
        javaScriptCanOpenWindowsAutomatically:false,mediaPlaybackRequiresUserGesture:true,
        supportMultipleWindows:false,useShouldOverrideUrlLoading:true,
      ),
      onWebViewCreated:(controller) {
        if(mounted && generation==epoch) browser=controller;
      },
      shouldOverrideUrlLoading:(_,action) async =>
          _allowed(action.request.url)?web.NavigationActionPolicy.ALLOW:web.NavigationActionPolicy.CANCEL,
      onLoadStart:(_,url)=>_track(epoch,url,busy:true),
      onUpdateVisitedHistory:(_,url,_)=>_track(epoch,url),
      onLoadStop:(_,url)=>_track(epoch,url,busy:false),
      onReceivedError:(_,request,error) {
        if(request.isForMainFrame==true && !error.type.toString().toLowerCase().contains('cancel')) {
          _error(epoch);
        }
      },
      onReceivedHttpError:(_,request,response) {
        if(request.isForMainFrame==true && (response.statusCode??0)>=400) _error(epoch);
      });
  }

  @override
  Widget build(BuildContext context) {
    final room=candidate;
    return Scaffold(appBar:AppBar(
      leading:BackButton(onPressed:_back),
      title:Text(widget.site.title+' · 网页搜索',maxLines:1,overflow:TextOverflow.ellipsis),
      actions:[
        if(widget.available) IconButton(tooltip:'重新搜索',onPressed:_restart,icon:const Icon(Icons.refresh)),
        IconButton(tooltip:'关闭网页',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),
      ]),
      body:SafeArea(child:Column(children:[
        if(room!=null) Material(color:Theme.of(context).colorScheme.secondaryContainer,
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),child:Row(children:[
              Expanded(child:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis)),
              FilledButton(onPressed:()=>Navigator.pop(context,room),child:const Text('进入直播间')),
            ]))),
        if(loading && widget.available) const LinearProgressIndicator(minHeight:2),
        Expanded(child:_surface(generation)),
      ])));
  }
}
