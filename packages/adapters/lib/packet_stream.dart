part of 'playlist_relay.dart';

/// The incoming byte offset refers to the upstream media object. A decoder
/// may probe a few bytes, retry after part of a TS header, or resume in the
/// middle of the media. Preserve the original range and object length.
extension _PacketStream on _LocalHls {
  static final _range=RegExp(r'^bytes=([0-9]{1,18})-([0-9]{0,18})$',caseSensitive:false);
  static final _bounds=RegExp(r'^bytes\s+([0-9]{1,18})-([0-9]{1,18})/([0-9]{1,18})$',caseSensitive:false);

  Future<void> _servePacketStream(HttpRequest request,Uri uri,HlsPacketLayout layout,
      String? range) async {
    final output=request.response;
    final asked=range==null?null:_range.firstMatch(range.trim());
    final first=asked==null?0:int.parse(asked[1]!);
    final last=asked==null || asked[2]!.isEmpty?null:int.parse(asked[2]!);
    if ((range!=null && asked==null) || (last!=null && last<first)) {
      output.statusCode=416;
      return;
    }
    final response=await _request(uri,range:asked?[0]);
    StreamIterator<List<int>>? reading;
    try {
      if (_closed) return;
      final code=response.statusCode;
      if (code!=HttpStatus.ok && code!=HttpStatus.partialContent) {
        output.statusCode=code>=400 && code<=599?code:HttpStatus.badGateway;
        return;
      }
      final type=response.headers.contentType?.mimeType.toLowerCase();
      final encoding=response.headers.value('content-encoding')?.toLowerCase();
      if (type=='text/html' || type=='application/json' || type?.contains('mpegurl')==true ||
          encoding!=null && encoding!='identity') {
        throw const FormatException('错误的传输流类型');
      }

      var length=response.contentLength;
      var offset=0;
      String? returned;
      if (code==HttpStatus.partialContent) {
        returned=response.headers.value('content-range');
        final span=returned==null?null:_bounds.firstMatch(returned.trim());
        if (span==null || asked==null) throw const FormatException('分片返回范围缺失');
        offset=int.parse(span[1]!);
        final end=int.parse(span[2]!),total=int.parse(span[3]!);
        if (total<layout.prefixLength || offset!=first || end<first ||
            end!=min(last??total-1,total-1) || length>=0 && length!=end-first+1) {
          throw const FormatException('分片返回范围与请求不一致');
        }
        length=end-first+1;
      } else if (length>=0 && length<layout.prefixLength ||
          response.headers.value('content-range')!=null) {
        throw const FormatException('传输流头部不完整');
      }

      // Validate the complete requested part of the prefix before committing
      // success to the decoder. Network chunk boundaries are immaterial.
      final needed=max(0,min(layout.prefixLength-offset,
          length<0?layout.prefixLength:length));
      final chunks=StreamIterator<List<int>>(response.timeout(const Duration(seconds:20)));
      final prefix=Uint8List(request.method=='HEAD'?0:needed);
      List<int>? remainder;
      var used=0;
      if (request.method!='HEAD') reading=chunks;
      while (used<prefix.length) {
        if (!await chunks.moveNext()) throw const FormatException('传输流头部已截断');
        if (_closed) return;
        final data=chunks.current;
        final n=min(data.length,prefix.length-used);
        prefix.setRange(used,used+n,data);
        used+=n;
        if (n<data.length) {
          remainder=data is Uint8List?Uint8List.sublistView(data,n):data.sublist(n);
        }
      }
      if (prefix.isNotEmpty) layout.normalize(offset,prefix);
      if (_closed) return;
      output.statusCode=code;
      output.headers.set('Cache-Control','no-store');
      output.headers.set('Accept-Ranges','bytes');
      output.headers.set('Content-Type','video/mp2t');
      if (returned!=null) output.headers.set('Content-Range',returned);
      if (length>=0) output.contentLength=length;
      if (request.method=='HEAD') return;
      if (prefix.isNotEmpty) output.add(prefix);
      if (remainder!=null) output.add(remainder);
      // Preserve socket backpressure. Do not collect the rest of the segment
      // in memory, even for a very slow writer or a parallel recording.
      await output.addStream(_tailBytes(chunks));
    } finally {
      final iterator=reading;
      if (iterator==null) {
        await response.listen(null,onError:(Object _) {}).cancel();
      } else {
        await iterator.cancel();
      }
    }
  }

  Stream<List<int>> _tailBytes(StreamIterator<List<int>> chunks) async* {
    while (!_closed && await chunks.moveNext()) {
      yield chunks.current;
    }
  }
}
