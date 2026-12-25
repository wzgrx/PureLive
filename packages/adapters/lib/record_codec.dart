part of 'recordings.dart';

/// Decoder configuration is copied intact into the sample description. Read
/// just enough of the AVC SPS to write the actual cropped track dimensions.
class _VideoBits {
  _VideoBits(this.bytes);
  final Uint8List bytes;
  int bit=0;
  int take(int n) {
    if(n<0 || n>32 || bit+n>bytes.length*8) throw const FormatException('不完整的视频参数');
    var value=0;
    for (var i=0;i<n;i++,bit++) {
      value=(value<<1)|((bytes[bit>>3]>>(7-(bit&7)))&1);
    }
    return value;
  }
  void skip(int n) {
    if (n<0 || bit+n>bytes.length*8) throw const FormatException('视频参数已截断');
    bit+=n;
  }
  int unsigned() {
    var count=0;
    while (take(1)==0) {
      if(++count>30) throw const FormatException('视频参数越界');
    }
    return (1<<count)-1+take(count);
  }
  int signed() {
    final n=unsigned();
    return n.isOdd?(n+1)~/2:-(n~/2);
  }
  void skipScaling(int size) {
    var last=8,next=8;
    for(var i=0;i<size;i++) {
      if(next!=0) next=(last+signed())&255;
      if(next!=0) last=next;
    }
  }
}

typedef _SizeInfo=({int width,int height,int prefix});

_SizeInfo _avcConfiguration(Uint8List config) {
  if (config.length<11 || config.first!=1 || (config[5]&31)==0) {
    throw const FormatException('无效的 AVC 配置');
  }
  final prefix=(config[4]&3)+1;
  if(prefix==3) throw const FormatException('不支持的 NAL 长度');
  final size=ByteData.sublistView(config).getUint16(6);
  if(size<5 || size>config.length-8 || (config[8]&31)!=7) {
    throw const FormatException('缺少 AVC 参数集');
  }
  // Keep all original parameter sets, but check that every declared
  // length fits and that at least one picture parameter set is present.
  final fields=ByteData.sublistView(config);
  int cursor=6;
  void sets(int count,int kind) {
    if(count==0) throw const FormatException('AVC 参数集为空');
    for(int i=0;i<count;i++) {
      if(cursor+2>config.length) throw const FormatException('缺少参数集长度');
      final n=fields.getUint16(cursor);
      cursor+=2;
      if(n==0 || n>config.length-cursor || (config[cursor]&31)!=kind) {
        throw const FormatException('参数集类型或长度错误');
      }
      cursor+=n;
    }
  }
  sets(config[5]&31,7);
  if(cursor>=config.length) throw const FormatException('缺少 AVC 图像参数');
  final pictures=config[cursor++];
  sets(pictures,8);
  final bits=_parameterBits(Uint8List.sublistView(config,9,8+size));
  final profile=bits.take(8);
  bits.take(16);
  bits.unsigned();
  int chroma=1;
  if (const {44,83,86,100,110,118,122,128,134,135,138,139,144,244}.contains(profile)) {
    chroma=bits.unsigned();
    if(chroma>3) throw const FormatException('AVC 色度格式无效');
    final lists=chroma==3?12:8;
    if(chroma==3 && bits.take(1)!=0) chroma=0;
    bits.unsigned();
    bits.unsigned();
    bits.take(1);
    if (bits.take(1)!=0) {
      for (var i=0;i<lists;i++) {
        if(bits.take(1)!=0) bits.skipScaling(i<6?16:64);
      }
    }
  }
  bits.unsigned();
  final order=bits.unsigned();
  if (order==0) {
    bits.unsigned();
  } else if (order==1) {
    bits.take(1);
    bits.signed();
    bits.signed();
    final count=bits.unsigned();
    if (count>255) throw const FormatException('AVC 时间参数越界');
    for(var i=0;i<count;i++) {bits.signed();}
  } else if(order!=2) {
    throw const FormatException('AVC 时间参数无效');
  }
  bits.unsigned();
  bits.take(1);
  int width=(bits.unsigned()+1)*16,height=(bits.unsigned()+1)*16;
  final fieldCount=2-bits.take(1);
  height*=fieldCount;
  if(fieldCount==2) bits.take(1);
  bits.take(1);
  if (bits.take(1)!=0) {
    width-=(bits.unsigned()+bits.unsigned())*(chroma==1 || chroma==2?2:1);
    height-=(bits.unsigned()+bits.unsigned())*fieldCount*(chroma==1?2:1);
  }
  if(width<=0 || height<=0 || width>16384 || height>16384) {
    throw const FormatException('画面尺寸不支持');
  }
  return (width:width,height:height,prefix:prefix);
}

_VideoBits _parameterBits(Uint8List bytes) {
  final payload=BytesBuilder();
  int zeros=0;
  for(final c in bytes) {
    if(zeros==2 && c==3) {zeros=0;continue;}
    payload.addByte(c);
    zeros=c==0?zeros+1:0;
  }
  return _VideoBits(payload.takeBytes());
}

void _skipHevcLayers(_VideoBits bits,int layers) {
  final profiles=<bool>[],levels=<bool>[];
  for(var i=0;i<layers;i++) {
    profiles.add(bits.take(1)==1);
    levels.add(bits.take(1)==1);
  }
  if (layers>0) bits.skip(2*(8-layers));
  for(var i=0;i<layers;i++) {
    if (profiles[i]) bits.skip(88);
    if (levels[i]) bits.skip(8);
  }
}

/// HEVCDecoderConfigurationRecord carries arrays of parameter sets, not the
/// length-prefixed picture samples used by the body of a video tag.
_SizeInfo _hevcConfiguration(Uint8List config) {
  if(config.length<23 || config.first!=1) throw const FormatException('无效的 HEVC 配置');
  final prefix=(config[21]&3)+1;
  if (prefix==3) throw const FormatException('不支持的 HEVC 长度字段');
  final fields=ByteData.sublistView(config);
  int pos=23;
  final kinds=<int>{};
  Uint8List? sps;
  for(int i=0;i<config[22];i++) {
    if(pos+3>config.length) throw const FormatException('缺少 HEVC 参数表');
    final type=config[pos++]&63;
    final count=fields.getUint16(pos);
    pos+=2;
    for (var j=0;j<count;j++) {
      if (pos+2>config.length) throw const FormatException('缺少 HEVC 参数长度');
      final length=fields.getUint16(pos);
      pos+=2;
      if(length<3 || length>config.length-pos || ((config[pos]>>1)&63)!=type) {
        throw const FormatException('HEVC 参数类型或长度错误');
      }
      kinds.add(type);
      if(type==33) sps??=Uint8List.sublistView(config,pos+2,pos+length);
      pos+=length;
    }
  }
  if(!kinds.containsAll({32,33,34}) || sps==null) throw const FormatException('缺少 HEVC 解码参数');
  final props=_hevcSps(sps);
  return (width:props.width,height:props.height,prefix:prefix);
}

({int width,int height,Uint8List profile,int chroma,int lumaDepth,int chromaDepth,
    int layers,int nested}) _hevcSps(Uint8List sps) {
  final bits=_parameterBits(sps);
  bits.take(4);
  final layers=bits.take(3);
  if(layers>6) throw const FormatException('HEVC 子层数量异常');
  final nested=bits.take(1);
  // profile_tier_level: general profile + compatibility + constraints + level.
  bits.skip(96);
  _skipHevcLayers(bits,layers);
  bits.unsigned();
  var chroma=bits.unsigned();
  if(chroma>3) throw const FormatException('HEVC 色度格式无效');
  final format=chroma;
  if(chroma==3 && bits.take(1)!=0) chroma=0;
  var width=bits.unsigned(),height=bits.unsigned();
  if (bits.take(1)!=0) {
    width-=(bits.unsigned()+bits.unsigned())*(chroma==1 || chroma==2?2:1);
    height-=(bits.unsigned()+bits.unsigned())*(chroma==1?2:1);
  }
  if(width<=0 || height<=0 || width>16384 || height>16384) {
    throw const FormatException('画面尺寸不支持');
  }
  final luma=bits.unsigned(),color=bits.unsigned();
  if (luma>7 || color>7) throw const FormatException('不支持的 HEVC 位深');
  return (width:width,height:height,profile:Uint8List.sublistView(bits.bytes,1,13),
      chroma:format,lumaDepth:luma,chromaDepth:color,layers:layers+1,nested:nested);
}

// Some legacy HEVC FLV streams use Annex B for both the sequence header
// and every frame. Only opt in from the sequence header: a valid four-byte
// sample length can itself resemble a start code.
Iterable<Uint8List> _annexUnits(Uint8List bytes) sync* {
  var start=-1,zeros=0,count=0;
  for (var i=0;i<bytes.length;i++) {
    final value=bytes[i];
    if (value==0) {
      zeros++;
      continue;
    }
    if (value==1 && zeros>=2) {
      if (++count>4096) throw const FormatException('视频单元过多');
      if (start>=0) {
        if (i-zeros-start<2) throw const FormatException('HEVC 单元过短');
        yield Uint8List.sublistView(bytes,start,i-zeros);
      }
      start=i+1;
    } else if (start<0) {
      throw const FormatException('缺少起始码');
    }
    zeros=0;
  }
  if (start<0 || bytes.length-start-zeros<2) throw const FormatException('视频单元不完整');
  yield Uint8List.sublistView(bytes,start,bytes.length-zeros);
}

Uint8List _lengthPrefixed(Uint8List bytes) {
  final out=BytesBuilder(copy:false);
  for (final unit in _annexUnits(bytes)) {
    out.add((ByteData(4)..setUint32(0,unit.length)).buffer.asUint8List());
    out.add(unit);
  }
  return out.takeBytes();
}

// Build an hvcC for the same VPS/SPS/PPS. Profile and level come from
// the unescaped SPS. The arrays themselves retain emulation prevention.
Uint8List _annexConfig(Uint8List bytes) {
  if (bytes.length>262144) throw const FormatException('视频配置过长');
  final sets=<int,List<Uint8List>>{};
  for (final unit in _annexUnits(bytes)) {
    final kind=(unit.first>>1)&63;
    if(kind<32 || kind>34) continue;
    if(unit.length>65535) throw const FormatException('视频参数过长');
    (sets[kind]??=[]).add(unit);
  }
  if(sets.length!=3 || sets[33]!.length!=1) throw const FormatException('需要单一 HEVC 视频配置');
  final sps=Uint8List.sublistView(sets[33]!.single,2);
  final props=_hevcSps(sps);
  final out=BytesBuilder();
  out.add([1,...props.profile,0xf0,0,0xfc,0xfc|props.chroma,0xf8|props.lumaDepth,
    0xf8|props.chromaDepth,0,0,(props.layers<<3)|(props.nested<<2)|3,3]);
  for (final kind in const [32,33,34]) {
    final group=sets[kind]!;
    out.add([0x80|kind,group.length>>8,group.length&255]);
    for(final unit in group) {
      out.add([unit.length>>8,unit.length&255]);
      out.add(unit);
    }
  }
  return out.takeBytes();
}

({bool key,bool inlineSets}) _nalSample(Uint8List data,int prefix,bool hevc) {
  int offset=0;
  bool idr=false,inBand=false;
  while (offset<data.length) {
    if(offset+prefix>=data.length) throw const FormatException('AVC 帧长度缺失');
    var length=0;
    for(var i=0;i<prefix;i++) {
      length=(length<<8)|data[offset++];
    }
    if(length<=0 || length>data.length-offset) throw const FormatException('AVC 帧长度无效');
    if (hevc) {
      if(length<2) throw const FormatException('HEVC 单元过短');
      final kind=(data[offset]>>1)&63;
      if(kind>=16 && kind<=21) idr=true;
      if(kind>=32 && kind<=34) inBand=true;
    } else if ((data[offset]&31)==5) {
      idr=true;
    }
    offset+=length;
  }
  return (key:idr,inlineSets:inBand);
}

({int rate,int channels}) _aacConfiguration(Uint8List config) {
  if(config.length<2 || config.length>96) throw const FormatException('无效的 AAC 配置');
  final bits=_VideoBits(config);
  final object=bits.take(5),index=bits.take(4);
  const rates=[96000,88200,64000,48000,44100,32000,24000,22050,16000,12000,11025,8000,7350];
  final rate=index==15?bits.take(24):index<rates.length?rates[index]:0;
  final channels=bits.take(4);
  if(object!=2 || rate<7350 || rate>65535 || channels<1 || channels>2 ||
      bits.take(1)!=0 || bits.take(1)!=0 || bits.take(1)!=0) {
    throw const FormatException('此 AAC 配置需要系统转封装');
  }
  return (rate:rate,channels:channels);
}
