part of 'playlist_relay.dart';

/// Reservations include partial responses and retained bodies. Every live
/// relay in this isolate shares the same byte and network limits. A miss
/// always falls through to the player's regular, uncached request.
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
  bool hasPayload=false;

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
    _timer=Timer(Duration(seconds:manifest?4:8),cancel);
    result=_collect(owner).then((piece) {
      if (!_gone) cached=piece;
      return cached;
    }).whenComplete(() {
      _timer?.cancel();
      _request=null;
      _body=null;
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
      final response=await owner._request(uri,opening:(request) {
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
      final bytes=BytesBuilder(copy:false);
      while (await reader.moveNext()) {
        final block=reader.current;
        if (!_reserve(bytes.length+block.length)) return null;
        bytes.add(block);
        if (block.isNotEmpty) hasPayload=true;
      }
      if (_gone || owner._closed || bytes.isEmpty || size>=0 && bytes.length!=size) return null;
      return (bytes:bytes.takeBytes(),type:type);
    } catch (_) {
      return null;
    } finally {
      try { await _body?.cancel(); } catch (_) {}
    }
  }

  void cancel() {
    if (_gone) return;
    _gone=true;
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
