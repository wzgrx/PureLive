part of 'recordings.dart';

/// Local FLV, ADTS and MPEG-TS pass-through. Do not transcode or replace
/// the input. All buffers, file handles and table files live in this isolate.
Future<({bool saved, _MappedCaptions? text})> _portableMp4(String source,String destination,bool openTail,
    {required String format,int? limit}) => Isolate.run(
        () {
          final movie = _LocalMovie();
          final saved = movie.save(source,destination,openTail,limit,format:format);
          return (saved: saved, text: saved ? movie.text : null);
        },debugName:'PureLive MP4');

final class _LocalMovie with _FlvReader {
  @override
  late final _MovieTrack video,audio;
  late final _BoxSink out;
  int? origin;
  final _captions = _FlvCaptionTrack();
  _MappedCaptions? text;

  @override
  void _script(Uint8List payload, int stamp) => _captions.accept(payload, stamp);
  final indexes=<_BoxSink>[];

  bool save(String path,String destination,bool openTail,int? limit,{required String format}) {
    final adts=format=='aac',transport=format=='ts';
    final target=File(destination);
    final scratch=Directory.systemTemp.createTempSync('purelive-index-');
    _BoxSink? sink;
    bool created=false,finished=false;
    try {
      _BoxSink index(String name) {
        final value=_BoxSink(File(_under(scratch,indexes.length.toString()+'-'+name)));
        indexes.add(value);
        return value;
      }
      video=_MovieTrack(true,index);
      audio=_MovieTrack(false,index);
      final file=File(path);
      final before=file.statSync();
      if (before.type!=FileSystemEntityType.file || before.size<28) return false;
      final bool expectsVideo,expectsAudio;
      final input=file.openSync();
      try {
        final head=input.readSync(9);
        if (head.length!=9) return false;
        if (!adts && !transport && (ascii.decode(head.take(3).toList(),allowInvalid:true)!='FLV' ||
            head[3]!=1 || (head[4]&5)==0 || (head[4]&0xfa)!=0)) return false;
        expectsVideo=!transport && !adts && (head[4]&1)!=0;
        expectsAudio=adts || !transport && (head[4]&4)!=0;
        input.setPositionSync(0);
        target.createSync(exclusive:true);
        created=true;
        sink=_BoxSink(target);
        out=sink;
        out.box('ftyp',(){
          out..type('isom')..u32(512)..type('isom')..type('iso2')..type('iso6')..type('mp41');
        });
        out.box('mdat',(){
          var remaining=limit??before.size;
          if (remaining<=0 || remaining>before.size) throw const FormatException('原片长度有变化');
          if (transport) {
            _TsMovie(this,fromCheckpoint:limit!=null).copy(input,remaining);
            return;
          }
          final _DirectFrames framer=adts?_AdtsFrames():_FlvFrames();
          while (remaining>0) {
            final chunk=input.readSync(remaining.clamp(1,256*1024));
            if (chunk.isEmpty) throw const FormatException('原片长度有变化');
            remaining-=chunk.length;
            for (final unit in framer.add(chunk)) {
              if (adts) {
                if (_AdtsFrames.tag(unit,0)) continue;
                final frame=_AdtsHeader.read(unit,0);
                if (frame.blocks!=1 || frame.profile!=2) throw const FormatException('此 AAC 配置需要系统转封装');
                if (audio.config==null) audio.configure(frame.config);
                audio.add(out,Uint8List.sublistView(unit,frame.header),0,0,0,exactAudio:true);
              } else {
                _tag(unit);
              }
            }
          }
          if (!openTail && framer.hasTail) throw const FormatException('源文件尾段不完整');
        },large:true);
      } finally {
        input.closeSync();
      }
      final after=file.statSync();
      if (after.size!=before.size || after.modified!=before.modified) {
        throw const Failure(Problem.unavailable,'录制文件仍在变化，请等待写入完成');
      }
      // Reject an incomplete video instead of silently producing only its
      // soundtrack. A real audio-only FLV has no video flag or video tags.
      if (video.samples==0 && (expectsVideo || videoSeen || audio.samples==0) ||
          audio.samples==0 && (expectsAudio || audioSeen)) return false;
      _index(transport:transport);
      out.flush();
      out.handle.flushSync();
      out.close();
      finished=true;
      return true;
    } on FormatException {
      // Unsupported codec, missing keyframe, changed configuration, or bad
      // transport clock. Leave the original and allow the platform exporter.
      return false;
    } finally {
      try {sink?.close(complete:false);} on FileSystemException {}
      if (created && !finished) {
        try {target.deleteSync();} on FileSystemException {}
      }
      for (final table in indexes) {
        try {table.close(complete:false);} on FileSystemException {}
        try {table.file.deleteSync();} on FileSystemException {}
      }
      try {scratch.deleteSync();} on FileSystemException {}
    }
  }

  @override
  void _sample(bool picture,Uint8List payload,int stamp,int cts) {
    final track=picture?video:audio;
    track.add(out,payload,stamp,(origin??=stamp),cts);
  }

  void _index({required bool transport}) {
    video.finish();
    audio.finish();
    final sound=audio.samples>0;
    final picture=video.samples>0;
    var start=picture?video.startMs:audio.startMs;
    if (sound && audio.startMs<start) start=audio.startMs;
    final v=picture?video.startMs-start+video.durationMs:0;
    final a=sound?audio.startMs-start+audio.durationMs:0;
    if (transport && sound && picture) {
      final stagger=(video.startMs-audio.startMs).abs();
      // Waiting for the first keyframe may shift the video start. Keep
      // that real delay, but do not manufacture an hour-long empty edit
      // to bridge two independent programme clocks.
      if (stagger>12000 || (v-a).abs()>5000 || v<=audio.startMs-start || a<=video.startMs-start) {
        throw const FormatException('音视频分片时间不匹配');
      }
    }
    if (!transport && origin != null) {
      text = _captions.map(origin!, start, v > a ? v : a);
    }
    out.box('moov',(){
      out.box('mvhd',(){
        out..zero(16)..u32(1000)..u64(v>a?v:a)..u32(0x10000)..u16(0x0100)
          ..zero(10)..matrix()..zero(24)..u32(sound?3:2);
      },flags:0x01000000);
      if (picture) video.write(out,start);
      if (sound) audio.write(out,start);
    });
  }
}

/// Parse each FLV tag exactly once. File and live writers share support for
/// codec headers, signed composition offsets and configuration changes.
mixin _FlvReader {
  _TrackFormat get video;
  _TrackFormat get audio;
  bool first=true,audioSeen=false,videoSeen=false;
  bool _annex=false;
  void _sample(bool picture,Uint8List payload,int stamp,int cts);

  void _script(Uint8List payload, int stamp) {}

  void _tag(Uint8List data) {
    final fields=ByteData.sublistView(data);
    final offset=first?fields.getUint32(5)+4:0;
    first=false;
    final size=data.length-offset-15;
    if (size<0) throw const FormatException('FLV 帧过短');
    final tail=fields.getUint32(data.length-4);
    if (tail!=0 && tail!=size+11) throw const FormatException('FLV 帧尾无效');
    final kind=data[offset];
    if (size==0) return;
    if (kind!=8 && kind!=9 && kind!=18) throw const FormatException('未支持的 FLV 标签');
    final stamp=(data[offset+7]<<24)|(data[offset+4]<<16)|
        (data[offset+5]<<8)|data[offset+6];
    final start=offset+11;
    if (kind == 18) {
      _script(Uint8List.sublistView(data, start, start + size), stamp);
      return;
    }
    final head=data[start];
    if (kind==8) {
      audioSeen=true;
      if (head>>4!=10 || size<=2) throw const FormatException('需要 AAC 音频');
      final payload=Uint8List.sublistView(data,start+2,start+size);
      switch (data[start+1]) {
        case 0: audio.configure(payload);
        case 1: _sample(false,payload,stamp,0);
        default: throw const FormatException('未知的音频包');
      }
      return;
    }
    videoSeen=true;
    final enhanced=(head&0x80)!=0;
    final frame=(head>>4)&7;
    final packet=head&15;
    if (frame==5 || enhanced && packet==4) return;
    if (size<5) throw const FormatException('视频包过短');
    late final bool hevc;
    late final int type;
    int payloadStart=start+5,cts=0;
    if (enhanced) {
      final codec=String.fromCharCodes(data,start+1,start+5);
      if(!const {'hvc1','hev1','avc1'}.contains(codec)) {
        throw const FormatException('不支持的扩展视频格式');
      }
      hevc=codec!='avc1';
      type=packet;
      if(type==1) {
        if (size<8) throw const FormatException('缺少扩展视频时间戳');
        payloadStart+=3;
      }
    } else {
      // Conventional AVC tags and the legacy CodecID 12 HEVC layout.
      if(packet!=7 && packet!=12) throw const FormatException('未支持的 FLV 编码');
      hevc=packet==12;
      type=data[start+1];
    }
    if(type==1) {
      cts=((data[payloadStart-3]<<16)|(data[payloadStart-2]<<8)|data[payloadStart-1]).toSigned(24);
    }
    final payload=Uint8List.sublistView(data,payloadStart,start+size);
    if(video.config!=null && hevc!=video.hevc) {
      throw const FormatException('录制编码中途变化');
    }
    switch (type) {
      case 0:
        video.hevc=hevc;
        _annex=hevc && !enhanced && payload.isNotEmpty && payload.first==0;
        video.configure(_annex?_annexConfig(payload):payload);
      case 1:
      case 3:
        if(type==3 && !enhanced) throw const FormatException('无效的编码帧');
        _sample(true,_annex?_lengthPrefixed(payload):payload,stamp,cts);
      case 2:
        break;
      default:
        throw const FormatException('未知的视频包');
    }
  }
}
