// Manual, opt-in native research. Never imported by the client or unit tests.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/live_vod.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:pure_live/app/desktop/app_window_api.dart';
import 'package:pure_live/platform/public_guest.dart';

void _emit(Map<String, Object?> row) {
  stdout.writeln('PUBLIC_GUEST_PROBE ${jsonEncode(row)}');
}

Future<void> main() async {
  if (Platform.environment['PURELIVE_PUBLIC_GUEST_PROBE'] != '1') exit(64);
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: Text('Official guest research')),
    ),
  );
  await WidgetsBinding.instance.endOfFrame;
  if (Platform.isMacOS) {
    await appWindow.waitUntilReadyToShow(
      const AppWindowOptions(
        size: Size(1280, 900),
        title: 'Official guest research',
        titleBarStyle: TitleBarStyle.hidden,
        windowButtonVisibility: true,
      ),
    );
    await appWindow.show();
    await appWindow.focus();
    _emit({
      'stage': 'native-window',
      'visible': await appWindow.isVisible(),
      'controlsVisible': native.WindowManager.instance.getCurrent()?.isWindowControlButtonsVisible,
    });
  }
  const browser = PublicGuestBrowser(FixedProxyPolicy());
  final http = IoLiveHttp();
  _emit({'stage': 'started', 'operatingSystem': Platform.operatingSystem, 'accountVaultAccess': false});
  try {
    final source = KuaishouVideoCatalog(
      http,
      guest: ({required site, required page, required capture, required script, cancel}) async {
        final wrapped = await browser.run(
          site: site,
          page: page,
          capture: capture,
          cancel: cancel,
          script:
              'try{const payload=await(async()=>{$script})();return {ok:true,payload,visibility:document.visibilityState,readyState:document.readyState,width:innerWidth,height:innerHeight};}catch(e){return {ok:false,visibility:document.visibilityState,readyState:document.readyState,width:innerWidth,height:innerHeight};}',
        );
        if (wrapped is! Map<Object?, Object?>) throw const ApiChanged('kuaishou', 'Missing control browser state');
        _emit({'site': 'kuaishou', 'stage': 'control-browser-state', 'result': _safeSummary(wrapped)});
        if (wrapped['ok'] != true) throw const ApiChanged('kuaishou', 'Official control SDK operation failed');
        return wrapped['payload'];
      },
    );
    final categories = await source.categories();
    final page = await source.page(categories.first);
    if (page.items.isEmpty) throw const ApiChanged('kuaishou', 'No public video');
    final selected = page.items.first.video as PublicWebVideo;
    final parts = await source.detail(selected);
    _emit({
      'site': 'kuaishou',
      'stage': 'control',
      'categories': categories.length,
      'items': page.items.length,
      'exactSelectedDetail': parts.single.id == '${selected.id}:1',
      'qualities': parts.single.qualities.length,
    });
  } on Object catch (error) {
    _failure('kuaishou', error);
  } finally {
    http.close();
  }
  await _probe(browser, 'xiaohongshu', Uri.parse('https://www.xiaohongshu.com/explore'), _xhsCapture, _xhsSnapshot);
  final value = await _probe(
    browser,
    'tiktok',
    Uri.parse('https://www.tiktok.com/live'),
    _tiktokCapture,
    _tiktokSnapshot,
  );
  final candidate = value?['nextUser'];
  final username = candidate is String && RegExp(r'^[A-Za-z0-9_.]{1,24}$').hasMatch(candidate) ? candidate : 'qvc';
  await _probe(browser, 'tiktok', Uri.parse('https://www.tiktok.com/@$username/live'), _tiktokCapture, _tiktokSnapshot);
  await _visibleProbe('tiktok', Uri.parse('https://www.tiktok.com/live'), _tiktokCapture, _tiktokSnapshot);
  await _visibleProbe('xiaohongshu', Uri.parse('https://www.xiaohongshu.com/explore'), _xhsCapture, _xhsSnapshot);
  _emit({'stage': 'done', 'physicalDevice': false});
  exit(0);
}

void _failure(String site, Object error) => _emit({
  'site': site,
  'stage': 'failed',
  'kind': error is SiteError ? error.kind : error.runtimeType.toString(),
  'reason': error is TransportFailure ? error.reason.name : null,
});

Future<Map<Object?, Object?>?> _probe(
  PublicGuestBrowser browser,
  String site,
  Uri page,
  String capture,
  String script,
) async {
  try {
    final value = await browser.run(site: site, page: page, capture: capture, script: script);
    if (value is! Map<Object?, Object?> || value['summary'] is! Map<Object?, Object?>) {
      throw ApiChanged(site, 'Missing fixed probe summary');
    }
    final summary = value['summary'];
    if (summary is! Map<Object?, Object?>) throw ApiChanged(site, 'Missing summary object');
    if (utf8.encode(jsonEncode(summary)).length > 65536) throw ApiChanged(site, 'Summary bounds');
    _emit({
      'site': site,
      'stage': page.path == '/live'
          ? 'directory'
          : site == 'tiktok'
          ? 'room'
          : 'ordinary-video',
      'result': _safeSummary(summary),
    });
    return value;
  } on Object catch (error) {
    _failure(site, error);
    return null;
  }
}

Future<void> _visibleProbe(String site, Uri page, String capture, String script) async {
  if (!Platform.isMacOS || !publicGuestPageAllowed(site, page)) return;
  var active = true;
  var executing = false;
  InAppWebViewController? owned;
  final result = Completer<Object?>();
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: InAppWebView(
        initialUrlRequest: URLRequest(url: WebUri.uri(page)),
        initialSettings: InAppWebViewSettings(
          incognito: true,

          userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
        ),
        initialUserScripts: UnmodifiableListView([
          UserScript(source: capture, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START),
        ]),
        onWebViewCreated: (controller) {
          owned = controller;
        },
        onLoadStop: (controller, url) async {
          if (!active || executing) return;
          executing = true;
          final actual = url?.uriValue;
          final location = actual == null
              ? null
              : Uri(
                  scheme: actual.scheme,
                  userInfo: actual.userInfo,
                  host: actual.host,
                  port: actual.hasPort ? actual.port : null,
                  path: actual.path,
                );
          if (location == null || !publicGuestPageAllowed(site, location)) {
            result.completeError(ApiChanged(site, 'Visible control left its approved public page'));
            return;
          }
          try {
            final value = await controller.callAsyncJavaScript(functionBody: script);
            if (!active || result.isCompleted) return;
            if (value == null || value.error != null) throw ApiChanged(site, 'Visible control script failed');
            result.complete(value.value);
          } on Object {
            if (active && !result.isCompleted) {
              result.completeError(ApiChanged(site, 'Visible control operation failed'));
            }
          }
        },
      ),
    ),
  );
  try {
    final value = await result.future.timeout(const Duration(seconds: 61));
    final summary = value is Map<Object?, Object?> ? value['summary'] : null;
    if (summary is! Map<Object?, Object?>) throw ApiChanged(site, 'Visible control summary missing');
    _emit({'site': site, 'stage': 'visible-page-control', 'result': _safeSummary(summary)});
  } on Object catch (error) {
    _failure(site, error);
  } finally {
    active = false;
    try {
      await owned?.stopLoading();
      await owned?.loadUrl(urlRequest: URLRequest(url: WebUri('about:blank')));
    } on Object {
      // Disposing the owned non-persistent view remains the final boundary.
    }
    runApp(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: Text('Official guest research')),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}

const _numericFields = {
  'http',
  'statusCode',
  'code',
  'bytes',
  'count',
  'step',
  'bodyCharacters',
  'itemCount',
  'verifiedLiveCandidates',
  'receivedFrames',
  'receivedBytes',
  'knownMedia',
  'categories',
  'width',
  'height',
};
const _booleanFields = {
  'readOnly',
  'pinia',
  'store',
  'canSwitch',
  'fetching',
  'success',
  'closed',
  'opened',
  'failed',
  'responseSeen',
};
const _schemaArrays = {
  'rootKeys',
  'dataKeys',
  'itemSchema',
  'roomSchema',
  'firstKeys',
  'storeNames',
  'exports',
  'keys',
  'types',
};
const _objects = {'before', 'after', 'feed', 'videoFeed', 'moduleError', 'error'};
const _recordArrays = {'runtimes', 'officialRequestRows', 'wire', 'sockets'};
const _errorNames = {'Error', 'TypeError', 'SyntaxError', 'ReferenceError', 'AbortError', 'TimeoutError'};

Map<String, Object?> _safeSummary(Map<Object?, Object?> input, [int depth = 0]) {
  if (depth > 4) return const {};
  final result = <String, Object?>{};
  for (final entry in input.entries.take(40)) {
    final key = entry.key;
    final value = entry.value;
    if (key is! String) continue;
    if (_numericFields.contains(key) && value is num && value.isFinite && value.abs() <= 2147483647) {
      result[key] = value;
    } else if (_booleanFields.contains(key) && value is bool) {
      result[key] = value;
    } else if (key == 'hasMore' && (value is bool || value == 0 || value == 1)) {
      result[key] = value;
    } else if (_schemaArrays.contains(key) && value is List<Object?>) {
      result[key] = value
          .whereType<String>()
          .where((item) => RegExp(r'^[A-Za-z_$][A-Za-z0-9_.$-]{0,79}$').hasMatch(item))
          .take(40)
          .toList();
    } else if (key == 'categories' && value is List<Object?>) {
      result[key] = value.length;
    } else if (_objects.contains(key) && value is Map<Object?, Object?>) {
      result[key] = _safeSummary(value, depth + 1);
    } else if (key == 'error' && value is bool) {
      result[key] = value;
    } else if (_recordArrays.contains(key) && value is List<Object?>) {
      result[key] = [
        for (final item in value.take(30))
          if (item is Map<Object?, Object?>) _safeSummary(item, depth + 1),
      ];
    } else if (key == 'path' &&
        value is String &&
        value.length < 200 &&
        RegExp(
          r'^/(?:live|explore|@[A-Za-z0-9_.]{1,24}/live|webcast/(?:feed/|feed/drawer_tabs/|im/ws_proxy/[a-z_]+/)|api-live/user/room/|api/sns/(?:web|red)/v[0-9]{1,2}/(?:homefeed|homefeed/category|common/dual_feed))$',
        ).hasMatch(value)) {
      result[key] = value;
    } else if (key == 'categoryPaths' && value is List<Object?>) {
      result[key] = value
          .whereType<String>()
          .where((path) => RegExp(r'^/live/category/[a-z0-9_-]{1,64}$').hasMatch(path))
          .take(30)
          .toList();
    } else if (key == 'host' &&
        const {'webcast-ws.us.tiktok.com', 'webcast-ws.eu.tiktok.com', 'webcast-ws.tiktok.com'}.contains(value)) {
      result[key] = value;
    } else if (key == 'visibility' && const {'visible', 'hidden', 'prerender'}.contains(value) ||
        key == 'readyState' && const {'loading', 'interactive', 'complete'}.contains(value) ||
        key == 'format' && const {'json', 'non-json'}.contains(value) ||
        key == 'outcome' && value == 'network-rejection' ||
        key == 'from' && const {'active-pinia', 'verified-module'}.contains(value) ||
        key == 'dataKind' && const {'object', 'array', 'undefined'}.contains(value) ||
        (key == 'errorName' || key == 'name') && _errorNames.contains(value) ||
        key == 'feedFactory' && const {'none', 'function', 'undefined'}.contains(value)) {
      result[key] = value;
    } else if (key == 'category' && value is String && RegExp(r'^[a-zA-Z0-9_.-]{1,80}$').hasMatch(value)) {
      result[key] = value;
    } else if (key == 'categoryKeys' && value is List<Object?>) {
      result[key] = value
          .whereType<String>()
          .where((item) => RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,79}$').hasMatch(item))
          .take(30)
          .toList();
    }
  }
  return result;
}

const _tiktokCapture = r'''
(()=>{
const s=window.__pureLiveOfficialProbe={rows:[],candidates:[],sockets:[]};
const allowed=(uri)=>['www.tiktok.com','webcast.us.tiktok.com','webcast.eu.tiktok.com','webcast.tiktok.com'].includes(uri.hostname)&&['/webcast/feed/','/webcast/feed/drawer_tabs/','/api-live/user/room/'].some(p=>uri.pathname.startsWith(p));
function consume(url,status,text){try{
 const u=new URL(url,location.href);if(!allowed(u)||text.length>4194304||s.rows.length>=30)return;
 let root;try{root=JSON.parse(text);}catch(_){s.rows.push({path:u.pathname,http:status,format:'non-json',bytes:text.length});return;}
 const list=Array.isArray(root.data)?root.data.flat(1):[];
 const rooms=[];
 for(const item of list.slice(0,100)){
  const room=item?.data,owner=room?.owner;
  const username=owner?.display_id;
  const id=owner?.own_room?.room_ids_str?.[0]||room?.id_str;
  if(typeof username==='string'&&/^[A-Za-z0-9_.]{1,24}$/.test(username)&&typeof id==='string'&&/^[0-9]{10,22}$/.test(id)&&room.status===2){
   rooms.push({username,id});
   if(s.candidates.length<10&&!s.candidates.some(x=>x.username===username))s.candidates.push({username,id});
  }
 }
 s.rows.push({path:u.pathname,http:status,format:'json',statusCode:root.status_code,rootKeys:Object.keys(root).slice(0,30),dataKind:Array.isArray(root.data)?'array':typeof root.data,itemCount:list.length,verifiedLiveCandidates:rooms.length,hasMore:root.extra?.has_more,
  itemSchema:list[0]&&typeof list[0]==='object'?Object.keys(list[0]).slice(0,30):[],roomSchema:list[0]?.data?Object.keys(list[0].data).slice(0,40):[]});
}catch(_){} }
const f=window.fetch;
window.fetch=async function(input,init){
 const url=typeof input==='string'?input:input.url;
 try{const r=await f.apply(this,arguments);r.clone().text().then(t=>consume(url,r.status,t)).catch(()=>{});return r;}
 catch(e){try{const u=new URL(url,location.href);if(allowed(u)&&s.rows.length<30)s.rows.push({path:u.pathname,outcome:'network-rejection',errorName:String(e.name)});}catch(_){}throw e;}
};
const open=XMLHttpRequest.prototype.open,send=XMLHttpRequest.prototype.send;
XMLHttpRequest.prototype.open=function(m,u){this.__pureProbeUrl=String(u);return open.apply(this,arguments);};
XMLHttpRequest.prototype.send=function(){this.addEventListener('load',()=>{try{if(this.responseType==='json')consume(this.responseURL||this.__pureProbeUrl,this.status,JSON.stringify(this.response));else consume(this.responseURL||this.__pureProbeUrl,this.status,this.responseText);}catch(_){}},{once:true});return send.apply(this,arguments);};
const Socket=window.WebSocket;
window.WebSocket=new Proxy(Socket,{construct(target,args,newTarget){
 const socket=Reflect.construct(target,args,newTarget);
 try{
  const u=new URL(socket.url);
  if(u.protocol==='wss:'&&['webcast-ws.us.tiktok.com','webcast-ws.eu.tiktok.com','webcast-ws.tiktok.com'].includes(u.hostname)&&u.pathname.startsWith('/webcast/im/')&&s.sockets.length<4){
   const row={host:u.hostname,path:u.pathname,opened:socket.readyState===1,failed:false,receivedFrames:0,receivedBytes:0,closed:false};s.sockets.push(row);
   socket.addEventListener('open',()=>{row.opened=true;});
   socket.addEventListener('error',()=>{row.failed=true;});
   socket.addEventListener('message',event=>{row.receivedFrames++;row.receivedBytes+=typeof event.data==='string'?new TextEncoder().encode(event.data).length:event.data instanceof ArrayBuffer||ArrayBuffer.isView(event.data)?event.data.byteLength:event.data instanceof Blob?event.data.size:0;});
   socket.addEventListener('close',()=>{row.closed=true;});
  }
 }catch(_){}
 return socket;
}});
})();
''';

const _tiktokSnapshot = r'''
for(let n=0;n<400;n++){
 const s=window.__pureLiveOfficialProbe;
 if(n>60&&(s?.candidates.length||s?.sockets.some(row=>row.receivedFrames>0)))break;
 await new Promise(resolve=>setTimeout(resolve,100));
}
const state=window.__pureLiveOfficialProbe||{};
const categories=[];
for(const anchor of Array.from(document.querySelectorAll('a[href]')).slice(0,1500))try{
 const u=new URL(anchor.href,location.href);
 if(u.origin===location.origin&&/^\/live\/category\/[a-z0-9_-]{1,64}$/.test(u.pathname)&&categories.length<30&&!categories.includes(u.pathname))categories.push(u.pathname);
}catch(_){}
return {summary:{path:location.pathname,visibility:document.visibilityState,readyState:document.readyState,width:innerWidth,height:innerHeight,bodyCharacters:document.body?.innerText.length||0,officialRequestRows:state.rows||[],verifiedLiveCandidates:state.candidates?.length||0,categoryPaths:categories,sockets:state.sockets||[],readOnly:true},
 nextUser:state.candidates?.[0]?.username||null};
''';

const _xhsCapture = '''
(function () {
  const state = window.__pureliveXhsWire = { rows: [] };
  function consume(url, status, body) {
    try {
      const uri = new URL(url, location.href);
      if (!['homefeed', 'common/dual_feed'].some(x => uri.pathname.includes(x))) return;
      const root = typeof body === 'string' ? JSON.parse(body) : body;
      const data = root?.data;
      const row = { path: uri.pathname, http: status, success: root?.success, code: root?.code,
        rootKeys: root && typeof root === 'object' ? Object.keys(root) : [],
        dataKeys: data && typeof data === 'object' ? Object.keys(data) : [],
        itemCount: Array.isArray(data?.items) ? data.items.length : Array.isArray(data) ? data.length : null };
      if (state.rows.length < 12) state.rows.push(row);
    } catch (_) {}
  }
  const f = window.fetch;
  window.fetch = async function (input, init) {
    const r = await f.apply(this, arguments);
    r.clone().text().then(t => { if (t.length < 4194304) consume(typeof input === 'string' ? input : input.url, r.status, t); }).catch(() => {});
    return r;
  };
  const open = XMLHttpRequest.prototype.open, send = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function (m, u) { this.__xhsWireUrl = String(u); return open.apply(this, arguments); };
  XMLHttpRequest.prototype.send = function () {
    this.addEventListener('load', () => { try { consume(this.responseURL || this.__xhsWireUrl, this.status,
      this.responseType === 'json' ? this.response : this.responseText); } catch (_) {} }, { once: true });
    return send.apply(this, arguments);
  };
})();
''';

const _xhsSnapshot = r'''
const summary={path:location.pathname,visibility:document.visibilityState,readyState:document.readyState,width:innerWidth,height:innerHeight,runtimes:[]};let store=null,pinia=null,capturedReq=null;
for(let n=0;n<300;n++){
 const app=document.querySelector('#app')?.__vue_app__;
 pinia=app?.config?.globalProperties?.$pinia;
 if(pinia?._s?.get('feed')){store=pinia._s.get('feed');summary.from='active-pinia';break;}
 const a=window.webpackChunkxhs_pc_web;
 if(Array.isArray(a)&&a.push!==Array.prototype.push){
  if(!capturedReq)try{a.push([['purelive-public-read-'+Date.now()],{},r=>{capturedReq=r;}]);}catch(_){}
  const req=capturedReq;
  if(req&&typeof req.m?.[46893]==='function'){
   const files=Array.from(document.scripts).map(x=>x.src);
   if(files.some(x=>x.endsWith('/index.7450b53e.js'))){
    try{const module=req(46893);summary.exports=Object.keys(module);const define=module.NW;
     if(typeof define==='function'){const value=define(pinia);if(typeof value.getHomefeedCategory==='function'){store=value;summary.from='verified-module';break;}}
    }catch(e){summary.moduleError={name:e?.name};}
   }
  }
  if(n%50===0)summary.runtimes.push({step:n,keys:req?Object.keys(req):[],count:req?Object.keys(req.m||{}).length:0,feedFactory:req?typeof req.m?.[46893]:'none'});
 }
 await new Promise(r=>setTimeout(r,100));
}
summary.store=!!store;summary.pinia=!!pinia;summary.storeNames=pinia?Array.from(pinia._s.keys()).slice(0,40):[];
if(store){try{
 summary.before={fetching:store.isFetching,error:store.isError,category:store.query?.category};await store.getHomefeedCategory();const unref=v=>v&&v.__v_isRef?v.value:v;const value=unref(store.channels);
 const categories=Array.isArray(value)?value:Array.isArray(value?.categories)?value.categories:Array.isArray(value?.data?.categories)?value.data.categories:null;
 summary.categoryKeys=value&&typeof value==='object'?Object.keys(value):typeof value;
 summary.categories=categories?.slice(0,50).map(x=>({id:x.id,name:x.name}))||null;
 if(categories?.length){
 await store.fetchFeeds();for(let n=0;n<60&&unref(store.isFetching);n++)await new Promise(r=>setTimeout(r,100));
 let list=unref(store.feeds)||[];summary.feed={count:list.length,firstKeys:list[0]?Object.keys(list[0]):[],types:Array.from(new Set(list.map(x=>x.noteCard?.type||x.note_card?.type)))};
 summary.after={fetching:unref(store.isFetching),error:unref(store.isError),category:store.query?.category};
 const denied=(window.__pureliveXhsWire?.rows||[]).some(r=>[401,403,406,461].includes(r.http)||r.success===false||(r.code!==undefined&&r.code!==0));
 const video=categories.find(x=>x.id==='homefeed.video_v3');
 summary.canSwitch=typeof store.switchCategory==='function';
 if(!denied&&!list.length&&video&&summary.canSwitch){await store.switchCategory(video.id);await new Promise(r=>setTimeout(r,2000));for(let n=0;n<80&&unref(store.isFetching);n++)await new Promise(r=>setTimeout(r,100));list=unref(store.feeds)||[];summary.videoFeed={count:list.length,firstKeys:list[0]?Object.keys(list[0]):[],category:store.query?.category};}
 summary.wire=window.__pureliveXhsWire?.rows||[];
}
}catch(e){summary.error={name:e?.name,code:typeof e?.code==='number'?e.code:null};}}
return {summary};
''';
