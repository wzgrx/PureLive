import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_media_probe.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';
import 'package:live_vod/src/catalog/visitor_cookie_jar.dart';

/// Official anonymous Explore categories and a finite visitor feed snapshot.
/// Signing stays in the official website SDK; account state is never used.
final class TikTokVideoCatalog
    implements VideoCatalogSource, PublicVideoSource, LiveDirectoryNotice, RefreshableVideoCatalogSource {
  /// Both transports share the app's proxy policy, without sharing account state.
  new({required this.http, required this.guest, DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// Anonymous transport for the selected public video and its media.
  final LiveHttp http;

  /// Application-owned isolated official-page operation.
  final PublicGuestOperation guest;
  final DateTime Function() _now;
  List<VideoCatalogCategory> _categories = const [];
  final _snapshots = <String, _TikTokSnapshot>{};
  final _latest = <String, String>{};
  int _cacheEpoch = 0;
  int _generation = 0;
  static final _id = RegExp(r'^[1-9][0-9]{14,23}$');
  static final _slug = RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.]{0,23}$');
  static const _agent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// A manual reload retires discovery snapshots, never current playback.
  @override
  void invalidate() {
    _cacheEpoch++;
    _snapshots.clear();
    _latest.clear();
  }

  @override
  String get site => SiteIds.tiktok;
  @override
  String get directoryNoticeKey => 'video_catalog_tiktok_snapshot_scope';

  void _check(CancelToken? cancel, {int? epoch}) {
    if ((cancel?.isCancelled ?? false) || epoch != null && epoch != _cacheEpoch) {
      throw const TransportFailure('tiktok', TransportReason.cancelled);
    }
  }

  Future<Map<String, dynamic>> _visit(Map<String, Object?> options, {CancelToken? cancel}) async {
    _check(cancel);
    final raw = await guest(
      site: site,
      page: Uri.https('www.tiktok.com', '/explore'),
      capture: _capture,
      script: _operation.replaceFirst('__PURELIVE_OPTIONS__', jsonEncode(options)),
      cancel: cancel,
    );
    _check(cancel);
    if (raw is! Map || raw.keys.any((key) => key is! String)) {
      throw ApiChanged(site, 'Official Explore payload unavailable');
    }
    final value = Map<String, dynamic>.from(raw);
    switch (value['kind']) {
      case 'categories' || 'catalog':
        return value;
      case 'login':
        throw NeedsLogin(site, 'Official Explore requires login');
      case 'refused':
        throw RiskControl(site, detail: 'Official visitor video request refused');
      default:
        throw ApiChanged(site, 'Official Explore did not initialize');
    }
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    final epoch = _cacheEpoch;
    final next = parseCategories(await _visit(const {'mode': 'categories'}, cancel: cancel));
    _check(cancel, epoch: epoch);
    _categories = next;
    return next;
  }

  /// Exact category Type/Name pairs from the official page's SSR scope.
  static List<VideoCatalogCategory> parseCategories(Map<String, dynamic> value) {
    final rows = value['categories'];
    if (rows is! List || rows.isEmpty || rows.length > 60) {
      throw const ApiChanged('tiktok', 'Official Explore categories missing');
    }
    final result = <VideoCatalogCategory>[];
    final seen = <int>{};
    for (final raw in rows) {
      if (raw is! Map) throw const ApiChanged('tiktok', 'Official Explore category shape');
      final type = raw['Type'];
      final name = raw['Name'];
      if (type is! int ||
          type < 1 ||
          type > 1000000 ||
          name is! String ||
          name.trim().isEmpty ||
          name.runes.length > 100 ||
          !seen.add(type)) {
        throw const ApiChanged('tiktok', 'Official Explore category identity');
      }
      result.add(VideoCatalogCategory(site: SiteIds.tiktok, id: '$type', name: name.trim()));
    }
    return List.unmodifiable(result);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    final epoch = _cacheEpoch;
    _check(cancel, epoch: epoch);
    if (category.site != site || page < 1 || page > 10000 || !_categories.any((row) => row.key == category.key)) {
      throw const FormatException('Invalid official Explore category');
    }
    _TikTokSnapshot? snapshot;
    final offset = (page - 1) * 20;
    if (page > 1) {
      final match = RegExp(r'^(ttv-[0-9]+):([0-9]{1,4})$').firstMatch(cursor ?? '');
      snapshot = match == null ? null : _snapshots[match[1]];
      if (snapshot == null || snapshot.category != category.id || int.tryParse(match![2]!) != offset) {
        throw StreamUnavailable(site, 'Current official video snapshot expired; refresh');
      }
    } else {
      snapshot = _snapshots[_latest[category.id]];
      final age = snapshot == null ? null : _now().difference(snapshot.at);
      if (age == null || age.isNegative || age >= const Duration(minutes: 2)) {
        final value = await _visit({'mode': 'catalog', 'categoryType': int.parse(category.id)}, cancel: cancel);
        final available = parseCategories(value);
        if (value['selected'] != category.id ||
            !available.any((row) => row.key == category.key) ||
            value['finiteSnapshot'] != true) {
          throw ApiChanged(site, 'Selected official Explore category changed');
        }
        final items = parseItems(value);
        _check(cancel, epoch: epoch);
        final next = _TikTokSnapshot('ttv-${++_generation}', category.id, _now(), items);
        _snapshots[next.key] = next;
        _latest[category.id] = next.key;
        _categories = available;
        snapshot = next;
        while (_snapshots.length > 12) {
          final removed = _snapshots.remove(_snapshots.keys.first)!;
          if (_latest[removed.category] == removed.key) _latest.remove(removed.category);
        }
      }
    }
    _check(cancel, epoch: epoch);
    if (snapshot == null) throw StreamUnavailable(site, 'Current official video snapshot unavailable');
    final end = (offset + 20).clamp(0, snapshot.items.length);
    return VideoCatalogPage(
      offset >= end ? const [] : List.unmodifiable(snapshot.items.sublist(offset, end)),
      hasMore: end < snapshot.items.length,
      nextCursor: end < snapshot.items.length ? '${snapshot.key}:$end' : null,
    );
  }

  /// No media URL or signed request context crosses the directory boundary.
  static List<CatalogVideo> parseItems(Map<String, dynamic> value) {
    final rows = value['items'];
    if (rows is! List || rows.length > 100) throw const ApiChanged('tiktok', 'Official Explore video rows missing');
    final result = <CatalogVideo>[];
    final seen = <String>{};
    for (final raw in rows) {
      if (raw is! Map || raw['type'] != 'video') continue;
      final id = raw['id'];
      final slug = raw['username'];
      if (id is! String || !_id.hasMatch(id) || slug is! String || !_slug.hasMatch(slug) || !seen.add(id)) continue;
      final title = jsonString(raw['title'])?.trim() ?? '';
      if (title.isEmpty || title.runes.length > 1024) continue;
      final cover = jsonUrl(raw['cover'])?.toString() ?? '';
      final author = jsonString(raw['author']) ?? '';
      final authorId = raw['authorId'] is String ? raw['authorId'] as String : '';
      final seconds = jsonInt(raw['duration']);
      final duration = seconds != null && seconds > 0 && seconds < 86400 ? Duration(seconds: seconds) : Duration.zero;
      final timestamp = jsonInt(raw['createTime']);
      final published = timestamp != null && timestamp > 0 && timestamp < 100000000000
          ? DateTime.fromMillisecondsSinceEpoch(timestamp * 1000)
          : null;
      final video = PublicWebVideo(
        site: SiteIds.tiktok,
        id: id,
        title: title,
        cover: cover,
        authorId: authorId,
        author: author,
        duration: duration,
        publishedAt: published,
        pageSource: slug,
      );
      result.add(
        CatalogVideo(
          site: SiteIds.tiktok,
          id: id,
          title: title,
          video: video,
          cover: cover,
          author: author,
          duration: duration,
          publishedAt: published,
        ),
      );
    }
    if (rows.isNotEmpty && result.isEmpty) {
      throw const ApiChanged('tiktok', 'No verified video identity in the official feed');
    }
    return List.unmodifiable(result);
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    _check(cancel);
    if (video.site != site || !_id.hasMatch(video.id) || !_slug.hasMatch(video.pageSource)) {
      throw const FormatException('Invalid selected public video');
    }
    final page = Uri.https('www.tiktok.com', '/@${video.pageSource}/video/${video.id}');
    final jar = VisitorCookieJar(now: _now);
    Map<String, String> headers(Uri target) {
      final cookie = jar.header(target);
      return {'user-agent': _agent, 'referer': page.toString(), if (cookie.isNotEmpty) 'cookie': cookie};
    }

    try {
      LiveResponse response;
      try {
        response = await http.send(
          LiveRequest(site: site, url: page, headers: headers(page), followRedirects: false, cancel: cancel),
        );
      } on TransportFailure catch (error) {
        throw TransportFailure(site, error.reason, 'Selected official video request failed');
      }
      _check(cancel);
      if (response.status == 401 || response.status >= 300 && response.status < 400) {
        throw NeedsLogin(site, 'Selected public page requires a new admission');
      }
      if (const {403, 412, 429}.contains(response.status)) {
        throw RiskControl(site, detail: 'Selected public video refused');
      }
      if (response.status == 404) throw NotFound(site, 'Selected public video unavailable');
      if (response.status != 200) throw NetworkFailure(site, 'Selected public video HTTP ${response.status}');
      if (response.url != page || response.bytes.isEmpty || response.bytes.length > 8388608) {
        throw ApiChanged(site, 'Selected public page changed');
      }
      jar.absorb(page, response.headers);
      final item = parseDetail(response.text, video);
      final rawVideo = _map(item['video']);
      final candidates = <String>[];
      void add(Object? value) {
        if (value is String) candidates.add(value);
        if (value is Map) {
          final urls = value['UrlList'] ?? value['urlList'];
          if (urls is List) candidates.addAll(urls.whereType<String>().take(10));
        }
      }

      add(rawVideo['playAddr']);
      final rows = rawVideo['bitrateInfo'];
      if (rows is List) {
        for (final row in rows.take(30)) {
          add(_map(row)['PlayAddr']);
        }
      }
      final urls = candidates.map(Uri.tryParse).whereType<Uri>().where(mediaAllowed).toList();
      if (urls.isEmpty) throw StreamUnavailable(site, 'Selected public MP4 unavailable');
      final media = await probePublicMp4(
        http,
        site: site,
        url: urls.first,
        allowed: mediaAllowed,
        headers: headers,
        received: jar.absorb,
        cancel: cancel,
      );
      _check(cancel);
      final seconds = jsonInt(rawVideo['duration']);
      final title = jsonString(item['desc'])?.trim();
      return [
        PublicVideoPart(
          id: '${video.id}:1',
          title: title != null && title.isNotEmpty ? title : video.title,
          duration: seconds != null && seconds > 0 && seconds < 86400 ? Duration(seconds: seconds) : video.duration,
          qualities: [
            PublicVideoQuality(id: 'official', label: 'MP4', url: media.url.toString(), headers: media.headers),
          ],
        ),
      ];
    } finally {
      jar.clear();
    }
  }

  /// Exact selected item and author, never an unrelated recommendation or a
  /// rounded numeric JavaScript id, are required before reading media URLs.
  static Map<String, dynamic> parseDetail(String html, PublicWebVideo selected) {
    if (html.length > 8388608) throw const ApiChanged('tiktok', 'Selected public detail bounds');
    final match = RegExp(
      r'''<script\b[^>]*\bid=["']__UNIVERSAL_DATA_FOR_REHYDRATION__["'][^>]*>([\s\S]*?)</script>''',
      caseSensitive: false,
    ).firstMatch(html);
    Object? raw;
    try {
      raw = match == null ? null : jsonDecode(match[1]!);
    } on FormatException {
      throw const ApiChanged('tiktok', 'Official selected detail shape');
    }
    final detail = _map(_map(_map(raw)['__DEFAULT_SCOPE__'])['webapp.video-detail']);
    if (detail['statusCode'] != 0) {
      throw const StreamUnavailable('tiktok', 'Selected public detail refused or unavailable');
    }
    final item = _map(_map(detail['itemInfo'])['itemStruct']);
    final author = _map(item['author']);
    if (item['id'] != selected.id || author['uniqueId'] != selected.pageSource) {
      throw const ApiChanged('tiktok', 'Selected public video identity changed');
    }
    if (item['privateItem'] == true ||
        item['secret'] == true ||
        item['needLogin'] == true ||
        item['isAgeRestricted'] == true ||
        item['canPlay'] == false) {
      throw const NeedsLogin('tiktok', 'Selected video requires additional admission');
    }
    return item;
  }

  /// Only naturally returned official media-family HTTPS URLs are eligible.
  static bool mediaAllowed(Uri uri) =>
      uri.scheme == 'https' &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      const [
        '.tiktok.com',
        '.tiktokv.com',
        '.tiktokcdn.com',
        '.tiktokcdn-us.com',
        '.tiktokcdn-eu.com',
        '.byteoversea.com',
      ].any(uri.host.endsWith);
}

final class _TikTokSnapshot {
  const new(this.key, this.category, this.at, this.items);
  final String key;
  final String category;
  final DateTime at;
  final List<CatalogVideo> items;
}

Map<String, dynamic> _map(Object? value) => value is Map ? Map<String, dynamic>.from(value) : const {};

const _capture = r'''
(()=>{
if(window.__pureLiveExplore)return;
const s=window.__pureLiveExplore={feeds:new Map(),failures:new Map(),seq:0,req:null,blocked:null};
function info(raw){try{const u=new URL(raw,location.href);if(u.protocol!=='https:'||u.hostname!=='www.tiktok.com'||u.pathname!=='/api/explore/item_list/')return null;
 const type=u.searchParams.get('categoryType');return /^[1-9][0-9]{0,6}$/.test(type||'')?type:null;}catch(_){return null;}}
function received(type,status,text){if(!type)return;s.seq++;
 if(status===401){s.blocked='login';s.failures.set(type,'login');return;}
 if(status!==200){const kind=[403,412,429].includes(status)?'refused':'uninitialized';if(kind==='refused')s.blocked=kind;s.failures.set(type,kind);return;}
 if(typeof text!=='string'||!text.length||text.length>4194304){s.failures.set(type,'uninitialized');return;}
 try{const root=JSON.parse(text);if(root.statusCode!==0||!Array.isArray(root.itemList)){if(root.statusCode===-1)s.blocked='refused';s.failures.set(type,root.statusCode===-1?'refused':'uninitialized');return;}
 let record=s.feeds.get(type);if(!record){record={items:[],ids:new Set(),hasMore:false,seq:0};s.feeds.set(type,record);}
 for(const item of root.itemList){const id=item?.id,user=item?.author?.uniqueId,video=item?.video;
  if(typeof id!=='string'||!/^[1-9][0-9]{14,23}$/.test(id)||typeof user!=='string'||!/^[A-Za-z0-9_][A-Za-z0-9_.]{0,23}$/.test(user)||!video||item.isAd===true||record.ids.has(id))continue;
  const title=typeof item.desc==='string'&&item.desc.trim()?item.desc.trim():typeof item.author?.nickname==='string'?item.author.nickname.trim():'';if(!title)continue;
  const cover=typeof video.cover==='string'?video.cover:typeof video.originCover==='string'?video.originCover:'';
  record.ids.add(id);record.items.push({type:'video',id,username:user,title:Array.from(title).slice(0,1024).join(''),cover,
   author:typeof item.author?.nickname==='string'?Array.from(item.author.nickname).slice(0,120).join(''):'',authorId:typeof item.author?.id==='string'?item.author.id:'',
   duration:Number.isSafeInteger(video.duration)?video.duration:0,createTime:Number.isSafeInteger(item.createTime)?item.createTime:0});
  if(record.items.length>=100)break;
 }
 record.hasMore=root.hasMore===true;record.seq=s.seq;s.failures.delete(type);
 while(s.feeds.size>12)s.feeds.delete(s.feeds.keys().next().value);
 }catch(_){s.failures.set(type,'uninitialized');}}
s.accept=(type,root)=>{try{received(type,200,JSON.stringify(root));}catch(_){s.failures.set(type,'uninitialized');}};
const original=window.fetch;if(typeof original==='function')window.fetch=function(input,init){const type=info(typeof input==='string'||input instanceof URL?String(input):input?.url);return original.call(this,input,init).then(response=>{
 if(type)response.clone().text().then(text=>received(type,response.status,text)).catch(()=>s.failures.set(type,'uninitialized'));return response;
});};
const open=XMLHttpRequest.prototype.open,send=XMLHttpRequest.prototype.send;
XMLHttpRequest.prototype.open=function(method,url,...rest){this.__pureLiveExploreType=info(String(url));return open.call(this,method,url,...rest);};
XMLHttpRequest.prototype.send=function(...args){const type=this.__pureLiveExploreType;if(type)this.addEventListener('load',()=>{try{received(type,this.status,this.responseType==='json'?JSON.stringify(this.response):this.responseText);}catch(_){s.failures.set(type,'uninitialized');}},{once:true});return send.apply(this,args);};
})();
''';

const _operation = r'''
const options=__PURELIVE_OPTIONS__,state=()=>window.__pureLiveExplore,deadline=Date.now()+40000;
const pause=()=>new Promise(resolve=>setTimeout(resolve,100));
function categories(){try{const node=document.querySelector('script#__UNIVERSAL_DATA_FOR_REHYDRATION__');if(!node||node.textContent.length>4194304)return null;
 const scope=JSON.parse(node.textContent).__DEFAULT_SCOPE__,root=scope?.['webapp.explore.categoryList'];if(root?.statusCode!==0||!Array.isArray(root.categoryList))return null;
 return root.categoryList.map(row=>({Type:row.Type,Name:row.Name}));}catch(_){return null;}}
function runtime(){const s=state(),chunks=self.__LOADABLE_LOADED_CHUNKS__;
 if(!s||!Array.isArray(chunks)||chunks.push===Array.prototype.push)return null;
 // Prefetch and the desktop application can install different loaders on
 // this same global array. Never keep an early loader after its owner changes.
 if(s.req&&s.reqChunks===chunks&&s.reqPush===chunks.push)return s.req;
 s.req=null;s.reqChunks=chunks;s.reqPush=chunks.push;
 try{chunks.push([['purelive-explore-read-'+Date.now()],{},req=>{s.req=req;}]);}catch(_){}return s.req;}

function guest(){return !document.cookie.split(';').some(pair=>/^(sessionid(?:_ss)?|sid_tt|sid_guard|uid_tt(?:_ss)?)\s*=/i.test(pair.trim()));}
if(!guest())return {kind:'refused'};
let groups=null;while(Date.now()<deadline){groups=categories();if(groups?.length)break;await pause();}
if(!groups?.length)return{kind:'uninitialized',phase:'categories'};
if(options.mode==='categories')return{kind:'categories',categories:groups};
const target=groups.find(row=>row.Type===options.categoryType);if(!target)return{kind:'uninitialized',phase:'category'};
const key=String(target.Type);
// Prefer the page's natural response. Missing data is never an empty feed.
const naturalDeadline=Math.min(deadline,Date.now()+2500);
while(!state()?.feeds.has(key)&&Date.now()<naturalDeadline)await pause();
if(state()?.blocked)return{kind:state().blocked};
if(!state()?.feeds.has(key)){
 let req=null,fetch=null,regional=null;
 // DOM readiness can precede the official loader/kernel initialization.
 // A natural successful feed proves the page has initialized its consumer.
 // Importing a half-initialized module can poison its webpack export cache.
 // Only readiness is polled; the selected business request runs at most once.
 while(Date.now()<deadline&&!state()?.feeds.has(key)){
  req=runtime();
  if(state()?.feeds.size>0&&typeof req?.m?.[345146]==='function'&&typeof req?.m?.[532096]==='function'){
   try{fetch=req(345146).h;regional=req(532096);}catch(_){}
   if(typeof fetch?.get==='function'&&regional?.Z4?.FixedWww!==undefined)break;
  }
  await pause();
 }
 if(state()?.blocked)return{kind:state().blocked};
 if(!state()?.feeds.has(key)){
 if(typeof fetch?.get!=='function'||regional?.Z4?.FixedWww===undefined)return{kind:'uninitialized',phase:'module'};
 // The current official Explore kernel uses this fixed-origin SDK method.
 // Its browser adds visitor parameters/signature; no request is exported.
 let root;try{root=await Promise.race([fetch.get('/api/explore/item_list/',{query:{categoryType:target.Type,count:8},baseUrlType:regional.Z4.FixedWww}),new Promise((_,reject)=>setTimeout(()=>reject(new Error('Official SDK deadline')),15000))]);}catch(_){return{kind:'uninitialized',phase:'request'};}
 if(root?.statusCode===-1)return{kind:'refused'};
 if(root?.statusCode!==0||!Array.isArray(root.itemList))return{kind:'uninitialized',phase:'response'};
 // The official SDK may hold a pristine transport which bypasses a page
 // fetch observer. Its verified JSON return is the same real response.
 state()?.accept(key,root);
 }
}
const s=state(),record=s?.feeds.get(key);if(!record)return{kind:s?.failures.get(key)||'uninitialized',phase:'projection'};
// Website-owned infinite scroll may add real items to the finite snapshot.
// The endpoint has no public cursor; app pages slice only observed items.
const before=record.seq;window.scrollTo(0,document.documentElement.scrollHeight);
const settle=Math.min(deadline,Date.now()+1800);while(Date.now()<settle&&record.seq===before)await pause();
if(!guest())return{kind:'refused'};
if(s.blocked)return{kind:s.blocked};
if(!record.items.length&&record.hasMore)return{kind:'uninitialized'};
return{kind:'catalog',categories:groups,selected:key,items:record.items.slice(0,100),finiteSnapshot:true};
''';
