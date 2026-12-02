// Manual, opt-in native research. Never imported by the client or unit tests.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:live_core/live_core.dart';
import 'package:live_danmaku/live_danmaku.dart';
import 'package:live_media/live_media.dart';
import 'package:live_net/live_net.dart';
import 'package:live_player/live_player.dart';
import 'package:live_vod/live_vod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as native;
import 'package:pure_live/app/desktop/app_window_api.dart';
import 'package:pure_live/platform/public_guest.dart';
import 'package:pure_live/platform/tiktok_guest.dart';

const _guestBrowser = PublicGuestBrowser(FixedProxyPolicy());
Future<Object?> _tracedGuest({
  required String site,
  required Uri page,
  required String capture,
  required String script,
  CancelToken? cancel,
}) async {
  final value = await _guestBrowser.run(site: site, page: page, capture: capture, script: script, cancel: cancel);
  if (value is Map<Object?, Object?>) {
    final kind = value['kind'];
    final diagnostic = value['diagnostic'];
    _emit({
      'site': site,
      'stage': 'browser-boundary',
      'result': {
        if (const {
          'categories',
          'catalog',
          'detail',
          'directory',
          'bootstrap',
          'native_request',
          'uninitialized',
          'refused',
          'unavailable',
          'login',
        }.contains(kind))
          'outcome': kind,
        if (diagnostic is Map<Object?, Object?>) ..._safeSummary(diagnostic),
      },
    });
  }
  return value;
}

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
  await _xhsProduct(browser);
  final broker = WebViewTikTokGuest(http: http, proxy: const FixedProxyPolicy(), page: _tracedGuest);
  TikTokDanmakuArgs? selected;
  try {
    final directory = await broker.directory();
    selected = directory.rooms.map((room) => room.danmakuData).whereType<TikTokDanmakuArgs>().firstOrNull;
    _emit({
      'site': 'tiktok',
      'stage': 'product-directory',
      'items': directory.rooms.length,
      'hasMore': directory.hasMore,
    });
  } on Object catch (error) {
    _failure('tiktok', error);
  }
  try {
    final groups = await broker.categories();
    _emit({
      'site': 'tiktok',
      'stage': 'product-categories',
      'categories': groups.fold<int>(0, (count, group) => count + group.children.length),
    });
  } on Object catch (error) {
    _failure('tiktok', error);
  }
  if (selected != null) {
    await _nativeChat(broker, selected);
    final path = Uri.parse(TikTokApi.roomUrl(selected.username));
    final wire = await _probe(browser, 'tiktok', path, _tiktokCapture, _tiktokSnapshot);
    if (wire != null) _decodeWire(wire);
    await _visibleProbe('tiktok', path, _tiktokCapture, _tiktokSnapshot);
  }
  http.close();
  _emit({'stage': 'done', 'physicalDevice': false});
  exit(0);
}

Future<void> _xhsProduct(PublicGuestBrowser browser) async {
  PlaybackSession? session;
  var operation = 'categories';
  try {
    final source = XiaohongshuVideoCatalog(guest: _tracedGuest);
    final categories = await source.categories();
    operation = 'directory';
    final page = await source.page(categories.first);
    _emit({
      'site': 'xiaohongshu',
      'stage': 'product-directory',
      'categories': categories.length,
      'items': page.items.length,
    });
    final selected = page.items.first.video as PublicWebVideo;
    operation = 'detail';
    final parts = await source.detail(selected);
    final part = parts.single;
    _emit({
      'site': 'xiaohongshu',
      'stage': 'product-detail',
      'exactSelectedDetail': part.id == '${selected.id}:1',
      'qualities': part.qualities.length,
    });
    operation = 'native-playback';
    final engine = await MpvEngine.create(
      config: const MpvEngineConfig(platform: MpvPlatform.macos, hardwareDecoding: false),
    );
    session = PlaybackSession(engine: () async => engine, opener: MediaOpener());
    runApp(
      MaterialApp(
        home: Scaffold(body: LiveVideoView(session: session)),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    final quality = part.qualities.first;
    await session.open(
      PlaybackRequest(
        site: 'xiaohongshu',
        plan: PlaybackPlan(
          onDemand: true,
          sources: [
            for (final location in [quality.url, ...quality.backups])
              LineSource(
                LivePlayLine(location, headers: quality.headers, format: quality.format, codec: quality.codec),
              ),
          ],
        ),
        volume: 0,
      ),
    );
    for (
      var i = 0;
      i < 30 && session.state.position < const Duration(seconds: 2) && session.state.status != PlaybackStatus.error;
      i++
    ) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    _emit({
      'site': 'xiaohongshu',
      'stage': 'product-native',
      'positionMs': session.state.position.inMilliseconds,
      'width': engine.player.state.videoParams.w,
      'height': engine.player.state.videoParams.h,
      'advanced': session.state.position >= const Duration(seconds: 2),
      'durationMs': session.state.duration.inMilliseconds,
    });
    await session.pause();
    await session.seek(const Duration(seconds: 5));
    await session.resume();
    for (var i = 0; i < 10 && session.state.position < const Duration(seconds: 6); i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    _emit({
      'site': 'xiaohongshu',
      'stage': 'product-seek',
      'positionMs': session.state.position.inMilliseconds,
      'advanced': session.state.position >= const Duration(seconds: 6),
    });
  } on Object catch (error) {
    _failure('xiaohongshu', error, operation: operation);
  } finally {
    runApp(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: Text('Official guest research')),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    await session?.dispose();
  }
}

Future<void> _nativeChat(WebViewTikTokGuest broker, TikTokDanmakuArgs args) async {
  final connection = TikTokDanmakuConnection(guest: broker);
  var chats = 0;
  var characters = 0;
  var users = 0;
  var ready = false;
  final events = connection.events.listen((event) {
    if (event is DanmakuReady) ready = true;
    if (event is DanmakuReceived && event.message.type == LiveMessageType.chat) {
      chats++;
      characters += event.message.message.runes.length;
      if (event.message.userId.isNotEmpty) users++;
    }
  });
  try {
    await connection.connect(args).timeout(const Duration(seconds: 80));
    for (var i = 0; i < 35 && chats == 0 && connection.status != DanmakuStatus.closed; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    _emit({
      'site': 'tiktok',
      'stage': 'product-native-chat',
      'ready': ready,
      'decodedChats': chats,
      'textCharacters': characters,
      'stableSenders': users,
    });
  } on Object catch (error) {
    _failure('tiktok', error);
  } finally {
    await connection.close();
    await events.cancel();
  }
}

void _decodeWire(Map<Object?, Object?> value) {
  var frames = 0;
  var chats = 0;
  var characters = 0;
  var users = 0;
  final rows = value['privateFrames'];
  if (rows is List<Object?>) {
    for (final row in rows.take(64)) {
      if (row is! Map<Object?, Object?> || row['roomId'] is! String || row['data'] is! String) continue;
      final room = row['roomId']! as String;
      final data = row['data']! as String;
      if (data.length > 131072) continue;
      try {
        final batch = TikTokDanmakuProtocol.decode(base64Decode(data), room);
        frames++;
        for (final message in batch.messages) {
          chats++;
          characters += message.message.runes.length;
          if (message.userId.isNotEmpty) users++;
        }
      } on FormatException {
        continue;
      }
    }
  }
  _emit({
    'site': 'tiktok',
    'stage': 'passive-codec',
    'decodedFrames': frames,
    'decodedChats': chats,
    'textCharacters': characters,
    'stableSenders': users,
  });
}

const _fixedProbeReasons = {
  'Official guest verification response',
  'Official guest content refused',
  'Official native feed contract changed',
  'Official native feed identities changed',
  'Official guest content contract changed',
  'Public video payload missing',
  'Official public SDK unavailable',
  'Public video contract changed',
  'Public video categories missing',
  'Public video categories empty',
  'Selected public category changed',
  'Public video rows missing',
  'Selected category context changed',
  'Selected public video changed',
  'Public video streams missing',
  'No permitted compatible public media',
  'Official guest result missing',
  'Official guest SDK not ready',
  'Official drawer missing',
  'Official drawer empty or unavailable',
  'Official feed missing',
  'Official room identity contract changed',
  'Official drawer response missing',
  'Official drawer sub-tabs changed',
  'Guest drawer contract changed',
  'Official guest operation refused',
  'Guest drawer refused',
  'Guest drawer verification response',
  'Invalid official guest directory request',
  'Guest request ownership unavailable',
  'Invalid official guest socket context',
  'Guest profile ownership unavailable',
};

void _failure(String site, Object error, {String? operation}) => _emit({
  'site': site,
  'stage': 'failed',
  'kind': error is SiteError ? error.kind : error.runtimeType.toString(),
  'operation': ?operation,
  if (error is PlatformException)
    'nativeCode':
        const {'private_profile', 'error', 'channel-error', 'unsupported', 'invalid', 'timeout'}.contains(error.code)
        ? error.code
        : 'other',
  'reason': error is TransportFailure
      ? error.reason.name
      : error is SiteError && _fixedProbeReasons.contains(error.detail)
      ? error.detail
      : null,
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
    if (site == 'tiktok' && value is Map<Object?, Object?>) _decodeWire(value);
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
  'feedVersion',
  'feedRows',
  'videoRows',
  'tokenRows',
  'identityRows',
  'backendStatusCode',
  'sdkStatusCode',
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
  'requestSeen',
  'queryMatched',
  'wireSeen',
  'wireGood',
  'wireRefused',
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
        key == 'outcome' &&
            const {
              'network-rejection',
              'categories',
              'catalog',
              'detail',
              'directory',
              'bootstrap',
              'native_request',
              'uninitialized',
              'refused',
              'unavailable',
              'login',
            }.contains(value) ||
        key == 'from' && const {'active-pinia', 'verified-module'}.contains(value) ||
        key == 'dataKind' && const {'object', 'array', 'undefined'}.contains(value) ||
        (key == 'errorName' || key == 'name') && _errorNames.contains(value) ||
        key == 'feedFactory' && const {'none', 'function', 'undefined'}.contains(value)) {
      result[key] = value;
    } else if (key == 'phase' &&
        const {
          'runtime',
          'categories-request',
          'categories-empty',
          'category-identity',
          'initial-busy',
          'switch-method',
          'replacement-request',
          'category-response',
          'category-retired',
          'drawer-chunk',
          'drawer-module',
          'drawer-response',
          'drawer-request',
          'feed-module',
          'feed-request',
          'feed-response',
          'feed-budget',
          'sdk-verification',
          'official-refused',
        }.contains(value)) {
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
const s=window.__pureLiveOfficialProbe={rows:[],candidates:[],sockets:[],raw:[],rawBytes:0};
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
   socket.addEventListener('message',event=>{row.receivedFrames++;row.receivedBytes+=typeof event.data==='string'?new TextEncoder().encode(event.data).length:event.data instanceof ArrayBuffer||ArrayBuffer.isView(event.data)?event.data.byteLength:event.data instanceof Blob?event.data.size:0;
    Promise.resolve(event.data instanceof Blob?event.data.arrayBuffer():event.data).then(buffer=>{
      const bytes=typeof buffer==='string'?new TextEncoder().encode(buffer):buffer instanceof ArrayBuffer?new Uint8Array(buffer):ArrayBuffer.isView(buffer)?new Uint8Array(buffer.buffer,buffer.byteOffset,buffer.byteLength):null;
      const roomId=u.searchParams.get('room_id');if(!bytes||bytes.length>65536||!roomId)return;
      while(s.raw.length&&(s.raw.length>=64||s.rawBytes+bytes.length>160000)){s.rawBytes-=s.raw.shift().length;}
      let text='';for(let i=0;i<bytes.length;i+=1024)text+=String.fromCharCode(...bytes.subarray(i,i+1024));
      s.raw.push({roomId,data:btoa(text),length:bytes.length});s.rawBytes+=bytes.length;
    }).catch(()=>{});
   });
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
 nextUser:state.candidates?.[0]?.username||null,privateFrames:state.raw||[]};
''';
