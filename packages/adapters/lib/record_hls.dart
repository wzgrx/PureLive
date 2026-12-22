part of 'recordings.dart';

typedef _MediaItem = ({int seq,int period,int durationUs,int? programUs,HlsObject body,HlsObject? init,bool gap,bool boundary});
typedef _PlaylistRead = ({Uri address,_RecordPlaylist playlist});
typedef _MediaReply = ({Uri uri,HttpClientResponse response});

final class _RecordPlaylist {
  _RecordPlaylist();
  final segments=<_MediaItem>[];
  ({String text,Uri base})? window;
  Uri? child,companion;
  String? companionName;
  bool finite=false;
  int interval=2;

  // Compare the last accepted item, never an unrelated rendition's
  // sequence number. Query tokens can rotate without changing a segment.
  int resumeAfter(_MediaItem prior,{bool handoff=false}) {
    const replaced=Failure(Problem.transport,'录制清单已替换上一片段，已保留连续部分');
    if (segments.isEmpty) return 0;
    final index=prior.seq+1-segments.first.seq;
    if (index<0) throw const Failure(Problem.transport,'录制清单有缺片，已保留连续录制部分');
    if (handoff && (index==0 || index>segments.length)) throw replaced;
    if (index>segments.length) {
      if (finite) throw replaced;
      return segments.length; // A cached poll can be behind the writer.
    }
    if (index==0) return index; // Exact adjacency is checked by checkNext.
    final current=segments[index-1];
    bool same(HlsObject? a,HlsObject? b) {
      if (a==null || b==null) return a==b;
      return a.uri.path==b.uri.path && a.range==b.range &&
          (!handoff || a.uri.origin==b.uri.origin);
    }
    if (current.gap || current.period!=prior.period ||
        (current.durationUs-prior.durationUs).abs()>1000 ||
        !same(current.body,prior.body) || !same(current.init,prior.init) ||
        !_aligned(prior.programUs,current.programUs)) throw replaced;
    return index;
  }

  // Absent wall clocks are common. A known clock supplements sequence
  // checks, allowing rounding drift in durations across the live window.
  static bool _aligned(int? expected,int? actual) =>
      expected==null || actual==null || (actual-expected).abs()<=100000;

  static bool _continues(_MediaItem prior,_MediaItem next) {
    final start=prior.programUs;
    final end=start==null || prior.durationUs==0 ? null : start+prior.durationUs;
    return next.seq==prior.seq+1 && !next.boundary && next.period==prior.period &&
        _aligned(end,next.programUs);
  }

  static void checkNext(_MediaItem? prior,_MediaItem next) {
    if (next.gap || prior!=null && !_continues(prior,next)) {
      throw const Failure(Problem.transport,'录制时间线中断，已保留连续部分');
    }
  }

  // At startup take only the newest continuous suffix. After the first
  // write a discontinuity must stop this take instead of skipping media.
  int entry({required bool paired}) {
    if (finite) return 0;
    var index=segments.length,total=0;
    final limit=paired?16:3;
    while (index>0 && segments.length-index<limit && (!paired || total<10000000)) {
      final item=segments[index-1];
      if (item.gap || index<segments.length && !_continues(item,segments[index])) break;
      index--;
      total+=item.durationUs>0?item.durationUs:4000000;
    }
    return index;
  }

  static const _max=0x7fffffffffffffff;
  static int _number(String value) {
    final n=int.tryParse(value,radix:10);
    if (n==null || n<0 || !RegExp(r'^\d+$').hasMatch(value)) {
      throw const FormatException('分片数字无效');
    }
    return n;
  }

  factory _RecordPlaylist.parse(Uri url,String source) {
    final result=_RecordPlaylist();
    if (source.length<=262144) result.window=(text:source,base:url);
    final lines=const LineSplitter().convert(source.trimLeft());
    if (lines.isEmpty || lines.first.trim()!='#EXTM3U') {
      throw const FormatException('缺少 HLS 清单头');
    }
    final variants=<({Uri uri,String? audio,bool audioOnly})>[];
    final embedded=<String>{};
    final audioGroups=<String,List<({Uri uri,bool primary,String? name})>>{};
    final clock=LiveProgramClock();
    var period=0,durationUs=0;
    var periodSet=false;
    HlsObject? init,prior;
    String? range;
    Map<String,String>? variant;
    var seq=0;
    int? skipped;
    bool gap=false,boundary=false,media=false,sequenceSet=false;
    bool hasMediaTags=false;
    for (final raw in lines.skip(1)) {
      final line=raw.trim();
      if (line.isEmpty) continue;
      if (!line.startsWith('#')) {
        final uri=url.resolve(line);
        if (variant!=null) {
          final group=variant['VIDEO']?.toLowerCase();
          final codecs=(variant['CODECS']??'').toLowerCase().split(',');
          final audioOnly=group=='audio_only' || group=='audio' ||
              !variant.containsKey('RESOLUTION') && codecs.every((c)=>
                  const {'mp4a','opus','ac-3','ec-3','vorbis'}.contains(c.trim().split('.').first));
          variants.add((uri:uri,audio:variant['AUDIO'],audioOnly:audioOnly));
          variant=null;
        } else {
          if(seq==_max) throw const FormatException('清单序号越界');
          final body=HlsReferences.part(uri,range,prior);
          final time=clock.advance(seq,durationUs);
          result.segments.add((seq:seq++,period:period,durationUs:durationUs,
              programUs:time,body:body,init:init,gap:gap,boundary:boundary));
          prior=body;
          range=null;
          gap=boundary=media=false;
          durationUs=0;
        }
        continue;
      }
      final colon=line.indexOf(':');
      final tag=colon<0?line:line.substring(0,colon);
      final args=colon<0?'':line.substring(colon+1).trim();
      // A variant declaration must be followed by its URI. Media tags in
      // between must not leak a range, gap or init segment to another URI.
      if (variant!=null && tag.startsWith('#EXT')) {
        throw const FormatException('子清单缺少地址');
      }
      // Remember playlist-level media tags too, irrespective of whether
      // they precede or follow a variant declaration.
      if (const {
        '#EXT-X-MEDIA-SEQUENCE','#EXT-X-SKIP','#EXT-X-TARGETDURATION',
        '#EXT-X-MAP','#EXT-X-BYTERANGE','#EXT-X-GAP','#EXT-X-DISCONTINUITY',
        '#EXTINF','#EXT-X-ENDLIST','#EXT-X-DISCONTINUITY-SEQUENCE',
      }.contains(tag)) {
        if (variants.isNotEmpty) throw const FormatException('混合清单');
        hasMediaTags=true;
      }
      switch (tag) {
        case '#EXT-X-KEY':
        case '#EXT-X-SESSION-KEY':
          if (HlsReferences.attributes(args)['METHOD']!='NONE') {
            throw const Failure(Problem.unsupported,'暂不支持录制加密片段');
          }
        case '#EXT-X-STREAM-INF':
          if (hasMediaTags || result.segments.isNotEmpty) {
            throw const FormatException('子清单与媒体片段标记不匹配');
          }
          variant=HlsReferences.attributes(args);
        case '#EXT-X-MEDIA':
          final attrs=HlsReferences.attributes(args);
          final group=attrs['GROUP-ID'];
          if(attrs['TYPE']=='AUDIO' && group!=null && group.isNotEmpty) {
            final raw=attrs['URI'];
            if(raw==null) {
              embedded.add(group);
            } else if(raw.isNotEmpty) {
              final items=audioGroups.putIfAbsent(group,()=>[]);
              if(items.length>=32) throw const FormatException('音轨数量过多');
              final name=attrs['NAME']?.trim();
              final label=name!=null && name.isNotEmpty && name.length<=96 &&
                  !RegExp(r'[\x00-\x1f]').hasMatch(name)?name:null;
              items.add((uri:url.resolve(raw),primary:attrs['DEFAULT']=='YES',name:label));
            }
          }
        case '#EXT-X-MEDIA-SEQUENCE':
          if(sequenceSet || skipped!=null || result.segments.isNotEmpty) throw const FormatException('无效清单序号');
          sequenceSet=true;
          seq=_number(args);
        case '#EXT-X-SKIP':
          if(skipped!=null || result.segments.isNotEmpty) throw const FormatException('无效增量清单');
          skipped=_number(HlsReferences.attributes(args)['SKIPPED-SEGMENTS']??'');
          if(skipped>_max-seq) throw const FormatException('清单序号越界');
          seq+=skipped;
        case '#EXT-X-PROGRAM-DATE-TIME':
          clock.stamp(args);
        case '#EXT-X-TARGETDURATION':
          result.interval=((int.tryParse(args)??4)~/2).clamp(1,10);
        case '#EXT-X-MAP':
          final mapFields=HlsReferences.attributes(args);
          final path=mapFields['URI'];
          if (path==null || path.isEmpty) throw const FormatException('缺少初始化段');
          init=HlsReferences.part(url.resolve(path),mapFields['BYTERANGE'],prior);
        case '#EXT-X-BYTERANGE':
          if (range!=null) throw const FormatException('重复分片范围');
          range=args;
        case '#EXT-X-GAP':
          gap=true;
        case '#EXT-X-DISCONTINUITY-SEQUENCE':
          if(periodSet || boundary || result.segments.isNotEmpty) throw const FormatException('分片时期声明重复');
          periodSet=true;
          period=_number(args);
        case '#EXT-X-DISCONTINUITY':
          if(period==_max) throw const FormatException('分片时期越界');
          period++;
          boundary=true;
        case '#EXTINF':
          if (media) throw const FormatException('缺少媒体片段');
          final length=double.tryParse(args.split(',').first)??0;
          durationUs=length.isFinite && length>0 && length<=120?(length*1000000).round():0;
          media=true;
        case '#EXT-X-ENDLIST':
          result.finite=true;
      }
    }
    if (range!=null || variant!=null || media || gap) throw const FormatException('清单不完整');
    if (variants.isNotEmpty) {
      if (result.segments.isNotEmpty) throw const FormatException('混合清单');
      // Prefer a self-contained variant. Never silently discard a separate
      // audio rendition or join video/audio as if they were adjacent chunks.
      final hasVideo=variants.any((item)=>!item.audioOnly);
      for (final item in variants) {
        if(hasVideo && item.audioOnly) continue;
        if (item.audio==null || embedded.contains(item.audio)) {
          result.child=item.uri;
          break;
        }
      }
      if(result.child==null) {
        for(final item in variants) {
          if(item.audioOnly) continue;
          final choices=audioGroups[item.audio];
          if(choices==null || choices.isEmpty) continue;
          final primary=choices.where((v)=>v.primary).toList();
          final chosen=choices.length==1?choices.single:primary.length==1?primary.single:null;
          if(chosen==null || chosen.uri==item.uri) continue;
          result.child=item.uri;
          result.companion=chosen.uri;
          result.companionName=chosen.name;
          break;
        }
      }
      if (result.child==null) {
        throw const Failure(Problem.unsupported,'此清单的音频与视频分离，请选择包含声音的录制线路');
      }
    }
    return result;
  }
}

/// Only a premature network EOF can retry. A malformed payload or a local
/// spill-file mismatch must leave the committed portion alone.
final class _ShortSegment implements Exception {
  const _ShortSegment();
}

/// Buffer a short segment in RAM, spill larger ones into a private, disposable
/// file. No bytes from an unfinished HTTP exchange enter the archive writer.
final class _RecordingSegment {
  static const _memory=2*1024*1024;
  static const _maximum=512*1024*1024;
  final _buffer=BytesBuilder(copy:false);
  Directory? _directory;
  File? _file;
  RandomAccessFile? _sink;
  int length=0;
  int? _first;

  Future<void> add(List<int> bytes) async {
    if (bytes.isEmpty) return;
    _first??=bytes.first;
    if (bytes.length>_maximum-length) {
      throw const Failure(Problem.unsupported,'单个直播分片过大，已停止写入');
    }
    length+=bytes.length;
    if (length<=_memory) {
      _buffer.add(bytes);
      return;
    }
    if (_file==null) {
      _directory=await Directory.systemTemp.createTemp('purelive-clip-');
      _file=File(_under(_directory!,'segment'));
      _sink=await _file!.open(mode:FileMode.write);
      if (_buffer.isNotEmpty) await _sink!.writeFrom(_buffer.takeBytes());
    }
    await _sink!.writeFrom(bytes);
  }

  Future<void> seal(int expected,{required bool transport}) async {
    final sink=_sink;
    if (sink!=null) {
      await sink.close();
      _sink=null;
      if (await _file!.length()!=length) throw const Failure(Problem.decoder,'录制分片落盘不完整');
    }
    if (length==0 || expected>length) throw const _ShortSegment();
    if (expected>=0 && expected!=length ||
        transport && _first==0x47 && length%188!=0 && length%204!=0 && length%192!=0) {
      throw const Failure(Problem.transport,'收到的录制分片不完整');
    }
  }

  // Packed AAC is not TS. Check every frame before committing the segment,
  // including ID3 boundaries and the final header. Re-reading a staged spill
  // is bounded; do not materialize a large segment on the UI isolate.
  Future<int?> packedAudioFormat() async {
    if (_first!=0xff && _first!=0x49) return null;
    final parser=_AdtsFrames();
    final probe=BytesBuilder(copy:false);
    var detected=false;
    await for (final block in blocks()) {
      var chunk=block is Uint8List?block:Uint8List.fromList(block);
      if (!detected) {
        probe.add(chunk);
        chunk=probe.takeBytes();
        final audio=_AdtsFrames.probe(chunk);
        if (audio==null) {probe.add(chunk);continue;}
        if (!audio) return null; // ID3 can prefix TS as well.
        detected=true;
      }
      // Exhaust the lazy parser before allowing any media bytes through.
      for(final unit in parser.add(chunk)) {
        if(unit.isEmpty) throw const FormatException('收到的录制分片不完整');
      }
    }
    if (parser.count==0 || parser.hasTail) throw const FormatException('收到的录制分片不完整');
    return parser.format;
  }

  // Multiple fragment headers can address one in-memory object. Materialize
  // its bytes only once, not once per moof when committing the output.
  Uint8List? _movieData;
  Uint8List get movieData=>_movieData??=_buffer.takeBytes();
  Stream<List<int>> blocks()=>_file?.openRead() ?? Stream.value(_buffer.toBytes());

  Future<void> release() async {
    try {await _sink?.close();} on FileSystemException {}
    _buffer.clear();
    _movieData=null;
    try {await _file?.delete();} on FileSystemException {}
    try {await _directory?.delete();} on FileSystemException {}
  }
}

/// Download short live segments while the next manifest is being polled.
/// Keep one ordered writer. A failed read retires all later data, including
/// already downloaded spill files, without turning a network loss into Stop.
final class _LiveSegmentQueue {
  _LiveSegmentQueue(this.owner);
  final _Capture owner;
  final _pending=ListQueue<Future<void>>();
  Object? _error;
  StackTrace? _stack;

  void check() {
    if (_error!=null) Error.throwWithStackTrace(_error!,_stack!);
  }

  Future<void> add(_MediaItem item,Future<void> Function(_MediaItem,_RecordingSegment) write) async {
    if (_pending.length>=4) await _pending.first;
    check();
    if (owner.stopped) return;
    final previous=_pending.lastOrNull;
    final read=owner._stage(item.body,transport:true);
    // Observe immediately even when this request fails before its predecessor.
    // The ordered await below receives the original error and stack.
    read.ignore();
    Future<void> commit() async {
      try {
        if (previous!=null) await previous;
        final body=await read;
        if (body==null) return;
        try {
          if (_error==null && !owner.stopped) await write(item,body);
        } finally {
          await body.release();
        }
      } catch (error,stack) {
        if (_error==null) {
          _error=error;
          _stack=stack;
          owner._closeNetwork();
        }
      } finally {
        _pending.removeFirst();
      }
    }
    _pending.addLast(commit());
  }

  Future<void> drain() async {
    if (_pending.isNotEmpty) await _pending.last;
    check();
  }
}

extension _RecordMedia on _Capture {
  // Playlist polling and bounded segment retries can overlap. Each wait
  // retires its own handle and a stop wakes all outstanding delays.
  Future<void> _waitForRead(Duration delay) async {
    if (stopped || _networkClosed || delay<=Duration.zero) return;
    final pause=Completer<void>();
    _readWaits.add(pause);
    final wake=Timer(delay,(){
      if (!pause.isCompleted) pause.complete();
    });
    try {
      await pause.future;
    } finally {
      wake.cancel();
      _readWaits.remove(pause);
    }
  }

  // Retry at most once, strictly before a complete segment is accepted.
  // Never retry a writer, disk error, format failure or permission decision.
  Future<T> _readBeforeCommit<T>(Future<T> Function() request) async {
    try {
      return await request();
    } catch (e) {
      final retry=e is SocketException || e is TimeoutException || e is HttpException ||
          e is _ShortSegment || e is Failure && const {408,500,502,503,504}.contains(e.httpStatus);
      if (_networkClosed || stopped || !retry) rethrow;
      await _waitForRead(const Duration(milliseconds:450));
      if (stopped) rethrow;
      try {
        return await request();
      } on _ShortSegment {
        throw const Failure(Problem.transport,'收到的录制分片不完整');
      }
    }
  }

  Future<_RecordPlaylist> _refreshPlaylist(Uri address) => _readBeforeCommit(() async {
    final reply=await get(address);
    final text=await _manifest(reply.response);
    return _RecordPlaylist.parse(reply.uri,text);
  });

  // An offer can arrive either during the poll delay or while the old
  // endpoint is in flight. Consume each offer at most once. Only a verified
  // handoff can replace a failed read, never a malformed media timeline.
  Future<_PlaylistRead?> _pollWindow(Uri address,
      Future<_PlaylistRead?> Function()? handoff) async {
    Future<_PlaylistRead?> candidate() async {
      if (stopped || handoff==null || _offered==null) return null;
      try {
        return await handoff();
      } catch (_) {
        // Keep the original cursor and any newer offer received during trial.
        return null;
      }
    }

    final ready=await candidate();
    if (ready!=null || stopped) return ready;
    try {
      return (address:address,playlist:await _refreshPlaylist(address));
    } catch (error) {
      final network=error is SocketException || error is TimeoutException ||
          error is HttpException || error is Failure && error.kind==Problem.transport;
      if (!network) rethrow;
      final replacement=await candidate();
      if (replacement==null) rethrow;
      return replacement;
    }
  }

  Future<_RecordingSegment?> _stage(HlsObject part,{required bool transport}) =>
      _readBeforeCommit(()=>_stageOnce(part,transport:transport));

  Future<_RecordingSegment?> _stageOnce(HlsObject part,{required bool transport}) async {
    final staged=_RecordingSegment();
    bool done=false;
    try {
      final reply=await get(part.uri,range:part.range);
      final response=reply.response;
      if (HlsReferences.isDocument(response.headers)) {
        await response.listen(null).cancel();
        throw const Failure(Problem.transport,'录制分片返回的内容不是媒体文件');
      }
      final expected=part.range?.length ??
          (response.compressionState==HttpClientResponseCompressionState.decompressed
              ? -1 : response.contentLength);
      await for (final block in response.timeout(timeout)) {
        if (stopped) return null;
        await staged.add(block);
      }
      if (stopped) return null;
      await staged.seal(expected,transport:transport);
      done=true;
      return staged;
    } finally {
      if (!done) await staged.release();
    }
  }

  Future<void> _appendSegment(_RecordingSegment part,String ext) async {
    final previous=bytes;
    await for (final block in part.blocks()) {
      // Once a complete segment is accepted, finish writing it even if
      // the stop button is pressed while copying it from temporary storage.
      await _write(block,ext);
    }
    if (bytes-previous!=part.length) throw const Failure(Problem.decoder,'写入录制分片时长度改变');
  }

  // A trial manifest never commits bytes, headers or a failure state. A
  // rejected trial resumes the original poll and keeps its sequence cursor.
  Future<_PlaylistRead?> _renewPlaylist(
      Uri address,_RecordPlaylist playlist,int? committed) async {
    final entry=_offered;
    _offered=null;
    if (entry==null || committed==null || entry.line.uri==address || !entry.current()) return null;
    final uri=entry.line.uri;
    bool allowed(Uri part)=>const {'http','https'}.contains(part.scheme) &&
        part.host.isNotEmpty && part.userInfo.isEmpty && part.origin==uri.origin;
    final old=playlist.window;
    if (old==null || old.base.origin!=uri.origin || old.base.path!=uri.path) return null;
    final before=LiveSequence.read(old.text,old.base,allowed);
    if (before==null || before.first+before.parts.length-1!=committed) return null;
    var inTime=true;
    bool current()=>inTime && !stopped && entry.current() &&
        entry.line.validity?.due(DateTime.now())!=true &&
        entry.line.validity?.expired(DateTime.now())!=true;
    Future<_RecordPlaylist?> trial() async {
      if (!current()) return null;
      final reply=await get(uri,trial:true);
      final response=reply.response;
      if (!current() || response.contentLength>262144) {
        await response.listen(null).cancel();
        return null;
      }
      final data=BytesBuilder(copy:false);
      await for (final block in response.timeout(const Duration(seconds:3))) {
        if (!current() || data.length+block.length>262144) return null;
        data.add(block);
      }
      if (!current()) return null;
      final text=utf8.decode(data.takeBytes());
      final after=LiveSequence.read(text,uri,allowed);
      if (after==null || !after.continues(before)) return null;
      final next=_RecordPlaylist.parse(uri,text);
      return next.child==null && !next.finite?next:null;
    }
    try {
      final next=await trial().timeout(const Duration(seconds:3),onTimeout:()=>null);
      return next==null || !current()?null:(address:uri,playlist:next);
    } catch (_) {
      return null;
    } finally {
      inTime=false;
    }
  }

  Future<void> _hls(Uri initial,String text) async {
    // Resolve children against the final response URL but keep refreshing
    // the original endpoint so a redirect can hand out a new location.
    var address=input.uri;
    var playlist=_RecordPlaylist.parse(initial,text);
    var depth=0;
    while (playlist.child!=null && !stopped) {
      final audio=playlist.companion;
      if(audio!=null) {
        _automaticTrack=playlist.companionName;
        await this._pairedHls(playlist.child!,audio);
        return;
      }
      if (++depth>3) throw const FormatException('子清单嵌套过深');
      address=playlist.child!;
      playlist=await _refreshPlaylist(address);
    }
    _MediaItem? committed;
    HlsObject? installed;
    Digest? signature;
    int? audioFormat;
    Future<void> write(_MediaItem item,[_RecordingSegment? ready]) async {
      _RecordingSegment? header,body;
      try {
        final init=item.init;
        if (init!=null && (init!=installed || item.boundary)) {
          header=await _stage(init,transport:false);
          if (header==null || stopped) return;
          final fingerprint=await sha256.bind(header.blocks()).single;
          if (signature!=null && signature!=fingerprint) {
            throw const Failure(Problem.unavailable,'初始化段已改变，已停止合并');
          }
          signature=fingerprint;
        }
        if (stopped) return;
        body=ready??await _stage(item.body,transport:init==null);
        if (body==null || stopped) return;
        final partBytes=body.length+(committed==null?(header?.length??0):0);
        if (limit>0 && partBytes>limit-bytes) {
          if (bytes==0) throw const Failure(Problem.unsupported,'首个完整分片超过录制上限，请调大单文件上限');
          limited=true;
          stop();
          return;
        }
        final packed=init==null?await body.packedAudioFormat():null;
        if (stopped) return;
        if (committed!=null && packed!=audioFormat) {
          throw const Failure(Problem.unavailable,'初始化段已改变，已停止合并');
        }
        audioFormat=packed;
        final ext=init!=null?'mp4':packed!=null?'aac':'ts';
        _writingSegment=true;
        if (committed==null && header!=null) await _appendSegment(header,ext);
        await _appendSegment(body,ext);
        _writingSegment=false;
        installed=init;
        committed=item;
        _hasSegments=true;
        await this._checkpoint(segmented:true);
      } finally {
        if (ready==null) await body?.release();
        await header?.release();
      }
    }

    // The listing can advance faster than a single round trip. Keep the
    // read cursor separate from the last segment durably written. Fragmented
    // MP4 initialization, cookie sessions and finite downloads stay serial.
    final short=!playlist.finite && _session==null && playlist.segments.isNotEmpty &&
        playlist.segments.length<=6 && playlist.segments.every((item)=>
            item.init==null && item.durationUs>0 && item.durationUs<=2500000);
    final queue=short?_LiveSegmentQueue(this):null;
    _MediaItem? scheduled;
    final sincePoll=Stopwatch()..start();
    var stalls=0;
    try {
      while (!stopped) {
        queue?.check();
        if (playlist.child!=null) throw const FormatException('媒体清单切换为主清单');
        final from=scheduled!=null ? playlist.resumeAfter(scheduled)
            : playlist.entry(paired:false);
        final before=scheduled;
        for (final item in playlist.segments.skip(from)) {
          if (stopped) return;
          _RecordPlaylist.checkNext(scheduled,item);
          if (scheduled!=null && (item.init==null)!=(scheduled.init==null)) {
            throw const Failure(Problem.unavailable,'录制容器已改变，已停止合并');
          }
          if (queue==null) {
            await write(item);
          } else {
            await queue.add(item,write);
          }
          scheduled=item;
        }
        if (playlist.finite || stopped) return;
        stalls=before==scheduled ? stalls+1 : 0;
        if (stalls>=12) throw const Failure(Problem.transport,'录制分片没有继续更新');
        final interval=Duration(seconds:playlist.interval);
        await _waitForRead(short && stalls==0?interval-sincePoll.elapsed:interval);
        if (stopped) return;
        queue?.check();
        sincePoll.reset();
        final next=await _pollWindow(address,depth==0 ? () async {
          if (queue!=null) await queue.drain();
          return _renewPlaylist(address,playlist,committed?.seq);
        } : null);
        if (next==null || stopped) return;
        address=next.address;
        playlist=next.playlist;
      }
    } finally {
      if (queue!=null) await queue.drain();
    }
  }
}
