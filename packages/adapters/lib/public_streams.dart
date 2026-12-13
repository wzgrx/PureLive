part of 'astra_adapters.dart';

/// Consume a long-lived response incrementally, including when the server
/// splits a length prefix across packets. Cursor URLs must never redirect.
mixin _PublicStreams implements PublicStreams {
  Library? get settings;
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
        if (response.statusCode != 200) throw const Failure(Problem.unavailable,'该批次聊天数据已失效');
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
  Future<Duplex> guest(Uri source,Uri target,{required String name,required Map<String,String> headers}) async {
    final client = routed(settings)..connectionTimeout = const Duration(seconds:8);
    try {
      final sourceSite = source.host.split('.').skip(1).join('.');
      if (source.scheme != 'https' || source.userInfo.isNotEmpty || source.hasPort ||
          target.scheme != 'wss' || target.userInfo.isNotEmpty || target.hasPort ||
          sourceSite != 'missevan.com' || !target.host.endsWith('.' + sourceSite) || name != 'FM_SESS') {
        throw const Failure(Problem.malformed,'访客连接地址不正确');
      }
      final req = await client.getUrl(source);
      req.followRedirects = false;
      final request = Map<String,String>.of(headers)..removeWhere((key,_) => key.toLowerCase() == 'cookie');
      request.forEach((key,value) => req.headers.set(key,value));
      final response = await req.close().timeout(const Duration(seconds:8));
      final value = response.cookies.where((c) => c.name == name).firstOrNull?.value;
      if (response.statusCode != 200 || value == null || value.isEmpty || value.length > 4096 ||
          value.contains(RegExp(r'[\s;,\x00-\x1f\x7f]'))) {
        throw const Failure(Problem.unavailable,'直播间暂未提供访客会话');
      }
      return dial(target,headers:{...request,'Cookie':'$name=$value'});
    } finally {
      client.close(force:true);
    }
  }
}
