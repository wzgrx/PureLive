part of 'recordings.dart';

/// Complete PES runs carried by one clear HLS transport segment. Input PIDs
/// are local to each source. Output uses one program with a video PCR.
typedef _TsRun=({int time,int from,int to});
const _ptsWrap=0x200000000;
int _tsEpoch(int raw,int near)=>near+((raw-near+_ptsWrap~/2)&(_ptsWrap-1))-_ptsWrap~/2;

int _tableCrc(Uint8List bytes) {
  var value=0xffffffff;
  for(final b in bytes) {
    value^=b<<24;
    for(var i=0;i<8;i++) {
      value=((value<<1)^((value&0x80000000)==0?0:0x04c11db7))&0xffffffff;
    }
  }
  return value;
}

final class _TsClip extends _PairUnit {
  _TsClip(this.picture,this.type,this.data,this.runs,this.nextCounter,this.duration);
  final bool picture;
  final int type,nextCounter,duration;
  final Uint8List data;
  final List<_TsRun> runs;
  int adjustment=0;
  int get firstTick=>runs.first.time+adjustment;
  @override int get start=>firstTick*1000000~/90000;
  @override int get end=>start+duration;
  @override int get retained=>data.length;
  @override Future<void> release() async {}
}

int _transportStamp(Uint8List input,int at,int prefix,int end) {
  if(at+5>end || input[at]>>4!=prefix ||
      (input[at]&input[at+2]&input[at+4]&1)==0) {
    throw const FormatException('时间戳字段缺失');
  }
  return ((input[at]&14)<<29)|(input[at+1]<<22)|((input[at+2]&254)<<14)|
      (input[at+3]<<7)|(input[at+4]>>1);
}

// A single-program PAT/PMT fits in a packet for the supported HLS inputs.
// Require the full section and checksum before trusting any stream IDs.
Uint8List _transportSection(Uint8List input,int p,int end,int kind) {
  if(p>=end) throw const FormatException('缺少节目表');
  p+=1+input[p];
  if(p+3>end || input[p]!=kind) throw const FormatException('节目表无效');
  final length=3+((input[p+1]&15)<<8)+input[p+2];
  if(length<(kind==0?16:21) || p+length>end || (input[p+5]&1)==0 ||
      input[p+6]!=0 || input[p+7]!=0) throw const FormatException('节目表不完整');
  final section=Uint8List.sublistView(input,p,p+length);
  if(_tableCrc(section)!=0) throw const FormatException('节目表校验失败');
  return section;
}

final class _TransportTrack {
  static const videoTypes={0x1b,0x24,0x02},audioTypes={0x0f,0x11,0x03,0x04};
  _TransportTrack(this.picture,this.input,this.next,this.duration);
  final bool picture;
  final Uint8List input;
  final int duration;
  int next;
  final _runs=<_TsRun>[];
  final _data=BytesBuilder(copy:false);
  int? _time;
  int _offset=0;

  void _flush() {
    final at=_time;
    if(at==null) return;
    if(_offset==_data.length || _runs.length>=16384) throw const FormatException('媒体包边界异常');
    _runs.add((time:at,from:_offset,to:_data.length));
    _offset=_data.length;
  }

  void _begin(int stamp) {
    final before=_time;
    _flush();
    final current=before==null?stamp:_tsEpoch(stamp,before);
    if(before!=null && (current<before || current-before>90000*12)) {
      throw const FormatException('媒体包时间不连续');
    }
    _time=current;
  }

  _TsClip parse() {
    if(!picture && input.length>=10 && input[0]==73 && input[1]==68 && input[2]==51) {
      return _packedAudio();
    }
    if(input.isEmpty || input.length%188!=0) throw const FormatException('不支持此分轨容器');
    int? mapId,program,element,type,previous;
    int? pesLength;
    int written=0;
    bool clock=false;
    for(var start=0;start<input.length;start+=188) {
      final end=start+188;
      final hi=input[start+1],flags=input[start+3];
      final pid=((hi&31)<<8)+input[start+2];
      if(input[start]!=0x47 || (hi&0x80)!=0 || (flags&0xc0)!=0 || (flags&0x30)==0) {
        throw const FormatException('TS 包无效或媒体受限');
      }
      final first=(hi&0x40)!=0,hasData=(flags&16)!=0;
      var p=start+4;
      if((flags&32)!=0) {
        final length=input[p++];
        if(p+length>end) throw const FormatException('TS 附加字段长度异常');
        if(pid==element && length>=7 && (input[p]&16)!=0) clock=true;
        p+=length;
      }
      if(hasData && p>=end || !hasData && p!=end) throw const FormatException('TS 包长度与内容不符');
      if(pid==0 && first && hasData) {
        final pat=_transportSection(input,p,end,0);
        var programs=0;
        for(int n=8;n+4<=pat.length-4;n+=4) {
          final id=(pat[n]<<8)+pat[n+1];
          if(id==0) continue;
          final mapped=((pat[n+2]&31)<<8)+pat[n+3];
          if(++programs!=1 || program!=null && program!=id || mapId!=null && mapId!=mapped) {
            throw const FormatException('TS 包含多个节目或节目已改变');
          }
          program=id;
          mapId=mapped;
        }
        if(programs==0) throw const FormatException('分片未声明节目');
        continue;
      }
      if(pid==mapId && first && hasData) {
        final pmt=_transportSection(input,p,end,2);
        final pcr=((pmt[8]&31)<<8)+pmt[9];
        if((pmt[3]<<8)+pmt[4]!=program) throw const FormatException('节目编号不匹配');
        var n=12+((pmt[10]&15)<<8)+pmt[11],found=0;
        while(n+5<=pmt.length-4) {
          final dataType=pmt[n];
          final stream=((pmt[n+1]&31)<<8)+pmt[n+2];
          if((picture?videoTypes:audioTypes).contains(dataType)) {
            if(++found!=1 || stream<16 || stream==0x1fff || stream==mapId ||
                picture && stream!=pcr || element!=null && element!=stream ||
                type!=null && type!=dataType) throw const FormatException('分轨节目结构已变化');
            element=stream;
            type=dataType;
          }
          n+=5+((pmt[n+3]&15)<<8)+pmt[n+4];
        }
        if(found!=1 || n!=pmt.length-4) throw const FormatException('未找到对应的分轨节目');
        continue;
      }
      if(pid!=element) continue;
      if(hasData) {
        final counter=flags&15;
        if(previous!=null && counter!=((previous+1)&15)) throw const FormatException('TS 包序号不连续');
        previous=counter;
        if(first) {
          if(pesLength!=null && written!=pesLength) throw const FormatException('媒体包不完整');
          if(p+14>end || input[p]!=0 || input[p+1]!=0 || input[p+2]!=1 ||
              (input[p+6]&0xf0)!=0x80 || p+9+input[p+8]>end) {
            throw const FormatException('媒体包头无效');
          }
          final length=(input[p+4]<<8)+input[p+5];
          pesLength=length==0?null:length+6;
          written=0;
          final times=input[p+7]>>6;
          if(times<2 || input[p+8]<(times==3?10:5)) throw const FormatException('媒体包缺少时间');
          final pts=_transportStamp(input,p+9,times,end);
          _begin(times==3?_transportStamp(input,p+14,1,end):pts);
        }
        if(_time==null) throw const FormatException('分片从不完整的媒体包开始');
        written+=end-p;
      }
      // Keep adaptation-only clock packets before the first PES as well.
      // Packet payload, PCR and PES timestamps remain bit-for-bit intact.
      input[start+1]=(hi&0x60)|1;
      input[start+2]=picture?0:1;
      input[start+3]=(flags&0xf0)|(hasData?next:(next+15)&15);
      if(hasData) next=(next+1)&15;
      _data.add(Uint8List.sublistView(input,start,end));
    }
    if(type==null || picture && !clock || pesLength!=null && written!=pesLength) {
      throw const FormatException('分轨节目缺少完整数据或时钟');
    }
    return _finish(type);
  }

  _TsClip _finish(int type) {
    _flush();
    if(_runs.isEmpty || _runs.last.time-_runs.first.time>duration*90~/1000+90000) {
      throw const FormatException('分轨节目时间不匹配');
    }
    return _TsClip(picture,type,_data.takeBytes(),_runs,next,duration);
  }

  int _idSize(int p,{required bool syncSafe}) {
    if(p+4>input.length) throw const FormatException('ID3 头不完整');
    int length=0;
    for(final b in Uint8List.sublistView(input,p,p+4)) {
      if(syncSafe && b>=128) throw const FormatException('ID3 长度无效');
      length=(length<<(syncSafe?7:8))|b;
    }
    return length;
  }

  // RFC 8216 packed AAC. The PRIV timestamp is mandatory: segment numbers
  // and the local download time are not a substitute for the media clock.
  _TsClip _packedAudio() {
    final version=input[3];
    if((version!=3 && version!=4) || input[5]!=0) throw const FormatException('ID3 版本不支持');
    final end=10+_idSize(6,syncSafe:true);
    if(end>input.length || end>131072) throw const FormatException('ID3 标签过大');
    int? stamp;
    int p=10;
    while(p+10<=end && input[p]!=0) {
      final size=_idSize(p+4,syncSafe:version==4),begin=p+10;
      if(begin+size>end || size<1) throw const FormatException('ID3 帧长度不匹配');
      if(String.fromCharCodes(input,p,p+4)=='PRIV' && input[p+8]==0 && input[p+9]==0) {
        const owner='com.apple.streaming.transportStreamTimestamp';
        if(size==owner.length+9 && input[begin+owner.length]==0 &&
            String.fromCharCodes(input,begin,begin+owner.length)==owner) {
          if(stamp!=null) throw const FormatException('重复的音频时钟');
          stamp=ByteData.sublistView(input,begin+owner.length+1).getUint64(0);
        }
      }
      p=begin+size;
    }
    if(stamp==null || stamp<0 || stamp>=_ptsWrap) throw const FormatException('没有可用的音频时钟');
    p=end;
    var samples=0,rate=0,config=-1;
    while(p<input.length) {
      final frame=_AdtsHeader.read(input,p);
      final length=frame.size;
      if (p+length>input.length || config!=-1 && frame.format!=config) {
        throw const FormatException('ADTS 帧损坏或格式已变化');
      }
      config=frame.format;
      rate=frame.rate;
      final pts=(stamp+(samples*90000+rate~/2)~/rate)%_ptsWrap;
      _begin(pts);
      _aacFrame(Uint8List.sublistView(input,p,p+length),pts);
      samples+=1024*frame.blocks;
      p+=length;
    }
    if(rate==0 || (samples*1000000~/rate-duration).abs()>250000) {
      throw const FormatException('音频分片时长不匹配');
    }
    return _finish(0x0f);
  }

  void _aacFrame(Uint8List frame,int pts) {
    final buffer=Uint8List(14+frame.length);
    buffer.setAll(0,[0,0,1,0xc0,(frame.length+8)>>8,(frame.length+8)&255,0x80,0x80,5,
        0x21|((pts>>29)&14),(pts>>22)&255,1|((pts>>14)&254),(pts>>7)&255,1|((pts<<1)&254)]);
    buffer.setRange(14,buffer.length,frame);
    for(int offset=0;offset<buffer.length;) {
      final amount=(buffer.length-offset).clamp(1,184);
      final block=Uint8List(188);
      block.setAll(0,[0x47,offset==0?0x41:1,1,(amount==184?0x10:0x30)|next]);
      next=(next+1)&15;
      if(amount<184) {
        block[4]=183-amount;
        if(amount<182) block.fillRange(6,188-amount,255);
      }
      block.setRange(188-amount,188,buffer,offset);
      _data.add(block);
      offset+=amount;
    }
  }
}

Future<_TsClip> _parseTransport(TransferableTypedData source,bool video,int counter,int duration) {
  return Isolate.run(()=>_TransportTrack(video,source.materialize().asUint8List(),counter,duration).parse());
}

final class _ProgramTables {
  int sequence=0;
  int? previous;
  int? video,audio;

  Uint8List _packet(int pid,List<int> section) {
    final packet=Uint8List(188);
    packet.fillRange(0,188,255);
    packet.setAll(0,[0x47,0x40|(pid>>8),pid&255,0x10|sequence,0,...section]);
    final end=5+section.length;
    ByteData.sublistView(packet).setUint32(end,_tableCrc(Uint8List.sublistView(packet,5,end)));
    return packet;
  }

  Iterable<Uint8List> _headers() sync* {
    yield _packet(0,[0,0xb0,13,0,1,0xc1,0,0,0,1,0xf0,0]);
    yield _packet(0x1000,[2,0xb0,23,0,1,0xc1,0,0,0xe1,0,0xf0,0,
      video!,0xe1,0,0xf0,0,audio!,0xe1,1,0xf0,0]);
  }

  // Recognize our own two-track PAT/PMT, including both checksums and
  // initial continuity counters, even after restart. Ordinary TS inputs
  // need not use these PIDs or contain both kinds of stream.
  static bool paired(Uint8List head) {
    if (head.length<376) return false;
    const entries=188+5+12;
    final videoType=head[entries],audioType=head[entries+5];
    if (!_TransportTrack.videoTypes.contains(videoType) ||
        !_TransportTrack.audioTypes.contains(audioType)) return false;
    final tables=_ProgramTables()..video=videoType..audio=audioType;
    var offset=0;
    for (final packet in tables._headers()) {
      for (final byte in packet) {
        if (head[offset++]!=byte) return false;
      }
    }
    return true;
  }

  Iterable<Uint8List> interleave(Iterable<_TsClip> clips) sync* {
    final runs=<({int time,_TsClip source,_TsRun run})>[];
    for(final clip in clips) {
      if(clip.picture) {video??=clip.type;} else {audio??=clip.type;}
      if((clip.picture?video:audio)!=clip.type) throw const FormatException('音视频格式已更换');
      for(final run in clip.runs) {
        runs.add((time:run.time+clip.adjustment,source:clip,run:run));
      }
    }
    if(video==null || audio==null) throw const FormatException('缺少音频或视频');
    runs.sort((a,b) {
      final order=a.time.compareTo(b.time);
      if(order!=0) return order;
      if(a.source.picture!=b.source.picture) return a.source.picture?-1:1;
      return a.run.from.compareTo(b.run.from);
    });
    for(final row in runs) {
      if(previous==null || row.time-previous!>=9000) {
        yield* _headers();
        sequence=(sequence+1)&15;
        previous=row.time;
      }
      yield Uint8List.sublistView(row.source.data,row.run.from,row.run.to);
    }
  }
}
