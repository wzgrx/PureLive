part of 'recordings.dart';

/// Worker input is video bytes only. Network access, session retirement,
/// cache limits and file ownership stay with the playback relay.
const int liveFragmentMaxSeconds=8;
typedef LiveFragment = ({int durationMs,TransferableTypedData data,TransferableTypedData? init});

void splitLiveFlv(SendPort output) => _splitFlv(output,continuous:false);

/// A continuous MP4 response does not have to wait for the next keyframe
/// after the first one. Disk-backed fragments remain independently seekable.
void pipeLiveFlv(SendPort output) => _splitFlv(output,continuous:true);

void _splitFlv(SendPort output,{required bool continuous}) {
  final receiver=ReceivePort();
  final units=_FlvFrames();
  final movie=_RollingMovie(continuous);
  output.send(receiver.sendPort);
  receiver.listen((message) {
    try {
      if(message is! TransferableTypedData) throw const FormatException();
      for(final unit in units.add(message.materialize().asUint8List())) {
        if(movie.first) {
          if(unit.length<13 || unit[0]!=70 || unit[1]!=76 || unit[2]!=86 || unit[3]!=1 ||
              (unit[4]&1)==0) throw const FormatException();
          movie.expectAudio=(unit[4]&4)!=0;
        }
        movie._tag(unit);
      }
      output.send(movie.take());
    } catch (_) {
      output.send(false);
      receiver.close();
    }
  });
}

/// Box metadata is small. Keep sample payloads out of nested builders and
/// transfer them with the complete moof + mdat header in one message.
final class _MemoryBoxes extends _BoxOutput {
  BytesBuilder _buffer=BytesBuilder();
  @override
  void write(List<int> data)=>_buffer.add(data);
  Uint8List take()=>_buffer.takeBytes();

  @override
  void box(String name,void Function() body,{int? flags,bool large=false}) {
    if(large) throw const FormatException();
    final outer=_buffer;
    _buffer=BytesBuilder();
    if(flags!=null) u32(flags);
    body();
    final data=take();
    _buffer=outer;
    u32(data.length+8);
    type(name);
    write(data);
  }
}

typedef _LiveSample = ({int ms,int cts,bool key,Uint8List bytes});

final class _RollingMovie with _FlvReader {
  _RollingMovie(this.continuous);
  final bool continuous;
  @override
  final video=_TrackFormat(true);
  @override
  final audio=_TrackFormat(false);
  bool expectAudio=false;
  bool? _withSound;
  int? _origin;
  int _number=0,_bytes=0;
  int _lastPicture=-1,_lastSound=-1;
  final _pictures=<_LiveSample>[],_sounds=<_LiveSample>[];
  List<LiveFragment> _ready=[];
  List<LiveFragment> take() {
    final result=_ready;
    _ready=[];
    return result;
  }

  @override
  void _sample(bool picture,Uint8List payload,int stamp,int cts) {
    final format=picture?video:audio;
    if(format.config==null || payload.isEmpty || cts.abs()>10000) throw const FormatException();
    bool key=!picture;
    if (picture) {
      final nal=_nalSample(payload,format.prefix,format.hevc);
      key=nal.key;
      if(nal.inlineSets && !format.inlineSets) {
        if(_number>0) throw const FormatException();
        format.inlineSets=true;
      }
      if(key) _origin??=stamp;
    } else if(_withSound==false) {
      // Do not let a late audio track turn into a permanently silent stream.
      throw const FormatException();
    }
    final origin=_origin;
    if(origin==null) return;
    final relative=(stamp-origin).toSigned(32);
    if(relative<0 && !picture && _lastSound<0) return;
    final last=picture?_lastPicture:_lastSound;
    if(relative<0 || relative+80<last || last>=0 && relative-last>10000) {
      throw const FormatException();
    }
    final time=relative<=last?last+1:relative;
    if (picture) {
      if (_pictures.isNotEmpty) {
        final span=time-_pictures.first.ms;
        if (span>liveFragmentMaxSeconds*1000) throw const FormatException();
        if (continuous ? span>=500 && (!expectAudio || _sounds.isNotEmpty && _sounds.first.ms<time)
            : key && span>=700) _publish(time);
      }
      _lastPicture=time;
    } else {
      _lastSound=time;
    }
    _bytes+=payload.length;
    if(_bytes>12*1024*1024 || _pictures.length+_sounds.length>=4096) {
      throw const FormatException();
    }
    (picture?_pictures:_sounds).add((ms:time,cts:cts,key:key,bytes:payload));
  }

  Uint8List _initialization(bool sound) {
    final out=_MemoryBoxes();
    void track(_TrackFormat format) {
      format.trackBox(out,(){
        format.description(out);
        for(final name in const ['stts','stsc','stsz','stco']) {
          out.box(name,()=>out.zero(name=='stsz'?8:4),flags:0);
        }
      });
    }
    out.box('ftyp',(){out..type('iso6')..u32(1)..type('iso6')..type('isom')..type('mp41');});
    out.box('moov',(){
      out.box('mvhd',(){
        out..zero(16)..u32(1000)..u64(0)..u32(0x10000)..u16(0x0100)
          ..zero(10)..matrix()..zero(24)..u32(sound?3:2);
      },flags:0x01000000);
      track(video);
      if (sound) track(audio);
      out.box('mvex',(){
        for(int id=1;id<=(sound?2:1);id++) {
          out.box('trex',(){out..u32(id)..u32(1)..zero(12);},flags:0);
        }
      });
    });
    return out.take();
  }

  // ISO/IEC 14496-12. Decode time is continuous across fragments, while
  // offsets in each trun are relative to its own movie fragment header.
  void _publish(int cut) {
    if ((!continuous || _number==0) && !_pictures.first.key || _ready.length>=3) throw const FormatException();
    final counts=_sounds.takeWhile((sample)=>sample.ms<cut).length;
    final sound=_withSound??=expectAudio || audioSeen;
    if(sound && counts==0) throw const FormatException();
    final starts=_pictures.first.ms;
    final header=_MemoryBoxes();
    final samples=_pictures.length+counts;
    // mfhd = 16. Each traf adds 8 + tfhd(16) + tfdt(20) + trun(20 + 16*n).
    final moofSize=24+(sound?128:64)+samples*16;
    int position=moofSize+8;
    void run(_TrackFormat track,List<_LiveSample> list,int end) {
      int ticks(int time)=>(time*track.rate+500)~/1000;
      header.box('traf',(){
        header.box('tfhd',()=>header.u32(track.video?1:2),flags:0x020000);
        header.box('tfdt',()=>header.u64(ticks(list.first.ms)),flags:0x01000000);
        header.box('trun',(){
          header..u32(end)..u32(position);
          for (var i=0;i<end;i++) {
            final sample=list[i];
            final next=i+1<list.length?ticks(list[i+1].ms):
                track.video?ticks(cut):ticks(sample.ms)+1024;
            final duration=next-ticks(sample.ms);
            if(duration<=0 || duration>track.rate*liveFragmentMaxSeconds) throw const FormatException();
            header..u32(duration)..u32(sample.bytes.length)
              ..u32(sample.key?0x02000000:0x01010000)..u32(sample.cts);
            position+=sample.bytes.length;
          }
        },flags:0x01000f01);
      });
    }
    header.box('moof',(){
      header.box('mfhd',()=>header.u32(_number+1),flags:0);
      run(video,_pictures,_pictures.length);
      if(sound) run(audio,_sounds,counts);
    });
    header..u32(position-moofSize)..type('mdat');
    final head=header.take();
    if (head.length!=moofSize+8) throw const FormatException();
    final data=TransferableTypedData.fromList([
      head,for(final sample in _pictures) sample.bytes,
      for(final sample in _sounds.take(counts)) sample.bytes,
    ]);
    _ready.add((durationMs:cut-starts,data:data,init:_number==0?
        TransferableTypedData.fromList([_initialization(sound)]):null));
    _number++;
    _pictures.clear();
    _sounds.removeRange(0,counts);
    _bytes=_sounds.fold<int>(0,(n,s)=>n+s.bytes.length);
  }
}
