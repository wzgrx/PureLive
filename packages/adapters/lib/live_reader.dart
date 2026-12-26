part of 'playlist_relay.dart';

typedef _ProgressiveRead = void Function(int length,String? type,Uint8List block);

/// Reservations include partial responses and retained bodies. Every live
/// relay in this isolate shares the same byte and network limits. Only
/// misses before the first forwarded byte may fall back to another GET.
final class _AheadRead {
  _AheadRead(this.uri,this.manifest,this._changed,{this.maxPiece=_one});
  final int maxPiece;
  final Uri uri;
  final bool manifest;
  final void Function() _changed;
  static const _total=24<<20;
  static const _one=12<<20;
  static int _reading=0,_polling=0,_held=0;
  static bool get available=>_reading<6 && _held<_total;
  static bool get mayPoll=>_polling<2;
  int _claim=0;
  bool _gone=false,_settled=false;
  HttpClientRequest? _request;
  StreamIterator<List<int>>? _body;
  Timer? _timer;
  _Piece? cached;
  late final Future<_Piece?> result;
  bool get running=>!_settled;
  bool get hasPayload=>_received>0;
  int _received=0;
  Uint8List? _fixed;
  String? _type;
  _ProgressiveRead? _forward;
  static const _idleLimit=Duration(seconds:8);
  static const _transferLimit=Duration(seconds:20);
  final _age=Stopwatch();
  Duration _lastByte=Duration.zero;

  // A decoder already consuming the response cannot transparently retry.
  // Keep the speculative deadline until transfer starts, then bound both
  // idle time and total duration without resetting a timer for every chunk.
  void _expire() {
    if (_gone || _settled) return;
    if (_forward!=null && _fixed!=null && hasPayload) {
      final elapsed=_age.elapsed;
      final idleLeft=_idleLimit-(elapsed-_lastByte);
      final totalLeft=_transferLimit-elapsed;
      final remaining=idleLeft<totalLeft?idleLeft:totalLeft;
      if (remaining>Duration.zero) {
        _timer=Timer(remaining,_expire);
        return;
      }
    }
    cancel();
  }

  // The first decoder may start consuming a known-length read while it
  // finishes. Other readers still await the complete, validated piece.
  void join(_ProgressiveRead forward) {
    if (_gone || !running || _forward!=null) return;
    _forward=forward;
    final data=_fixed;
    if (data!=null && _received>0) {
      forward(data.length,_type,Uint8List.sublistView(data,0,_received));
    }
  }

  bool _reserve(int length) {
    if (_gone || length>(manifest?262144:maxPiece)) return false;
    if (length<=_claim) return true;
    final extra=length-_claim;
    if (_held+extra>_total) return false;
    _held+=extra;
    _claim=length;
    return true;
  }

  void _free() {
    _held-=_claim;
    _claim=0;
  }

  void start(_LocalHls owner) {
    if (manifest) {
      _polling++;
    } else {
      _reading++;
    }
    _age.start();
    _timer=Timer(manifest?const Duration(seconds:4):_idleLimit,_expire);
    result=_collect(owner).then((piece) {
      if (!_gone) cached=piece;
      return cached;
    }).whenComplete(() {
      _timer?.cancel();
      _request=null;
      _body=null;
      _forward=null;
      _fixed=null;
      _settled=true;
      if (manifest) {
        _polling--;
      } else {
        _reading--;
      }
      if (_gone || cached==null) _free();
      if (!_gone) _changed();
    });
  }

  Future<_Piece?> _collect(_LocalHls owner) async {
    try {
      final response=await owner._request(uri,media:!manifest,opening:(request) {
        if (_gone || owner._closed) return false;
        _request=request;
        return true;
      });
      final size=response.contentLength;
      final type=response.headers[HttpHeaders.contentTypeHeader]?.firstOrNull;
      final mime=type?.split(';').first.trim().toLowerCase()??'';
      if (_gone || response.statusCode!=200 || size==0 ||
          (response.headers.value(HttpHeaders.contentEncodingHeader)??'identity').toLowerCase()!='identity' ||
          !manifest && (mime.contains('mpegurl') || mime=='text/html' || mime=='application/json') ||
          size>0 && !_reserve(size)) {
        await response.listen((_) {},onError:(Object _) {}).cancel();
        return null;
      }
      final reader=_body=StreamIterator<List<int>>(response);
      // Reserve the full declared size before allocating. Published slices
      // never change, and neither the prefix nor the final body needs copying.
      final fixed=_fixed=!manifest && size>0 ? Uint8List(size) : null;
      _type=type;
      final bytes=BytesBuilder(copy:false);
      while (await reader.moveNext()) {
        final block=reader.current;
        if (block.isEmpty) continue;
        final from=_received, end=from+block.length;
        if (size>=0 && end>size || !_reserve(end)) return null;
        _received=end;
        if (fixed==null) {
          bytes.add(block);
        } else {
          fixed.setRange(from,end,block);
          _lastByte=_age.elapsed;
          _forward?.call(size,type,Uint8List.sublistView(fixed,from,end));
        }
      }
      if (_gone || owner._closed || _received==0 || size>=0 && _received!=size) return null;
      return (bytes:fixed??bytes.takeBytes(),type:type);
    } catch (_) {
      return null;
    } finally {
      try { await _body?.cancel(); } catch (_) {}
    }
  }

  void cancel() {
    if (_gone) return;
    _gone=true;
    _forward=null;
    _timer?.cancel();
    cached=null;
    if (_settled) {
      _free();
    } else {
      try { _request?.abort(); } catch (_) {}
      _body?.cancel().ignore();
    }
  }
}
