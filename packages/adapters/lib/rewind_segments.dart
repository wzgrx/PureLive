part of 'playlist_relay.dart';

typedef _ObjectKey = ({String path,HlsSlice? range});
typedef _Segment = ({int number, _ObjectKey key, String info});
typedef _Saved = ({_Segment segment, File file, int bytes, String alias});

/// A paused player may not write a file for hours. Modification time is
/// only a sweep filter, never proof of ownership. POSIX locks belong to
/// the whole process, so other isolates must skip this PID before opening.
final class _RewindFolder {
  const _RewindFolder(this.directory,this.handle);
  final Directory directory;
  final RandomAccessFile handle;
  static final _name=RegExp(r'^buffer-([1-9]\d*)-[A-Za-z0-9_-]+$');
  static final _media=RegExp(r'^[1-9][0-9]*\.(?:ts|m4s)$');
  static bool _cleaning=false;

  static Future<_RewindFolder> create(Directory base) async {
    final directory=await base.createTemp('buffer-$pid-');
    RandomAccessFile? handle;
    try {
      handle=await File(directory.path+'/owner.lock').open(mode:FileMode.append);
      await handle.lock(FileLock.exclusive,0,1);
      if (!_cleaning) {
        _cleaning=true;
        _sweep(base).whenComplete(()=>_cleaning=false).ignore();
      }
      return _RewindFolder(directory,handle);
    } catch (_) {
      await handle?.close().catchError((_) {});
      await _remove(directory);
      rethrow;
    }
  }

  static Future<void> _sweep(Directory base) async {
    final cutoff=DateTime.now().subtract(const Duration(days:1));
    await for (final entry in base.list(followLinks:false)) {
      if (entry is! Directory) continue;
      final match=_name.firstMatch(entry.path.split(Platform.pathSeparator).last);
      if (match==null || match[1]==pid.toString()) continue;
      RandomAccessFile? other;
      try {
        if (!(await entry.stat()).modified.isBefore(cutoff)) continue;
        final marker=File(entry.path+'/owner.lock');
        if (await FileSystemEntity.type(marker.path,followLinks:false)!=FileSystemEntityType.file) continue;
        other=await marker.open(mode:FileMode.append);
        await other.lock(FileLock.exclusive,0,1);
        await other.close();
        other=null;
        // Session names are unique and never reopened for playback.
        await _remove(entry);
      } on FileSystemException {
        // Another player holds the lock, or has just closed the folder.
      } finally {
        if (other!=null) {
          try { await other.close(); } on FileSystemException {}
        }
      }
    }
  }

  static Future<void> _remove(Directory directory) async {
    try {
      if (await FileSystemEntity.type(directory.path,followLinks:false)!=FileSystemEntityType.directory) return;
      // Refuse unfamiliar files, links and nested directories. Keep the
      // owner marker until the last segment is gone, so a later sweep can retry.
      final marker=File(directory.path+'/owner.lock');
      final files=<File>[];
      await for (final item in directory.list(followLinks:false)) {
        if (item is! File) return;
        final name=item.path.split(Platform.pathSeparator).last;
        if (name=='owner.lock') continue;
        if (!_media.hasMatch(name) || files.length>=4097) return;
        files.add(item);
      }
      for (final file in files) { await file.delete(); }
      if (await marker.exists()) await marker.delete();
      await directory.delete();
    } on FileSystemException { /* A reader can still be draining the final segment. */ }
  }

  Future<void> release() async {
    try { await handle.close(); } finally { await _remove(directory); }
  }
}

/// Session-local tail for complete, clear TS and fragmented MP4. Only opaque
/// local references are indexed. Never persist a playlist or upstream URL.
final class _SegmentStore {
  _SegmentStore(this.root,int mib) : limit=mib.clamp(256,8192)*1024*1024;
  final Future<Directory> Function() root;
  final int limit;
  static const _perPiece=12*1024*1024;
  static const _mapLimit=2*1024*1024;
  final _saved=<int,_Saved>{};
  final _addresses=<String,_Saved>{};
  final _objects=<_ObjectKey,int>{};
  final _saving=<int>{};
  final _reading=<_ObjectKey>{};
  Map<_ObjectKey,_Segment> _current={};
  Uri? _playlist;
  _ObjectKey? _map;
  Uint8List? _init;
  int _epoch=0, _serial=0, _used=0, _builders=0, _queued=0;
  int? _first, _last;
  LiveProgramClock? _program;
  String? _continuity, _prefix;
  bool _closed=false, _limited=false, _disabled=false, _catching=false;
  Future<_RewindFolder>? _folder;
  Future<void> _writes=Future<void>.value();

  int get generation=>_epoch;
  int get _size=>_used+(_init?.length??0);
  String get _initUrl=>'$_prefix/init-$_epoch.mp4';
  RewindUsage? get usage => _playlist==null && !_disabled ? null :
      (bytes:_size,limit:limit,limited:_limited,disabled:_disabled);

  static final _sequence=RegExp(r'^#EXT-X-MEDIA-SEQUENCE:(\d{1,15})$');
  static final _duration=RegExp(r'^#EXTINF:(\d+(?:\.\d{1,9})?),');
  static final _target=RegExp(r'^#EXT-X-TARGETDURATION:\d{1,4}$');
  static final _other=RegExp(r'^#EXT-X-(?:VERSION:\d{1,2}|INDEPENDENT-SEGMENTS|DISCONTINUITY-SEQUENCE:\d{1,15})$');

  String extend(Uri playlist,String source,String prefix) {
    if (_closed || _disabled) return source;
    if (!source.contains('#EXTINF:')) {
      // Independent audio and video renditions must not be shifted separately.
      if (RegExp(r'^#EXT-X-MEDIA:.*\bURI=',multiLine:true).hasMatch(source) ||
          source.contains('#EXT-X-SESSION-KEY:')) {
        _disable();
      }
      return source;
    }
    if (_playlist!=null && _playlist!=playlist) _reset();
    try {
      final result=_extend(playlist,source,prefix);
      if (result!=null) return result;
    } on FormatException {
      // The optional cache must never make an upstream playlist unplayable.
    }
    if (_playlist!=null) _reset();
    return source;
  }

  String? _extend(Uri playlist,String source,String prefix) {
    if (source.length>262144) return null;
    final lines=const LineSplitter().convert(source);
    var sequenceAt=-1,start=-1,mapAt=-1;
    var target=false;
    int? first;
    String? duration,range;
    final program=LiveProgramClock();
    var durationUs=0;
    var continuity='0';
    final entries=<_ObjectKey,_Segment>{};
    final whole=<String>{},slices=<String>{};
    HlsObject? previousObject;
    _ObjectKey? init;
    final local=Uri.parse(prefix);
    bool allowed(Uri url)=>url.scheme==local.scheme && url.authority==local.authority &&
        !url.hasQuery && !url.hasFragment && url.path.startsWith(local.resolve('.').path);
    for (var i=0;i<lines.length;i++) {
      final line=lines[i];
      if (line.isEmpty || i==0 && line=='#EXTM3U') continue;
      if (line.startsWith('#EXTINF:')) {
        if (duration!=null) return null;
        final match=_duration.firstMatch(line);
        if (match==null) return null;
        final seconds=double.tryParse(match[1]!);
        if (seconds==null || seconds<=0 || seconds>120) return null;
        if (start<0) start=i;
        duration=match[0]!;
        durationUs=(seconds*Duration.microsecondsPerSecond).round();
        if (durationUs<Duration.microsecondsPerMillisecond) return null;
      } else if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:')) {
        if (!program.stamp(line.substring(line.indexOf(':')+1).trim())) return null;
        if (start<0) start=i;
      } else if (line.startsWith('#EXT-X-MAP:')) {
        if (init!=null || entries.isNotEmpty || duration!=null) return null;
        final fields=HlsReferences.attributes(line.substring(line.indexOf(':')+1));
        final uri=Uri.tryParse(fields['URI']??'');
        if(uri==null || !allowed(uri)) return null;
        final ref=HlsReferences.part(uri,fields['BYTERANGE'],null);
        if((ref.range?.length??0)>_mapLimit) return null;
        mapAt=i;
        init=(path:uri.path,range:ref.range);
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        if(range!=null || duration==null) return null;
        range=line.substring(line.indexOf(':')+1).trim();
      } else if (line.startsWith('#')) {
        if (!line.startsWith('#EXT')) continue;
        if (start>=0) return null;
        final seq=_sequence.firstMatch(line);
        if (seq!=null && first==null) {
          first=int.parse(seq[1]!);
          sequenceAt=i;
        } else if (_target.hasMatch(line)) {
          target=true;
        } else if (_other.hasMatch(line)) {
          if (line.startsWith('#EXT-X-DISCONTINUITY-SEQUENCE:')) continuity=line.split(':').last;
        } else {
          return null;
        }
      } else {
        if (duration==null || first==null || entries.length>=1024) return null;
        final uri=Uri.tryParse(line);
        if (uri==null || !allowed(uri)) return null;
        final ref=HlsReferences.part(uri,range,previousObject);
        final path=ref.uri.path;
        final key=(path:path,range:ref.range);
        if (key==init || entries.containsKey(key) || (key.range?.length??0)>_perPiece) return null;
        if (key.range==null) {
          if(slices.contains(path) || init?.path==path) return null;
          whole.add(path);
        } else {
          if(whole.contains(path) || init?.path==path && init?.range==null) return null;
          slices.add(path);
        }
        program.append(first+entries.length,durationUs);
        entries[key]=(number:first+entries.length,key:key,info:duration);
        previousObject=ref;
        duration=null;
        range=null;
      }
    }
    if (first==null || !target || start<0 || entries.isEmpty || duration!=null || range!=null ||
        program.incomplete) return null;
    final last=first+entries.length-1;
    final previous=_first;
    if (previous!=null) {
      // A shrunken tail can later be republished with different bytes at
      // the same sequence number. Retire queued writers and aliases too.
      if (first<previous || first>_last!+1 || last<_last! || continuity!=_continuity ||
          init!=_map || _program!=null && !program.agrees(_program!)) {
        _reset();
      } else {
        for (final clip in entries.values) {
          final former=_current[clip.key];
          if ((former!=null && former!=clip) ||
              (clip.number<=_last! && former==null) ||
              (_objects[clip.key]??clip.number)!=clip.number) {
            _reset();
            break;
          }
        }
      }
    }
    _playlist=playlist;
    _prefix=prefix;
    _first=first;
    _last=last;
    _program=program;
    _continuity=continuity;
    _current=entries;
    _map=init;
    if(init!=null && _init==null) return source;
    var from=first;
    while (from>0 && _saved.containsKey(from-1)) {
      from--;
    }
    if (from==first) return source;
    // History aliases represent whole local files, even when the original
    // refers to several byte ranges in one growing media resource.
    lines[sequenceAt]='#EXT-X-MEDIA-SEQUENCE:'+from.toString();
    final out=StringBuffer();
    for (var i=0;i<lines.length;i++) {
      if (i==start) {
        if (init!=null) out.writeln('#EXT-X-MAP:URI="$_initUrl"');
        for (var number=from;number<first;number++) {
          final saved=_saved[number]!;
          out.writeln(saved.segment.info);
          out.writeln(saved.alias);
        }
      }
      if (i!=mapAt) out.writeln(lines[i]);
    }
    return out.toString();
  }

  static bool _isTransportStream(Uint8List bytes) =>
      bytes.length>=188*3 && bytes.length%188==0 &&
      bytes[0]==0x47 && bytes[188]==0x47 && bytes[376]==0x47;

  /// The exact BYTERANGE must match both the requested and returned bytes.
  /// A resume from the middle of a segment is never a complete cache entry.
  Stream<List<int>> copy(String path,Stream<List<int>> input,int expected,
      HlsSlice? range,int? generation) async* {
    final key=(path:path,range:range);
    final clip=_current[key];
    final init=key==_map;
    final cap=init?_mapLimit:_perPiece;
    if (generation!=_epoch || !init && clip==null || expected>cap || _closed || _disabled ||
        !init && _saved.containsKey(clip?.number) || _builders+_queued>=2 || !_reading.add(key)) {
      yield* input;
      return;
    }
    final epoch=_epoch;
    _builders++;
    BytesBuilder? data=BytesBuilder(copy:true);
    try {
      await for (final chunk in input) {
        if (data!=null) {
          if (epoch!=_epoch || data.length+chunk.length>cap) {
            data=null;
          } else {
            data.add(chunk);
          }
        }
        yield chunk;
      }
      if (epoch==_epoch && data!=null && (expected<0 || data.length==expected) &&
          (range==null || range.length==data.length)) {
        final bytes=data.takeBytes();
        if(init) {
          if(!_FragmentShape(bytes).valid(initialization:true)) {
            _disable();
          } else if(_init==null) {
            _init=bytes;
          } else if(sha256.convert(_init!)!=sha256.convert(bytes)) {
            _disable();
          }
        } else if(clip!=null) {
          _put(clip,bytes);
        }
      }
    } finally {
      _builders--;
      if(epoch==_epoch) _reading.remove(key);
    }
  }

  void accept(String path,Uint8List bytes,int? generation) {
    if(generation!=_epoch) return;
    final clip=_current[(path:path,range:null)];
    if (clip!=null) _put(clip,bytes);
  }

  /// During delayed viewing, a successful historical media request may
  /// acquire a single new adjacent piece. Refreshes never trigger downloads.
  void catchUp(Future<_Piece?> Function(String,HlsSlice?) fetch) {
    if (_closed || _disabled || _catching || _saved.isEmpty || _queued+_builders>=2) return;
    final next=_current.values.where((entry) => !_saved.containsKey(entry.number) &&
        _saved.containsKey(entry.number-1) && !_saving.contains(entry.number) &&
        !_reading.contains(entry.key)).firstOrNull;
    if (next==null) return;
    final epoch=_epoch;
    _catching=true;
    unawaited(() async {
      try {
        final piece=await fetch(next.key.path,next.key.range);
        if (_epoch==epoch && piece!=null) _put(next,piece.bytes);
      } finally {
        _catching=false;
      }
    }());
  }

  Future<_RewindFolder> _createFolder() async {
    final cache=await root();
    final base=Directory(cache.path+'/astra-hls-v1');
    if (await FileSystemEntity.isLink(base.path)) throw const FileSystemException('缓存目录无效');
    await base.create(recursive:true);
    return _RewindFolder.create(base);
  }

  void _put(_Segment clip,Uint8List bytes) {
    if (_closed || _disabled || bytes.length>_perPiece || _queued>=2 ||
        _saved.containsKey(clip.number) ||
        (clip.key.range!=null && bytes.length!=clip.key.range!.length) ||
        !(_map==null?_isTransportStream(bytes):_FragmentShape(bytes).valid(initialization:false)) ||
        !_saving.add(clip.number)) return;
    final epoch=_epoch;
    _queued++;
    _writes=_writes.then((_) async {
      try {
        if (_epoch!=epoch) return;
        final dir=(await (_folder??=_createFolder())).directory;
        if (_epoch!=epoch) return;
        while (_size+bytes.length>limit || _saved.length>=4096) {
          final key=_saved.keys.reduce(min);
          if (key>=clip.number) return;
          final old=_saved[key]!;
          _forget(old);
          _limited=true;
          if (await old.file.exists()) await old.file.delete();
          if (_epoch!=epoch) return;
        }
        final name=(++_serial).toString()+(_map==null?'.ts':'.m4s');
        final file=File(dir.path+'/'+name);
        try {
          await file.writeAsBytes(bytes);
          if (_epoch!=epoch) {
            await file.delete();
            return;
          }
          final item=(segment:clip,file:file,bytes:bytes.length,alias:'$_prefix/$name');
          _saved[clip.number]=item;
          _addresses[Uri.parse(item.alias).path]=item;
          _objects[clip.key]=clip.number;
          if(clip.key.range==null) _addresses[clip.key.path]=item;
          _used+=bytes.length;
        } on FileSystemException {
          if (await file.exists()) await file.delete();
          rethrow;
        }
      } catch (_) {
        if (epoch==_epoch) _disable();
      } finally {
        _queued--;
        if (epoch==_epoch) _saving.remove(clip.number);
      }
    });
  }

  void _forget(_Saved item) {
    if (_saved[item.segment.number]!=item) return;
    _saved.remove(item.segment.number);
    _addresses.remove(Uri.parse(item.alias).path);
    _objects.remove(item.segment.key);
    if(item.segment.key.range==null) _addresses.remove(item.segment.key.path);
    _used-=item.bytes;
  }

  bool historical(String path)=>_prefix!=null && path.startsWith(Uri.parse(_prefix!).path+'/') &&
      _addresses.containsKey(path);

  Future<bool> serve(HttpRequest request,String path,String? range,{_LocalHls? observer}) async {
    if(_closed || _disabled) return false;
    final observerGeneration=observer?._observerGeneration;
    final diskGeneration=generation;
    final init=_init;
    if(init!=null && path==Uri.parse(_initUrl).path) {
      await _localMedia(request,range,init.length,'video/mp4',(start,end) =>
          Stream.value(Uint8List.sublistView(init,start,end)));
      return true;
    }
    final item=_addresses[path];
    if (item==null) return false;
    try {
      if (await item.file.length()!=item.bytes) {
        _forget(item);
        return false;
      }
    } on FileSystemException {
      _forget(item);
      return false;
    }
    if (_closed || _addresses[path]!=item) return false;
    await _localMedia(request,range,item.bytes,_map==null?'video/mp2t':'video/mp4',
        (start,end) {
          final input=item.file.openRead(start,end);
          if (start!=0 || end!=item.bytes || observer==null || observerGeneration==null ||
              !observer._hasObserver || observerGeneration!=observer._observerGeneration) {
            return input;
          }
          return observer._observeSaved(input,item,this,observerGeneration,diskGeneration);
        });
    return true;
  }

  void _disable() {
    _disabled=true;
    _reset();
  }

  void _reset() {
    _epoch++;
    _playlist=null;
    _prefix=null;
    _first=_last=null;
    _program=null;
    _saved.clear();
    _saving.clear();
    _addresses.clear();
    _objects.clear();
    _reading.clear();
    _init=null;
    _map=null;
    _current.clear();
    _used=0;
    _limited=false;
    final folder=_folder;
    _folder=null;
    if (folder!=null) {
      _writes=_writes.then((_) async {
        try {
          final dir=await folder;
          await dir.release();
        } catch (_) { /* A cache sweep may already have removed it. */ }
      });
    }
  }

  Future<void> close() {
    _closed=true;
    _reset();
    return _writes;
  }
}

/// Serve a committed local object only. Never expose the upstream byte
/// offset: for an alias the first byte of the saved object is byte zero.
Future<void> _localMedia(HttpRequest request,String? range,int length,String mime,
    Stream<List<int>> Function(int start,int end) open) async {
  final response=request.response;
  var begin=0,end=length;
  response.headers.set('Accept-Ranges','bytes');
  response.headers.set('Cache-Control','no-store');
  if(range!=null) {
    final match=RegExp(r'^bytes=(\d+)-(\d*)$',caseSensitive:false).firstMatch(range.trim());
    begin=int.tryParse(match?[1]??'')??-1;
    final raw=match?[2]??'';
    final last=raw.isEmpty?length-1:int.tryParse(raw);
    if(begin<0 || begin>=length || last==null || last<begin) {
      response.statusCode=416;
      response.headers.set('Content-Range','bytes */'+length.toString());
      response.contentLength=0;
      return;
    }
    if(last<length-1) end=last+1;
    response.statusCode=HttpStatus.partialContent;
    response.headers.set('Content-Range','bytes $begin-'+(end-1).toString()+'/'+length.toString());
  }
  response.headers.set('Content-Type',mime);
  response.contentLength=end-begin;
  if(request.method=='GET') await response.addStream(open(begin,end));
}
