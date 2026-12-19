import 'dart:convert';
import 'dart:typed_data';

/// Preserve the original bytes until their encoding has been determined.
/// Invalid code units must not become station identities or playback URLs.
String decodePlaylistText(Uint8List bytes,ByteData mappings) {
  if (bytes.isEmpty) throw const FormatException('列表为空');
  if (bytes.length>1 && ((bytes[0]==255 && bytes[1]==254) || (bytes[0]==254 && bytes[1]==255))) {
    if (bytes.length.isOdd) throw const FormatException('UTF-16 文件尾缺少字节');
    final view=ByteData.sublistView(bytes);
    final endian=bytes.first==255?Endian.little:Endian.big;
    final units=Uint16List(bytes.length~/2-1);
    var surrogate=false;
    for (var i=0;i<units.length;i++) {
      final v=view.getUint16(i*2+2,endian);
      if (v==0 || surrogate!=(v>=0xdc00 && v<=0xdfff)) {
        throw const FormatException('UTF-16 字符无效');
      }
      surrogate=v>=0xd800 && v<=0xdbff;
      units[i]=v;
    }
    if (surrogate) throw const FormatException('UTF-16 文件尾缺少字符');
    return String.fromCharCodes(units);
  }
  final marked=bytes.length>=3 && bytes[0]==0xef && bytes[1]==0xbb && bytes[2]==0xbf;
  final header=latin1.decode(bytes.length<=512?bytes:Uint8List.sublistView(bytes,0,512));
  final codec=RegExp(r'''^\s*<\?xml\s+[^>]*?\bencoding\s*=\s*['"]([^'"]+)['"]''',
      caseSensitive:false).firstMatch(header)?[1]?.trim().toLowerCase();
  if (bytes.contains(0)) throw const FormatException('文件包含非文本数据');
  if (marked || codec=='utf-8' || codec=='utf8') return utf8.decode(bytes);
  // A declared XML encoding takes precedence over a coincidentally valid
  // sequence of UTF-8 bytes. Never infer Latin-1 from a damaged playlist.
  if (codec=='iso-8859-1' || codec=='latin1') return latin1.decode(bytes);
  if (!const {'gbk','gb2312','cp936','windows-936'}.contains(codec)) {
    try { return utf8.decode(bytes); } on FormatException {
      if (codec!=null) throw const FormatException('未识别的节目单编码');
    }
  }
  if (mappings.lengthInBytes!=126*190*2) throw const FormatException('缺少 GBK 字符映射');
  final output=Uint16List(bytes.length);
  var n=0;
  for (var i=0;i<bytes.length;i++) {
    final lead=bytes[i];
    if (lead<=0x7f) {
      output[n++]=lead;
      continue;
    }
    if (lead==0x80) {
      output[n++]=0x20ac;
      continue;
    }
    if (lead==0xff || ++i>=bytes.length) throw const FormatException('GBK 字符不完整');
    final trail=bytes[i];
    if (trail<0x40 || trail==0x7f || trail>0xfe) throw const FormatException('GBK 字符无效');
    final column=trail-0x40-(trail>0x7f?1:0);
    final unit=mappings.getUint16(((lead-0x81)*190+column)*2,Endian.little);
    if (unit==0) throw const FormatException('GBK 字符未定义');
    output[n++]=unit;
  }
  return String.fromCharCodes(output,0,n);
}
