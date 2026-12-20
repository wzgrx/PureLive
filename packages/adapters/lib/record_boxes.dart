part of 'recordings.dart';

// Use the same flags as the FLV file header. A hint such as probeAudio
// does not establish the presence or absence of either track.
const _movieVideo=1,_movieAudio=4,_movieBoth=_movieVideo|_movieAudio;

Future<int> _expectedTracks(File original,String format,int available) async {
  if (const {'aac','m4a','mp3'}.contains(format)) return _movieAudio;
  if (format!='flv' && format!='ts') return 0;
  final needed=format=='flv'?5:available.clamp(0,65536);
  if (available<needed || format=='ts' && needed<376) return 0;
  final input=await original.open();
  try {
    final head=await input.read(needed);
    if (head.length!=needed) throw const Failure(Problem.decoder,'原片长度发生变化，请重新确认');
    if (format=='ts') return _TsProgram.expected(head);
    if (head[0]!=0x46 || head[1]!=0x4c || head[2]!=0x56 || head[3]!=1 ||
        (head[4]&0xfa)!=0) return 0;
    return head[4]&_movieBoth;
  } finally {await input.close();}
}

// Follow moov/trak/mdia/hdlr only. Seek past sample tables instead of
// loading a potentially multi-hour recording's index on the UI isolate.
Future<int> _movieHandlers(RandomAccessFile source,int start,int end) async {
  const path=['trak','mdia','hdlr'];
  var remaining=1024;
  Future<int> scan(int pos,int stop,int depth) async {
    var found=false,mask=0;
    while (pos<stop) {
      if (--remaining<0) throw const FormatException('MP4 分片结构过多');
      await source.setPosition(pos);
      final box=_PairBox.head(await source.read((stop-pos).clamp(1,16)),stop-pos);
      final payload=pos+box.header;
      pos+=box.length;
      if (box.kind!=path[depth]) continue;
      if (depth!=0 && found) throw const FormatException('MP4 轨道结构不唯一');
      found=true;
      if (depth<2) {
        mask|=await scan(payload,pos,depth+1);
      } else {
        if (pos-payload<12) throw const FormatException('MP4 轨道数据不完整');
        await source.setPosition(payload+8);
        final handler=String.fromCharCodes(await source.read(4));
        if (handler=='vide') mask|=_movieVideo;
        if (handler=='soun') mask|=_movieAudio;
      }
    }
    return mask;
  }
  return scan(start,end,0);
}

/// Read a finalized ISO movie clock without loading its media or sample tables.
/// A fragment's initialization header, live stream and unknown duration do not
/// establish the length of a recording. Callers keep progress indeterminate.
Future<int?> recordingMovieDurationUs(File file, {bool Function()? cancelled}) async {
  if (!const {'.mp4', '.m4a', '.mov'}.any(file.path.toLowerCase().endsWith)) return null;
  try {
    final input = await file.open();
    try {
      final length = await input.length();
      var remaining = 256;
      var type = false, media = false, movie = false;
      int? duration;
      Future<bool> scan(int pos, int stop, {required bool insideMovie}) async {
        while (pos < stop) {
          if (--remaining < 0 || cancelled?.call() == true) return false;
          await input.setPosition(pos);
          final header = await input.read((stop - pos).clamp(1, 16));
          final box = _PairBox.head(header, stop - pos);
          final payload = pos + box.header;
          pos += box.length;
          if (!insideMovie) {
            if (box.kind == 'ftyp' && pos - payload >= 8) type = true;
            if (box.kind == 'mdat' && pos > payload) media = true;
            if (box.kind == 'moof') return false;
            if (box.kind != 'moov') continue;
            if (movie) return false;
            movie = true;
            if (!await scan(payload, pos, insideMovie: true)) return false;
            continue;
          }
          if (box.kind == 'mvex') return false;
          if (box.kind != 'mvhd') continue;
          if (duration != null || pos - payload < 100) return false;
          await input.setPosition(payload);
          final data = await input.read(32);
          if (data.length != 32 || data.first > 1) return false;
          final fields = ByteData.sublistView(data);
          final wide = data.first == 1;
          if (wide && pos - payload < 112) return false;
          final scale = fields.getUint32(wide ? 20 : 12);
          final ticks = wide ? fields.getUint64(24) : fields.getUint32(16);
          if (scale == 0 || ticks <= 0 || (!wide && ticks == 0xffffffff)) return false;
          final seconds = ticks ~/ scale;
          if (seconds > 0x7fffffffffffffff ~/ 1000000 - 1) return false;
          duration = seconds * 1000000 + (ticks % scale) * 1000000 ~/ scale;
        }
        return pos == stop;
      }

      if (!await scan(0, length, insideMovie: false) || !type || !media ||
          (duration ?? 0) <= 0 || await input.length() != length) return null;
      return duration;
    } finally {
      await input.close();
    }
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// One sample-description writer for completed recordings and live fMP4.
abstract class _BoxOutput {
  final ByteData _word=ByteData(8);
  void write(List<int> data);
  void box(String name,void Function() body,{int? flags,bool large=false});
  void zero(int length)=>write(Uint8List(length));
  void type(String fourCC)=>write(ascii.encode(fourCC));
  void u16(int n) {
    _word.setUint16(0,n);
    write(_word.buffer.asUint8List(0,2));
  }
  void u32(int n) {
    _word.setUint32(0,n.toUnsigned(32));
    write(_word.buffer.asUint8List(0,4));
  }
  void u64(int n) {
    if(n<0) { _word.setInt64(0,n); } else { _word.setUint64(0,n); }
    write(_word.buffer.asUint8List());
  }
  void matrix() {
    u32(0x10000);
    zero(12);
    u32(0x10000);
    zero(12);
    u32(0x40000000);
  }
}

/// Synchronous disk IO runs only inside the export isolate. Keep sample
/// tables in scratch files instead of retaining an entire broadcast in RAM.
class _BoxSink extends _BoxOutput {
  _BoxSink(this.file) : handle=file.openSync(mode:FileMode.write);
  final File file;
  final RandomAccessFile handle;
  final _buf=BytesBuilder();
  int count=0;
  bool closed=false;
  @override
  void write(List<int> data) {
    count+=data.length;
    // A high-bitrate keyframe already has a contiguous backing buffer.
    // Write it synchronously without growing the small box-header buffer.
    if (data is Uint8List && data.length>=65536) {
      flush();
      handle.writeFromSync(data);
      return;
    }
    _buf.add(data);
    if (_buf.length>=65536) flush();
  }
  void flush() {
    if (_buf.isNotEmpty) handle.writeFromSync(_buf.takeBytes());
  }
  void close({bool complete=true}) {
    if (closed) return;
    closed=true;
    try {
      if (complete) flush();
    } finally {
      handle.closeSync();
    }
  }
  @override
  void box(String name,void Function() body,{int? flags,bool large=false}) {
    final start=count;
    u32(large?1:0);
    type(name);
    if (large) u64(0);
    if (flags!=null) u32(flags);
    body();
    final length=count-start;
    if (!large && length>0xffffffff) throw const FormatException('MP4 索引过大');
    flush();
    handle.setPositionSync(start+(large?8:0));
    if (large) {
      _word.setUint64(0,length);
    } else {
      _word.setUint32(0,length);
    }
    handle.writeFromSync(_word.buffer.asUint8List(0,large?8:4));
    handle.setPositionSync(count);
  }
  void table(_BoxSink source,{int addOffset=0}) {
    source.close();
    final input=source.file.openSync();
    try {
      if (input.lengthSync()!=source.count) throw const FormatException('MP4 索引长度变化');
      var left=source.count;
      while(left>0) {
        final size=left>65536?65536:left;
        final chunk=input.readSync(size);
        if (chunk.length!=size) throw const FormatException('MP4 索引读取不完整');
        if (addOffset!=0) {
          // Composition offsets are written as signed values during capture.
          // Normalize them for a non-negative version-zero ctts table.
          final view=ByteData.sublistView(chunk);
          for (var pos=4;pos<size;pos+=8) {
            view.setUint32(pos,view.getInt32(pos)+addOffset);
          }
        }
        write(chunk);
        left-=size;
      }
    } finally {
      input.closeSync();
    }
  }
}

class _SampleRun {
  _SampleRun(this.dest);
  final _BoxSink dest;
  int _value=0,_count=0;
  void add(int value) {
    if (_count>0 && value!=_value) finish();
    _value=value;
    _count++;
  }
  void finish() {
    if (_count==0) return;
    dest..u32(_count)..u32(_value);
    _count=0;
  }
}

class _TrackFormat {
  _TrackFormat(this.video);
  final bool video;
  Uint8List? config;
  bool hevc=false,inlineSets=false;
  int width=0,height=0,prefix=0,channels=0,rate=1000;
  void configure(Uint8List bytes) {
    if (config!=null) {
      final before=config!;
      if (bytes.length!=before.length) throw const FormatException('录制格式中途变化');
      for (var i=0;i<bytes.length;i++) {
        if (before[i]!=bytes[i]) throw const FormatException('录制参数中途变化');
      }
      return;
    }
    if (video) {
      final size=hevc?_hevcConfiguration(bytes):_avcConfiguration(bytes);
      width=size.width;
      height=size.height;
      prefix=size.prefix;
    } else {
      final audio=_aacConfiguration(bytes);
      rate=audio.rate;
      channels=audio.channels;
    }
    config=Uint8List.fromList(bytes);
  }

  void trackBox(_BoxOutput out,void Function() tables,{
      int durationMs=0,int delay=0,int mediaEnd=0,int? mediaStart}) {
    final trackId=video?1:2;
    out.box('trak',(){
      out.box('tkhd',(){
        out..zero(16)..u32(trackId)..u32(0)..u64(delay+durationMs)..zero(12)
          ..u16(video?0:0x0100)..u16(0)..matrix()..u32(width<<16)..u32(height<<16);
      },flags:0x01000007);
      if(mediaStart!=null) out.box('edts',(){
        out.box('elst',(){
          out.u32(delay>0?2:1);
          if (delay>0) out..u64(delay)..u64(-1)..u32(0x10000);
          out..u64(durationMs)..u64(mediaStart)..u32(0x10000);
        },flags:0x01000000);
      });
      out.box('mdia',(){
        out.box('mdhd',(){
          out..zero(16)..u32(rate)..u64(mediaEnd)..u16(0x55c4)..u16(0);
        },flags:0x01000000);
        out.box('hdlr',(){
          out..zero(4)..type(video?'vide':'soun')..zero(12)..write(utf8.encode(video?'Video':'Sound'))..zero(1);
        },flags:0);
        out.box('minf',(){
          if(video) {
            out.box('vmhd',()=>out.zero(8),flags:1);
          } else {
            out.box('smhd',()=>out.zero(4),flags:0);
          }
          out.box('dinf',(){
            out.box('dref',(){
              out.u32(1);
              out.box('url ',(){},flags:1);
            },flags:0);
          });
          out.box('stbl',tables);
        });
      });
    });
  }

  void description(_BoxOutput out) {
    out.box('stsd',(){
      out.u32(1);
      final entry=!video?'mp4a':!hevc?'avc1':inlineSets?'hev1':'hvc1';
      out.box(entry,(){
        out..zero(6)..u16(1);
        if(video) {
          out..zero(16)..u16(width)..u16(height)..u32(0x480000)..u32(0x480000)
             ..zero(4)..u16(1)..zero(32)..u16(24)..u16(0xffff);
          out.box(hevc?'hvcC':'avcC',()=>out.write(config!));
        } else {
          out..zero(8)..u16(channels)..u16(16)..zero(4)..u32(rate<<16);
          out.box('esds',(){
            // DecoderSpecificInfo, DecoderConfig, ES and SL descriptors.
            final size=config!.length;
            out..write([3,23+size,0,2,0,4,15+size,0x40,0x15])
               ..zero(11)..write([5,size])..write(config!)..write([6,1,2]);
          },flags:0);
        }
      });
    },flags:0);
  }
}

/// Timestamps for both FLV tracks are milliseconds. Preserve their common
/// origin, reorder offsets and any initial delay between audio and video.
class _MovieTrack extends _TrackFormat {
  _MovieTrack(bool video,_BoxSink Function(String) scratch)
      : offsets=scratch('offsets'),sizes=scratch('sizes'),
        times=_SampleRun(scratch('time')),composition=_SampleRun(scratch('cts')),
        sync=scratch('sync'),super(video);
  final _BoxSink offsets,sizes,sync;
  final _SampleRun times,composition;
  int samples=0;
  int _start=0,_last=0,_elapsed=0,_decoded=0,_lastDelta=0;
  int _low=0,_high=0,_minOffset=0;
  bool _hasOffsets=false;

  void add(_BoxSink output,Uint8List bytes,int stamp,int origin,int cts,
      {bool exactAudio=false,bool transportClock=false}) {
    if (config==null || bytes.isEmpty) throw const FormatException('缺少流配置或帧数据');
    if (video) {
      if (transportClock) rate=90000;
      final access=_nalSample(bytes,prefix,hevc);
      if (samples==0 && !access.key) return;
      if (access.inlineSets) inlineSets=true;
      if (access.key) sync.u32(samples+1);
    }
    if (samples==0) {
      _start=transportClock?((stamp-origin)/90).round():(stamp-origin).toSigned(32);
      _low=_high=cts;
    } else {
      final elapsed=(stamp-_last)&0xffffffff;
      if (elapsed>3600000) throw const FormatException('录制时钟发生跳变');
      _elapsed+=elapsed;
      final wanted=transportClock?_elapsed:(_elapsed*rate+500)~/1000;
      // A raw AAC-LC block lasts exactly 1024 samples. Rounding each
      // block to milliseconds drifts during long radio recordings.
      _lastDelta=exactAudio?1024:wanted>_decoded?wanted-_decoded:1;
      _decoded+=_lastDelta;
      times.add(_lastDelta);
    }
    _last=stamp;
    if (video) {
      if(cts!=0) _hasOffsets=true;
      if(cts<_minOffset) _minOffset=cts;
      composition.add(cts);
    }
    final pts=_decoded+cts;
    if(pts<_low) _low=pts;
    if(pts>_high) _high=pts;
    offsets.u64(output.count);
    sizes.u32(bytes.length);
    output.write(bytes);
    samples++;
  }

  late int _end,_duration;
  int get startMs=>_start+_low*1000~/rate;
  int get durationMs=>(_duration*1000+rate-1)~/rate;
  void finish() {
    if(samples==0) return;
    final tail=video?(_lastDelta==0?rate~/25:_lastDelta):1024;
    times..add(tail)..finish();
    composition.finish();
    _duration=_high-_low+tail;
    final shown=_high-_minOffset+tail;
    _end=shown>_decoded+tail?shown:_decoded+tail;
  }

  void write(_BoxSink out,int originMs) {
    trackBox(out,()=>_samples(out),durationMs:durationMs,delay:startMs-originMs,
        mediaEnd:_end,mediaStart:_low-_minOffset);
  }

  void _samples(_BoxSink out) {
    description(out);
    out.box('stts',(){
      out..u32(times.dest.count~/8)..table(times.dest);
    },flags:0);
    if (video && _hasOffsets) {
      out.box('ctts',(){
        out..u32(composition.dest.count~/8)..table(composition.dest,addOffset:-_minOffset);
      },flags:0);
    }
    if (video) {
      out.box('stss',(){
        out..u32(sync.count~/4)..table(sync);
      },flags:0);
    }
    // One chunk per sample preserves the original interleaving. Offsets
    // remain absolute even when the media data crosses the 4 GiB boundary.
    out.box('stsc',(){
      out..u32(1)..u32(1)..u32(1)..u32(1);
    },flags:0);
    out.box('stsz',(){
      out..u32(0)..u32(samples)..table(sizes);
    },flags:0);
    out.box('co64',(){
      out..u32(samples)..table(offsets);
    },flags:0);
  }
}
