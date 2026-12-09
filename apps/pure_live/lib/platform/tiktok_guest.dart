import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:pure_live/platform/public_guest.dart';

/// Structural boundary also used by deterministic browser-free tests.
typedef TikTokOfficialPage = Future<Object?> Function({
  required String site,
  required Uri page,
  required String capture,
  required String script,
  CancelToken? cancel,
});

/// Official anonymous SDK discovery and short-lived socket bootstrap.
/// Account storage and external signing providers are deliberately absent.
final class WebViewTikTokGuest implements TikTokGuest {
  /// The app supplies the same proxy policy to its browser and native HTTP.
  new({required this.http, required ProxyPolicy proxy, TikTokOfficialPage? page})
    : _page = page ?? PublicGuestBrowser(proxy).run;

  static final RegExp _webcastHostPattern = RegExp(
    r'^webcast(?:[a-z0-9-]{0,48}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?)?\.tiktok\.com$',
  );

  /// Whether [host] is an official TikTok webcast feed/drawer HTTPS host
  /// (`www.tiktok.com` or a regional `webcast*.tiktok.com` host).
  static bool isAllowedWebcastHost(String host) {
    final normalized = host.trim().toLowerCase();
    return normalized == 'www.tiktok.com' || _webcastHostPattern.hasMatch(normalized);
  }

  /// Anonymous app transport; only an actual SDK-produced read request may
  /// cross this boundary when a browser cannot expose the response.
  final LiveHttp http;
  final TikTokOfficialPage _page;

  void _check(CancelToken? cancel) {
    if (cancel?.isCancelled ?? false) throw const TransportFailure('tiktok', TransportReason.cancelled);
  }

  Future<Map<String, dynamic>> _call(Map<String, Object?> options, {Uri? page, CancelToken? cancel}) async {
    _check(cancel);
    final raw = await _page(
      site: 'tiktok',
      page: page ?? Uri.parse('https://www.tiktok.com/live'),
      capture: _capture,
      script: _operation.replaceFirst('__PURELIVE_OPTIONS__', jsonEncode(options)),
      cancel: cancel,
    );
    _check(cancel);
    if (raw is! Map<Object?, Object?> || raw.keys.any((key) => key is! String)) {
      throw const ApiChanged('tiktok', 'Official guest result missing');
    }
    // StandardMessageCodec on Apple returns object-keyed maps, unlike the
    // JSON-decoded Android/Linux result. Validate keys before normalizing.
    final value = Map<String, dynamic>.from(raw);
    switch (value['kind']) {
      case 'native_request':
        return await _nativeOfficialRead(value, options, cancel);
      case 'categories' || 'directory' || 'bootstrap':
        return value;
      case 'login':
        throw const NeedsLogin('tiktok', 'This room requires login');
      case 'region_blocked':
        throw const RegionBlocked('tiktok', 'TikTok LIVE is unavailable in this region');
      case 'refused':
        throw const RiskControl('tiktok', detail: 'Official guest operation refused');
      case 'unavailable':
        throw const StreamUnavailable('tiktok', 'Current guest room unavailable');
      default:
        throw const ApiChanged('tiktok', 'Official guest SDK not ready');
    }
  }

  /// A fallback is not an unsigned or reconstructed request. The official
  /// SDK produced this exact URL and visitor headers in the owning page.
  Future<Map<String, dynamic>> _nativeOfficialRead(
    Map<String, dynamic> value,
    Map<String, Object?> options,
    CancelToken? cancel,
  ) async {
    final feed = options['mode'] == 'directory';
    final context = options['category'];
    final kind = context is Map ? context['kind'] : null;
    final tag = context is Map ? context['tag'] : '';
    final channel = switch (kind) {
      'gaming' => '1111009',
      'lifestyle' => '1222001',
      'action' => '1111012',
      null => '87',
      _ => '',
    };
    final location = value['location'];
    final uri = location is String && location.length <= 16384 ? Uri.tryParse(location) : null;
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        uri.port != 443 ||
        !isAllowedWebcastHost(uri.host) ||
        (feed
            ? uri.path != '/webcast/feed/' ||
                  channel.isEmpty ||
                  uri.queryParametersAll['channel_id']?.length != 1 ||
                  uri.queryParameters['channel_id'] != channel ||
                  (uri.queryParametersAll['related_live_tag']?.length ?? 0) > 1 ||
                  (uri.queryParameters['related_live_tag'] ?? '') != tag
            : uri.path != '/webcast/feed/drawer_tabs/' ||
                  uri.queryParametersAll['scene']?.length != 1 ||
                  uri.queryParameters['scene'] != '2')) {
      throw const ApiChanged('tiktok', 'Invalid official guest directory request');
    }
    final headers = <String, String>{};
    if (value['headers'] case final Map<Object?, Object?> values) {
      for (final entry in values.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is! String || value is! String || value.length > 16384 || value.contains(RegExp(r'[\r\n]'))) {
          throw const ApiChanged('tiktok', 'Invalid official visitor header');
        }
        final name = key.toLowerCase();
        if (const {
              'cookie',
              'user-agent',
              'origin',
              'referer',
              'accept',
              'accept-language',
              'content-type',
            }.contains(name) ||
            RegExp(r'^x-[a-z0-9-]{1,48}$').hasMatch(name)) {
          headers[name] = value;
        }
      }
    }
    if (headers['origin'] != 'https://www.tiktok.com' ||
        RegExp(
          r'(?:^|;)\s*(?:sessionid|sessionid_ss|sid_tt|sid_guard)\s*=',
          caseSensitive: false,
        ).hasMatch(headers['cookie'] ?? '')) {
      throw const ApiChanged('tiktok', 'Guest request ownership unavailable');
    }
    final response = await http.send(
      LiveRequest(site: 'tiktok', url: uri, headers: headers, cancel: cancel, followRedirects: false),
    );
    _check(cancel);
    if (response.status == 451) {
      throw const RegionBlocked('tiktok', 'Guest directory unavailable in this region');
    }
    if (response.status == 429) {
      throw const RateLimited('tiktok', detail: 'Guest directory rate-limited');
    }
    if (const {401, 403}.contains(response.status)) {
      throw const RiskControl('tiktok', detail: 'Guest drawer refused');
    }
    if (response.status != 200) throw const NetworkFailure('tiktok', 'Guest drawer HTTP failure');
    if (response.bytes.isEmpty || response.text.trim().isEmpty) {
      throw const NetworkFailure('tiktok', 'Official guest response body unavailable');
    }
    if (response.bytes.length > 4 * 1024 * 1024) throw const ApiChanged('tiktok', 'Guest drawer bounds');
    Object? decoded;
    try {
      decoded = jsonDecode(response.text);
    } on FormatException {
      throw const RiskControl('tiktok', detail: 'Official guest verification response');
    }
    if (decoded is! Map<String, dynamic>) throw const ApiChanged('tiktok', 'Official guest envelope changed');
    final code = jsonInt(decoded['status_code']);
    if (code != null && code != 0) throw const RiskControl('tiktok', detail: 'Official guest content refused');
    if (code != 0 || decoded['data'] is! List) {
      throw const ApiChanged('tiktok', 'Official guest content contract changed');
    }
    return feed ? projectFeed(decoded) : projectDrawer(decoded);
  }

  /// Current successful official feed only; streams and visitor capabilities
  /// never enter room/history storage through this projection.
  static Map<String, dynamic> projectFeed(Map<String, dynamic> response) {
    final raw = response['data'];
    if (jsonInt(response['status_code']) != 0 || raw is! List || raw.length > 100) {
      throw const ApiChanged('tiktok', 'Official native feed contract changed');
    }
    final rows = <Object?>[];
    for (final item in raw) {
      if (item is List) {
        rows.addAll(item.take(100 - rows.length));
      } else {
        rows.add(item);
      }
      if (rows.length >= 100) break;
    }
    final rooms = <Map<String, Object?>>[];
    var liveCandidates = 0;
    String image(Object? value) {
      if (value is String) return value;
      if (value is Map) {
        final values = value['url_list'];
        if (values is List) return values.whereType<String>().firstOrNull ?? '';
      }
      return '';
    }

    for (final item in rows) {
      if (item is! Map || item['data'] is! Map) continue;
      final data = item['data'] as Map;
      if (jsonInt(data['status']) != 2) continue;
      liveCandidates++;
      final owner = data['owner'];
      if (owner is! Map) continue;
      final username = TikTokLink.normalizeUsername(jsonString(owner['display_id']) ?? '');
      final ownRoom = owner['own_room'];
      final ids = ownRoom is Map ? ownRoom['room_ids_str'] : null;
      final id = data['id_str'] is String
          ? data['id_str'] as String
          : ids is List
          ? ids.whereType<String>().firstOrNull
          : null;
      if (username == null || id == null || TikTokLink.normalizeLiveRoomId(id) == null) continue;
      rooms.add({
        'username': username,
        'roomId': id,
        'status': 2,
        'title': jsonString(data['title']) ?? '',
        'nickname': jsonString(owner['nickname']) ?? '',
        'ownerId': owner['id_str'] is String ? owner['id_str'] : '',
        'cover': image(data['cover']),
        'avatar': image(owner['avatar_thumb'] ?? owner['avatar_medium']),
        'online': jsonString(data['user_count']) ?? '',
        'ageRestricted': data['age_restricted'] == true || data['age_restricted'] == 1,
      });
    }
    if (liveCandidates > 0 && rooms.isEmpty) {
      throw const ApiChanged('tiktok', 'Official native feed identities changed');
    }
    return {'kind': 'directory', 'rooms': rooms.take(60).toList(), 'hasMore': false, 'finiteSnapshot': true};
  }

  /// Actual scene-2 sub-tabs, preserving official namespace and tag.
  static Map<String, dynamic> projectDrawer(Map<String, dynamic> response) {
    final data = response['data'];
    if (jsonInt(response['status_code']) != 0 || data is! List || data.length > 20) {
      throw const ApiChanged('tiktok', 'Official drawer response missing');
    }
    final groups = <Map<String, Object?>>[];
    for (final kind in const ['gaming', 'lifestyle']) {
      final parent = data.whereType<Map<Object?, Object?>>().where((value) => value['tab_type'] == kind).firstOrNull;
      if (parent == null) continue;
      final rows = parent['sub_tabs'];
      if (rows is! List || rows.length > 512) throw const ApiChanged('tiktok', 'Official drawer sub-tabs changed');
      final items = <Map<String, Object?>>[];
      for (final row in rows) {
        if (row is! Map) continue;
        final tag = jsonString(row['tab_type']) ?? '';
        final name = jsonString(row['tab_name'])?.trim() ?? '';
        if (!TikTokGuestApi.validTag(tag) || name.isEmpty || kind == 'lifestyle' && tag == 'lifestyle') continue;
        final cover = row['cover_url'];
        final image = cover is Map
            ? (cover['url_list'] is List ? (cover['url_list'] as List).whereType<String>().firstOrNull : null)
            : cover;
        items.add({'id': tag, 'name': name, 'cover': normalizeImageUrl(image)});
      }
      groups.add({
        'kind': kind,
        'name': jsonString(parent['tab_name']) ?? (kind == 'gaming' ? '游戏' : '生活'),
        'items': items,
      });
    }
    return {'kind': 'categories', 'groups': groups};
  }

  @override
  Future<List<LiveCategory>> categories({CancelToken? cancel}) async => TikTokGuestApi.categories(
    await _call(
      const {'mode': 'categories'},
      page: Uri.parse('https://www.tiktok.com/live/category/gaming'),
      cancel: cancel,
    ),
  );

  @override
  Future<LiveDirectoryPage> directory({int page = 1, LiveArea? category, CancelToken? cancel}) async {
    _check(cancel);
    if (page < 1 || page > 10000) throw RangeError.range(page, 1, 10000, 'page');
    if (category != null &&
        (category.platform != 'tiktok' ||
            !TikTokGuestApi.kinds.contains(category.areaType) ||
            !TikTokGuestApi.validTag(category.areaId))) {
      throw const FormatException('Invalid TikTok category context');
    }
    // One finite visitor operation returns its entire bounded live snapshot.
    // There is no mutable cross-listing page cache or replayed profile cursor.
    if (page > 1) return LiveDirectoryPage(rooms: const [], page: page, hasMore: false);
    final value = await _call({
      'mode': 'directory',
      if (category != null) 'category': {'kind': category.areaType, 'tag': category.areaId},
    }, cancel: cancel);
    _check(cancel);
    final current = TikTokGuestApi.directory(value, page: 1);
    return LiveDirectoryPage(rooms: current.rooms, page: page, hasMore: false);
  }

  @override
  Future<TikTokSocketSeed> bootstrap(TikTokDanmakuArgs room, {CancelToken? cancel}) async {
    final username = TikTokLink.normalizeUsername(room.username);
    final id = TikTokLink.normalizeLiveRoomId(room.liveRoomId);
    if (username == null || id == null) throw const ApiChanged('tiktok', 'Invalid public room bootstrap');
    final result = await _call(
      {'mode': 'bootstrap', 'username': username, 'roomId': id},
      page: Uri.parse(TikTokApi.roomUrl(username)),
      cancel: cancel,
    );
    final headers = <String, String>{};
    if (result['headers'] case final Map<Object?, Object?> values) {
      for (final entry in values.entries) {
        if (entry.key is! String || entry.value is! String) {
          throw const ApiChanged('tiktok', 'Invalid visitor transport context');
        }
        headers[entry.key! as String] = entry.value! as String;
      }
    }
    return TikTokSocketSeed(
      username: username,
      liveRoomId: id,
      location: jsonString(result['location']) ?? '',
      headers: headers,
    );
  }
}

const _capture = r'''
(()=>{
if(window.__pureLiveTiktokGuest)return;
const s=window.__pureLiveTiktokGuest={request:null,natural:null,feeds:new Map(),drawer:null,failedFeeds:new Map(),responseSeq:0,lastHttp:null,requestSeq:0,seeds:[],req:null};
function isWebcastHost(host){const h=String(host||'').toLowerCase();return h==='www.tiktok.com'||/^webcast(?:[a-z0-9-]{0,48}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,30}[a-z0-9])?)?\.tiktok\.com$/.test(h);}
function requestInfo(url,init){try{const u=new URL(url,location.href);
 if(u.protocol!=='https:'||!isWebcastHost(u.hostname))return null;
 if(!['/webcast/feed/','/webcast/feed/drawer_tabs/'].includes(u.pathname))return null;
 return {u,init,seq:++s.requestSeq};}catch(_){return null;}}
function failed(info){if(!info)return;
 const headers={};try{new Headers(info.init?.headers).forEach((value,key)=>{if(key!=='authorization'&&key!=='cookie'&&value.length<=4096)headers[key]=value;});}catch(_){}
 const request={location:info.u.href,headers,seq:info.seq};
 if(info.u.pathname==='/webcast/feed/drawer_tabs/')s.request=request;
 else{const key=(info.u.searchParams.get('channel_id')||'')+':'+(info.u.searchParams.get('related_live_tag')||'');
  if(key.length<=150){s.failedFeeds.set(key,request);while(s.failedFeeds.size>8)s.failedFeeds.delete(s.failedFeeds.keys().next().value);}
 }
}
function received(info,status,text,logId){try{
 if(info){s.responseSeq++;s.lastHttp=status;}
 if(!info||status!==200||text.length>4194304)return;
 const root=JSON.parse(text);if(root.status_code!==0||!Array.isArray(root.data))return;
 if(info.u.pathname==='/webcast/feed/drawer_tabs/'){
  if(info.u.searchParams.get('scene')==='2'){s.drawer=root;if(typeof logId==='string'&&logId&&logId.length<=128)s.drawer.__headers={log_id:logId};}
  return;
 }
 s.natural={root,channel:info.u.searchParams.get('channel_id'),tag:info.u.searchParams.get('related_live_tag')||'',
  deviceType:info.u.searchParams.get('device_type'),nonPersonalized:info.u.searchParams.get('is_non_personalized')};
 const key=s.natural.channel+':'+s.natural.tag;
 if(key.length<=150){s.feeds.set(key,s.natural);while(s.feeds.size>8)s.feeds.delete(s.feeds.keys().next().value);}
}catch(_){} }
const fetch=window.fetch;
window.fetch=async function(input,init){
 const inherited=typeof Request==='function'&&input instanceof Request?input.headers:undefined;
 const effective={...init,headers:init?.headers===undefined?inherited:init.headers};
 const url=typeof input==='string'||input instanceof URL?String(input):input?.url;
 const info=requestInfo(url,effective);
 try{const result=await fetch.apply(this,arguments);if(info)result.clone().text().then(text=>received(info,result.status,text,result.headers.get('x-tt-logid'))).catch(()=>{});return result;}
 catch(error){failed(info);throw error;}};
const open=XMLHttpRequest.prototype.open,send=XMLHttpRequest.prototype.send,setHeader=XMLHttpRequest.prototype.setRequestHeader;
XMLHttpRequest.prototype.open=function(method,url){this.__plTiktok=requestInfo(String(url),{headers:{}});return open.apply(this,arguments);};
if(typeof setHeader==='function')XMLHttpRequest.prototype.setRequestHeader=function(name,value){
 const result=setHeader.call(this,name,value),info=this.__plTiktok;
 if(info&&typeof name==='string'&&typeof value==='string'&&value.length<=4096){
  try{const headers=new Headers(info.init?.headers);headers.append(name,value);info.init={...info.init,headers};}catch(_){}
 }
 return result;
};
XMLHttpRequest.prototype.send=function(){const info=this.__plTiktok;
 this.addEventListener('error',()=>failed(info),{once:true});
 this.addEventListener('load',()=>{try{if(this.status===0)failed(info);received(info,this.status,this.responseType==='json'?JSON.stringify(this.response):this.responseText,this.getResponseHeader('x-tt-logid'));}catch(_){}},{once:true});return send.apply(this,arguments);
};
const Socket=window.WebSocket;
window.WebSocket=new Proxy(Socket,{construct(target,args,newTarget){const socket=Reflect.construct(target,args,newTarget);
 try{const u=new URL(socket.url);
  if(u.protocol==='wss:'&&['webcast-ws.us.tiktok.com','webcast-ws.eu.tiktok.com','webcast-ws.tiktok.com'].includes(u.hostname)&&u.pathname==='/webcast/im/ws_proxy/ws_reuse_supplement/'){
   const seed={location:socket.url,roomId:u.searchParams.get('room_id'),socket,opened:socket.readyState===1,failed:false,closed:false};s.seeds.push(seed);while(s.seeds.length>4)s.seeds.shift();
   socket.addEventListener('open',()=>{seed.opened=true;});socket.addEventListener('error',()=>{seed.failed=true;});socket.addEventListener('close',()=>{seed.closed=true;});
  }
 }catch(_){}return socket;}});
})();
''';

const _operation = r'''
const options=__PURELIVE_OPTIONS__,state=()=>window.__pureLiveTiktokGuest;
const deadline=Date.now()+40000,pause=()=>new Promise(resolve=>setTimeout(resolve,100));
function failed(phase,kind='uninitialized',statusCode,root){return{kind,diagnostic:{phase,
 ...(typeof statusCode==='number'?{statusCode}:{}),responseSeen:(state()?.responseSeq||0)>0,requestSeen:(state()?.requestSeq||0)>0,
 ...(typeof root?.status_code==='number'?{backendStatusCode:root.status_code}:{}),...(typeof root?.statusCode==='number'?{sdkStatusCode:root.statusCode}:{}),
 rootKeys:root&&typeof root==='object'?Object.keys(root).slice(0,30):[],dataKeys:root?.data&&typeof root.data==='object'?Object.keys(root.data).slice(0,30):[],
 dataKind:Array.isArray(root)?'array':typeof root,http:typeof root?.status==='number'?root.status:state()?.lastHttp}};}
function refusedOrChanged(phase,root){
 // The official verifier's sentinel is an interruption, not a JSON response
 // or permission to replay the request through a different transport.
 if(root?.statusCode===-1)return failed('sdk-verification','refused',-1,root);
 return failed(phase,typeof root?.status_code==='number'&&root.status_code!==0?'refused':'uninitialized',root?.status_code,root);
}
function runtime(){const s=state(),chunks=window.rspackChunk_tiktok_webapp_live;
 if(!s)return null;
 if(!Array.isArray(chunks)||chunks.push===Array.prototype.push){s.req=null;s.reqChunks=null;s.reqPush=null;return null;}
 // LIVE and ordinary Explore have separate loader/state owners. The live
 // prefetch loader may be replaced while the mounted official page starts.
 if(s.req&&s.reqChunks===chunks&&s.reqPush===chunks.push)return s.req;
 s.req=null;s.reqChunks=chunks;s.reqPush=chunks.push;
 try{chunks.push([['purelive-read-'+Date.now()],{},req=>{s.req=req;}]);}catch(_){}return s.req;
}

function chatId(value){return typeof value==='string'&&/^[A-Za-z0-9_-]{1,64}$/.test(value)||typeof value==='number'&&Number.isSafeInteger(value)&&value>=0&&value<=2147483647;}
function chatLiteral(text){const value=/^["']/.test(text)?text.slice(1,-1):Number(text);return chatId(value)?value:null;}
function chatEscape(text){return text.replace(/[.*+?^${}()|[\]\\]/g,'\\$&');}
function chatDescriptor(source){
 const markers=['setAcrawler','EnableSocketResume','clusterRegion','clientEnter','wsDirect','fetchBeforeWsSuccess'];
 if(!markers.every(marker=>source.includes(marker)))return null;
 if(source.length>262144)return{invalid:true};
 const formal=source.slice(0,source.indexOf('{')).match(/\(([^)]*)\)/),loader=formal?.[1].split(',').map(x=>x.trim())[2];
 if(!loader||!/^[A-Za-z_$][\w$]*$/.test(loader))return{invalid:true};
 const name=chatEscape(loader),literal='(?:"[A-Za-z0-9_-]{1,64}"|\'[A-Za-z0-9_-]{1,64}\'|[0-9]{1,10})';
 const pattern=new RegExp('Promise\\.all\\(\\s*\\[([^\\]]{1,4096})\\]\\s*\\)\\.then\\(\\s*'+name+'\\.bind\\(\\s*'+name+'\\s*,\\s*('+literal+')\\s*\\)\\s*\\)','g');
 const imports=Array.from(source.matchAll(pattern));if(imports.length!==1)return{invalid:true};
 const calls=new RegExp(name+'\\.e\\(\\s*('+literal+')\\s*\\)','g'),inner=imports[0][1];
 const chunks=Array.from(inner.matchAll(calls)).map(m=>chatLiteral(m[1])),sdk=chatLiteral(imports[0][2]);
 if(!chatId(sdk)||!chunks.length||chunks.length>16||chunks.some(x=>!chatId(x))||new Set(chunks.map(String)).size!==chunks.length||inner.replace(calls,'').replace(/[,\s]/g,''))return{invalid:true};
 const aliases=new Map(Array.from(source.matchAll(new RegExp('([A-Za-z_$][\\w$]*)\\s*=\\s*'+name+'\\(\\s*('+literal+')\\s*\\)','g'))).map(m=>[m[1],chatLiteral(m[2])]));
 function binding(matches){const rows=Array.from(new Map(matches.filter(m=>aliases.has(m[1])).map(m=>{const x={module:aliases.get(m[1]),key:m[2]};return[JSON.stringify(x),x];})).values());return rows.length===1?rows[0]:null;}
 const app=binding(Array.from(source.matchAll(/([A-Za-z_$][\w$]*)\.([A-Za-z_$][\w$]*)\.clusterRegion\b/g)));
 const cluster=binding(Array.from(source.matchAll(/([A-Za-z_$][\w$]*)\.([A-Za-z_$][\w$]*)\.(?:US_TTP|EU_TTP)\b/g)));
 const host=Array.from(source.matchAll(/host\s*:\s*\(\s*0\s*,\s*([A-Za-z_$][\w$]*)\.([A-Za-z_$][\w$]*)\s*\)\s*\(\s*\1\.([A-Za-z_$][\w$]*)\.Webcast\s*\)/g));
 const names=Array.from(source.matchAll(/appName\s*:\s*(?:String\(\s*)?([A-Za-z_$][\w$]*)\.([A-Za-z_$][\w$]*)/g));
 const appName=binding(names);
 if(!app||!cluster||!appName||host.length!==1||!aliases.has(host[0][1]))return{invalid:true};
 return{sdk,chunks,app,cluster,appName,regional:{module:aliases.get(host[0][1]),resolve:host[0][2],kind:host[0][3]}};
}
async function chatContract(req){
 const pageState=state(),manifest=window._MODERNJS_ROUTE_MANIFEST,assets=manifest?.routeAssets;
 const bad=phase=>({ok:false,phase});
 if(!assets||typeof assets!=='object')return bad('sdk-semantic-manifest');
 const routes=Object.entries(assets).filter(([key])=>key.endsWith('___live-container/layout')||key.endsWith('___live-container/(anchorName).live/page'));
 if(routes.length!==2||routes.some(([,row])=>!Array.isArray(row?.chunkIds)||!row.chunkIds.length||row.chunkIds.length>16||!row.chunkIds.every(chatId)))return bad('sdk-semantic-manifest');
 const routeStamp=JSON.stringify(routes.map(([key,row])=>[key,row.chunkIds]));
 const owned=()=>state()===pageState&&guest()&&runtime()===req&&window._MODERNJS_ROUTE_MANIFEST===manifest&&JSON.stringify(routes.map(([key])=>[key,assets[key]?.chunkIds]))===routeStamp;
 async function scan(){
  const table=req.m,keys=Object.keys(table||{});if(keys.length>4096)return bad('sdk-semantic-scan-bounds');
  let chars=0,batch=0;const found=[],refs=[];
  for(let i=0;i<keys.length;i++){
   if(!owned())return bad('sdk-runtime-owner');
   if(Date.now()>=deadline-5000)return bad('sdk-semantic-scan-deadline');
   const fn=table[keys[i]];refs.push(fn);if(typeof fn!=='function')continue;
   const source=Function.prototype.toString.call(fn);chars+=source.length;batch+=source.length;
   if(chars>33554432)return bad('sdk-semantic-scan-bounds');
   const descriptor=chatDescriptor(source);if(descriptor)found.push({...descriptor,owner:keys[i],factory:fn});
   if(i%64===63||batch>=8388608){await new Promise(resolve=>setTimeout(resolve,0));batch=0;}
  }
  if(!owned()||req.m!==table||Object.keys(table).length!==keys.length||keys.some((key,i)=>table[key]!==refs[i]))return bad('sdk-semantic-table-changed');
  if(found.length!==1||found[0].invalid)return bad('sdk-semantic-ambiguous');
  return{ok:true,...found[0],table};
 }
 let plan=await scan();
 // Wait for the page's own route registration; never require its React/video entry.
 if(!plan.ok)return plan;
 if(typeof req.e!=='function'||typeof req.u!=='function')return bad('sdk-semantic-loader');
 for(const chunk of plan.chunks){let file;try{file=req.u(chunk);}catch(_){return bad('sdk-semantic-chunk-map');}
  if(typeof file!=='string'||!file.endsWith('.js')||file.includes('undefined')||/[?#]/.test(file))return bad('sdk-semantic-chunk-map');}
 const limit=Math.min(25000,deadline-Date.now()-5000);if(limit<=0)return bad('sdk-semantic-chunk-deadline');
 let hitDeadline=false,timer;const failures=[],loaded=new Set();
 const safeName=value=>typeof value==='string'&&/^[A-Za-z][A-Za-z0-9_-]{0,63}$/.test(value)?value:'Error';
 const jobs=plan.chunks.map(async id=>{try{await req.e(id);loaded.add(String(id));}
  catch(error){failures.push({id:String(id),errorName:safeName(error?.name),errorType:safeName(error?.type)});}});
 try{await Promise.race([Promise.all(jobs),new Promise(resolve=>{timer=setTimeout(()=>{hitDeadline=true;resolve();},limit);})]);}
 finally{if(typeof clearTimeout==='function'&&timer!==undefined)clearTimeout(timer);}
 if(hitDeadline||failures.length)return{...bad('sdk-semantic-chunk-load'),diagnostic:{chunkDeadline:hitDeadline,chunkBudgetMs:limit,
  failedChunks:failures.slice(0,16),pendingChunkIds:plan.chunks.map(String).filter(id=>!loaded.has(id)&&!failures.some(row=>row.id===id)),
  loadedChunkCount:loaded.size,overallRemainingMs:Math.max(0,deadline-Date.now())}};
 if(!owned()||req.m[plan.owner]!==plan.factory)return bad('sdk-runtime-owner');
 return{...plan,req,stillOwned:()=>owned()&&req.m===plan.table&&req.m[plan.owner]===plan.factory};
}

function visitorHeaders(extra){const headers={};if(extra&&typeof extra==='object')for(const [key,value]of Object.entries(extra))if(typeof value==='string'&&value.length<=4096&&!/^(authorization|cookie)$/i.test(key))headers[key.toLowerCase()]=value;
 headers.origin='https://www.tiktok.com';headers.referer=location.origin+location.pathname;headers['user-agent']=navigator.userAgent;headers.cookie=document.cookie;
 return headers;
}
function guest(){return !document.cookie.split(';').some(pair=>/^(sessionid|sessionid_ss|sid_tt|sid_guard)\s*=/i.test(pair.trim()));}
if(!guest())return{kind:'refused'};
if(options.mode==='bootstrap'){
 const matching=()=>state()?.seeds.filter(row=>row.roomId===options.roomId)||[];
 const opened=()=>matching().find(row=>row.opened&&!row.failed&&!row.closed&&row.socket.readyState===1);
 const outcome=(kind,category,extra={})=>({kind,diagnostic:{category,...extra}});
 const observeUntil=Math.min(deadline,Date.now()+10000);
 while(Date.now()<observeUntil){const seed=opened();if(seed)return{kind:'bootstrap',location:seed.location,headers:visitorHeaders(),diagnostic:{category:'natural-sdk-open'}};
  if(matching().some(row=>row.failed||row.closed))return outcome('refused','natural-sdk-rejected');await pause();
 }
 if(matching().length){while(Date.now()<deadline){const seed=opened();if(seed)return{kind:'bootstrap',location:seed.location,headers:visitorHeaders(),diagnostic:{category:'natural-sdk-open'}};if(matching().some(row=>row.failed||row.closed))return outcome('refused','natural-sdk-rejected');await pause();}return outcome('unavailable','natural-sdk-timeout');}
 let sdk=null,listener=null,chatType=null,originalSocket=null,chat=0,characters=0,frames=0;
 try{
  const url=new URL('/api-live/user/room/',location.origin);for(const [key,value]of Object.entries({aid:'1988',sourceType:'54',staleTime:'600000',uniqueId:options.username}))url.searchParams.set(key,value);
  const response=await fetch(url.href,{credentials:'include'});if(response.status!==200)return outcome('refused','admission-http');
  const text=await response.text();if(text.length>1048576)return outcome('unavailable','admission-bounds');
  let root;try{root=JSON.parse(text);}catch(_){return outcome('refused','admission-response');}
  const data=root?.data,user=data?.user,live=data?.liveRoom;
  if(root.statusCode!==0||typeof user?.uniqueId!=='string'||user.uniqueId.toLowerCase()!==options.username.toLowerCase()||typeof user.roomId!=='string'||user.roomId!==options.roomId||live?.status!==2)return outcome('unavailable','admission-identity');
  const paid=live.paidEvent;if(user.secret===true||live.liveSubOnly===1||live.liveSubOnly==='1'||paid&&Number(paid.paid_type)>0)return outcome('refused','admission-restricted');
  for(const object of [root,data,user,live]){if(!object)continue;if(object.regionRestricted===true)return outcome('region_blocked','admission-region-restricted');if(object.needLogin===true||object.need_login===true)return outcome('login','admission-login-required');if(object.canWatchLive===false||object.can_watch_live===false||object.ageRestricted===true||object.isAgeRestricted===true)return outcome('refused','admission-restricted');}
  let req=null;while(Date.now()<deadline){req=runtime();if(req)break;await pause();}if(!req)return outcome('unavailable','sdk-runtime');
   const contract=await chatContract(req);if(!contract.ok)return outcome('uninitialized',contract.phase,contract.diagnostic||{});
  req=runtime();
   if(req!==contract.req||!contract.stillOwned())return outcome('uninitialized','sdk-runtime-owner');
  if(Date.now()>=deadline||matching().length)return outcome('unavailable','sdk-late-natural');
   while(!window.byted_acrawler&&Date.now()<deadline){if(!contract.stillOwned())return outcome('uninitialized','sdk-runtime-owner');await pause();}if(!window.byted_acrawler)return outcome('unavailable','sdk-acrawler');
   req=runtime();if(req!==contract.req||!contract.stillOwned())return outcome('uninitialized','sdk-runtime-owner');
   let mod,app,regional,cluster,appName;
   try{mod=req(contract.sdk);app=req(contract.app.module)[contract.app.key];regional=req(contract.regional.module);cluster=req(contract.cluster.module)[contract.cluster.key];appName=req(contract.appName.module)[contract.appName.key];}catch(_){return outcome('uninitialized','sdk-module-owner');}
   if(typeof mod?.default!=='function'||typeof mod?.EnableSocketResume!=='object'||mod.EnableSocketResume.disable===undefined||mod?.RoomIdentityEnum?.Audience===undefined||mod?.IMMessageTypes?.ChatMessage===undefined||typeof app?.clusterRegion!=='string'||typeof app?.language!=='string'||typeof regional?.[contract.regional.resolve]!=='function'||regional?.[contract.regional.kind]?.Webcast===undefined||!cluster||typeof appName!=='string')return outcome('uninitialized','sdk-constructor');
  const region=app.clusterRegion;const socketHost=[cluster.US_TTP,cluster.US_BOE,cluster.US_TTP2,cluster.TTP].includes(region)?'wss://webcast-ws.us.tiktok.com':region===cluster.EU_TTP?'wss://webcast-ws.eu.tiktok.com':'wss://webcast-ws.tiktok.com';
   sdk=new mod.default();if(!['setAcrawler','config','start','stop','on','off'].every(key=>typeof sdk[key]==='function'))return outcome('uninitialized','sdk-instance');
   sdk.setAcrawler(window.byted_acrawler);sdk.config({host:regional[contract.regional.resolve](regional[contract.regional.kind].Webcast),socketHost,wsDirect:'1',fetchBeforeWsSuccess:'1',aid:'1988',appName,liveId:'12',versionCode:'270000',appLanguage:app.language,clientEnter:mod.EnableSocketResume.disable,identity:mod.RoomIdentityEnum.Audience,roomId:options.roomId,filterByRoomId:'1',debug:false});
  listener=payload=>{const id=payload?.common?.room_id??payload?.common?.roomId;if(String(id)!==options.roomId||typeof payload?.content!=='string'||payload.content.length>8192)return;chat++;characters+=Array.from(payload.content).length;};
  chatType=mod.IMMessageTypes.ChatMessage;sdk.on(chatType,listener);
  originalSocket=window.WebSocket;
  window.WebSocket=new Proxy(originalSocket,{construct(target,args,newTarget){
   let uri;try{uri=new URL(String(args[0]));}catch(_){return Reflect.construct(target,args,newTarget);}
   if(uri.protocol==='wss:'&&['webcast-ws.us.tiktok.com','webcast-ws.eu.tiktok.com','webcast-ws.tiktok.com'].includes(uri.hostname)&&uri.pathname==='/webcast/im/ws_proxy/ws_reuse_supplement/'&&uri.searchParams.get('room_id')===options.roomId){
    if(!state().freshNative)state().freshNative={location:String(args[0]),signed:uri.searchParams.has('X-Gnarly')||uri.searchParams.has('x-gnarly')};
    throw new Error('Owned visitor transport transferred');
   }
   return Reflect.construct(target,args,newTarget);
  }});
  sdk.start();let observed=null;
  while(Date.now()<deadline){const fresh=state()?.freshNative;
   if(fresh){if(!fresh.signed)return outcome('unavailable','sdk-signer-unavailable');return{kind:'bootstrap',location:fresh.location,headers:visitorHeaders(),diagnostic:{category:'cancelled-sdk-native-transport',success:true,count:0,receivedFrames:0}};}
   const all=matching();if(all.length>1)return outcome('unavailable','sdk-competing-sockets');if(all.some(row=>row.failed||row.closed))return outcome('refused','sdk-socket-rejected',{count:chat,bodyCharacters:characters,receivedFrames:frames});
   const seed=opened();if(seed&&!observed){observed=seed;seed.socket.addEventListener('message',()=>{frames++;});}
   if(seed&&(chat>0||frames>=3))return{kind:'bootstrap',location:seed.location,headers:visitorHeaders(),diagnostic:{category:'explicit-sdk-open',count:chat,bodyCharacters:characters,receivedFrames:frames}};
   await pause();
  }
  return outcome('unavailable','sdk-open-timeout',{count:chat,bodyCharacters:characters,receivedFrames:frames});
 }catch(_){const fresh=state()?.freshNative;if(fresh?.signed)return{kind:'bootstrap',location:fresh.location,headers:visitorHeaders(),diagnostic:{category:'cancelled-sdk-native-transport',count:0,receivedFrames:0}};return outcome('unavailable','sdk-operation-error');}
 finally{if(originalSocket)window.WebSocket=originalSocket;if(sdk){if(listener)try{sdk.off(chatType,listener);}catch(_){}try{sdk.stop();}catch(_){}}}
}
// The default page owns its first recommendation request. A transient
// browser rejection can precede its successful automatic retry. Observe it
// before acquiring private runtime modules, preserving a bounded SDK budget.
if(options.mode==='directory'&&!options.category){
 const observationDeadline=Math.min(deadline-15000,Date.now()+20000);
 while(Date.now()<observationDeadline){
  const current=state()?.feeds?.get('87:')||state()?.natural;
  if(current?.channel==='87'&&current.tag===''){
   const projected=project(current.root);
   if(projected?.invalidIdentity)return failed('feed-identity');
    if(projected)return{...projected,hasMore:false,finiteSnapshot:true};
  }
  await pause();
 }
}
// Let the mounted official page complete its own drawer first. Runtime
// acquisition can otherwise disturb its chunk initialization and signing.
if(options.mode==='categories'){
 const observationDeadline=Math.min(deadline-10000,Date.now()+20000);
 while(!state()?.drawer&&Date.now()<observationDeadline)await pause();
 if(state()?.drawer)return categories(state().drawer);
}
let req=null;
while(Date.now()<deadline){req=runtime();if(req&&typeof req.m==='object')break;await pause();}
if(!req)return failed('runtime');
if(options.mode==='categories'&&typeof req.m.vf!=='function'){
 try{await Promise.race([req.e('f8'),new Promise((_,reject)=>setTimeout(()=>reject(new Error('SDK chunk deadline')),10000))]);}catch(_){return failed('drawer-chunk');}
}

function categories(root){
 if(root?.status_code!==0||!Array.isArray(root.data))return{kind:'refused'};
 const groups=[];
 for(const kind of ['gaming','lifestyle']){
  const parent=root.data.find(row=>row?.tab_type===kind);if(!parent)continue;
  if(!Array.isArray(parent.sub_tabs)||parent.sub_tabs.length>512)return{kind:'uninitialized'};
  const items=[];
  for(const row of parent.sub_tabs){
   const id=row?.tab_type,name=row?.tab_name;
   if(typeof id!=='string'||!id||id.length>128||typeof name!=='string'||!name||name.length>120||kind==='lifestyle'&&id==='lifestyle')continue;
   const cover=typeof row.cover_url==='string'?row.cover_url:row.cover_url?.url_list?.[0]||'';
   items.push({id,name,cover:typeof cover==='string'?cover:''});
  }
  groups.push({kind,name:typeof parent.tab_name==='string'?parent.tab_name:kind,items});
 }
 return{kind:'categories',groups};
}
if(options.mode==='categories'){
 const visitorDeadline=Math.min(deadline,Date.now()+5000);while(!state()?.drawer&&Date.now()<visitorDeadline)await pause();
 const marker=state().requestSeq;
 function networkFallback(){const request=state().request;
  if(request&&request.seq>marker)try{if(new URL(request.location).searchParams.get('scene')==='2')return{kind:'native_request',location:request.location,headers:visitorHeaders(request.headers)};}catch(_){}
  return null;
 }
 try{
  let first=state()?.drawer;
  if(!first){
   req=runtime();if(!req)return failed('drawer-runtime-owner');
   if(typeof req.m?.vf!=='function')return failed('drawer-module');
   const module=req('vf');if(typeof module?.p!=='function')return failed('drawer-module');
   first=await module.p({scene:2});
  }
  // Some official callers settle undefined after a transport rejection. Only
  // an independently observed, exact failed SDK request permits fallback.
  if(first==null){const fallback=networkFallback();if(fallback)return fallback;}
  if(first?.status_code!==0||!Array.isArray(first.data))return refusedOrChanged('drawer-response',first);
  const firstLog=first.__headers?.log_id;
  if((first.extra?.has_more===true||first.extra?.has_more===1)&&typeof firstLog==='string'&&firstLog&&firstLog.length<=128&&Date.now()+5000<deadline){
   try{
    const current=runtime();
    if(!current||current!==req||typeof current.m?.vf!=='function')return categories(first);
    const module=current('vf');if(typeof module?.p!=='function')return categories(first);
    const next=await module.p({scene:2,req_id:firstLog});
    if(next?.status_code===0&&Array.isArray(next.data)&&!next.extra?.if_expire){
     const game=first.data.find(row=>row?.tab_type==='gaming'),moreGames=next.data.find(row=>row?.tab_type==='gaming');
     if(game&&Array.isArray(game.sub_tabs)&&Array.isArray(moreGames?.sub_tabs)){
      const merged={...first,data:first.data.map(row=>row===game?{...game,sub_tabs:[...game.sub_tabs,...moreGames.sub_tabs].slice(0,512)}:row)};
      return categories(merged);
     }
    }
   }catch(_){/* Keep the already successful finite category batch. */}
  }
  return categories(first);
 }
 catch(_){return networkFallback()||failed('drawer-request');
 }
}
const context=options.category;
let channel=87,tag='',first='live_mt_pc_web_rec_tab_refresh',more='live_mt_pc_web_rec_tab_loadmore';
if(context){
 if(typeof context.tag!=='string'||!context.tag||context.tag.length>128||/[\\/?#\x00-\x1f\x7f]/.test(context.tag))return{kind:'uninitialized'};
 tag=context.tag;
 if(context.kind==='gaming'){channel=1111009;first='pc_web_game_category_feed_refresh';more='pc_web_game_category_feed_loadmore';}
 else if(context.kind==='lifestyle'){channel=1222001;first='webapp_taxonomy_drawer_enter_feed';more='webapp_taxonomy_drawer_feed_loadmore';}
 else if(context.kind==='action'){channel=1111012;first='pc_web_setting_section_sub_feed_refresh';more='pc_web_setting_section_sub_feed_loadmore';}
 else return{kind:'uninitialized'};
}
function project(root){if(root?.status_code!==0||!Array.isArray(root.data)||root.data.length>100)return null;
 const rooms=[],seen=new Set();let liveCandidates=0;
 for(const item of root.data.flat(1)){
  const data=item?.data,owner=data?.owner,username=owner?.display_id;
  if(data?.status===2||data?.status==='2')liveCandidates++;
  const roomId=typeof data?.id_str==='string'?data.id_str:owner?.own_room?.room_ids_str?.[0];
  if(data?.status!==2||typeof username!=='string'||!/^[A-Za-z0-9_][A-Za-z0-9_.]{0,23}$/.test(username)||typeof roomId!=='string'||!/^[1-9][0-9]{14,24}$/.test(roomId)||seen.has(username.toLowerCase()))continue;
  seen.add(username.toLowerCase());const image=value=>typeof value==='string'?value:typeof value?.url_list?.[0]==='string'?value.url_list[0]:'';
  rooms.push({username,roomId,status:2,title:Array.from(String(data.title||'')).slice(0,512).join(''),nickname:Array.from(String(owner.nickname||'')).slice(0,120).join(''),
   ownerId:typeof owner.id_str==='string'?owner.id_str:'',cover:image(data.cover),avatar:image(owner.avatar_thumb||owner.avatar_medium),online:String(data.user_count??''),ageRestricted:data.age_restricted===true});
  if(rooms.length>=40)break;
 }
 if(liveCandidates>0&&!rooms.length)return{invalidIdentity:true};
 return{kind:'directory',rooms,hasMore:root.extra?.has_more===true||root.extra?.has_more===1};
}
let firstResponse=null;
if(!context){
 // A missing or different natural request must leave time for the actual
 // official SDK operation; it is never proof of a successful empty feed.
 const observationDeadline=Math.min(deadline,Date.now()+2000);
 while(Date.now()<observationDeadline){const current=state()?.feeds?.get('87:')||state()?.natural;if(current?.channel==='87'){firstResponse=current.root;break;}await pause();}
}
function naturalResponse(){const current=state()?.feeds?.get(String(channel)+':'+tag)||state()?.natural;
 return current?.channel===String(channel)&&current.tag===tag?current.root:null;
}
async function awaitNatural(){while(Date.now()<deadline){const current=naturalResponse();if(current)return current;await pause();}return null;}
function nativeFeed(){const request=state()?.failedFeeds?.get(String(channel)+':'+tag);
 return request?{kind:'native_request',location:request.location,headers:visitorHeaders(request.headers)}:null;
}
// Registration and the website's own first request can finish after loadStop.
// Observe their real result without inventing a cursor or repeating requests.
while(Date.now()<deadline&&!firstResponse){
 const current=runtime();
 if(current&&typeof current.m?.msy==='function'){req=current;break;}
 req=null;firstResponse=naturalResponse();if(!firstResponse)await pause();
}
if(!req||typeof req.m?.msy!=='function'){
 const first=firstResponse&&project(firstResponse);
 if(first?.invalidIdentity)return failed('feed-identity');
 if(first)return{kind:'directory',rooms:first.rooms.slice(0,60),hasMore:false,finiteSnapshot:true};
 return failed('feed-runtime-owner');
}
const rooms=[],seenRooms=new Set();
let hasMore=true,receivedResponse=false;
for(let batch=0;batch<3&&Date.now()<deadline;batch++){
 let response;
 if(batch===0&&firstResponse)response=firstResponse;
 else{
  const business={channel_id:channel,related_live_tag:tag,req_from:batch===0?first:more};
  const observed=state()?.natural;
  if(observed?.deviceType)business.device_type=observed.deviceType;
  if(observed?.nonPersonalized==='0'||observed?.nonPersonalized==='1')business.is_non_personalized=Number(observed.nonPersonalized);
  const current=runtime();
  if(!current||typeof current.m?.msy!=='function'){if(rooms.length)break;return failed('feed-runtime-owner');}
  if(current!==req&&rooms.length)break;
  req=current;
  let module;try{module=req('msy');}catch(_){if(rooms.length)break;return failed('feed-module');}
  if(typeof module?.x!=='function'){if(rooms.length)break;return failed('feed-module');}
  try{response=await module.x(business);}catch(_){
   if(!rooms.length&&!context)response=await awaitNatural();
   if(!response){if(!rooms.length)return nativeFeed()||failed('feed-request');break;}
  }
 }
 // A real verification or business refusal is terminal. A missing transport
 // result may still be followed by the website's own permitted natural feed.
 if(!rooms.length&&!context&&!project(response)&&response?.statusCode!==-1&&
    !(typeof response?.status_code==='number'&&response.status_code!==0)){
  response=await awaitNatural()||response;
 }
 const projected=project(response);if(projected?.invalidIdentity)return failed('feed-identity');if(!projected){if(!rooms.length){
  if(response?.statusCode===-1||typeof response?.status_code==='number'&&response.status_code!==0)return refusedOrChanged('feed-response',response);
  return nativeFeed()||refusedOrChanged('feed-response',response);
 }break;}
 receivedResponse=true;
 let added=0;for(const room of projected.rooms)if(!seenRooms.has(room.username.toLowerCase())){seenRooms.add(room.username.toLowerCase());rooms.push(room);added++;}
 hasMore=projected.hasMore;
 if(!hasMore||!added||rooms.length>=60)break;
}
if(!receivedResponse)return failed('feed-budget');
return{kind:'directory',rooms:rooms.slice(0,60),hasMore:false,finiteSnapshot:true};
''';
