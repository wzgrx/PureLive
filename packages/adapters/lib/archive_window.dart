part of 'playlist_relay.dart';

/// Convert a validated, finite recording to the same local HLS window used
/// by the replay player. Only the active quality owns a server; no network
/// requests or files are needed to build its seek index.
Future<ArchivePlaylist?> _openVodWindow(LocalHls factory,Line line,VodSequence timeline) async {
  final first=timeline.first;
  const allowed={'user-agent','referer','origin','accept','accept-language'};
  bool accepts(Uri uri)=>_sequenceAddress(first,uri);
  if (timeline.count<1 || timeline.count>VodSequence.limit || timeline.number<0 ||
      timeline.number>99999999 || !accepts(first) || line.audioOnly || line.lease!=null ||
      line.hlsPair!=null || line.headers.keys.any((key)=>!allowed.contains(key.toLowerCase()))) {
    return null;
  }
  _LocalHls? pending;
  try {
    final socket=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final relay=_LocalHls(socket,first,accepts,(_)=>line.headers,factory.settings);
    pending=relay;
    final index=await _buildSequence(timeline,relay._prefix);
    if (index==null || relay._closed) return null;
    final window=_ArchiveWindow(relay,index);
    relay.archive=window;
    pending=null;
    return window;
  } on Exception {
    return null;
  } finally {
    if (pending!=null) await pending.close();
  }
}

bool _sequenceAddress(Uri first,Uri uri)=>uri.scheme=='https' && uri.host==first.host && !uri.hasPort &&
    !uri.hasFragment && uri.userInfo.isEmpty && uri.host.endsWith('.akamaized.net') &&
    uri.path.endsWith('.ts') && uri.toString().length<=8192;

// Isolate closures capture only value objects. The server, HTTP client,
// settings connection and decoder stay with their owning session.
Future<_ArchiveIndex?> _buildSequence(VodSequence timeline,String prefix) =>
    Isolate.run(()=>_sequenceIndex(timeline,prefix));

_ArchiveIndex? _sequenceIndex(VodSequence timeline,String prefix) {
  final first=timeline.first;
  final parts=<_ArchivePart>[];
  int start=0,longest=0,bytes=0;
  for (final part in timeline.pieces) {
    final duration=part.endUs-start;
    if (duration<=0 || duration>30000000 || parts.length>=timeline.count ||
        !_sequenceAddress(first,part.source) || parts.isEmpty && part.source!=first) return null;
    bytes+=part.source.toString().length+32;
    if (bytes>VodSequence.byteLimit) return null;
    if (duration>longest) longest=duration;
    parts.add((source:part.source,start:start,period:0,program:null,
        seconds:(duration/1000000).toStringAsFixed(6)));
    start=part.endUs;
  }
  if (parts.length!=timeline.count || timeline.durationUs!=start) return null;
  return _ArchiveIndex(parts,Duration(microseconds:start),timeline.number,3,
      (longest+999999)~/1000000,false,prefix);
}

bool _huyaSegment(Uri origin,Uri uri)=>uri.scheme=='https' && uri.host==origin.host &&
    uri.port==443 && uri.userInfo.isEmpty && !uri.hasFragment && uri.toString().length<=16384;

/// Index closed Huya recordings by EXTINF. Even without a declared cut,
/// a long TS recording can change its native timestamp origin.
/// Unsupported or incomplete manifests continue through the original player.
Future<ArchivePlaylist?> _openHuyaWindow(LocalHls factory,Line line) async {
  final origin=line.uri;
  const hosts=['huya.com','huyalive.com','msstatic.com','huyavod.com'];
  const headers={'user-agent','referer','origin','accept','accept-language'};
  bool accepts(Uri uri)=>_huyaSegment(origin,uri);
  if (!accepts(origin) || !origin.path.toLowerCase().endsWith('.m3u8') ||
      !hosts.any((domain)=>origin.host==domain || origin.host.endsWith('.'+domain)) ||
      line.audioOnly || line.lease!=null ||
      line.headers.keys.any((name)=>!headers.contains(name.toLowerCase()))) return null;
  _LocalHls? pending;
  try {
    final socket=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    final relay=_LocalHls(socket,origin,accepts,(_)=>line.headers,factory.settings);
    pending=relay;
    final index=await _readArchive(relay).timeout(const Duration(seconds:5));
    if (index==null || relay._closed) return null;
    relay.archive=index;
    pending=null;
    return index;
  } catch (_) {
    return null;
  } finally {
    if (pending!=null) await pending.close();
  }
}

Future<_ArchiveWindow?> _readArchive(_LocalHls relay) async {
  const bound=8*1024*1024;
  final source=await relay._request(relay._master);
  if (source.statusCode!=200 || source.contentLength>bound) return null;
  final buffer=BytesBuilder(copy:false);
  await for (final chunk in source) {
    if (relay._closed || buffer.length+chunk.length>bound) return null;
    buffer.add(chunk);
  }
  final index=await _parseArchive(buffer.takeBytes(),relay._master,relay._prefix);
  return index==null || relay._closed?null:_ArchiveWindow(relay,index);
}

Future<_ArchiveIndex?> _parseArchive(Uint8List bytes,Uri master,String prefix) =>
    Isolate.run(()=>_huyaIndex(bytes,master,prefix));

_ArchiveIndex? _huyaIndex(Uint8List bytes,Uri master,String prefix) {
  final raw=utf8.decode(bytes);
  if (!RegExp(r'^#EXTM3U[ \t]*(?:[\r\n]|$)').hasMatch(raw)) return null;
  final segments=<_ArchivePart>[];
  int? target;
  var total=0,period=0,sequence=0,version=3;
  String? duration,program;
  var cut=false,closed=false,independent=false,transportStream=true;
  for (final line in const LineSplitter().convert(raw).map((e)=>e.trim())) {
    if (line.isEmpty || line.startsWith('#') && !line.startsWith('#EXT')) continue;
    if (closed) return null;
    if (line=='#EXTM3U' || line=='#EXT-X-PLAYLIST-TYPE:VOD') continue;
    if (line=='#EXT-X-ENDLIST') {
      closed=true;
    } else if (line=='#EXT-X-INDEPENDENT-SEGMENTS') {
      independent=true;
    } else if (line=='#EXT-X-DISCONTINUITY') {
      if (duration!=null) return null;
      period++;
      cut=segments.isNotEmpty || cut;
    } else if (line.startsWith('#EXTINF:')) {
      if (duration!=null) return null;
      duration=line.substring(8).split(',').first.trim();
    } else if (line.startsWith('#EXT-X-PROGRAM-DATE-TIME:')) {
      if (line.length>96) return null;
      program=line;
    } else if (line.startsWith('#')) {
      // No rewriting key, map, range, partial, master or interactive lists.
      if (segments.isNotEmpty || duration!=null) return null;
      final pair=line.split(':');
      if (pair.length!=2) return null;
      final number=int.tryParse(pair[1]);
      if (number==null || number<0 || number>0x7fffffff) return null;
      switch (pair.first) {
        case '#EXT-X-VERSION': version=number;
        case '#EXT-X-TARGETDURATION': target=number;
        case '#EXT-X-DISCONTINUITY-SEQUENCE': period=number;
        case '#EXT-X-MEDIA-SEQUENCE': sequence=number;
        default: return null;
      }
    } else {
      if (duration==null || segments.length>=50000 || line.length>16384) return null;
      final seconds=double.tryParse(duration);
      if (seconds==null || !seconds.isFinite || seconds<.001 || seconds>3600) return null;
      final uri=master.resolve(line);
      if (!_huyaSegment(master,uri) || uri.path.toLowerCase().endsWith('.m3u8')) return null;
      if (!uri.path.toLowerCase().endsWith('.ts')) transportStream=false;
      final us=(seconds*1000000).round();
      segments.add((start:total,period:period,seconds:(us/1000000).toString(),
          program:program,source:uri));
      total+=us;
      duration=null;
      program=null;
    }
  }
  // Keep single-file and non-TS continuous lists on the native player.
  // Two segments still have a zero origin with one segment of preroll.
  if (!cut && (!transportStream || segments.length<3)) return null;
  if (!closed || duration!=null || program!=null || target==null || target<1 ||
      version<1 || segments.isEmpty) return null;
  return _ArchiveIndex(segments,Duration(microseconds:total),sequence,version,target,independent,prefix);
}

typedef _ArchivePart=({int start,int period,String seconds,String? program,Uri source});

/// One immutable manifest tail per selected recording. Store byte positions
/// just after a boundary tag, since a window starting at that boundary has
/// its own discontinuity sequence header. Serving a seek or HEAD must not
/// rebuild the remainder of a twelve-hour recording on the UI thread.
final class _ArchiveIndex {
  _ArchiveIndex(this.parts,this.length,this.sequence,this.version,this.target,
      this.independent,String prefix):offsets=Uint32List(parts.length) {
    final output=BytesBuilder();
    final root='/'+prefix+'/archive/';
    void emit(String line)=>output.add(utf8.encode(line+'\n'));
    for (var i=0;i<parts.length;i++) {
      final part=parts[i];
      if (i>0 && part.period!=parts[i-1].period) emit('#EXT-X-DISCONTINUITY');
      offsets[i]=output.length;
      if (part.program case final stamp?) emit(stamp);
      emit('#EXTINF:'+part.seconds+',');
      emit(root+i.toString()+'.ts');
    }
    emit('#EXT-X-ENDLIST');
    body=output.takeBytes();
  }
  final List<_ArchivePart> parts;
  final Duration length;
  final int sequence,version,target;
  final bool independent;
  final Uint32List offsets;
  late final Uint8List body;
}

// One instance per manifest GET. A late response from a retired seek must
// not invalidate the next window, even when both start at the same offset.
final class _ArchiveOpening {
  _ArchiveOpening(this.first,this.offset);
  final int first;
  final Duration offset;
  int failures=0;
  bool settled=false,skipped=false;

  // A CDN may answer 200 with just the TS tables. Forwarding them lets mpv
  // silently use the following segment as time zero. Hold only small replies,
  // including chunked ones, before exposing any bytes to playback or ASR.
  static const probeLimit=8*1024;
  static Future<Stream<List<int>>> checkTransport(StreamIterator<List<int>> input) async {
    final prefix=BytesBuilder(copy:false);
    while (await input.moveNext()) {
      if (prefix.length+input.current.length>probeLimit) {
        return _forward(prefix.takeBytes(),input);
      }
      prefix.add(input.current);
    }
    final bytes=prefix.takeBytes();
    if (!hasTransportPayload(bytes)) throw const FormatException('回放分片缺少媒体数据');
    return Stream.value(bytes);
  }

  static Stream<List<int>> _forward(Uint8List prefix,StreamIterator<List<int>> input) async* {
    if (prefix.isNotEmpty) yield prefix;
    do {
      yield input.current;
    } while (await input.moveNext());
  }

  void received(int index,bool delivered) {
    if (settled) return;
    if (index==first) {
      if (delivered) {
        settled=true;
      } else {
        failures++;
      }
    } else if (delivered && index>first && failures>0) {
      skipped=settled=true;
    }
  }
}

final class _ArchiveWindow implements ArchiveBoundaryIndex, ArchiveOriginMonitor, ObservableLocalPlaylist {
  _ArchiveOpening? _opening;

  @override
  bool skippedOrigin(Duration offset) {
    final opening=_opening;
    return opening!=null && opening.offset==offset && opening.skipped;
  }

  ({_ArchiveOpening opening,int index})? openingRead(String path) {
    final opening=_opening;
    if (opening==null || opening.settled) return null;
    final match=_chunk.firstMatch(path);
    if (match==null) return null;
    final index=int.parse(match[1]!);
    if (index<opening.first || index>=parts.length) return null;
    return (opening:opening,index:index);
  }

  @override
  bool get fragmentedFlv => false;
  @override
  void setSegmentObserver(HlsSegmentObserver? observer) =>
      relay.setSegmentObserver(observer);
  @override
  void setObservedSegmentObserver(HlsObservedSegmentObserver? observer) =>
      relay.setObservedSegmentObserver(observer);

  // The archive index already knows the original timeline, including the
  // preceding decoder preroll. Never expose the signed upstream URL.
  _PlaylistSegmentMeta? mediaFor(String path) {
    final match = _chunk.firstMatch(path);
    if (match == null) return null;
    final n = int.parse(match[1]!);
    if (n >= parts.length) return null;
    final part = parts[n];
    final end = n + 1 == parts.length ? length.inMicroseconds : parts[n + 1].start;
    final key = entry.toString();
    relay._renditionFor(key).nextExpectedMediaSequence ??= index.sequence + n;
    return _PlaylistSegmentMeta(
      renditionKey: key, sequence: index.sequence + n,
      durationUs: end - part.start, mediaStartUs: part.start,
      discontinuity: n > 0 && parts[n - 1].period != part.period,
    );
  }

  _ArchiveWindow(this.relay,this.index);
  final _LocalHls relay;
  final _ArchiveIndex index;
  List<_ArchivePart> get parts=>index.parts;
  @override
  Duration get length=>index.length;
  late final String _root='/'+relay._prefix+'/archive/';
  late final RegExp _list=RegExp('^'+_root+r'([0-9]{1,5})\.m3u8$');
  late final RegExp _chunk=RegExp('^'+_root+r'([0-9]{1,5})\.ts$');
  @override
  Uri get entry=>relay.entry;
  @override
  Future<void> close()=>relay.close();

  int _partAt(int us) {
    var left=0,right=parts.length;
    while (right-left>1) {
      final middle=(left+right)~/2;
      if (parts[middle].start<=us) {
        left=middle;
      } else {
        right=middle;
      }
    }
    return left;
  }

  @override
  ArchiveSlice? restartAfter(Duration position,{required bool wrapped}) {
    if (position.isNegative || position>=length) return null;
    final current=_partAt(position.inMicroseconds);
    final next=current+1;
    if (next>=parts.length || !wrapped && parts[next].period==parts[current].period) return null;
    return _slice(next,parts[next].start);
  }

  @override
  ArchiveSlice locate(Duration target,{bool preroll=true}) {
    final us=target.inMicroseconds.clamp(0,length.inMicroseconds-1);
    var left=_partAt(us);
    // Decode a little pre-roll, never across an unrelated timestamp epoch.
    if (preroll && left>0 && parts[left-1].period==parts[left].period) left--;
    return _slice(left,us);
  }

  ArchiveSlice _slice(int left,int us) {
    final base=parts[left].start;
    return (entry:left==0?entry:Uri.parse(relay._origin+_root+left.toString()+'.m3u8'),
        offset:Duration(microseconds:base),start:Duration(microseconds:us-base));
  }

  Uri? segment(String path) {
    final match=_chunk.firstMatch(path);
    if (match==null) return null;
    final n=int.parse(match[1]!);
    return n<parts.length?parts[n].source:null;
  }

  bool manifest(HttpRequest request) {
    final path=request.uri.path;
    final match=_list.firstMatch(path);
    if (path!=entry.path && match==null) return false;
    final start=match==null?0:int.parse(match[1]!);
    if (start>=parts.length) return false;
    final response=request.response;
    final text=StringBuffer('#EXTM3U\n')
      ..writeln('#EXT-X-VERSION:'+index.version.toString())
      ..writeln('#EXT-X-TARGETDURATION:'+index.target.toString())
      ..writeln('#EXT-X-PLAYLIST-TYPE:VOD')
      ..writeln('#EXT-X-MEDIA-SEQUENCE:'+(index.sequence+start).toString())
      ..writeln('#EXT-X-DISCONTINUITY-SEQUENCE:'+parts[start].period.toString());
    if (index.independent) text.writeln('#EXT-X-INDEPENDENT-SEGMENTS');
    final head=utf8.encode(text.toString());
    final offset=index.offsets[start];
    response.headers.set('Content-Type','application/vnd.apple.mpegurl');
    response.headers.set('Cache-Control','no-store');
    response.contentLength=head.length+index.body.length-offset;
    if (request.method=='GET') {
      _opening=_ArchiveOpening(start,Duration(microseconds:parts[start].start));
      response.add(head);
      response.add(Uint8List.sublistView(index.body,offset));
    }
    return true;
  }
}
