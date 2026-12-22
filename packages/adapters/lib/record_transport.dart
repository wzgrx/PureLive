part of 'recordings.dart';

/// A short transport segment containing only program tables or null packets
/// cannot establish the decoder clock. Look for a PES start without requiring
/// a particular codec or relying on the position of the program map.
bool hasTransportPayload(Uint8List bytes) {
  final ({int offset,int stride}) layout;
  try {
    layout=_TsProgram.layout(bytes);
  } on FormatException {
    return false;
  }
  for (var i=layout.offset;i+188<=bytes.length;i+=layout.stride) {
    final hi=bytes[i+1], flags=bytes[i+3];
    if (bytes[i]!=0x47 || (hi&0xc0)!=0x40 || (flags&0x10)==0) continue;
    final pid=((hi&31)<<8)|bytes[i+2];
    if (pid<16 || pid==0x1fff) continue;
    final p=i+4+((flags&0x20)==0?0:1+bytes[i+4]);
    if (p+6<i+188 && bytes[p]==0 && bytes[p+1]==0 && bytes[p+2]==1) return true;
  }
  return false;
}

/// Clear, single-program MPEG-TS. A failed parse abandons only this candidate.
/// Multiple programs, track switches and unsupported codecs go to the system
/// exporter with the original input. Never guess a track from its MIME label.
final class _TsProgram {
  int? program,mapPid,videoPid,audioPid;
  int videoType=0,audioType=0;
  int tracks=0;
  bool get known=>tracks!=0;

  static ({int offset,int stride}) layout(Uint8List head) {
    for (final stride in const [188,204,192]) {
      for (final offset in stride==192?const [0,4]:const [0]) {
        if (head.length<offset+stride+188 || head[offset]!=0x47 ||
            head[offset+stride]!=0x47 ||
            head.length>offset+stride*2 && head[offset+stride*2]!=0x47) continue;
        return (offset:offset,stride:stride);
      }
    }
    throw const FormatException('未识别到 TS 包边界');
  }

  // This bounded probe is also used to validate externally generated MP4s.
  // Failure to identify a supported program is not evidence of audio-only.
  static int expected(Uint8List bytes) {
    if (_ProgramTables.paired(bytes)) return _movieBoth;
    final program=_TsProgram();
    try {
      final layout=_TsProgram.layout(bytes);
      for (var i=layout.offset;i+188<=bytes.length;i+=layout.stride) {
        program.packet(bytes,i,null);
        if (program.known) return program.tracks;
      }
    } on FormatException {return 0;}
    return 0;
  }

  void _association(Uint8List data) {
    int? next,mapped;
    for (var i=8;i+4<=data.length-4;i+=4) {
      final number=(data[i]<<8)|data[i+1];
      if (number==0) continue;
      if (next!=null) throw const FormatException('TS 包含多个节目或节目已改变');
      next=number;
      mapped=((data[i+2]&31)<<8)|data[i+3];
    }
    if ((data.length-12)%4!=0 || next==null || mapped==null || mapped<16 || mapped==0x1fff ||
        program!=null && (program!=next || mapPid!=mapped)) {
      throw const FormatException('节目表无效');
    }
    program=next;
    mapPid=mapped;
  }

  void _mapping(Uint8List data,{required bool probe}) {
    if (((data[3]<<8)|data[4])!=program) throw const FormatException('节目编号不匹配');
    int? picture,sound;
    int video=0,audio=0,mask=0;
    int p=12+((data[10]&15)<<8)+data[11];
    final end=data.length-4;
    while (p+5<=end) {
      final type=data[p],pid=((data[p+1]&31)<<8)|data[p+2];
      if (pid<16 || pid==0x1fff || pid==mapPid) throw const FormatException('节目表无效');
      // A second track disqualifies the local single-track path, but
      // must not let the system exporter silently strip a known track.
      if (_TransportTrack.videoTypes.contains(type) || type==0x01 || type==0x10) mask|=_movieVideo;
      if (_TransportTrack.audioTypes.contains(type) || type==0x81 || type==0x87) mask|=_movieAudio;
      if (probe) {
        p+=5+((data[p+3]&15)<<8)+data[p+4];
        continue;
      }
      if (_TransportTrack.videoTypes.contains(type)) {
        if (picture!=null) throw const FormatException('分轨节目结构已变化');
        picture=pid;
        video=type;
      } else if (_TransportTrack.audioTypes.contains(type)) {
        if (sound!=null) throw const FormatException('分轨节目结构已变化');
        sound=pid;
        audio=type;
      } else if (type!=0x15) {
        // Timed ID3 is not an audio track. Other private descriptors can
        // be additional audio, captions or a different video codec.
        throw const FormatException('未找到对应的分轨节目');
      }
      p+=5+((data[p+3]&15)<<8)+data[p+4];
    }
    if (p!=end) throw const FormatException('节目表无效');
    if (probe) { tracks=mask;return; }
    if (picture==sound || known && (picture!=videoPid || video!=videoType ||
        sound!=audioPid || audio!=audioType)) throw const FormatException('分轨节目结构已变化');
    tracks=mask;
    videoPid=picture;
    audioPid=sound;
    videoType=video;
    audioType=audio;
  }

  // An adaptation field can be present just to carry PCR. Only actual
  // stuffing beyond the declared fields can serve as an end hint.
  static bool _hasStuffing(Uint8List block,int p,int end) {
    if (p>=end) return false;
    final flags=block[p++];
    if ((flags&16)!=0) p+=6;
    if ((flags&8)!=0) p+=6;
    if ((flags&4)!=0) p++;
    for (final bit in const [2,1]) {
      if ((flags&bit)==0) continue;
      if (p>=end) throw const FormatException('TS 附加字段长度异常');
      p+=1+block[p];
    }
    if (p>=end) return false;
    while (p<end) {
      if (block[p++]!=255) return false;
    }
    return true;
  }

  void packet(Uint8List block,int start,_TsMovie? movie) {
    final end=start+188,hi=block[start+1],flags=block[start+3];
    if (block[start]!=0x47 || (hi&0x80)!=0 || (flags&0xc0)!=0 || (flags&0x30)==0) {
      throw const FormatException('TS 包无效或媒体受限');
    }
    final pid=((hi&31)<<8)|block[start+2];
    if (pid!=0 && pid!=mapPid && pid!=videoPid && pid!=audioPid) return;
    var p=start+4;
    if ((flags&32)!=0) {
      final size=block[p++];
      if (p+size>end) throw const FormatException('TS 附加字段长度异常');
      if (size>0 && (block[p]&128)!=0 && (pid==videoPid || pid==audioPid)) {
        movie?.discontinuity(pid==videoPid);
      }
      p+=size;
    }
    if ((flags&16)==0) {
      if (p!=end) throw const FormatException('TS 包长度与内容不符');
      return;
    }
    if (p>=end) throw const FormatException('TS 包长度与内容不符');
    final first=(hi&64)!=0;
    if (pid==0 || pid==mapPid) {
      if (!first) throw const FormatException('节目表不完整');
      final table=_transportSection(block,p,end,pid==0?0:2);
      if (pid==0) {
        _association(table);
      } else {
        _mapping(table,probe:movie==null);
      }
    } else if (movie!=null) {
      if (videoPid!=null && videoType!=0x1b && videoType!=0x24 ||
          audioPid!=null && audioType!=0x0f) {
        throw const FormatException('此编码需要系统转封装');
      }
      final packet=pid==videoPid?movie.picture:movie.sound;
      packet.add(block,p,end,flags&15,first,
          (flags&32)!=0 && _hasStuffing(block,start+5,p));
    }
  }
}

/// Keep one PES per stream. Copy only its payload so a sparse PID never
/// retains all the 1024-packet input batches from which it was collected.
final class _TsPayload {
  _TsPayload(this.owner,this.video);
  final _TsMovie owner;
  final bool video;
  final _bytes=BytesBuilder(copy:true);
  int? _previous;
  int? _clock;
  bool _stuffed=false;

  void add(Uint8List block,int p,int end,int counter,bool first,bool stuffed) {
    final last=_previous;
    if (last!=null && counter!=((last+1)&15)) {
      throw const FormatException('TS 包序号不连续');
    }
    if (first) {
      flush();
    } else if (last==null) {
      // A direct recording can start in the middle of the first PES.
      return;
    }
    _previous=counter;
    _stuffed=stuffed;
    owner._lastPayload=this;
    if (_bytes.length+end-p>(video?16*1024*1024:1024*1024)) {
      throw const FormatException('媒体包边界异常');
    }
    _bytes.add(Uint8List.sublistView(block,p,end));
  }

  void flush({bool end=false}) {
    if (_bytes.isEmpty) return;
    final data=_bytes.takeBytes();
    if (data.length<9 || data[0]!=0 || data[1]!=0 || data[2]!=1 ||
        (data[6]&0xf0)!=0x80 ||
        (video?(data[3]&0xf0)!=0xe0:(data[3]&0xe0)!=0xc0)) {
      throw const FormatException('媒体包头无效');
    }
    final declared=(data[4]<<8)|data[5];
    // A checkpoint proves whole TS packets, not a complete last PES.
    // A recovery copy may end at the previous verified video frame. Never
    // drop an ambiguous video frame from an ordinary, finalized recording.
    final lastPacket=end && !_stuffed && identical(owner._lastPayload,this);
    final shortPacket=declared>0 && data.length<declared+6;
    if (lastPacket && video && owner.fromCheckpoint && (declared==0 || shortPacket) &&
        owner.movie.video.samples>0) return;
    // AAC has its own lengths. Keep every complete ADTS frame in the tail.
    final shortAudio=lastPacket && !video && shortPacket;
    if (declared>0 && data.length!=declared+6 && !shortAudio ||
        declared==0 && (!video || end && !_stuffed)) {
      throw const FormatException('媒体包不完整');
    }
    final header=9+data[8],times=data[7]>>6;
    if (header>=data.length || times<2 || data[8]<(times==3?10:5)) {
      throw const FormatException('媒体包缺少时间');
    }
    final pts=_transportStamp(data,9,times,header);
    final raw=times==3?_transportStamp(data,14,1,header):pts;
    final last=_clock;
    final stamp=_tsEpoch(raw,last??(owner.anchor??=raw));
    if (last!=null && (stamp<=last || stamp-last>90000*12)) {
      throw const FormatException('媒体包时间不连续');
    }
    _clock=stamp;
    final payload=Uint8List.sublistView(data,header);
    if (video) {
      final delta=_tsEpoch(pts,stamp)-stamp;
      if (delta.abs()>90000*12) throw const FormatException('媒体包时间不连续');
      owner.video(payload,stamp,delta);
    } else {
      if (pts!=raw) throw const FormatException('媒体包时间不连续');
      owner.audio(payload,stamp,partialLength:shortAudio?declared+6-header:null);
    }
  }
}

final class _TsMovie {
  _TsMovie(this.movie,{required this.fromCheckpoint});
  final bool fromCheckpoint;
  final _LocalMovie movie;
  final program=_TsProgram();
  _TsPayload? _lastPayload;
  late final picture=_TsPayload(this,true),sound=_TsPayload(this,false);
  int? anchor;
  int? _audioStart,_audioConfig;
  final _parameters=<int,Uint8List>{};
  bool get hevc=>program.videoType==0x24;

  void discontinuity(bool video) {
    final track=video?picture:sound;
    if (track._previous!=null) throw const FormatException('媒体包时间不连续');
  }

  // Parse fixed-size batches in the remux isolate. File positions and
  // sample tables remain 64-bit, with no whole-file allocation.
  void copy(RandomAccessFile input,int length) {
    final first=input.readSync(length.clamp(0,816));
    final layout=_TsProgram.layout(first);
    input.setPositionSync(0);
    final stride=layout.stride,offset=layout.offset;
    var remaining=length;
    if (length%stride!=0) throw const FormatException('TS 包无效或媒体受限');
    while (remaining>0) {
      final count=remaining.clamp(1,stride*1024);
      final block=input.readSync(count);
      if (block.length!=count) throw const FormatException('原片长度有变化');
      remaining-=count;
      for (var i=offset;i+188<=block.length;i+=stride) {
        program.packet(block,i,this);
      }
    }
    picture.flush(end:true);
    sound.flush(end:true);
    if (!program.known || program.videoPid!=null && movie.video.samples==0 ||
        program.audioPid!=null && movie.audio.samples==0) {
      throw const FormatException('分轨节目缺少完整数据或时钟');
    }
  }

  int _ms(int ticks)=>((ticks-(anchor??ticks))/90).round();

  void audio(Uint8List bytes,int ticks,{int? partialLength}) {
    final start=_audioStart??=ticks;
    final track=movie.audio;
    int p=0;
    while (p<bytes.length) {
      if (partialLength!=null && p+7>bytes.length && partialLength-p>=8 &&
          bytes[p]==255 && (p+1==bytes.length || _AdtsHeader.starts(bytes,p))) return;
      final frame=_AdtsHeader.read(bytes,p);
      final stop=p+frame.size;
      if (frame.profile!=2 || frame.blocks!=1 || frame.format!=(_audioConfig??=frame.format)) {
        throw const FormatException('此 AAC 配置需要系统转封装');
      }
      if (stop>bytes.length) {
        if (partialLength!=null && stop<=partialLength) return;
        throw const FormatException('媒体包不完整');
      }
      if (track.config==null) track.configure(frame.config);
      final elapsed=(track.samples*1024*90000+frame.rate~/2)~/frame.rate;
      // Reject missing audio instead of silently closing a gap and making
      // the remainder drift against the picture. Sub-frame jitter is fine.
      if (p==0 && (ticks-start-elapsed).abs()>90000*1024~/frame.rate) {
        throw const FormatException('媒体包时间不连续');
      }
      final payload=Uint8List.sublistView(bytes,p+frame.header,stop);
      track.add(movie.out,payload,_ms(start+elapsed),0,0,exactAudio:true);
      p=stop;
    }
  }

  // Annex B start codes are delimiters, not part of the MP4 sample.
  // Emulation-prevention bytes remain in the stored NAL payload.
  static Iterable<Uint8List> _units(Uint8List bytes) sync* {
    int start=-1,zeros=0;
    for (var i=0;i<bytes.length;i++) {
      final byte=bytes[i];
      if (byte==0) {
        zeros++;
        continue;
      }
      if (byte==1 && zeros>=2) {
        if (start>=0) {
          if (i-zeros<=start) throw const FormatException('AVC 帧长度无效');
          yield Uint8List.sublistView(bytes,start,i-zeros);
        }
        start=i+1;
      } else if (start<0) {
        throw const FormatException('缺少流配置或帧数据');
      }
      zeros=0;
    }
    if (start<0 || start>=bytes.length-zeros) throw const FormatException('AVC 帧长度无效');
    yield Uint8List.sublistView(bytes,start,bytes.length-zeros);
  }

  void video(Uint8List bytes,int ticks,int delta) {
    final track=movie.video;
    final frame=BytesBuilder(copy:false);
    int slices=0,count=0;
    bool key=false;
    for (final unit in _units(bytes)) {
      if (++count>4096 || (unit[0]&128)!=0 || hevc && (unit.length<3 ||
          (unit[0]&1)!=0 || (unit[1]&0xf8)!=0 || (unit[1]&7)==0)) {
        throw const FormatException('无效的编码帧');
      }
      final kind=hevc?((unit[0]>>1)&63):(unit[0]&31);
      if (hevc?kind>=32 && kind<=34:kind==7 || kind==8) {
        if (slices!=0 || unit.length<2 || unit.length>65535) throw const FormatException('无效的编码帧');
        final previous=_parameters[kind];
        if (previous==null) {
          _parameters[kind]=Uint8List.fromList(unit);
        } else if (previous.length!=unit.length || !_sameSet(previous,unit)) {
          throw const FormatException('录制参数中途变化');
        }
        continue;
      }
      if (hevc?kind==35:kind==9) {
        if (slices!=0) throw const FormatException('媒体包边界异常');
        continue;
      }
      if (hevc?kind<=31:kind==1 || kind==5) {
        if (unit.length<2 || ((unit[hevc?2:1]&0x80)!=0)!=(slices==0)) {
          // first_slice_segment_in_pic_flag or first_mb_in_slice == 0.
          // This path requires exactly one picture per timestamp.
          throw const FormatException('媒体包边界异常');
        }
        final sync=hevc?kind>=16 && kind<=21:kind==5;
        if (slices>0 && sync!=key) throw const FormatException('无效的编码帧');
        slices++;
        key=sync;
      } else if (hevc?kind!=39 && kind!=40:kind!=6) {
        // Filler and sequence endings do not contribute media samples.
        if (hevc?kind>=36 && kind<=38:kind>=10 && kind<=12) continue;
        throw const FormatException('此编码需要系统转封装');
      }
      final size=ByteData(4)..setUint32(0,unit.length);
      frame..add(size.buffer.asUint8List())..add(unit);
    }
    if (slices==0 || track.samples==0 && !key) return;
    if (track.config==null) {
      track.hevc=hevc;
      track.configure(hevc?_hvcC():_avcC());
    }
    // Preserve the original decode clock and B-frame offsets. At
    // 29.97 or 59.94 fps integer-millisecond timing would add jitter.
    track.add(movie.out,frame.takeBytes(),ticks,anchor!,delta,transportClock:true);
  }

  static bool _sameSet(Uint8List before,Uint8List after) {
    for (var i=0;i<before.length;i++) {
      if (before[i]!=after[i]) return false;
    }
    return true;
  }

  Uint8List _set(int type) {
    final value=_parameters[type];
    if (value==null) throw const FormatException('缺少流配置或帧数据');
    return value;
  }
  void _append(BytesBuilder dest,Uint8List bytes) {
    dest..add([bytes.length>>8,bytes.length&255])..add(bytes);
  }

  Uint8List _avcC() {
    final sps=_set(7),pps=_set(8);
    if (sps.length<5) throw const FormatException('缺少 AVC 参数集');
    final bits=_parameterBits(Uint8List.sublistView(sps,1));
    final profile=bits.take(8),compat=bits.take(8),level=bits.take(8);
    final result=BytesBuilder(copy:false)..add([1,profile,compat,level,255,225]);
    _append(result,sps);
    result.addByte(1);
    _append(result,pps);
    if (const {100,110,122,144}.contains(profile)) {
      bits.unsigned();
      final chroma=bits.unsigned();
      if (chroma==3) bits.take(1);
      final luma=bits.unsigned(),color=bits.unsigned();
      if (chroma>3 || luma>6 || color>6) throw const FormatException('无效的 AVC 配置');
      result.add([0xfc|chroma,0xf8|luma,0xf8|color,0]);
    }
    return result.takeBytes();
  }

  Uint8List _hvcC() {
    final bits=_parameterBits(Uint8List.sublistView(_set(33),2));
    bits.skip(4);
    final layers=bits.take(3),nested=bits.take(1);
    if (layers>6) throw const FormatException('HEVC 子层数量异常');
    final profile=[for (int i=0;i<12;i++) bits.take(8)];
    _skipHevcLayers(bits,layers);
    bits.unsigned();
    final chroma=bits.unsigned();
    if (chroma==3) bits.skip(1);
    bits.unsigned();
    bits.unsigned();
    if (bits.take(1)!=0) {
      for (var i=0;i<4;i++) {bits.unsigned();}
    }
    final luma=bits.unsigned(),color=bits.unsigned();
    if (chroma>3 || luma>7 || color>7) throw const FormatException('无效的 HEVC 配置');
    final result=BytesBuilder(copy:false)..add([1,...profile,0xf0,0,0xfc,0xfc|chroma,
      0xf8|luma,0xf8|color,0,0,((layers+1)<<3)|(nested<<2)|3,3]);
    for (final kind in [32,33,34]) {
      result.add([0x80|kind,0,1]);
      _append(result,_set(kind));
    }
    return result.takeBytes();
  }
}
