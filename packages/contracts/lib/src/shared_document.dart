part of '../astra_contracts.dart';

/// Supplied by an OS document grant or an explicit desktop file argument.
/// Pasted text and external links cannot construct a local file reader.
final class SharedDocument {
  const SharedDocument(this.name,this.size,this.read,{this.error});
  final String name;
  final int size;
  final String? error;
  final Future<Uint8List> Function(bool Function() active,void Function(int) progress) read;
  static const chunk=1024*1024, capacity=12;
  static const lifetime=Duration(minutes:10);

  static LinkResource? kindOf(String value) {
    final leaf=value.toLowerCase();
    if (const ['.m3u','.m3u8','.txt'].any(leaf.endsWith)) return LinkResource.playlist;
    if (const ['.xml','.gz','.json'].any(leaf.endsWith)) return LinkResource.schedule;
    return null;
  }
  static int maxBytes(LinkResource? kind)=>switch (kind) {
    LinkResource.playlist=>16*chunk,
    LinkResource.schedule=>48*chunk,
    _=>0,
  };
  static bool validName(String value)=>value.isNotEmpty && value.length<=255 &&
      value.trim()==value && !RegExp(r'[/\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(value);
  LinkResource? get kind=>kindOf(name);
  String? get problem {
    if (error!=null) return error;
    if (!validName(name) || kind==null || size<=0) return 'invalid';
    return size>maxBytes(kind)?'tooLarge':null;
  }

  /// Re-importing an older feed named "guide.xml.gz" should also match
  /// its 6.0 name "guide". The displayed filename stays intact.
  static String suggestedName(String name) {
    var stem=name.trim();
    if (kindOf(stem)!=null) {
      final dot=stem.indexOf('.',1);
      if (dot>0) stem=stem.substring(0,dot).trim();
    }
    if (stem.length<=120) return stem;
    final short=StringBuffer();
    for (final rune in stem.runes) {
      if (short.length+(rune>0xffff?2:1)>120) break;
      short.writeCharCode(rune);
    }
    return short.toString().trim();
  }
}
