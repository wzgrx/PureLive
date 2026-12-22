part of 'astra_adapters.dart';

/// Consume a long-lived response incrementally, including when the server
/// splits a length prefix across packets. Cursor URLs must never redirect.
mixin _PublicStreams implements PublicStreams, PublicVideoProbe {
  Library? get settings;
  @override
  Future<bool> publicMp4Header(Uri url,{required Map<String,String> headers}) async {
    if (url.scheme!='https' || url.host.isEmpty || url.port!=443 || url.userInfo.isNotEmpty ||
        url.hasFragment) return false;
    const wait=Duration(seconds:5);
    final client=routed(settings)..connectionTimeout=wait;
    final deadline=Timer(const Duration(seconds:9),()=>client.close(force:true));
    try {
      final request=await client.getUrl(url).timeout(wait);
      request.followRedirects=false;
      headers.forEach((name,value)=>request.headers.set(name,value));
      request.headers.set(HttpHeaders.rangeHeader,'bytes=0-63');
      request.headers.set(HttpHeaders.acceptEncodingHeader,'identity');
      final response=await request.close().timeout(wait);
      if (response.statusCode!=HttpStatus.ok && response.statusCode!=HttpStatus.partialContent) return false;
      if (response.statusCode==HttpStatus.partialContent &&
          !(response.headers.value(HttpHeaders.contentRangeHeader)??'').toLowerCase().startsWith('bytes 0-')) {
        return false;
      }
      // Some CDNs ignore Range. Read just the first ISO BMFF box header,
      // then close this dedicated connection even for a whole-body response.
      final head=<int>[];
      await for (final data in response.timeout(wait)) {
        head.addAll(data.take(12-head.length));
        if (head.length==12) {
          final size=ByteData.sublistView(Uint8List.fromList(head)).getUint32(0);
          return String.fromCharCodes(head,4,8)=='ftyp' && (size==1 || size>=16);
        }
      }
      return false;
    } on TimeoutException {
      throw const Failure(Problem.transport,'网络连接失败，请稍后重试');
    } on IOException {
      throw const Failure(Problem.transport,'网络连接失败，请稍后重试');
    } finally {
      deadline.cancel();
      client.close(force:true);
    }
  }

  @override
  Stream<List<int>> chunks(Uri url,{required Map<String,String> headers,required Duration silence}) {
    final client = routed(settings)..connectionTimeout = const Duration(seconds:10);
    late StreamController<List<int>> out;
    StreamSubscription<List<int>>? body;
    bool done = false;
    void finish([Object? error]) {
      if (done) return;
      done = true;
      client.close(force:true);
      unawaited(body?.cancel());
      if (error != null) out.addError(error is Failure ? error : const Failure(Problem.transport,'消息流已断开'));
      unawaited(out.close());
    }
    Future<void> start() async {
      try {
        if (url.scheme != 'https' || url.userInfo.isNotEmpty || url.host.isEmpty || url.hasFragment) {
          throw const Failure(Problem.malformed,'消息地址异常');
        }
        final request = await client.getUrl(url);
        if (done) return;
        request.followRedirects = false;
        headers.forEach((key,value) => request.headers.set(key,value));
        final response = await request.close().timeout(silence);
        if (done) return;
        if (response.statusCode != 200) {
          // A missing first playlist can be a quiet room. Later segments
          // need separate handling for expired files and server failures.
          throw Failure(Problem.unavailable,'该批次聊天数据已失效',httpStatus:response.statusCode);
        }
        body = response.timeout(silence).listen((data) {
          if (!done) out.add(data);
        },onDone:finish,onError:(Object error) => finish(error),cancelOnError:true);
        if (out.isPaused) body?.pause();
      } catch (e) { finish(e); }
    }
    out = StreamController<List<int>>(onListen:start,onPause:() => body?.pause(),
      onResume:() => body?.resume(),onCancel:finish);
    return out.stream;
  }
}

final class _FrameCodecs implements ChatInflaters {
  const _FrameCodecs();
  @override
  List<int> gzipFrame(Uint8List input,int limit) {
    if (input.length > 4194304 || limit <= 0 || limit > 4194304) throw const FormatException();
    try {
      return WebTransport.unpack(input,limit:limit);
    } catch (_) { throw const FormatException('无效的压缩弹幕数据'); }
  }
  @override
  List<int> zlibFrame(List<int> input,int limit) {
    if (input.length > 4194304 || limit <= 0 || limit > 4194304) throw const FormatException();
    final sink = _LimitedBytes(limit);
    try {
      ZLibDecoder().startChunkedConversion(sink)..add(input)..close();
      return sink.buffer.takeBytes();
    } catch (_) { throw const FormatException('无效的压缩弹幕数据'); }
  }
  @override
  Uint8List brotliFrame(List<int> input,int limit) {
    if (input.length > 4194304 || limit <= 0 || limit > 4194304) throw const FormatException();
    final sink = _LimitedBytes(limit);
    try {
      const BrotliDecoder().startChunkedConversion(sink)..add(input)..close();
      return sink.buffer.takeBytes();
    } catch (_) { throw const FormatException('无效的压缩弹幕数据'); }
  }
}

mixin _GuestMessaging implements CompressedSockets {
  Library? get settings;
  @override
  Uint8List rawFrame(List<int> input,int limit) {
    if (input.length > 4194304 || limit <= 0 || limit > 4194304) throw const FormatException();
    final sink = _LimitedBytes(limit);
    try {
      ZLibDecoder(raw:true).startChunkedConversion(sink)..add(input)..close();
      return sink.buffer.takeBytes();
    } catch (_) { throw const FormatException('无效的压缩弹幕数据'); }
  }
  @override
  ChatInflaters get detachedCodec => const _FrameCodecs();
  @override
  Uint8List brotliFrame(List<int> input,int limit) => detachedCodec.brotliFrame(input,limit);

  @override
  Future<Duplex> guest(Uri source,Uri target,{required String name,required Map<String,String> headers,
      void Function()? ensureSubscribed}) async {
    final douyin = name == 'ttwid' && source == Uri.https('live.douyin.com','/') &&
        const {'webcast100-ws-web-lq.douyin.com','webcast100-ws-web-hl.douyin.com'}.contains(target.host) &&
        target.path == '/webcast/im/push/v2/';
    final fm = name == 'FM_SESS' && source == Uri.https('fm.missevan.com','/api/user/info') &&
        target.host.endsWith('.missevan.com');
    if ((!douyin && !fm) || target.scheme != 'wss' || target.userInfo.isNotEmpty ||
        target.hasPort || target.hasFragment) {
      throw const Failure(Problem.malformed,'访客连接地址不正确');
    }
    final request = Map<String,String>.of(headers)..removeWhere((key,_) =>
        !const {'origin','referer','user-agent','accept','accept-language'}.contains(key.toLowerCase()));
    const wait = Duration(seconds:8);
    final client = routed(settings)..connectionTimeout = wait;
    final String value;
    try {
      final req = await client.getUrl(source).timeout(wait);
      req.followRedirects = false;
      request.forEach((key,value) => req.headers.set(key,value));
      final response = await req.close().timeout(wait);
      final status = response.statusCode;
      if (status == 429) throw const Failure(Problem.throttled,'请求频繁，请稍后再试',httpStatus:429);
      if (status != HttpStatus.ok) {
        throw Failure(Problem.unavailable,'直播间暂未提供访客会话',httpStatus:status);
      }
      value = _guestValue(response.headers[HttpHeaders.setCookieHeader] ?? const [],name);
    } finally {
      client.close(force:true);
    }
    ensureSubscribed?.call();
    return dial(target,headers:{...request,'Cookie':'$name=$value'});
  }

  // Douyin sometimes writes Secure as a true-valued attribute. dart:io
  // accepts only the bare flag. Preserve Secure and all other attributes.
  static final _secureFlag = RegExp(r';\s*secure=(?:true|1)\s*(?=;|$)',caseSensitive:false);

  // Parse only the named visitor cookie. A malformed sibling is irrelevant.
  static String _guestValue(List<String> fields,String name) {
    for (final raw in fields) {
      if (!raw.trimLeft().startsWith('$name=')) continue;
      try {
        final cookie = Cookie.fromSetCookieValue(
            name == 'ttwid' ? raw.replaceAll(_secureFlag,'; Secure') : raw);
        if (name == 'ttwid' && (cookie.domain?.toLowerCase().replaceFirst(RegExp(r'^\.'),'') != 'douyin.com' ||
            (cookie.path != null && cookie.path != '/'))) continue;
        final age = cookie.maxAge;
        if (age != null ? age <= 0 : cookie.expires?.isBefore(DateTime.now()) == true) continue;
        if (cookie.value.isNotEmpty && cookie.value.length <= 4096) return cookie.value;
      } on HttpException {
        continue;
      } on FormatException {
        continue;
      }
    }
    throw const Failure(Problem.unavailable,'直播间暂未提供访客会话');
  }
}
