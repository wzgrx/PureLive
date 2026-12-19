part of 'recordings.dart';

/// A frame header is shared by raw radio streams, packed HLS audio, and
/// transport-stream pairing. Never look for the next sync word inside a
/// damaged payload: the previous complete frame is the recovery boundary.
final class _AdtsHeader {
  const _AdtsHeader(this.size,this.header,this.slot,this.profile,this.channels,this.blocks);
  static const _rates=[96000,88200,64000,48000,44100,32000,24000,22050,16000,12000,11025,8000,7350];
  final int size,header,slot,profile,channels,blocks;
  int get rate=>_rates[slot];
  int get format=>(profile<<7)|(slot<<3)|channels;
  Uint8List get config=>Uint8List.fromList([(profile<<3)|(slot>>1),((slot&1)<<7)|(channels<<3)]);

  static bool starts(List<int> data,int i)=>i+2<=data.length && data[i]==255 && (data[i+1]&0xf6)==0xf0;
  static _AdtsHeader read(List<int> data,int i) {
    if(i+7>data.length || !starts(data,i)) throw const FormatException('未识别的 ADTS 音频');
    final slot=(data[i+2]>>2)&15;
    final profile=(data[i+2]>>6)+1;
    final channels=((data[i+2]&1)<<2)|(data[i+3]>>6);
    final size=((data[i+3]&3)<<11)|(data[i+4]<<3)|(data[i+5]>>5);
    final header=(data[i+1]&1)==0?9:7;
    if(slot>=_rates.length || size<=header) throw const FormatException('ADTS 帧损坏或格式已变化');
    return _AdtsHeader(size,header,slot,profile,channels,(data[i+6]&3)+1);
  }
}

final class _AdtsFrames extends _DirectFrames {
  Uint8List _tail=Uint8List(0);
  int? format;
  int count=0;
  @override bool get hasTail=>_tail.isNotEmpty;

  static bool tag(List<int> data,int i)=>i+3<=data.length &&
      data[i]==0x49 && data[i+1]==0x44 && data[i+2]==0x33;

  static int? _endOfTag(List<int> bytes,int at) {
    if (bytes.length-at<10) return null;
    final version=bytes[at+3];
    if (version!=3 && version!=4) throw const FormatException('ID3 版本不支持');
    var size=0;
    for(var i=at+6;i<at+10;i++) {
      if(bytes[i]>=128) throw const FormatException('ID3 帧长度不匹配');
      size=(size<<7)|bytes[i];
    }
    if (size>131072) throw const FormatException('ID3 标签过大');
    final end=at+10+size+(version==4 && (bytes[at+5]&16)!=0?10:0);
    return end<=bytes.length?end:null;
  }

  /// ID3 alone also prefixes MP3 and some transport streams. Wait for one
  /// complete, bounded AAC frame before selecting this recording format.
  static bool? probe(List<int> input) {
    var p=0;
    while (tag(input,p)) {
      final end=_endOfTag(input,p);
      if (end==null) return null;
      if (end>131092) throw const FormatException('ID3 标签过大');
      p=end;
    }
    if (input.length-p<7) return null;
    if (!_AdtsHeader.starts(input,p)) return false;
    final header=_AdtsHeader.read(input,p);
    return p+header.size<=input.length?true:null;
  }

  @override
  Iterable<Uint8List> add(Uint8List data) sync* {
    final input=_tail.isEmpty?data:(BytesBuilder(copy:false)..add(_tail)..add(data)).takeBytes();
    var p=0;
    while (p+7<=input.length) {
      if (tag(input,p)) {
        // Packed HLS segments may repeat ID3v2 at each boundary. Preserve
        // the original tag in the archive but omit it from the MP4 samples.
        final end=_endOfTag(input,p);
        if (end==null) break;
        yield Uint8List.sublistView(input,p,end);
        p=end;
        continue;
      }
      final frame=_AdtsHeader.read(input,p);
      if (frame.format!=(format??=frame.format)) throw const FormatException('录制格式中途变更');
      if (p+frame.size>input.length) break;
      yield Uint8List.sublistView(input,p,p+frame.size);
      count++;
      p+=frame.size;
    }
    _tail=input.sublist(p);
  }
}
