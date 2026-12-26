part of 'playlist_relay.dart';

/// Demand-driven only. A playlist refresh or paused player never initiates a
/// media download. Only a real GET can schedule its immediate successor.
typedef _Piece = ({Uint8List bytes, String? type});

final class _LookAhead {
  _LookAhead(this.owner);
  final _LocalHls owner;
  static const limit = 6 << 20;
  // Reservations include in-flight bytes across every wall slot.
  static int _reserved = 0;
  final _next = <Uri,Uri>{};
  final _pending = <Uri,_Prefetched>{};

  void index(List<Uri> playlist) {
    for (var i = 1; i < playlist.length; i++) {
      final from = playlist[i-1], to = playlist[i];
      if (from == to) continue;
      _next.remove(from);
      if (_next.length >= 96) _next.remove(_next.keys.first);
      _next[from] = to;
    }
  }

  Future<_Piece?> read(Uri current) async {
    final cached = _pending[current];
    final next = _next.remove(current);
    if (next != null && !_pending.containsKey(next) && _pending.length < 2 &&
        _reserved < 3 && _AheadRead.available) {
      _reserved++;
      final job=_AheadRead(next,false,(){},maxPiece:limit)..start(owner);
      final item = _Prefetched(job);
      _pending[next] = item;
      item.expire = Timer(const Duration(seconds:12),() => _drop(next,item));
    }
    if (cached == null) return null;
    try {
      // Do not let a speculative slow connection block the ordinary read.
      return await cached.result.timeout(const Duration(milliseconds:1200),onTimeout:()=>null);
    } finally {
      _drop(current,cached);
    }
  }

  void _drop(Uri uri, _Prefetched item) {
    if (!identical(_pending[uri],item)) return;
    _pending.remove(uri);
    item.expire.cancel();
    item.job.cancel();
    // A timed-out request can still hold a partial response.
    item.result.whenComplete(() { _reserved--; }).ignore();
  }

  void close() {
    _next.clear();
    for (final key in _pending.keys.toList()) {
      _drop(key,_pending[key]!);
    }
  }
}

final class _Prefetched {
  _Prefetched(this.job);
  final _AheadRead job;
  Future<_Piece?> get result=>job.result;
  late final Timer expire;
}

extension _Speculation on _LocalHls {
  Future<HttpClientResponse> _request(Uri uri, {String? range, bool media=false,
      _PlaybackDemand? demand,
      bool Function(HttpClientRequest)? opening}) async {
    final response=await _send(uri,range:range,opening:opening);
    // Start exactly one successor only for a real player request. A valid
    // YouTube redirect already confirms the CDN route, so the next fragment
    // can negotiate its own edge while this one waits for response headers.
    void accepted() {
      if (demand!=null) demand.track?.beginFixedRead(demand);
    }
    if (response.statusCode==200 || response.statusCode==206) {
      accepted();
      return response;
    }
    // YouTube may assign the serving edge separately for each media
    // fragment. Keep the original keyed URI for demand and cancellation.
    // Never follow playlist redirects or forward a guest session.
    if (!media || !youtubeEdges || !response.isRedirect ||
        !uri.host.endsWith('.googlevideo.com')) return response;
    final location=response.headers[HttpHeaders.locationHeader]?.singleOrNull;
    if (location==null || location.length>16384) return response;
    final Uri next;
    try {
      next=uri.resolve(location);
    } on FormatException {
      return response;
    }
    if (next==uri || !next.host.endsWith('.googlevideo.com') || !_accepts(next)) {
      return response;
    }
    await response.listen((_) {},onError:(Object _) {}).cancel();
    final edge=_send(next,range:range,opening:opening);
    accepted();
    return edge;
  }

  Future<HttpClientResponse> _send(Uri uri, {String? range,
      bool Function(HttpClientRequest)? opening}) async {
    if (_closed || !_accepts(uri)) throw const FormatException('不可用的线路');
    final outgoing = await _client.getUrl(uri);
    if (_closed || opening!=null && !opening(outgoing)) {
      outgoing.done.ignore();
      outgoing.abort();
      throw const Failure(Problem.cancelled,'播放已结束');
    }
    outgoing.followRedirects = false;
    outgoing.headers.set('Accept-Encoding','identity');
    for (final pair in _headers(uri).entries) {
      outgoing.headers.set(pair.key,pair.value);
    }
    if (range != null) outgoing.headers.set('Range',range);
    guest?.apply(uri,outgoing);
    final response=await outgoing.close().timeout(const Duration(seconds:15),onTimeout:() {
      outgoing.abort();
      throw TimeoutException('读取线路超时');
    });
    if (!_closed) guest?.observe(uri,response);
    return response;
  }

  Future<_Piece?> _fetch(Uri uri,{HlsSlice? slice}) async {
    // Only the history reader can request an explicit, entire ranged segment.
    if(slice!=null && slice.length>_LookAhead.limit) return null;
    try {
      final response = await _request(uri,media:true,range:slice==null?null:HlsReferences.header(slice));
      final type = response.headers.value(HttpHeaders.contentTypeHeader);
      final valid=slice==null?response.statusCode==200:HlsReferences.matches(slice,response);
      if (_closed || !valid || response.contentLength > _LookAhead.limit ||
          type?.toLowerCase().contains('mpegurl') == true ||
          (response.headers.value('content-encoding') ?? 'identity') != 'identity') {
        await response.listen((_) {},onError:(Object _) {}).cancel();
        return null;
      }
      final bytes = BytesBuilder(copy:false);
      final watch = Stopwatch()..start();
      await for (final data in response.timeout(const Duration(seconds:4))) {
        if (_closed || bytes.length + data.length > _LookAhead.limit ||
            watch.elapsed > const Duration(seconds:6)) return null;
        bytes.add(data);
      }
      if (bytes.isEmpty || slice!=null && bytes.length!=slice.length ||
          response.contentLength>=0 && response.contentLength!=bytes.length) return null;
      return (bytes:bytes.takeBytes(),type:type);
    } catch (_) {
      return null;
    }
  }
}
