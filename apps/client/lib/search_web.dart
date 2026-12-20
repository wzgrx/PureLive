part of 'main.dart';

Future<Room?> _searchBrowser(BuildContext context,Catalog catalog,String id,Uri uri) async {
  final origin=ModalRoute.of(context);
  final site=catalog.lookup(id,Capability.search);
  final share=PublicSharePage.from(uri);
  if (share!=null && (share.site!=id || share.uri!=uri)) return null;
  final available=Platform.isIOS || Platform.isAndroid || Platform.isMacOS ||
      Platform.isWindows && await _webRuntimePresent();
  if(!context.mounted || origin?.isCurrent==false) return null;
  return Navigator.of(context).push<Room>(MaterialPageRoute<Room>(
    settings:const RouteSettings(name:'/web_search'),
    builder:(_)=>_SearchBrowser(site,uri,available,share)));
}

Future<bool> _webRuntimePresent() async {
  try {
    final version=await web.WebViewEnvironment.getAvailableVersion();
    return version!=null && version.isNotEmpty;
  } catch (_) { return false; }
}

class _SearchBrowser extends StatefulWidget {
  const _SearchBrowser(this.site,this.uri,this.available,this.share);
  final PublicSharePage? share;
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
  int _visit=0;
  bool _confirming=false;
  Uri? _document;

  bool _allowed(Uri? url) {
    if(url==null || url.scheme!='https' || url.userInfo.isNotEmpty || url.hasPort) return false;
    final share=widget.share;
    if (share!=null) return share.permits(url);
    // The official profile and historic room links use different hosts
    // from the search page. Only a concrete room route may cross hosts.
    if (widget.site is Kilakila && KilaLink.parse(url)?.code!=null) return true;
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

  bool _backing=false,_closing=false;
  bool get _current=>mounted && !_closing && ModalRoute.isCurrentOf(context)==true;

  void _close([Room? picked]) {
    if (!_current) return;
    _closing=true;
    _visit++;
    Navigator.pop(context,picked);
  }

  void _track(int epoch,Uri? url,{bool? busy}) {
    if (!mounted || _closing || epoch!=generation || failed) return;
    // A one-page web app can change rooms without replacing the view.
    // A → B → A still invalidates any outstanding confirmation of A.
    final changed=_document?.toString()!=url?.toString() || busy==true;
    final nextBusy=busy??loading;
    if (!changed && loading==nextBusy) return;
    setState(() {
      if (changed) {
        _visit++;
        _document=url;
        _confirming=false;
      }
      loading=nextBusy;
      candidate=widget.share==null && !loading?_recognize(url):null;
    });
  }

  Future<void> _enterSearchResult(Room expected) async {
    final controller=browser;
    if (!_current || controller==null || _backing || _confirming || loading || failed) return;
    final revision=_visit;
    bool attached()=>mounted && !_closing && revision==_visit && identical(browser,controller);
    bool valid()=>attached() && _current && !_backing &&
        !loading && !failed && candidate?.id==expected.id;
    setState(()=>_confirming=true);
    try {
      final url=await controller.getUrl().timeout(const Duration(seconds:3));
      if (!valid()) return;
      final latest=_recognize(url);
      if (url?.toString()!=_document?.toString() || latest?.id!=expected.id) {
        _track(generation,url,busy:false);
        return;
      }
      if (latest!=null) _close(latest);
    } catch (_) {
      if (valid()) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content:AstraText('链接解析失败，请稍后重试')));
    } finally {
      if (attached()) setState(()=>_confirming=false);
    }
  }

  // Pick only the page's own public URL declarations. Keep cookies,
  // scripts, links in recommendations and the rest of the DOM in the view.
  static const _declarations=r'''(() => {
    const head=document.head;
    if(!head)return '';
    const lines=[],subjects=[];
    let size=0;
    for(const node of head.querySelectorAll('link[rel],meta[property],meta[name]')){
      const link=node.localName==='link';
      const label=(link?node.getAttribute('rel'):
        node.getAttribute('property')||node.getAttribute('name')||'').trim().toLowerCase();
      if(link?!label.split(/\s+/).some(v=>v==='canonical'||v==='author'):
         label!=='og:url'&&label!=='twitter:url')continue;
      const value=node.getAttribute(link?'href':'content');
      if(!value)continue;
      if(value.length>8192||label.length>256||lines.length>=128)return '';
      const declaration=document.createElement(link?'link':'meta');
      declaration.setAttribute(link?'rel':'property',label);
      declaration.setAttribute(link?'href':'content',value);
      const html=declaration.outerHTML;
      size+=html.length;
      if(size>131072)return '';
      lines.push(html);
    }
    if (['live.kilakila.cn','www.hongdoufm.com','live.hongrenshuo.com.cn',
         'www.liveme.com','liveme.com'].includes(location.hostname)) {
      // No script text, media links, recommendations or free-form
      // messages are passed to the client. Keep only identity links on
      // the declared subject, with the same caps as the HTTP reader.
      let blocks=0,total=0,invalid=false;
      const identityUrl=value=>{
        if(value==null)return null;
        const ref=Array.isArray(value)&&value.length===1?value[0]:value;
        if(typeof ref==='string')return ref;
        if(ref&&typeof ref==='object'&&!Array.isArray(ref)&&Object.keys(ref).length===1&&
          typeof ref['@id']==='string')return ref['@id'];
        // Preserve a malformed or ambiguous declaration as invalid. Dropping
        // it would allow another, conflicting @id to win on the browser path.
        return []
      };
      const refs=p=>typeof p==='string'?p:(!p||typeof p!=='object'?null:{
        '@type':p['@type'],url:identityUrl(p.url),
        '@id':typeof p['@id']==='string'?p['@id']:null
      });
      const authors=by=>{
        if(!Array.isArray(by))return refs(by);
        if(by.length>8){invalid=true;return null}
        return by.map(refs)
      };
      const subject=p=>{
        if (!p||typeof p!=='object'||Array.isArray(p))return null;
        const parent=p.mainEntityOfPage;
        const owner=Array.isArray(parent)
          ?(parent.length===1?[refs(parent[0])]:[]):refs(parent);
        return {...refs(p),author:authors(p.author),creator:authors(p.creator),
          mainEntityOfPage:owner}
      };
      // Keep a same-page reference as a reference. Dart selects only a
      // page's explicit main entity and its author from the bounded graph.
      const schema=p=>{
        const raw=p?.['@context'];
        const name=Array.isArray(raw)&&raw.length===1?raw[0]:raw;
        return typeof name==='string'&&/^https?:\/\/schema\.org\/?$/.test(name)?name:null
      };
      const page=p=>{
        if(!p||typeof p!=='object'||Array.isArray(p))return null;
        if('@context' in p&&!schema(p))return null;
        const raw=p.mainEntity;
        if(Array.isArray(raw)&&raw.length>1)return {...subject(p),mainEntity:[null,null]};
        const main=Array.isArray(raw)?raw[0]:raw;
        return {...subject(p),mainEntity:typeof main==='string'?main:subject(main)}
      };
      const project=value=>{
        const context=schema(value);
        if(!context||Array.isArray(value))return null;
        const nodes=value['@graph'];
        const graph=nodes && typeof nodes==='object' && !Array.isArray(nodes)?[nodes]:nodes;
        if(Array.isArray(graph)&&graph.length>64){invalid=true;return null}
        return {'@context':context,...page(value),
          ...(Array.isArray(graph)?{'@graph':graph.map(page).filter(Boolean)}:{})}
      };
      for (const node of document.querySelectorAll('script[type]')) {
        if(node.getAttribute('type').split(';',1)[0].trim().toLowerCase()!=='application/ld+json')continue;
        const source=node.textContent||'';
        total+=source.length;
        if(++blocks>16||source.length>65536||total>131072)return '';
        let value;
        try{value=JSON.parse(source)}catch{continue}
        if(Array.isArray(value)&&value.length>64)return '';
        const selected=Array.isArray(value)?value.map(project).filter(Boolean):project(value);
        if (!selected)continue;
        const projected=JSON.stringify(selected).replace(/</g,'\\u003c');
        if (invalid)return '';
        const html='<script type="application/ld+json">'+projected+'</script>';
        size+=html.length;
        if(size>131072)return '';
        (head.contains(node)?lines:subjects).push(html)
      }
    }
    return lines.length||subjects.length?'<head>'+lines.join('')+'</head><body>'+subjects.join('')+'</body>':'';
  })()''';

  Future<({Uri page,String? owner})?> _declaredTarget(web.InAppWebViewController controller,PublicSharePage share,Uri page) async {
    final html=await controller.evaluateJavascript(source:_declarations)
        .timeout(const Duration(seconds:3));
    if (html is! String || html.isEmpty || html.length>131100) return null;
    if (share.site=='kilakila') return Kilakila.declaredPage(page,html);
    final presenter=LiveMe.declaredPresenter(page,html);
    return presenter==null?null:(page:presenter,owner:null);
  }

  Future<Room?> _resolvePublished(PublicSharePage share,Uri target,
      {String? owner,bool declared=false,required bool Function() active}) async {
    if (!active() || share.destination(target)==null) return null;
    final site=widget.site;
    if (site is LiveMe) {
      var expired=false;
      try {
        return await site.confirmPublicShare(share.uri,target,declaredByVideo:declared,
            current:()=>!expired && active()).timeout(const Duration(seconds:8));
      } finally {
        expired=true;
      }
    }
    if (site is Kilakila) {
      final room=site.recognize(target.toString());
      if (room==null) return null;
      return site.resolveSharedRoom(room,declaredOwner:owner,current:active)
          .timeout(const Duration(seconds:8));
    }
    return null;
  }

  // A pasted location is an explicit navigation choice. It is never
  // evidence that the original page declared a presenter. Keep the
  // original video check for LiveMe and ask before switching rooms.
  Future<void> _pasteDestination() async {
    if (!_current || _confirming || _backing) return;
    final revision=_visit,epoch=generation;
    bool attached()=>mounted && !_closing && revision==_visit && epoch==generation;
    bool active()=>attached() && _current && !_backing;
    void report(String message) {
      if (active()) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:AstraText(message)));
    }
    setState(()=>_confirming=true);
    try {
      final raw=(await Clipboard.getData(Clipboard.kTextPlain)
          .timeout(const Duration(seconds:3)))?.text;
      if (!active()) return;
      final text=raw==null || raw.length>16384?null:SharedText.unwrap(raw);
      final links=text==null?const <Uri>[]:shareLinks(text,webOnly:true).take(2).toList();
      final url=links.singleOrNull;
      if (url==null || url.hasPort || url.userInfo.isNotEmpty) {
        report('请填写当前平台的直播间地址');
        return;
      }
      // The system browser can copy an http URL; never load that value
      // into this view. Only the provider's own public address is used.
      final address=url.replace(scheme:'https');
      final share=widget.share;
      final site=widget.site;
      final Room? hint;
      if (share==null) {
        final selected=_recognize(address);
        hint=selected!=null && site is Kilakila
            ?await site.resolveSharedRoom(selected,current:active).timeout(const Duration(seconds:8))
            :selected;
      } else {
        final target=share.destination(address);
        hint=target==null?null:await _resolvePublished(share,target,active:active);
      }
      if (!active()) return;
      final room=hint!=null && site is Kilakila
          ?await site.status(hint).timeout(const Duration(seconds:8)):hint;
      if (!active()) return;
      if (room!=null && hint!=null && room.id!=hint.id) {
        report('分享链接与主播平台不符');
        return;
      }
      if (room==null || room.id.source!=widget.site.id || room.id.publicPage==null) {
        report('请填写当前平台的直播间地址');
        return;
      }
      final accepted=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        scrollable:true,title:const AstraText('进入直播间'),
        content:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(widget.site.title+' · '+room.id.value,maxLines:3,overflow:TextOverflow.ellipsis),
          if (room.name.isNotEmpty && room.name!=room.id.value)
            Text(room.name,maxLines:2,overflow:TextOverflow.ellipsis),
        ]),
        actions:[
          TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx,false),child:const AstraText('取消')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const AstraText('确认')),
        ],
      ));
      if (accepted==true && active()) _close(room);
    } on Failure catch (error) {
      report(error.description);
    } catch (_) {
      report('链接解析失败，请稍后重试');
    } finally {
      if (attached()) setState(()=>_confirming=false);
    }
  }

  Future<void> _confirmPage() async {
    final controller=browser,share=widget.share;
    if (!_current || _backing || _confirming || loading || failed || controller==null || share==null) return;
    final revision=_visit,epoch=generation;
    bool attached()=>mounted && !failed && epoch==generation &&
        revision==_visit && identical(browser,controller);
    bool current()=>attached() && !loading && !_backing && _current;
    if (!current()) return;
    setState(()=>_confirming=true);
    void report(String text) {
      if (!current()) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:AstraText(text)));
    }
    try {
      final page=await controller.getUrl().timeout(const Duration(seconds:3));
      if (!current()) return;
      Room? result;
      if (page!=null && share.permits(page)) {
        final direct=share.destination(page);
        final onOriginal=direct==null;
        final declared=onOriginal?await _declaredTarget(controller,share,page):null;
        final target=direct??declared?.page;
        if (!current()) return;
        if (target!=null) {
          result=await _resolvePublished(share,target,owner:declared?.owner,
              declared:onOriginal,active:current);
        }
        if (!current()) return;
        // The web app may replace its metadata without changing the URL
        // while the profile is being checked. Do not accept a stale owner.
        if (onOriginal && result!=null) {
          final latest=await _declaredTarget(controller,share,page);
          if (!current()) return;
          if (latest==null || latest!=declared) {
            report('网页内容已变化，请刷新');
            return;
          }
        }
        final end=await controller.getUrl().timeout(const Duration(seconds:3));
        if (!current() || end?.toString()!=page.toString()) return;
      }
      if (result==null || result.id.source!=share.site) {
        report('请先打开直播间或主播主页，再试一次');
        return;
      }
      _close(result);
    } on Failure catch (error) {
      report(error.description);
    } catch (_) {
      report('链接解析失败，请稍后重试');
    } finally {
      if (attached()) setState(()=>_confirming=false);
    }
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
    _visit++;
    _document=null;
    _confirming=false;
    browser=null;
    candidate=null;
    failed=false;
    loading=true;
  });

  Future<void> _back() async {
    if (!_current || _backing) return;
    final controller=browser,epoch=generation;
    if (controller==null || failed) { _close();return; }
    setState(() {
      _visit++;
      _confirming=false;
      _backing=true;
    });
    final revision=_visit;
    bool same()=>_current && epoch==generation && identical(browser,controller) && revision==_visit;
    try {
      final prior=await controller.canGoBack().timeout(const Duration(seconds:2));
      if (!same()) return;
      if (prior) {
        await controller.goBack().timeout(const Duration(seconds:3));
      } else {
        _close();
      }
    } catch (_) {
      if (same()) _close();
    } finally {
      if (mounted && !_closing) setState(()=>_backing=false);
    }
  }

  // Do not expose a navigation URL that can contain page-specific data.
  // Prefer the recognized public room URL, otherwise keep the initial one.
  Uri get _address=>!failed && !loading && widget.share==null?
      (candidate?.id.publicPage??widget.uri):widget.uri;

  Future<void> _copySearch() async {
    var message='已复制';
    try {
      await Clipboard.setData(ClipboardData(text:_address.toString()));
    } catch (_) { message='复制失败，请检查剪贴板权限'; }
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:AstraText(message)));
  }

  Future<void> _outside() async {
    try {
      if(await launchUrl(_address,mode:LaunchMode.externalApplication)) return;
    } catch (_) { /* Offer a visible failure below. */ }
    if(mounted) ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content:AstraText('浏览器打开失败，请复制地址后重试')));
  }

  Widget _surface(int epoch) {
    if(!widget.available || failed) {
      return Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),
        child:Column(mainAxisSize:MainAxisSize.min,children:[
          const Icon(Icons.language,size:40),
          const SizedBox(height:12),
          AstraText(failed?'加载失败':Platform.isWindows?'未检测到 WebView2 运行环境':'请在浏览器中打开',
            style:Theme.of(context).textTheme.titleMedium,textAlign:TextAlign.center),
          const SizedBox(height:8),
          Text(widget.uri.host,textAlign:TextAlign.center),
          const SizedBox(height:8),
          const AstraText('请填写当前平台的直播间地址',textAlign:TextAlign.center),
          const SizedBox(height:16),
          Wrap(alignment:WrapAlignment.center,spacing:10,children:[
            if(widget.available) FilledButton(onPressed:_confirming?null:_restart,child:const AstraText('重试')),
            FilledButton.tonalIcon(onPressed:_confirming || _backing?null:_pasteDestination,
              icon:const Icon(Icons.content_paste_rounded),
              label:AstraText(_confirming?'正在确认主播':'粘贴直播链接')),
            OutlinedButton(onPressed:_outside,child:const AstraText('在浏览器中打开')),
            TextButton(onPressed:_copySearch,child:const AstraText('复制地址')),
          ]),
        ])));
    }
    return web.InAppWebView(key:ValueKey(epoch),
      initialUrlRequest:web.URLRequest(url:web.WebUri.uri(widget.uri)),
      initialSettings:web.InAppWebViewSettings(
        incognito:widget.share!=null,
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
    final share=widget.share!=null;
    String word(String key)=>ClientWords.of(context,key);
    return PopScope<Room>(
      canPop:!widget.available || failed,
      onPopInvokedWithResult:(didPop,_) {
        if (didPop) { _closing=true;_visit++; }
        else { unawaited(_back()); }
      },
      child:Scaffold(appBar:AppBar(
      leading:BackButton(onPressed:_back),
      title:Text(widget.site.title+' · '+word(share?'分享链接':'网页搜索'),maxLines:1,overflow:TextOverflow.ellipsis),
      actions:[
        if(widget.available) IconButton(tooltip:word('重新加载'),onPressed:_restart,icon:const Icon(AstraIcons.refresh)),
        if(widget.available && !failed) PopupMenuButton<String>(
          tooltip:word('更多操作'),onSelected:(choice) {
            if(choice=='paste') { unawaited(_pasteDestination()); }
            else if(choice=='copy') { unawaited(_copySearch()); }
            else { unawaited(_outside()); }
          },itemBuilder:(_)=>const [
            PopupMenuItem(value:'external',child:AstraText('在浏览器中打开')),
            PopupMenuItem(value:'copy',child:AstraText('复制地址')),
            PopupMenuItem(value:'paste',child:AstraText('粘贴直播链接')),
          ]),
        IconButton(tooltip:word('关闭'),onPressed:()=>_close(),icon:const Icon(Icons.close)),
      ]),
      body:SafeArea(child:Column(children:[
        if (share && widget.available && !failed)
          Material(color:Theme.of(context).colorScheme.secondaryContainer,
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),
              child:Row(children:[
                Expanded(child:Text(_document?.host??widget.uri.host,
                  maxLines:1,overflow:TextOverflow.ellipsis)),
                const SizedBox(width:10),
                Flexible(flex:2,child:Align(alignment:AlignmentDirectional.centerEnd,
                  child:FilledButton.icon(onPressed:browser==null || loading || _confirming || _backing?null:_confirmPage,
                    icon:const Icon(Icons.link),label:AstraText(_confirming?'正在确认主播':'识别当前页',
                      textAlign:TextAlign.center,maxLines:2,overflow:TextOverflow.ellipsis)))),
              ]))),
        if(room!=null) Material(color:Theme.of(context).colorScheme.secondaryContainer,
            child:Padding(padding:const EdgeInsets.symmetric(horizontal:12,vertical:6),child:Row(children:[
              Expanded(child:Text(room.name,maxLines:1,overflow:TextOverflow.ellipsis)),
              FilledButton(onPressed:_confirming || _backing || loading?null:()=>_enterSearchResult(room),
                  child:const AstraText('进入直播间')),
            ]))),
        if((loading || _confirming) && widget.available && !failed) const LinearProgressIndicator(minHeight:2),
        Expanded(child:_surface(generation)),
      ]))));
  }
}
