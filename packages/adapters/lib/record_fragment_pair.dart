part of 'recordings.dart';

/// Checked box boundaries for the single-track fMP4 inputs accepted here.
/// A fragment remains relocatable: no absolute media offsets, no sample
/// decryption and no changes to the compressed sample data.
final class _PairBox {
  _PairBox(this.kind,this.bytes,this.header):data=ByteData.sublistView(bytes,header);
  final String kind;
  final Uint8List bytes;
  final int header;
  final ByteData data;
  int get length=>data.lengthInBytes;

  static ({String kind,int length,int header}) head(Uint8List data,int remaining) {
    if(data.length<8) throw const FormatException('MP4 片段缺少头信息');
    final fields=ByteData.sublistView(data);
    final kind=String.fromCharCodes(data,4,8);
    var length=fields.getUint32(0),header=8;
    if(length==1) {
      if(data.length<16) throw const FormatException('MP4 扩展头不完整');
      header=16;
      length=fields.getUint64(8);
    }
    // A zero-length box extends to EOF and cannot safely be followed by
    // another track or by a later capture interval.
    if(length<header || length>remaining) throw const FormatException('MP4 分片长度无效');
    return (kind:kind,length:length,header:header);
  }

  static List<_PairBox> parse(Uint8List bytes) {
    final boxes=<_PairBox>[];
    var position=0;
    while(position<bytes.length) {
      if(boxes.length>=1024) throw const FormatException('MP4 分片结构过多');
      final raw=Uint8List.sublistView(bytes,position);
      final item=head(raw,raw.length);
      boxes.add(_PairBox(item.kind,Uint8List.sublistView(raw,0,item.length),item.header));
      position+=item.length;
    }
    return boxes;
  }

  List<_PairBox> children([int skip=0]) {
    check(skip);
    return parse(Uint8List.sublistView(bytes,header+skip));
  }
  static _PairBox one(List<_PairBox> boxes,String name) {
    final found=boxes.where((box)=>box.kind==name);
    final first=found.firstOrNull;
    if(first==null || found.skip(1).isNotEmpty) throw const FormatException('MP4 轨道结构不唯一');
    return first;
  }
  _PairBox child(String name)=>one(children(),name);
  void check(int size) {
    if(size<0 || size>length) throw const FormatException('MP4 轨道数据不完整');
  }
  int word(int offset) {
    check(offset+4);
    return data.getUint32(offset);
  }
  int get version=>word(0)>>>24;
  int get flags=>word(0)&0xffffff;
  int get timedOffset=>switch(version) {
    0=>12,1=>20,_=>throw const FormatException('未知 MP4 时间格式'),
  };
}

final class _PairTrack {
  _PairTrack._(this.picture,this.inputId,this.scale,this.defaultDuration,
      this.defaultSize,this.track,this.defaults);
  final bool picture;
  final int inputId,scale,defaultDuration,defaultSize;
  final Uint8List track,defaults;
  int get id=>picture?1:2;

  static const _movieScale = 1000;

  // Fragmented encoders can delay the first presentation to compensate
  // for reordered video frames or AAC priming. The empty edit is in
  // movie ticks, but the following media_time stays in track ticks.
  static void _retimeEdits(_PairBox list, int movieScale, int trackScale) {
    const unsupported = FormatException('分轨文件包含独立剪辑偏移');
    final count = list.word(4);
    if (list.version > 1 || list.flags != 0 || count > 2 ||
        movieScale < 1 || movieScale > 1000000000) throw unsupported;
    final wide = list.version == 1;
    final width = wide ? 8 : 4;
    final stride = 2 * width + 4;
    if (list.length != 8 + count * stride) throw unsupported;
    for (var i = 0; i < count; i++) {
      final offset = 8 + i * stride;
      final duration = wide ? list.data.getUint64(offset) : list.word(offset);
      final media = wide
          ? list.data.getInt64(offset + width)
          : list.data.getInt32(offset + width);
      if (list.word(offset + 2 * width) != 65536) throw unsupported;
      if (i == count - 1) {
        // Only a single, open-ended media interval can cover future fragments.
        if (duration != 0 || media < 0 || media > 2 * trackScale) throw unsupported;
      } else {
        if (media != -1 || duration <= 0 || duration > 2 * movieScale) throw unsupported;
        final delay = (duration * _movieScale + movieScale ~/ 2) ~/ movieScale;
        if (wide) {
          list.data.setUint64(offset, delay);
        } else {
          list.data.setUint32(offset, delay);
        }
      }
    }
  }

  factory _PairTrack.read(Uint8List init,{required bool picture}) {
    final root=_PairBox.parse(init);
    _PairBox.one(root,'ftyp').check(8);
    final movie=_PairBox.one(root,'moov').children();
    if(root.any((b)=>const {'moof','mdat','pssh'}.contains(b.kind)) ||
        movie.any((b)=>b.kind=='pssh')) throw const FormatException('初始化段不适用');
    final trak=_PairBox.one(movie,'trak');
    final entries=trak.children();
    final tkhd=_PairBox.one(entries,'tkhd');
    final old=tkhd.word(tkhd.timedOffset);
    final mdia=_PairBox.one(entries,'mdia');
    final header=mdia.child('mdhd');
    final scale=header.word(header.timedOffset);
    final handler=mdia.child('hdlr').word(8);
    if(old==0 || scale<1 || scale>1000000000 ||
        handler!=(picture?0x76696465:0x736f756e)) {
      throw const FormatException('初始化段与音视频轨道不匹配');
    }
    if (entries.where((item) => item.kind == 'edts').length > 1) {
      throw const FormatException('轨道含多个剪辑表');
    }
    for(final item in entries) {
      if(item.kind=='tref') throw const FormatException('轨道引用需要单独处理');
      if(item.kind!='edts') continue;
      final mvhd = _PairBox.one(movie, 'mvhd');
      _retimeEdits(item.child('elst'), mvhd.word(mvhd.timedOffset), scale);
    }
    final minf=mdia.child('minf');
    final hasReferences=minf.children().any((b)=>b.kind=='dinf');
    if(hasReferences) {
      final dref=minf.child('dinf').child('dref');
      final references=dref.children(8);
      if(dref.word(4)!=1 || references.length!=1 || references.single.kind!='url ' ||
          references.single.flags!=1) throw const FormatException('不支持外部媒体引用');
    }
    final stbl=minf.child('stbl');
    final table=stbl.child('stsd');
    final records=table.children(8);
    const pictureCodes={'avc1','avc3','hev1','hvc1','av01','vp09','vp08'};
    const soundCodes={'mp4a','Opus','ac-3','ec-3','fLaC'};
    if(table.word(4)!=1 || records.length!=1 ||
        !(picture?pictureCodes:soundCodes).contains(records.single.kind) ||
        (records.single.word(4)&65535)!=1) {
      throw const Failure(Problem.unsupported,'此分轨编码暂不支持直接保存');
    }
    for(final table in stbl.children()) {
      if((const {'stts','stsc','stco','co64','ctts','stss'}.contains(table.kind) && table.word(4)!=0) ||
          table.kind=='stsz' && table.word(8)!=0) throw const FormatException('初始化段含旧媒体索引');
    }
    final trex=_PairBox.one(movie,'mvex').child('trex');
    trex.check(24);
    if(trex.word(4)!=old || trex.word(8)!=1) throw const FormatException('默认轨道标识不匹配');
    final id=picture?1:2;
    tkhd.data.setUint32(tkhd.timedOffset,id);
    trex.data.setUint32(4,id);
    final track=hasReferences?trak.bytes:_localReference(trak);
    return _PairTrack._(picture,old,scale,trex.word(12),trex.word(16),track,trex.bytes);
  }

  // Steam omits dinf in its single-track initialization segments. Only
  // index 1 is accepted above. Fragments must still reference their own
  // mdat and account for every payload byte before this track is written.
  static Uint8List _localReference(_PairBox track) {
    final out=_MemoryBoxes();
    void rebuild(_PairBox parent) {
      out.box(parent.kind,(){
        for(final child in parent.children()) {
          if (parent.kind=='trak' && child.kind=='mdia' ||
              parent.kind=='mdia' && child.kind=='minf') {
            rebuild(child);
            continue;
          }
          if (parent.kind=='minf' && child.kind=='stbl') {
            out.box('dinf',(){
              out.box('dref',(){
                out.u32(1);
                out.box('url ',(){},flags:1);
              },flags:0);
            });
          }
          out.write(child.bytes);
        }
      });
    }
    rebuild(track);
    return out.take();
  }

  static Uint8List movie(_PairTrack video,_PairTrack audio) {
    final out=_MemoryBoxes();
    out.box('ftyp',(){out..type('iso6')..u32(1)..type('iso6')..type('isom')..type('mp41');});
    out.box('moov',(){
      out.box('mvhd',(){
        out..zero(16)..u32(_movieScale)..u64(0)..u32(0x10000)..u16(0x0100)
          ..zero(10)..matrix()..zero(24)..u32(3);
      },flags:0x01000000);
      out..write(video.track)..write(audio.track);
      out.box('mvex',(){out..write(video.defaults)..write(audio.defaults);});
    });
    return out.take();
  }

  int micros(int ticks) {
    if(ticks<0 || ticks~/scale>9000000000000) throw const FormatException('媒体时间超出范围');
    return (ticks~/scale)*1000000+((ticks%scale)*1000000)~/scale;
  }
  int units(int us)=>(us~/1000000)*scale+((us%1000000)*scale)~/1000000;
}

/// Retain only metadata in RAM for a spilled segment. The mdat header
/// and its payload are streamed unchanged from the staged object.
final class _PairPart {
  _PairPart._(this.track,this.source,this.header,this.sequence,this.time,this.start,
      this.end,this.begin,this.stop);
  final _PairTrack track;
  final _RecordingSegment source;
  final Uint8List header;
  final _PairBox sequence,time;
  final int start,end,begin,stop;
  int get size=>header.length+stop-begin;
  int get firstUs=>track.micros(start);
  int get lastUs=>track.micros(end);

  static Future<List<_PairPart>> read(_PairTrack track,_RecordingSegment segment) async {
    final file=await segment._file?.open();
    final memory=file==null?segment.movieData:null;
    Future<Uint8List> slice(int start,int count) async {
      if(memory!=null) return Uint8List.sublistView(memory,start,start+count);
      await file!.setPosition(start);
      final bytes=await file.read(count);
      if(bytes.length!=count) throw const FileSystemException('暂存分片长度发生变化');
      return bytes;
    }
    final result=<_PairPart>[];
    try {
      var offset=0,metadata=0,boxes=0;
      _PairBox? movie;
      while(offset<segment.length) {
        if(++boxes>512) throw const FormatException('单个媒体分片过于复杂');
        final remaining=segment.length-offset;
        final head=_PairBox.head(await slice(offset,remaining<16?remaining:16),remaining);
        if(head.kind=='moof') {
          metadata+=head.length;
          if(movie!=null || metadata>2*1024*1024) throw const FormatException('分片索引异常');
          movie=_PairBox('moof',await slice(offset,head.length),head.header);
        } else if(head.kind=='mdat') {
          if(movie==null || head.header==head.length) throw const FormatException('缺少媒体分片索引');
          final part=_parse(track,segment,movie,offset,head.length,head.header);
          if(result.isNotEmpty && result.last.end!=part.start) {
            throw const FormatException('分片内部时间不连续');
          }
          result.add(part);
          movie=null;
        } else if(movie!=null || !const {'styp','sidx','free','skip','prft','emsg'}.contains(head.kind)) {
          throw const FormatException('不支持此媒体分片排列');
        }
        offset+=head.length;
      }
      if(movie!=null || result.isEmpty) throw const FormatException('未收到完整的媒体分片');
      return result;
    } finally { await file?.close(); }
  }

  static _PairPart _parse(_PairTrack track,_RecordingSegment segment,_PairBox movie,
      int begin,int size,int mdatHeader) {
    final boxes=movie.children();
    final sequence=_PairBox.one(boxes,'mfhd');
    sequence.check(8);
    final entries=_PairBox.one(boxes,'traf').children();
    if(boxes.any((b)=>!const {'mfhd','traf','free'}.contains(b.kind)) ||
        entries.any((b)=>!const {'tfhd','tfdt','trun','sdtp','sgpd','sbgp','free'}.contains(b.kind))) {
      throw const FormatException('分片包含未支持的轨道元数据');
    }
    final tfhd=_PairBox.one(entries,'tfhd');
    final flags=tfhd.flags;
    if(tfhd.version!=0 || tfhd.word(4)!=track.inputId || (flags&~0x02003a)!=0) {
      throw const FormatException('分片并非单轨相对地址');
    }
    var pos=8,duration=track.defaultDuration,sampleSize=track.defaultSize;
    if((flags&2)!=0) {
      if(tfhd.word(pos)!=1) throw const FormatException('媒体描述发生变化');
      pos+=4;
    }
    if((flags&8)!=0) { duration=tfhd.word(pos);pos+=4; }
    if((flags&16)!=0) { sampleSize=tfhd.word(pos);pos+=4; }
    if((flags&32)!=0) pos+=4;
    if(tfhd.length!=pos) throw const FormatException('轨道头长度无效');
    final clock=_PairBox.one(entries,'tfdt');
    if(clock.version>1 || clock.flags!=0 || clock.length!=(clock.version==1?12:8)) {
      throw const FormatException('分片没有可用解码时间');
    }
    final start=clock.version==1?clock.data.getUint64(4):clock.word(4);
    var span=0,payload=0,count=0;
    for(final run in entries.where((b)=>b.kind=='trun')) {
      final f=run.flags,n=run.word(4);
      if(run.version>1 || (f&~0xf05)!=0 || n<1 || n>65536-count ||
          (f&4)!=0 && (f&0x400)!=0) throw const FormatException('媒体样本表无效');
      var cursor=8;
      if((f&1)!=0) {
        final offset=run.word(cursor);
        if(offset!=movie.bytes.length+mdatHeader+payload) throw const FormatException('分片数据偏移不一致');
        cursor+=4;
      } else if(count==0) {
        throw const FormatException('缺少首个样本地址');
      }
      if((f&4)!=0) cursor+=4;
      final stride=((f&0x400)!=0?4:0)+((f&0x800)!=0?4:0);
      if((f&0x300)==0) {
        if(duration==0 || sampleSize==0) throw const FormatException('缺失默认样本长度或时间');
        cursor+=stride*n;
        span+=duration*n;
        payload+=sampleSize*n;
      } else {
        for(var i=0;i<n;i++) {
          final delta=(f&0x100)!=0?run.word(cursor):duration;
          if((f&0x100)!=0) cursor+=4;
          final length=(f&0x200)!=0?run.word(cursor):sampleSize;
          if((f&0x200)!=0) cursor+=4;
          cursor+=stride;
          if(delta<=0 || length<=0) throw const FormatException('缺失媒体样本长度或时间');
          payload+=length;
          span+=delta;
        }
      }
      if(cursor!=run.length) throw const FormatException('媒体样本表长度异常');
      count+=n;
    }
    if(count==0 || payload!=size-mdatHeader || span>track.scale*120 ||
        start<0 || start>0x7fffffffffffffff-span) throw const FormatException('媒体分片未完整匹配样本表');
    tfhd.data.setUint32(4,track.id);
    return _PairPart._(track,segment,movie.bytes,sequence,clock,start,start+span,begin,begin+size);
  }

  void rebase(int number,int baseUs) {
    final ticks=start-track.units(baseUs);
    if(ticks<0 || number>0xffffffff || time.version==0 && ticks>0xffffffff) {
      throw const FormatException('录制时间超出当前容器范围');
    }
    sequence.data.setUint32(4,number);
    if(time.version==1) {
      time.data.setUint64(4,ticks);
    } else {
      time.data.setUint32(4,ticks);
    }
  }
}
