part of '../astra_contracts.dart';

/// Interoperable room references. Only p/r determine the destination.
/// Imported addresses, artwork, cookies and playback fields are never used.
abstract final class RoomShare {
  static String _label(String value,int length) {
    if(value.contains('://')) return '';
    return String.fromCharCodes(value.runes.take(length))
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),' ').trim();
  }

  static String encode(Room room) {
    if(!RelatedChange.supports(room.id)) return '';
    final data=<String,String>{
      'm':'pure_live','p':room.id.source,'r':room.id.value,
      'ti':_label(room.title,120),'n':_label(room.name,64),
      'l':room.id.publicPage?.toString()??'','c':'','a':'',
    };
    final out=BytesBuilder()..addByte(0x80+data.length);
    void put(String field) {
      final bytes=utf8.encode(field);
      final n=bytes.length;
      if(n<32) {
        out.addByte(0xa0+n);
      } else if(n<=255) {
        out.add([0xd9,n]);
      } else {
        out.add([0xda,n>>8,n&255]);
      }
      out.add(bytes);
    }
    for(final pair in data.entries) { put(pair.key);put(pair.value); }
    return base64Url.encode(out.takeBytes()).replaceAll('=','');
  }

  static final _tokens=RegExp(r'[a-zA-Z0-9_+/-]{24,8192}={0,2}');
  static Iterable<(String,Room)> parse(String text) sync* {
    if(text.length<24 || text.length>16384) return;
    final found=<RoomId>{};
    for(final match in _tokens.allMatches(text).take(64)) {
      final code=match[0]!;
      final room=decode(code);
      if(room!=null && found.add(room.id)) yield (code,room);
    }
  }

  static Room? decode(String code) {
    if(code.length<24 || code.length>8192) return null;
    try {
      final payload=base64Url.decode(base64Url.normalize(code));
      final reader=_RoomPacket(ByteData.sublistView(payload));
      final root=reader.value(0);
      if(!reader.done || root is! Map<String,Object?> || root['m']!='pure_live') return null;
      final raw=root['r'],platform=root['p'];
      if(platform is! String || (raw is! int && raw is! String)) return null;
      final id=RoomId(platform,raw.toString());
      if(!RelatedChange.supports(id)) return null;
      final name=_label(root['n'] is String?root['n'] as String:'',120);
      final title=_label(root['ti'] is String?root['ti'] as String:'',240);
      return Room(id,name:name.isEmpty?id.value:name,title:title);
    } on FormatException { return null; }
  }
}

class _RoomPacket {
  _RoomPacket(this.data);
  final ByteData data;
  int cursor=0;
  bool get done=>cursor==data.lengthInBytes;
  int _take(int n) {
    if(n<0 || n>data.lengthInBytes-cursor) throw const FormatException();
    final start=cursor;
    cursor+=n;
    return start;
  }
  int get _byte=>data.getUint8(_take(1));
  int get _short=>data.getUint16(_take(2));
  int get _long=>data.getUint32(_take(4));
  String _word(int size) {
    final start=_take(size);
    return utf8.decode(Uint8List.sublistView(data,start,cursor));
  }
  Json _fields(int count,int depth) {
    if(count>64 || depth>=4) throw const FormatException();
    final result=<String,Object?>{};
    for(int i=0;i<count;i++) {
      final key=value(depth+1);
      if(key is! String || result.containsKey(key)) throw const FormatException();
      result[key]=value(depth+1);
    }
    return result;
  }
  Object? value(int depth) {
    final tag=_byte;
    return switch(tag) {
      <=0x7f=>tag,
      <=0x8f=>_fields(tag&15,depth),
      >=0xa0 && <=0xbf=>_word(tag&31),
      0xc0=>null,0xc2=>false,0xc3=>true,
      0xca=>data.getFloat32(_take(4)),0xcb=>data.getFloat64(_take(8)),
      0xcc=>_byte,0xcd=>_short,0xce=>_long,0xcf=>data.getUint64(_take(8)),
      0xd0=>data.getInt8(_take(1)),0xd1=>data.getInt16(_take(2)),
      0xd2=>data.getInt32(_take(4)),0xd3=>data.getInt64(_take(8)),
      0xd9=>_word(_byte),0xda=>_word(_short),0xdb=>_word(_long),
      0xde=>_fields(_short,depth),0xdf=>_fields(_long,depth),
      >=0xe0=>tag-256,
      _=>throw const FormatException(),
    };
  }
}
