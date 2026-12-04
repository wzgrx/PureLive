import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';

/// Video-only projections of the official anonymous Explore SDK.
/// The browser owns signing and cursor state; note access context is transient.
final class XiaohongshuVideoCatalog
    implements VideoCatalogSource, PublicVideoSource, LiveDirectoryNotice, RefreshableVideoCatalogSource {
  /// Creates an independent catalog over a finite isolated guest operation.
  new({required this.guest, DateTime Function()? now}) : _now = now ?? DateTime.now;

  /// App-owned, fixed-origin browser boundary, without account-vault access.
  final PublicGuestOperation guest;
  final DateTime Function() _now;
  final _snapshots = <String, _Snapshot>{};
  final _latest = <String, String>{};
  int _cacheEpoch = 0;
  int _generation = 0;
  static final _id = RegExp(r'^[0-9a-f]{24}$');
  static final _category = RegExp(r'^[A-Za-z0-9_.-]{1,64}$');

  /// A manual reload retires discovery snapshots, never current playback.
  @override
  void invalidate() {
    _cacheEpoch++;
    _snapshots.clear();
    _latest.clear();
  }

  @override
  String get site => SiteIds.xiaohongshu;

  @override
  String get directoryNoticeKey => 'video_catalog_snapshot_scope';

  void _check(CancelToken? cancel, {int? epoch}) {
    if ((cancel?.isCancelled ?? false) || epoch != null && epoch != _cacheEpoch) {
      throw const TransportFailure('xiaohongshu', TransportReason.cancelled);
    }
  }

  Future<Map<String, dynamic>> _visit(Map<String, Object?> options, {CancelToken? cancel, Uri? page}) async {
    _check(cancel);
    final raw = await guest(
      site: site,
      page: page ?? Uri.parse('https://www.xiaohongshu.com/explore'),
      capture: _capture,
      script: _snapshot.replaceFirst('__PURELIVE_OPTIONS__', jsonEncode(options)),
      cancel: cancel,
    );
    _check(cancel);
    if (raw is! Map<Object?, Object?> || raw.keys.any((key) => key is! String)) {
      throw const ApiChanged('xiaohongshu', 'Public video payload missing');
    }
    // StandardMessageCodec on Apple returns object-keyed maps, unlike the
    // JSON-decoded Android/Linux result. Validate keys before normalizing.
    final value = Map<String, dynamic>.from(raw);
    switch (value['kind']) {
      case 'refused':
        throw const RiskControl('xiaohongshu', detail: 'Official guest content request refused');
      case 'login':
        throw const NeedsLogin('xiaohongshu', 'Selected content requires login');
      case 'unavailable':
        throw const StreamUnavailable('xiaohongshu', 'Selected public video unavailable');
      case 'uninitialized':
        throw const ApiChanged('xiaohongshu', 'Official public SDK unavailable');
      case 'categories' || 'catalog' || 'detail':
        return value;
      default:
        throw const ApiChanged('xiaohongshu', 'Public video contract changed');
    }
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async =>
      parseCategories(await _visit(const {'mode': 'categories'}, cancel: cancel));

  /// Dynamic official identities, preferring its existing video category.
  static List<VideoCatalogCategory> parseCategories(Map<String, dynamic> value) {
    final rows = value['categories'];
    if (rows is! List || rows.length > 100) throw const ApiChanged('xiaohongshu', 'Public video categories missing');
    final result = <VideoCatalogCategory>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map) continue;
      final id = jsonString(row['id']) ?? '';
      final name = jsonString(row['name'])?.trim() ?? '';
      if (!_category.hasMatch(id) || name.isEmpty || name.runes.length > 64 || !seen.add(id)) continue;
      result.add(VideoCatalogCategory(site: SiteIds.xiaohongshu, id: id, name: name));
    }
    if (result.isEmpty) throw const ApiChanged('xiaohongshu', 'Public video categories empty');
    final preferred = jsonString(value['defaultCategory']) ?? 'homefeed.video_v3';
    final video = result.indexWhere((row) => row.id == preferred);
    if (video > 0) result.insert(0, result.removeAt(video));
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
    if (category.site != site || !_category.hasMatch(category.id) || page < 1 || page > 10000) {
      throw const FormatException('Invalid public video page');
    }
    _Snapshot? snapshot;
    var offset = 0;
    if (page > 1) {
      final match = RegExp(r'^(xhs-[0-9]+):([0-9]{1,4})$').firstMatch(cursor ?? '');
      if (match == null) throw const FormatException('Invalid public video continuation');
      snapshot = _snapshots[match[1]];
      offset = int.parse(match[2]!);
      if (snapshot == null || snapshot.category != category.id || offset != (page - 1) * 20) {
        throw const StreamUnavailable('xiaohongshu', 'Current public video list expired; refresh');
      }
    } else {
      final previous = _snapshots[_latest[category.id]];
      if (previous != null &&
          _now().difference(previous.at) >= Duration.zero &&
          _now().difference(previous.at) < const Duration(minutes: 2)) {
        snapshot = previous;
      } else {
        final value = await _visit({'mode': 'catalog', 'categoryId': category.id}, cancel: cancel);
        // Validate the entire result before publishing a replacement cache.
        final available = parseCategories(value);
        if (value['selected'] != category.id || !available.any((row) => row.id == category.id)) {
          throw const ApiChanged('xiaohongshu', 'Selected public category changed');
        }
        final items = parseItems(value, category.id);
        _check(cancel, epoch: epoch);
        final key = 'xhs-${++_generation}';
        snapshot = _Snapshot(key, category.id, items, _now());
        _snapshots[key] = snapshot;
        _latest[category.id] = key;
        while (_snapshots.length > 12) {
          final removed = _snapshots.remove(_snapshots.keys.first)!;
          if (_latest[removed.category] == removed.key) _latest.remove(removed.category);
        }
      }
    }
    _check(cancel, epoch: epoch);
    final end = (offset + 20).clamp(0, snapshot.items.length);
    final items = offset >= end ? const <CatalogVideo>[] : snapshot.items.sublist(offset, end);
    return VideoCatalogPage(
      List.unmodifiable(items),
      hasMore: end < snapshot.items.length,
      nextCursor: end < snapshot.items.length ? '${snapshot.key}:$end' : null,
    );
  }

  /// Only matching video cards are selectable; image posts and tokens of
  /// authors or other notes never become a selection.
  static List<CatalogVideo> parseItems(Map<String, dynamic> value, String categoryId) {
    final rows = value['items'];
    if (rows is! List || rows.length > 200) throw const ApiChanged('xiaohongshu', 'Public video rows missing');
    final items = <CatalogVideo>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row is! Map || row['type'] != 'video') continue;
      final id = jsonString(row['id']) ?? '';
      if (!_id.hasMatch(id) || seen.contains(id)) continue;
      final token = row['pageToken'];
      final source = row['pageSource'];
      if (token is! String ||
          token.isEmpty ||
          token.length > 1024 ||
          source is! String ||
          !const {'pc_feed', 'pc_cfeed'}.contains(source)) {
        continue;
      }
      if (source != (categoryId == 'homefeed_recommend' ? 'pc_feed' : 'pc_cfeed')) {
        throw const ApiChanged('xiaohongshu', 'Selected category context changed');
      }
      seen.add(id);
      final title = jsonString(row['title'])?.trim() ?? '';
      final author = jsonString(row['author'])?.trim() ?? '';
      final video = PublicWebVideo(
        site: SiteIds.xiaohongshu,
        id: id,
        title: String.fromCharCodes(title.runes.take(512)),
        cover: normalizeImageUrl(row['cover']),
        authorId: jsonString(row['authorId']) ?? '',
        author: String.fromCharCodes(author.runes.take(120)),
        pageToken: token,
        pageSource: source,
      );
      items.add(
        CatalogVideo(
          site: video.site,
          id: video.id,
          title: video.title,
          cover: video.cover,
          author: video.author,
          video: video,
        ),
      );
    }
    return List.unmodifiable(items);
  }

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    _check(cancel);
    if (video.site != site ||
        !_id.hasMatch(video.id) ||
        video.pageToken.isEmpty ||
        video.pageToken.length > 1024 ||
        !const {'pc_feed', 'pc_cfeed'}.contains(video.pageSource)) {
      throw const StreamUnavailable('xiaohongshu', 'Selected video access context expired; refresh its list');
    }
    final page = Uri.https('www.xiaohongshu.com', '/explore/${video.id}', {
      'xsec_token': video.pageToken,
      'xsec_source': video.pageSource,
    });
    final value = await _visit(
      {'mode': 'detail', 'videoId': video.id, 'token': video.pageToken, 'source': video.pageSource},
      page: page,
      cancel: cancel,
    );
    return parseDetail(value, video);
  }

  /// Exact identity and an actual permitted media URL are mandatory. The
  /// family EF4 alone is not a codec, quality claim or duration unit.
  static List<PublicVideoPart> parseDetail(Map<String, dynamic> value, PublicWebVideo selected) {
    if (value['id'] != selected.id || value['kind'] != 'detail') {
      throw const ApiChanged('xiaohongshu', 'Selected public video changed');
    }
    final rows = value['qualities'];
    if (rows is! List || rows.length > 12) throw const ApiChanged('xiaohongshu', 'Public video streams missing');
    final agent = value['userAgent'];
    final headers = <String, String>{'referer': 'https://www.xiaohongshu.com/'};
    if (agent is String && agent.isNotEmpty && agent.length <= 1024 && !agent.contains(RegExp(r'[\r\n]'))) {
      headers['user-agent'] = agent;
    }
    final qualities = <PublicVideoQuality>[];
    final seen = <String>{};
    final identities = <String>{};
    for (final row in rows) {
      if (row is! Map || row['encrypted'] == true) continue;
      final url = _url(row['url']);
      if (url == null || !seen.add(url)) continue;
      final backups = <String>[];
      if (row['backups'] case final List<Object?> values) {
        for (final value in values.take(8)) {
          final backup = _url(value);
          if (backup != null && backup != url && !backups.contains(backup)) backups.add(backup);
        }
      }
      final height = jsonInt(row['height']);
      final label = height != null && height > 0 && height <= 16384 ? '${height}p' : '默认';
      final codec = switch (jsonString(row['codec'])?.toLowerCase()) {
        'h264' || 'avc' || 'avc1' => 'h264',
        'h265' || 'hevc' => 'h265',
        'av1' || 'av01' => 'av1',
        _ => null,
      };
      final suppliedId = jsonString(row['id']);
      final identity =
          suppliedId != null &&
              suppliedId.isNotEmpty &&
              suppliedId.length <= 160 &&
              !suppliedId.contains(RegExp(r'[\r\n]'))
          ? suppliedId
          : 'public:${jsonInt(row['width']) ?? 0}:${height ?? 0}:${codec ?? ''}';
      if (!identities.add(identity)) continue;
      final uri = Uri.parse(url);
      qualities.add(
        .new(
          id: identity,
          label: label,
          url: url,
          backups: List.unmodifiable(backups),
          codec: codec,
          format: uri.path.toLowerCase().endsWith('.m3u8') ? StreamFormat.hls : StreamFormat.other,
          headers: Map.unmodifiable(headers),
        ),
      );
    }
    if (qualities.isEmpty) throw const StreamUnavailable('xiaohongshu', 'No permitted compatible public media');
    return [PublicVideoPart(id: '${selected.id}:1', title: selected.title, qualities: List.unmodifiable(qualities))];
  }

  static String? _url(Object? value) {
    if (value is! String || value.isEmpty || value.length > 4096 || value.trim() != value) return null;
    final uri = jsonUrl(value);
    return uri != null && uri.userInfo.isEmpty ? value : null;
  }
}

final class _Snapshot {
  const new(this.key, this.category, this.items, this.at);
  final String key;
  final String category;
  final List<CatalogVideo> items;
  final DateTime at;
}

// App-owned scripts use only the official page stores and read operations.
const _capture = r'''
(()=>{
if(window.__pureLiveXhsVideos)return;
const s=window.__pureLiveXhsVideos={feedVersion:0,feed:null,byCategory:new Map(),categoryIds:new Map(),notes:new Map(),categoryRefused:false};
function context(url,body){try{const u=new URL(url,location.href);if(u.protocol!=='https:'||!(u.hostname==='www.xiaohongshu.com'||u.hostname.endsWith('.xiaohongshu.com')))return null;
 if(!['/api/sns/web/v1/homefeed','/api/sns/web/v1/homefeed/initial_load','/api/sns/web/v1/homefeed/category','/api/sns/web/v1/feed'].includes(u.pathname))return null;
 let data={};if(typeof body==='string'&&body.length<65536)try{data=JSON.parse(body);}catch(_){}
 return {path:u.pathname,category:typeof data.category==='string'?data.category:null,noteId:typeof data.source_note_id==='string'?data.source_note_id:null};
}catch(_){return null;}}
function consume(ctx,status,text){if(!ctx||typeof text!=='string'||text.length>4194304)return;try{
 const root=JSON.parse(text),good=status===200&&root.code===0&&root.success===true;
 const refused=[401,403,406,461].includes(status)||root.success===false||typeof root.code==='number'&&root.code!==0;
 if(ctx.path.endsWith('/homefeed/category')){s.categoryRefused=refused;return;}
 const data=root.data,items=Array.isArray(data?.items)?data.items:[];
 if(ctx.path.endsWith('/homefeed')||ctx.path.endsWith('/homefeed/initial_load')){
  s.feed={version:++s.feedVersion,category:ctx.category,good,refused,http:status,statusCode:root.code,count:items.length,cursor:data?.cursor_score,
   ids:items.map(row=>String(row.id||row.note_card?.note_id||'')).filter(id=>/^[0-9a-f]{24}$/.test(id))};
  if(typeof ctx.category==='string'&&/^[A-Za-z0-9_.-]{1,64}$/.test(ctx.category)){
   s.byCategory.set(ctx.category,s.feed);
   if(good){const ids=s.categoryIds.get(ctx.category)||new Set();for(const id of s.feed.ids)if(ids.size<1000)ids.add(id);s.categoryIds.set(ctx.category,ids);}
  }
 }else{
  const ids=items.map(row=>String(row.id||row.note_card?.note_id||row.noteCard?.noteId||'')).filter(id=>/^[0-9a-f]{24}$/.test(id));
  if(ctx.noteId&&/^[0-9a-f]{24}$/.test(ctx.noteId))s.notes.set(ctx.noteId,{good:good&&ids.includes(ctx.noteId),refused,http:status,statusCode:root.code});
  for(const id of ids)s.notes.set(id,{good,refused,http:status,statusCode:root.code});
  while(s.notes.size>32)s.notes.delete(s.notes.keys().next().value);
 }
}catch(_){}}
const fetch=window.fetch;
window.fetch=async function(input,init){const url=typeof input==='string'?input:input instanceof URL?input.href:input.url;
 if(!context(url,''))return fetch.apply(this,arguments);
 // Some official SDK transports pass a Request rather than init.body. Clone
 // only the approved request body; never consume or delay the SDK request.
 const pending=typeof init?.body==='string'?Promise.resolve(context(url,init.body)):
  input instanceof Request?input.clone().text().then(body=>context(url,body)).catch(()=>context(url,'')):Promise.resolve(context(url,''));
 const r=await fetch.apply(this,arguments);Promise.all([pending,r.clone().text()]).then(([ctx,text])=>consume(ctx,r.status,text)).catch(()=>{});return r;
};
const open=XMLHttpRequest.prototype.open,send=XMLHttpRequest.prototype.send;
XMLHttpRequest.prototype.open=function(method,url){this.__plXhsUrl=String(url);return open.apply(this,arguments);};
XMLHttpRequest.prototype.send=function(body){const ctx=context(this.__plXhsUrl,body);this.addEventListener('load',()=>{try{consume(ctx,this.status,this.responseType==='json'?JSON.stringify(this.response):this.responseText);}catch(_){}},{once:true});return send.apply(this,arguments);};
})();
''';

const _snapshot = r'''
const options=__PURELIVE_OPTIONS__;
const unref=value=>value&&value.__v_isRef?value.value:value;
const state=()=>window.__pureLiveXhsVideos;
const deadline=Date.now()+40000;
const pause=()=>new Promise(resolve=>setTimeout(resolve,100));
let pinia=null,feed=null,noteStore=null;
function unavailable(phase,kind='uninitialized'){const q=unref(feed?.query)||{},w=options.mode==='detail'?state()?.notes?.get(options.videoId):state()?.byCategory?.get(options.categoryId),rows=unref(feed?.feeds);
 return{kind,diagnostic:{phase,http:w?.http,statusCode:w?.statusCode,feedVersion:state()?.feedVersion||0,feedRows:Array.isArray(rows)?rows.length:0,
  videoRows:Array.isArray(rows)?rows.filter(row=>row?.noteCard?.type==='video').length:0,tokenRows:Array.isArray(rows)?rows.filter(row=>typeof row?.xsecToken==='string'&&row.xsecToken).length:0,identityRows:Array.isArray(rows)?rows.filter(row=>/^[0-9a-f]{24}$/.test(String(row?.id||''))).length:0,
  fetching:!!unref(feed?.isFetching),queryMatched:q.category===options.categoryId,wireSeen:!!w,wireGood:!!w?.good,wireRefused:!!w?.refused}};
}
while(Date.now()<deadline){
 pinia=document.querySelector('#app')?.__vue_app__?.config?.globalProperties?.$pinia;
 feed=pinia?._s?.get('feed');noteStore=pinia?._s?.get('note');
 if(options.mode==='detail'?noteStore?.noteRequest?.fetchNote:feed?.getHomefeedCategory)break;
 await pause();
}
if(!state()||(!feed&&options.mode!=='detail')||(options.mode==='detail'&&!noteStore?.noteRequest?.fetchNote))return unavailable('runtime');
function url(value){if(typeof value!=='string'||!value||value.length>4096||value.trim()!==value)return null;try{const u=new URL(value);return ['https:','http:'].includes(u.protocol)&&!u.username&&!u.password?value:null;}catch(_){return null;}}
function mediaOf(note){let parsed=null;if(typeof note?.video?.mediaV2==='string'&&note.video.mediaV2.length<1048576)try{parsed=JSON.parse(note.video.mediaV2);}catch(_){}return parsed?.stream?parsed:note?.video?.media;}
function projectDetail(note){
 if(!note||note.type!=='video')return null;
 const id=String(note.noteId||note.note_id||note.id||'');if(id!==options.videoId)return null;
 const media=mediaOf(note);if(!media?.stream||typeof media.stream!=='object')return null;
 const entries=Object.entries(media.stream).slice(0,12).sort((a,b)=>(a[0]==='h264'?-1:0)-(b[0]==='h264'?-1:0));
 const qualities=[],seen=new Set(),identities=new Set();
 for(const [family,rows] of entries){if(!Array.isArray(rows))continue;
  for(const row of rows.slice(0,12)){
   if(!row||typeof row!=='object'||row.encrypted===true||row.isEncrypted===true||row.drmInfo)continue;
   if(typeof row.masterUrl==='string'&&typeof row.master_url==='string'&&row.masterUrl!==row.master_url)continue;
   const master=url(row.masterUrl||row.master_url);if(!master||seen.has(master))continue;seen.add(master);
   const rawBackups=Array.isArray(row.backupUrls)?row.backupUrls:Array.isArray(row.backup_urls)?row.backup_urls:[];
   const backups=rawBackups.map(url).filter(Boolean).slice(0,8);
   const codec=typeof row.codec==='string'?row.codec:typeof row.videoCodec==='string'?row.videoCodec:null;
   const dimension=value=>Number.isFinite(value)&&value>0&&value<=16384?Math.floor(value):0;
   const tier=typeof row.qualityType==='string'?row.qualityType:typeof row.quality_type==='string'?row.quality_type:'';
   const bitrate=Number.isFinite(row.avgBitrate??row.avg_bitrate)?Math.floor(row.avgBitrate??row.avg_bitrate):0;
   const fps=Number.isFinite(row.fps)?row.fps:0;
   const identity=[family,tier.slice(0,40),dimension(row.width),dimension(row.height),fps,bitrate,codec||''].join(':');
   if(identities.has(identity))continue;identities.add(identity);
   qualities.push({id:identity,url:master,backups,height:dimension(row.height)||null,width:dimension(row.width)||null,codec});
   if(qualities.length>=12)break;
  }if(qualities.length>=12)break;
 }
 return qualities.length?{kind:'detail',id,title:String(note.displayTitle||note.title||''),qualities,userAgent:navigator.userAgent}:null;
}
if(options.mode==='detail'){
 if(!/^[0-9a-f]{24}$/.test(options.videoId)||typeof options.token!=='string'||options.token.length>1024||!['pc_feed','pc_cfeed'].includes(options.source))return{kind:'unavailable'};
 const current=()=>unref(noteStore.noteDetailMap)?.[options.videoId]?.note;
 // A same-id media result in this fresh official document is already a valid SSR source.
 let result=projectDetail(current());if(result)return result;
 if(state().notes.get(options.videoId)?.refused)return unavailable('official-refused','refused');
 try{
  if(typeof noteStore.setNoteXsecSourceOverride==='function')noteStore.setNoteXsecSourceOverride(options.videoId,options.source);
  await Promise.race([noteStore.noteRequest.fetchNote(options.videoId,undefined,true,{xsecToken:options.token,xsecSource:options.source}),new Promise(resolve=>setTimeout(resolve,10000))]);
 }catch(_){return{kind:'unavailable'};}
 while(Date.now()<deadline){
  const wire=state().notes.get(options.videoId);
  if(wire?.refused)return unavailable('official-refused','refused');
  result=projectDetail(current());if(wire?.good&&result)return result;
  await pause();
 }
 return{kind:'unavailable'};
}
let channelValue;
try{await feed.getHomefeedCategory();channelValue=unref(feed.channels);}catch(_){return unavailable('categories-request');}
const rawCategories=Array.isArray(channelValue)?channelValue:channelValue?.categories;
const categories=Array.isArray(rawCategories)?rawCategories.slice(0,100).filter(row=>row&&typeof row.id==='string'&&typeof row.name==='string').map(row=>({id:row.id,name:Array.from(row.name).slice(0,64).join('')})):[];
// The official Explore recommendation is a special tab outside channels.categories.
const defaultCategory='homefeed_recommend';
if(defaultCategory==='homefeed_recommend'&&!categories.some(row=>row.id===defaultCategory))categories.unshift({id:defaultCategory,name:'推荐'});
if(state().categoryRefused)return unavailable('official-refused','refused');
if(!categories.length)return unavailable('categories-empty');
if(options.mode==='categories')return{kind:'categories',categories,defaultCategory};
const requested=options.categoryId;
if(!categories.some(row=>row.id===requested))return unavailable('category-identity');
const query=()=>unref(feed.query)||{};
const rows=()=>{const value=unref(feed.feeds);return Array.isArray(value)?value:[];};
const wireForCategory=()=>state().byCategory.get(requested);
// The official switch resets query before its replacement response completes.
// fetchFeeds itself does not queue while busy, so settle the initial operation.
const idleDeadline=Math.min(deadline,Date.now()+10000);
while(unref(feed.isFetching)&&Date.now()<idleDeadline)await pause();
if(unref(feed.isFetching))return unavailable('initial-busy');
const before=state().feedVersion;
let switched=query().category!==requested;
async function settle(milliseconds,version){const until=Math.min(deadline,Date.now()+milliseconds);
 while(Date.now()<until){const wire=wireForCategory();
  if(wire?.refused)return;
  if(query().category===requested&&!unref(feed.isFetching)&&wire?.good&&wire.version>version)return;
  await pause();
 }
}
if(switched){
 if(typeof feed.switchCategory!=='function')return unavailable('switch-method');
 feed.switchCategory(requested);
 await settle(8000,before);
 if(query().category!==requested&&!unref(feed.isFetching)&&Date.now()+6000<deadline){
  await new Promise(resolve=>setTimeout(resolve,1000));
  feed.switchCategory(requested);await settle(5000,before);
 }
}
let current=wireForCategory();
if(current?.refused)return unavailable('official-refused','refused');
// A fresh default Explore document may already contain an official SSR or
// prefetched list. It is not a switched category's stale replacement result.
const defaultSnapshot=()=>!switched&&requested==='homefeed_recommend'&&!unref(feed.isError)&&rows().some(row=>
 /^[0-9a-f]{24}$/.test(String(row?.id||''))&&row?.noteCard&&typeof row.xsecToken==='string'&&row.xsecToken);
const confirmed=()=>query().category===requested&&!unref(feed.isFetching)&&
 ((wireForCategory()?.good&&(!switched||wireForCategory().version>before))||defaultSnapshot());
if(!confirmed()&&query().category===requested&&!unref(feed.isFetching)&&Date.now()+5000<deadline){
 // Trigger the same official replacement request once when automatic startup
 // supplied only prefetched/SSR state or an observation was missed.
 const version=state().feedVersion;
 try{await Promise.race([feed.fetchFeeds(false,true),new Promise(resolve=>setTimeout(resolve,10000))]);}
 catch(_){return unavailable('replacement-request');}
 await settle(5000,version);
}
current=wireForCategory();
if(current?.refused)return unavailable('official-refused','refused');
if(!confirmed())return unavailable('category-response');
const source=requested==='homefeed_recommend'?'pc_feed':'pc_cfeed';
function project(){const result=[],seen=new Set();
 for(const row of rows().slice(0,1000)){
  const card=row?.noteCard,id=String(row?.id||card?.noteId||'');
  if(switched&&!state().categoryIds.get(requested)?.has(id))continue;
  if(card?.type!=='video'||row.ignore===true||!/^[0-9a-f]{24}$/.test(id)||seen.has(id)||card.noteId&&String(card.noteId)!==id)continue;
  const token=row.xsecToken;if(typeof token!=='string'||!token||token.length>1024)continue;seen.add(id);
  const cover=card.cover?.urlDefault||card.cover?.url||'';
  result.push({type:'video',id,title:Array.from(String(card.displayTitle||card.title||'')).slice(0,512).join(''),
   cover:typeof cover==='string'?cover:'',authorId:String(card.user?.userId||''),author:Array.from(String(card.user?.nickname||'')).slice(0,120).join(''),pageToken:token,pageSource:source});
  if(result.length>=60)break;
 }return result;
}
// Keep actual SDK pagination inside one finite visitor job. Its query.noteIndex
// counts every post, including image posts; never replace it with video count.
for(let round=0;round<2&&Date.now()+6000<deadline&&project().length<60;round++){
 if(wireForCategory()?.refused)break;
 const previousIds=new Set(rows().map(row=>row?.id)),version=state().feedVersion;
 try{await Promise.race([feed.fetchFeeds(),new Promise(resolve=>setTimeout(resolve,5000))]);}catch(_){break;}
 for(let n=0;n<20&&Date.now()<deadline&&(!wireForCategory()||wireForCategory().version<=version);n++)await pause();
 if(!wireForCategory()||wireForCategory().version<=version||wireForCategory().refused||!wireForCategory().good||query().category!==requested)break;
 if(!rows().some(row=>!previousIds.has(row?.id)))break;
}
if(query().category!==requested)return unavailable('category-retired');
const items=project();
if(!items.length&&wireForCategory()?.refused)return unavailable('official-refused','refused');
const value={kind:'catalog',categories,defaultCategory,selected:requested,items,finiteSnapshot:true};
while(items.length&&new TextEncoder().encode(JSON.stringify(value)).byteLength>180000)items.pop();
return value;
''';
