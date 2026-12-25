part of 'playlist_relay.dart';

/// The player is the sole consumer of a rolling playlist. A single upstream
/// connection feeds the worker, even if Media3 polls the manifest in parallel.
/// No external media address or request header is passed to the worker.
final class _FlvWindow {
  _FlvWindow(this.owner) {
    if (owner.store==null) return;
    store._playlist=owner.entry;
    store._prefix=owner._origin+'/'+owner._prefix+'/rewind';
  }

  final _LocalHls owner;
  _SegmentStore get store=>owner.store!;
  final _ready=Completer<bool>();
  final _lost=Completer<bool>();
  Isolate? _worker;
  ReceivePort? _inbox;
  bool _started=false, _closed=false;
  int _next=0;
  final _discontinuities=<int>{};
  int _droppedDiscontinuities=0;
  Uint8List? _snapshot;
  Timer? _deadline;

  void stop({bool failed=false}) {
    if(_closed) return;
    _closed=true;
    _deadline?.cancel();
    _worker?.kill(priority:Isolate.immediate);
    _inbox?.close();
    _snapshot=null;
    if(failed) {
      owner._client.close(force:true);
      if(owner.store!=null && !store._disabled) store._disable();
    }
    if(!_ready.isCompleted) _ready.complete(false);
    _lost.complete(failed);
  }

  Future<void> serve(HttpRequest request,String path,String? range) async {
    final response=request.response;
    response.headers.set('Cache-Control','no-store');
    if(_closed) {
      response.statusCode=HttpStatus.gone;
      return;
    }
    if (owner.store==null) {
      if (path!=owner.entry.path || _started || range!=null && range!='bytes=0-') {
        response.statusCode=HttpStatus.notFound;
        return;
      }
      response.headers.set('Content-Type','video/mp4');
      response.headers.set('Accept-Ranges','none');
      if (request.method=='HEAD') return;
      _started=true;
      response.bufferOutput=false;
      _deadline=Timer(const Duration(seconds:12),()=>stop(failed:true));
      try {
        await _connection(null,pipe:response);
        if (_next==0) response.statusCode=HttpStatus.badGateway;
      } finally {
        stop();
      }
      return;
    }
    if(path!=owner.entry.path) {
      if(!store.historical(path) && path!=Uri.parse(store._initUrl).path) {
        response.statusCode=HttpStatus.notFound;
        return;
      }
      if(!await store.serve(request,path,range,observer:owner)) {
        response.statusCode=HttpStatus.gone;
        // A missing committed file invalidates the advertised timeline.
        if(!_closed) stop(failed:true);
      }
      return;
    }
    response.headers.set('Content-Type','application/vnd.apple.mpegurl');
    if(request.method=='HEAD') return;
    if(!_started) {
      _started=true;
      _deadline=Timer(const Duration(seconds:12),()=>stop(failed:true));
      unawaited(_run());
    }
    final ok=await _ready.future;
    if(!ok || _closed || store._saved.isEmpty) {
      response.statusCode=HttpStatus.serviceUnavailable;
      return;
    }
    final bytes=_snapshot??=_manifest();
    response.contentLength=bytes.length;
    response.add(bytes);
  }

  Future<void> _run() async {
    final refresh=owner.refresh;
    _Replacement? next;
    try {
      while (!_closed) {
        final first=_next;
        try {
          await _connection(next);
        } on IOException {
          // The CDN can end a valid window by closing its connection.
        } on TimeoutException {
          // Only a prepared successor is eligible to continue below.
        }
        if (_closed || _next==first || refresh==null || store._disabled) return;
        next=refresh.take();
        if (next==null) return;
        // Give the new stream one startup interval to produce a keyframe.
        _deadline?.cancel();
        _deadline=Timer(const Duration(seconds:12),()=>stop(failed:true));
      }
    } catch (_) {
      // A new format, a failed write or an invalid source retires the
      // optional relay. The watch session decides how to resume playback.
    } finally {
      stop(failed:true);
    }
  }

  Future<void> _connection(_Replacement? replacement,{HttpResponse? pipe}) async {
    Uint8List? init;
    int mediaUs=0;
    final inbox=_inbox=ReceivePort();
    final events=StreamIterator<dynamic>(inbox);
    Future<Object?> receive() async {
      if(_closed || !await events.moveNext().timeout(const Duration(seconds:5))) {
        throw const FormatException();
      }
      return events.current;
    }
    try {
      final worker=await Isolate.spawn<SendPort>(pipe==null?splitLiveFlv:pipeLiveFlv,inbox.sendPort,
          onError:inbox.sendPort,onExit:inbox.sendPort,debugName:'Live FLV');
      if(_closed) {
        worker.kill(priority:Isolate.immediate);
        return;
      }
      _worker=worker;
      final port=await receive();
      if(port is! SendPort || _closed) return;
      if (replacement!=null && owner.refresh?.available(replacement)!=true) return;
      final url=replacement?.line.uri??owner._master;
      var response=await owner._request(url);
      if (!_closed && pipe!=null && response.isRedirect && url.host.endsWith('.flv.huya.com')) {
        final target=response.headers.value('location');
        await response.listen((_) {},onError:(Object _){}).cancel();
        final edge=target==null?null:Uri.tryParse(target);
        if (_closed || edge==null || !LocalHls._huyaEdge(url,edge) || !owner._accepts(edge)) return;
        response=await owner._request(edge);
      }
      if(_closed || response.statusCode!=200 ||
          replacement!=null && owner.refresh?.available(replacement)!=true ||
          (response.headers.value('content-encoding')??'identity').toLowerCase()!='identity') {
        await response.listen((_) {},onError:(Object _){}).cancel();
        return;
      }
      var first=true;
      // Batch small packets and wait for each acknowledgement. A slow worker
      // or disk must apply backpressure instead of growing the isolate queue.
      final pending=BytesBuilder(copy:false);
      await for(final chunk in response.timeout(const Duration(seconds:12))) {
        if(_closed) return;
        for(var offset=0;offset<chunk.length;) {
          final end=min(offset+65536-pending.length,chunk.length);
          pending.add(chunk is Uint8List ? Uint8List.sublistView(chunk,offset,end) : chunk.sublist(offset,end));
          offset=end;
          if(pending.length<8192) continue;
          port.send(TransferableTypedData.fromList([pending.takeBytes()]));
          final reply=await receive();
          if(reply is! List<LiveFragment> || _closed) return;
          for(final fragment in reply) {
            if(_closed) return;
            if(first && replacement!=null) {
              if(owner.refresh?.available(replacement)!=true) return;
              owner.refresh?.active=url;
            }
            if (pipe==null) {
              await _publish(fragment,discontinuity:first && replacement!=null);
            } else {
              if (first) {
                init=fragment.init!.materialize().asUint8List();
                pipe.add(init);
              }
              final bytes=fragment.data.materialize().asUint8List();
              final generation=owner._observerGeneration;
              pipe.add(bytes);
              await pipe.flush().timeout(const Duration(seconds:12));
              _deadline?.cancel();
              if (_closed) return;
              final duration=fragment.durationMs*1000;
              final sequence=_next++;
              owner._notifySegment(generation,_PlaylistSegmentMeta(renditionKey:'flv',
                  sequence:sequence,durationUs:duration,mediaStartUs:mediaUs,discontinuity:false),
                  owner.entry,bytes,'video/mp4',localInit:init);
              mediaUs+=duration;
            }
            first=false;
          }
        }
      }
    } finally {
      _worker?.kill(priority:Isolate.immediate);
      _worker=null;
      inbox.close();
      _inbox=null;
      events.cancel().ignore();
    }
  }

  Future<void> _publish(LiveFragment fragment,{required bool discontinuity}) async {
    if (fragment.durationMs<1 || fragment.durationMs>liveFragmentMaxSeconds*1000) {
      throw const FormatException();
    }
    if(_next==0) {
      final init=fragment.init?.materialize().asUint8List();
      if(init==null || init.length>_SegmentStore._mapLimit ||
          !_FragmentShape(init).valid(initialization:true)) throw const FormatException();
      store._map=(path:'init.mp4',range:null);
      store._init=init;
    } else {
      // A fresh worker restarts decode time at zero. Only a byte-identical
      // initialization segment may keep the existing local map and history.
      if((fragment.init!=null)!=discontinuity) throw const FormatException();
      if(discontinuity) {
        final init=fragment.init!.materialize().asUint8List();
        final original=store._init;
        if(original==null || init.length!=original.length ||
            sha256.convert(init)!=sha256.convert(original)) throw const FormatException();
        _discontinuities.add(_next);
      }
    }
    final info='#EXTINF:'+(fragment.durationMs/1000).toStringAsFixed(3)+',';
    final key=(path:'gop-$_next',range:null);
    final bytes=fragment.data.materialize().asUint8List();
    store._put((number:_next,key:key,info:info),bytes);
    await store._writes;
    if(_closed) return;
    if(!store._saved.containsKey(_next)) throw const FileSystemException();
    _next++;
    while(_discontinuities.isNotEmpty && _discontinuities.first<store._saved.keys.first) {
      _discontinuities.remove(_discontinuities.first);
      _droppedDiscontinuities++;
    }
    _snapshot=null;
    // Network traffic alone is not progress. Audio or metadata packets may
    // keep arriving after the video encoder has stopped sending keyframes.
    _deadline?.cancel();
    _deadline=Timer(const Duration(seconds:14),()=>stop(failed:true));
    if(!_ready.isCompleted) _ready.complete(true);
  }

  Uint8List _manifest() {
    final text=StringBuffer()
      ..writeln('#EXTM3U')
      ..writeln('#EXT-X-VERSION:7')
      // This target is constant for the entire playlist, even if the
      // encoder changes its keyframe cadence after the first fragment.
      ..writeln('#EXT-X-TARGETDURATION:$liveFragmentMaxSeconds')
      ..writeln('#EXT-X-MEDIA-SEQUENCE:'+store._saved.keys.first.toString())
      ..writeln('#EXT-X-DISCONTINUITY-SEQUENCE:'+_droppedDiscontinuities.toString())
      ..writeln('#EXT-X-INDEPENDENT-SEGMENTS')
      ..writeln('#EXT-X-MAP:URI="'+store._initUrl+'"');
    for(final item in store._saved.values) {
      if(_discontinuities.contains(item.segment.number)) text.writeln('#EXT-X-DISCONTINUITY');
      text..writeln(item.segment.info)..writeln(item.alias);
    }
    return utf8.encode(text.toString());
  }
}
