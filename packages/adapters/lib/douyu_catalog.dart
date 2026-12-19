part of 'astra_adapters.dart';

/// One anonymous catalogue request. No account storage, cross-host redirects
/// or state shared between this catalogue, a playback request and live chat.
mixin _DouyuCatalogueTransport implements DouyuVideoPages,DouyuRoomPages {
  Library? get settings;

  // Public aliases redirect once. A vanity number may instead return
  // its own room page with the player number already declared in it.
  // Read declarations as text and never run the page's scripts.
  static String? _declaredRoomNumber(String html) {
    for (final field in [
      RegExp(r'\bwindow\.room_id\s*=\s*"?([1-9]\d{0,17})"?(?=\s*(?:;|,|<|$))'),
      RegExp(r'\\?"room_id\\?"\s*:\s*(?:\\?")?([1-9]\d{0,17})(?:\\?")?(?=\s*[,}])'),
    ]) {
      String? candidate;
      for (final match in field.allMatches(html)) {
        final id=match[1]!;
        if (candidate!=null && candidate!=id) return null;
        candidate=id;
      }
      if (candidate!=null) return candidate;
    }
    return null;
  }

  @override
  Future<String?> douyuRoomNumber(String name,{required bool redirectOnly}) async {
    if (!DouyuAddress.valid(name)) return null;
    final url=Uri.https('www.douyu.com','/'+name);
    final client=IOClient(routed(settings));
    final timer=Timer(const Duration(seconds:4),client.close);
    try {
      final request=http.Request('GET',url)..followRedirects=false;
      request.headers['User-Agent']='Mozilla/5.0';
      final res=await client.send(request);
      final status=res.statusCode;
      if (const {301,302,303,307,308}.contains(status)) {
        final value=res.headers['location']?.trim();
        if (value==null || value.isEmpty || value.length>4096 ||
            RegExp(r'[\s\\\x00-\x1f]').hasMatch(value)) return null;
        final link=Uri.tryParse(value);
        if (link==null) return null;
        final target=url.resolveUri(link);
        if (target.scheme!='https' && target.scheme!='http' || target.userInfo.isNotEmpty ||
            target.hasPort || !const {'douyu.com','www.douyu.com','m.douyu.com'}.contains(target.host)) return null;
        final id=DouyuAddress.parse(target);
        return id!=null && DouyuAddress.number(id) && target.pathSegments.firstOrNull==id?id:null;
      }
      if (status==404 || status==410) return null;
      if (status!=200) throw Failure(status==429?Problem.throttled:
          status==401 || status==403?Problem.unavailable:Problem.transport,
          '服务器返回 HTTP '+status.toString(),httpStatus:status);
      if (redirectOnly) return null;
      const limit=2*1024*1024;
      if ((res.contentLength??0)>limit) throw const Failure(Problem.malformed,'访客页面数据量过大');
      final buffer=_LimitedBytes(limit);
      await for(final part in res.stream) {
        buffer.add(part);
      }
      if (!timer.isActive) throw const Failure(Problem.transport,'访客页面连接已中断');
      return _declaredRoomNumber(utf8.decode(buffer.buffer.takeBytes(),allowMalformed:true));
    } on http.ClientException {
      throw const Failure(Problem.transport,'访客页面连接已中断');
    } on SocketException {
      throw const Failure(Problem.transport,'访客页面连接已中断');
    } finally {
      timer.cancel();
      client.close();
    }
  }

  @override
  Future<Json> publicCategoryVideos({
    required int navId,required int namespace,required int offset,
  }) async {
    if (navId<=0 || navId>9999999999 || (namespace!=1 && namespace!=2) ||
        offset<0 || offset>9999999) {
      throw const Failure(Problem.malformed,'视频分类或页码无效');
    }
    const host='v.douyu.com',path='/wgapi/vodnc/front/home/tagVideoList';
    const wait=Duration(seconds:7);
    final client=routed(settings)..connectionTimeout=wait;
    final stop=Timer(const Duration(seconds:24),()=>client.close(force:true));
    Future<HttpClientRequest> open(String method,String target) async {
      final req=await client.openUrl(method,Uri.https(host,target)).timeout(wait);
      req.followRedirects=false;
      req.headers.set('Origin','https://v.douyu.com');
      req.headers.set('Referer','https://v.douyu.com/');
      req.headers.set('Cache-Control','no-cache');
      req.headers.set(HttpHeaders.userAgentHeader,
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36');
      return req;
    }
    Future<HttpClientResponse> send(HttpClientRequest req) async {
      final response=await req.close().timeout(wait);
      if (response.statusCode==429) throw const Failure(Problem.throttled,'请求受限，请稍后再试');
      if (response.statusCode==401 || response.statusCode==403) {
        throw const Failure(Problem.login,'平台要求登录后再查看');
      }
      if (response.statusCode!=HttpStatus.ok) {
        throw Failure(Problem.transport,'视频列表暂时不可用，请稍后重试',httpStatus:response.statusCode);
      }
      return response;
    }
    try {
      final landing=await send(await open('GET','/api/csrf/getCookie'));
      Cookie? csrf;
      for (final item in landing.cookies) {
        if (item.name!='acf_ctn' && item.name!='ctn') continue;
        final domain=(item.domain??host).toLowerCase().replaceFirst(RegExp(r'^\.'),'');
        final scope=item.path??'/';
        if (domain!=host && domain!='douyu.com' ||
            path!=scope && !path.startsWith(scope.endsWith('/')?scope:scope+'/') ||
            (item.maxAge??1)<=0 || item.expires?.isAfter(DateTime.now())==false ||
            item.value.isEmpty || item.value.length>4096 ||
            item.value.contains(RegExp(r'[;\x00-\x20\x7f]'))) continue;
        if (csrf==null || item.name=='acf_ctn') csrf=item;
      }
      if (csrf==null) throw const Failure(Problem.unavailable,'斗鱼推荐列表结构变化');
      var bytes=0;
      await for (final chunk in landing.timeout(wait)) {
        bytes+=chunk.length;
        if (bytes>262144) throw const Failure(Problem.malformed,'斗鱼推荐列表结构变化');
      }
      final request=await open('POST',path);
      request.headers.contentType=ContentType.json;
      request.cookies.add(csrf);
      request.add(utf8.encode(jsonEncode({
        'navId':navId,'isRecomTag':namespace,'offset':offset,'limit':20,'readList':'',
        'ccn':Uri.decodeComponent(csrf.value),
      })));
      final response=await send(request);
      final limited=_LimitedBytes(8388608);
      await for (final part in response.timeout(wait)) { limited.add(part); }
      final result=jsonDecode(utf8.decode(WebTransport.unpack(limited.buffer.takeBytes(),limit:8388608)));
      if (result is! Json) throw const Failure(Problem.malformed,'斗鱼推荐列表结构变化');
      return result;
    } on Failure {
      rethrow;
    } on FormatException {
      throw const Failure(Problem.malformed,'斗鱼推荐列表结构变化');
    } catch (_) {
      throw const Failure(Problem.transport,'视频列表暂时不可用，请稍后重试');
    } finally {
      stop.cancel();
      client.close(force:true);
    }
  }
}
