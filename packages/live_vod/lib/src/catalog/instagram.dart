import 'dart:convert';

import 'package:live_core/live_core.dart';
import 'package:live_net/live_net.dart';
import 'package:live_vod/src/catalog/models.dart';
import 'package:live_vod/src/catalog/public_media_probe.dart';
import 'package:live_vod/src/catalog/public_video.dart';
import 'package:live_vod/src/catalog/source.dart';

/// Current public Popular/Reels snapshots from an isolated official visitor.
///
/// Conceptual protocol reference: yt-dlp Instagram extractor, commit 6ec0efa13776.
/// This implementation uses independent official-page observations. Discovery
/// carries metadata only; selected media is resolved fresh.
final class InstagramVideoCatalog
    implements VideoCatalogSource, PublicVideoSource, RefreshableVideoCatalogSource, LiveDirectoryNotice {
  /// Both transports use the app's existing route, without account storage.
  new({required this.http, required this.guest});

  /// Anonymous transport for bounded selected-media verification.
  final LiveHttp http;

  /// The app owns a new nonpersistent visitor for every fixed page operation.
  final PublicGuestOperation guest;

  List<VideoCatalogCategory> _categories = const [];
  int _epoch = 0;
  static const _origin = 'https://www.instagram.com';
  static const _agent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static final _pk = RegExp(r'^[1-9][0-9]{1,31}$');
  static final _shortcode = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _opaque = RegExp(r'^[A-Za-z0-9_:=+\-]{1,128}$');

  @override
  String get site => 'instagram';

  @override
  String get directoryNoticeKey => 'video_catalog_instagram_scope';

  @override
  void invalidate() => _epoch++;

  void _check(CancelToken? cancel, [int? epoch]) {
    if ((cancel?.isCancelled ?? false) || epoch != null && epoch != _epoch) {
      throw const TransportFailure('instagram', TransportReason.cancelled);
    }
  }

  Future<Map<String, dynamic>> _visit(
    String mode,
    Uri page, {
    Map<String, Object?> options = const {},
    CancelToken? cancel,
    int? epoch,
  }) async {
    _check(cancel, epoch);
    Object? raw;
    try {
      raw = await guest(
        site: site,
        page: page,
        capture: '',
        script: _operation.replaceFirst(
          '__PURELIVE_INSTAGRAM_OPTIONS__',
          jsonEncode({'mode': mode, 'page': page.toString(), ...options}),
        ),
        cancel: cancel,
      );
    } on Object catch (error) {
      _check(cancel, epoch);
      throw switch (error) {
        final TransportFailure failure => TransportFailure(
          site,
          failure.reason,
          'Official public browser request failed',
        ),
        NeedsLogin() => const NeedsLogin('instagram', 'Official public page requires login'),
        RiskControl() => const RiskControl('instagram', detail: 'Official public page refused'),
        StreamUnavailable() => const StreamUnavailable('instagram', 'Official public page unavailable'),
        NetworkFailure() => const NetworkFailure('instagram', 'Official public browser request failed'),
        final ApiChanged failure => ApiChanged.withCode(
          'instagram',
          failure.code,
          'Official public browser operation failed',
        ),
        _ => const ApiChanged('instagram', 'Official public browser operation failed'),
      };
    }
    _check(cancel, epoch);
    if (raw is! Map || raw.keys.any((key) => key is! String)) {
      throw const ApiChanged('instagram', 'Official public page result missing');
    }
    final value = Map<String, dynamic>.from(raw);
    switch (value['kind']) {
      case 'login':
        throw const NeedsLogin('instagram', 'This official public page requires login');
      case 'refused':
        throw const RiskControl('instagram', detail: 'Official public page refused');
      case 'unavailable':
        throw const StreamUnavailable('instagram', 'Current official public page unavailable');
      case 'categories' || 'catalog' || 'detail':
        final canonical = value['canonicalUrl'];
        if (value['origin'] != _origin ||
            (mode == 'categories'
                ? canonical != '$_origin/popular/' && canonical != '$_origin/explore/'
                : canonical != page.toString())) {
          throw const ApiChanged('instagram', 'Official public page identity changed');
        }
        if (value['kind'] != (mode == 'page' ? 'catalog' : mode)) {
          throw const ApiChanged('instagram', 'Official public page operation changed');
        }
        return value;
      default:
        throw const ApiChanged('instagram', 'Official public page did not initialize');
    }
  }

  @override
  Future<List<VideoCatalogCategory>> categories({CancelToken? cancel}) async {
    final epoch = _epoch;
    final value = await _visit('categories', Uri.parse('$_origin/explore/'), epoch: epoch, cancel: cancel);
    final next = parseCategories(value);
    _check(cancel, epoch);
    _categories = next;
    return next;
  }

  /// Official keywords retain both their business text and validated page path.
  static List<VideoCatalogCategory> parseCategories(Map<String, dynamic> value) {
    final rows = value['categories'];
    if (rows is! List || rows.isEmpty || rows.length > 120) {
      throw const ApiChanged('instagram', 'Official Popular categories missing');
    }
    final result = <VideoCatalogCategory>[];
    final seen = <String>{};
    for (final raw in rows) {
      if (raw is! Map) throw const ApiChanged('instagram', 'Official Popular category shape');
      final keyword = raw['keyword'];
      final name = raw['name'];
      final path = raw['path'];
      if (keyword is! String ||
          !_keywordAllowed(keyword) ||
          name is! String ||
          name.trim().isEmpty ||
          name.runes.length > 150 ||
          path is! String ||
          !_popularPage(Uri.tryParse('$_origin$path')) ||
          !seen.add(path)) {
        throw const ApiChanged('instagram', 'Official Popular category identity');
      }
      result.add(VideoCatalogCategory(site: 'instagram', id: keyword, name: name.trim(), parent: path));
    }
    return List.unmodifiable(result);
  }

  static bool _keywordAllowed(String value) =>
      value.isNotEmpty &&
      value.trim() == value &&
      value.runes.length <= 128 &&
      value != '.' &&
      value != '..' &&
      !value.runes.contains(0xfeff) &&
      !value.contains(RegExp(r'[/\\%?#\x00-\x1f\x7f]'));

  static bool _popularPage(Uri? uri) {
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'www.instagram.com' ||
        uri.port != 443 ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.toString().length > 4096 ||
        uri.toString().toLowerCase().contains('%ef%bb%bf')) {
      return false;
    }
    final parts = uri.pathSegments;
    return parts.length == 3 && parts[0] == 'popular' && parts.last.isEmpty && _keywordAllowed(parts[1]);
  }

  @override
  Future<VideoCatalogPage> page(
    VideoCatalogCategory category, {
    int page = 1,
    String? cursor,
    CancelToken? cancel,
  }) async {
    final epoch = _epoch;
    _check(cancel, epoch);
    final address = Uri.tryParse('$_origin${category.parent}');
    if (category.site != site ||
        page < 1 ||
        page > 10000 ||
        cursor != null ||
        !_popularPage(address) ||
        !_categories.any((row) => row.key == category.key)) {
      throw const FormatException('Invalid official Popular category');
    }
    // This provider deliberately exposes one current, bounded public snapshot.
    // The website's own has_next_page is retained as metadata, never guessed.
    if (page > 1) return const VideoCatalogPage([], hasMore: false);
    final value = await _visit('page', address!, options: {'keyword': category.id}, cancel: cancel, epoch: epoch);
    if (value['keyword'] != category.id || value['finiteSnapshot'] != true || value['serverHasMore'] is! bool) {
      throw const ApiChanged('instagram', 'Selected Popular snapshot changed');
    }
    final items = parseItems(value);
    _check(cancel, epoch);
    return VideoCatalogPage(items, hasMore: false);
  }

  /// Exact string identities from the current category, without signed media.
  static List<CatalogVideo> parseItems(Map<String, dynamic> value) {
    final rows = value['items'];
    if (rows is! List || rows.length > 12) throw const ApiChanged('instagram', 'Official Popular item bounds');
    final result = <CatalogVideo>[];
    final seen = <String>{};
    for (final raw in rows) {
      if (raw is! Map) throw const ApiChanged('instagram', 'Official Popular item shape');
      final pk = raw['pk'];
      final id = raw['id'];
      final code = raw['shortcode'];
      if (pk is! String ||
          !_pk.hasMatch(pk) ||
          id is! String ||
          !_opaque.hasMatch(id) ||
          code is! String ||
          !_shortcode.hasMatch(code)) {
        throw const ApiChanged('instagram', 'Official Popular video identity');
      }
      if (!seen.add(pk)) continue;
      final rawTitle = raw['title'];
      final title = rawTitle is String && rawTitle.trim().isNotEmpty ? rawTitle.trim() : code;
      final rawAuthor = raw['author'];
      final cover = raw['cover'];
      final seconds = jsonInt(raw['duration']);
      final duration = seconds != null && seconds > 0 && seconds < 86400 ? Duration(seconds: seconds) : Duration.zero;
      final video = PublicWebVideo(
        site: 'instagram',
        id: pk,
        title: String.fromCharCodes(title.runes.take(1024)),
        cover: cover is String && mediaAllowed(Uri.tryParse(cover)) ? cover : '',
        author: rawAuthor is String ? String.fromCharCodes(rawAuthor.runes.take(120)) : '',
        duration: duration,
        pageToken: id,
        pageSource: Uri.https('www.instagram.com', '/reel/$code/').toString(),
      );
      result.add(
        CatalogVideo(
          site: 'instagram',
          id: pk,
          title: video.title,
          video: video,
          cover: video.cover,
          author: video.author,
          duration: duration,
        ),
      );
    }
    return List.unmodifiable(result);
  }

  /// Only verified Instagram CDN capabilities from the exact selected object.
  static bool mediaAllowed(Uri? uri) =>
      uri != null &&
      uri.scheme == 'https' &&
      uri.host.endsWith('.cdninstagram.com') &&
      uri.port == 443 &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment &&
      uri.toString().length <= 16384;

  @override
  Future<List<PublicVideoPart>> detail(PublicWebVideo video, {CancelToken? cancel}) async {
    _check(cancel);
    final page = Uri.tryParse(video.pageSource);
    final parts = page?.pathSegments;
    if (video.site != site ||
        !_pk.hasMatch(video.id) ||
        !_opaque.hasMatch(video.pageToken) ||
        page == null ||
        page.scheme != 'https' ||
        page.host != 'www.instagram.com' ||
        page.port != 443 ||
        page.userInfo.isNotEmpty ||
        page.hasQuery ||
        page.hasFragment ||
        parts == null ||
        parts.length != 3 ||
        parts[0] != 'reel' ||
        parts.last.isNotEmpty ||
        !_shortcode.hasMatch(parts[1])) {
      throw const FormatException('Invalid selected public Reel');
    }
    final code = parts[1];
    final value = await _visit(
      'detail',
      page,
      options: {'shortcode': code, 'pk': video.id, 'id': video.pageToken},
      cancel: cancel,
    );
    if (value['shortcode'] != code || value['pk'] != video.id || value['id'] != video.pageToken) {
      throw const ApiChanged('instagram', 'Selected public Reel identity changed');
    }
    final variants = value['variants'];
    if (variants is! List || variants.length > 12) throw const ApiChanged('instagram', 'Selected rendition bounds');
    final urls = variants.whereType<String>().map(Uri.tryParse).where(mediaAllowed).whereType<Uri>().toList();
    if (urls.isEmpty) throw const StreamUnavailable('instagram', 'Selected public MP4 unavailable');
    Map<String, String> headers(Uri _) => {'user-agent': _agent, 'referer': page.toString()};
    final media = await probePublicMp4(
      http,
      site: site,
      url: urls.first,
      allowed: mediaAllowed,
      headers: headers,
      cancel: cancel,
    );
    _check(cancel);
    return [
      PublicVideoPart(
        id: '${video.id}:1',
        title: video.title,
        duration: video.duration,
        qualities: [
          PublicVideoQuality(id: 'official', label: 'MP4', url: media.url.toString(), headers: media.headers),
        ],
      ),
    ];
  }
}

const _operation = r'''
const options=__PURELIVE_INSTAGRAM_OPTIONS__;
const origin='https://www.instagram.com',expected=new URL(options.page),deadline=Date.now()+48000;
const pause=()=>new Promise(resolve=>setTimeout(resolve,250));
const pk=value=>typeof value==='string'&&/^[1-9][0-9]{1,31}$/.test(value);
const code=value=>typeof value==='string'&&/^[A-Za-z0-9_-]{1,64}$/.test(value);
const opaque=value=>typeof value==='string'&&/^[A-Za-z0-9_:=+-]{1,128}$/.test(value);
function bounded(value,n){return typeof value==='string'?Array.from(value).slice(0,n).join(''):'';}
function media(value){try{const u=new URL(value);return typeof value==='string'&&value.length<=16384&&u.protocol==='https:'&&u.hostname.endsWith('.cdninstagram.com')&&!u.username&&!u.password&&!u.hash&&(!u.port||u.port==='443')?u.href:null;}catch(_){return null;}}
function popular(value){try{const u=new URL(value,origin);if(u.origin!==origin||u.hash||u.username||u.password)return null;
 for(const key of u.searchParams.keys())if(key!=='utm_source')return null;u.search='';
 const parts=u.pathname.split('/');if(parts.length!==4||parts[1]!=='popular'||parts[3]!==''||parts[2].length>1536)return null;
 const segment=decodeURIComponent(parts[2]);if(!segment||Array.from(segment).length>128||segment!==segment.trim()||segment==='.'||segment==='..'||segment.includes(String.fromCharCode(0xfeff))||/[\/%?#\x00-\x1f\x7f]/.test(segment))return null;return u.pathname;}catch(_){return null;}}
function scopes(){const found=[];let visited=0,total=0;
 function payload(value,depth){if(++visited>24000||depth>12)return;if(Array.isArray(value)){for(const row of value.slice(0,200))payload(row,depth+1);}else if(value&&typeof value==='object'){
  if(value.__bbox?.result?.data&&typeof value.__bbox.result.data==='object')found.push(value.__bbox.result.data);
  if(value.__bbox)payload(value.__bbox,depth+1);if(value.result)payload(value.result,depth+1);
 }}
 function scheduled(value,depth){if(++visited>24000||depth>22)return;if(Array.isArray(value)){
  if(value[0]==='RelayPrefetchedStreamCache'){payload(value.slice(1),0);return;}
  for(const row of value.slice(0,200))scheduled(row,depth+1);
 }else if(value&&typeof value==='object'){if(value.require)scheduled(value.require,depth+1);if(value.__bbox)scheduled(value.__bbox,depth+1);}}
 for(const element of Array.from(document.querySelectorAll('script[type="application/json"]')).slice(0,100)){
  const text=element.textContent||'';total+=text.length;if(text.length>4194304||total>12582912)return[];try{scheduled(JSON.parse(text),0);}catch(_){}
 }return found;
}
function row(node){if(!node||!code(node.code)||!pk(node.pk)||!opaque(node.id))return null;
 const title=bounded(node.caption?.text||node.caption,1024)||node.code;
 const cover=media(node.display_uri)||media(node.display_uri?.uri)||media(node.image_versions2?.candidates?.[0]?.url)||'';
 return{shortcode:node.code,pk:node.pk,id:node.id,title,cover,author:bounded(node.user?.full_name||node.user?.username,120),duration:typeof node.video_duration==='number'?Math.floor(node.video_duration):0};}
while(Date.now()<deadline){
 if(location.origin!==origin)return{kind:'refused'};
 if(location.pathname.startsWith('/accounts/'))return{kind:'login'};
 if(location.pathname.startsWith('/challenge/')||location.pathname.startsWith('/checkpoint/'))return{kind:'refused'};
 let canonical;try{const href=document.querySelector('link[rel="canonical"]')?.href;if(href)canonical=new URL(href);}catch(_){}
 const current=location.pathname===expected.pathname;
 const match=canonical?.origin===origin&&(options.mode==='categories'?['/popular/','/explore/'].includes(canonical.pathname):canonical.pathname===expected.pathname);
 if(current&&match){
  const base={origin,canonicalUrl:canonical.href};
  const data=scopes();
  if(options.mode==='categories'){
   const home=data.find(value=>Array.isArray(value.popular_search_home_sections));
   if(home){const categories=[],seen=new Set();for(const section of home.popular_search_home_sections.slice(0,30))for(const edge of (section?.entries_connection?.edges||[]).slice(0,200)){
    const item=edge?.node?.keyword,path=popular(item?.page_url),keyword=item?.keyword_text;
    if(!path||typeof keyword!=='string'||!keyword||Array.from(keyword).length>128||seen.has(path))continue;
    seen.add(path);categories.push({keyword,name:bounded(item.display_name||keyword,150),path});if(categories.length>=120)break;
   }if(categories.length)return{kind:'categories',...base,categories};return{kind:'uninitialized'};}
  }else if(options.mode==='page'){
   const selected=data.find(value=>value.xig_logged_out_popular_search_media_info);
   if(selected){const connection=selected.xig_logged_out_popular_search_media_info;if(!Array.isArray(connection.edges)||connection.edges.length>200||typeof connection.page_info?.has_next_page!=='boolean')return{kind:'uninitialized'};
    const items=[];for(const edge of connection.edges){const node=edge?.node;if(!Array.isArray(node?.video_versions)||!node.video_versions.length)continue;const item=row(node);if(!item)return{kind:'uninitialized'};items.push(item);if(items.length>=12)break;}
    return{kind:'catalog',...base,keyword:options.keyword,items,finiteSnapshot:true,serverHasMore:connection.page_info.has_next_page};
   }
  }else if(options.mode==='detail'){
   const selected=data.find(value=>value.xig_polaris_media);
   if(selected){const node=selected.xig_polaris_media.if_not_gated_logged_out;if(node===null)return{kind:'login'};
    if(node){if(node.code!==options.shortcode||node.pk!==options.pk||node.id!==options.id)return{kind:'unavailable'};
     const item=row(node);if(!item||!Array.isArray(node.video_versions)||node.video_versions.length>12)return{kind:'uninitialized'};
     const variants=node.video_versions.map(value=>media(value?.url)).filter(Boolean);if(!variants.length)return{kind:'unavailable'};
     return{kind:'detail',...base,shortcode:item.shortcode,pk:item.pk,id:item.id,variants};
    }
   }
  }
 }
 await pause();
}
return{kind:'uninitialized'};
''';
