import 'dart:io';

/// RFC 8216 sections 4.3.2.2 and 4.3.2.5. A range without an offset
/// refers to the preceding media segment in this playlist, not a prior poll.
typedef HlsSlice = ({int start,int length});
typedef HlsObject = ({Uri uri,HlsSlice? range});

abstract final class HlsReferences {
  static bool isDocument(HttpHeaders headers) {
    final mime=headers.contentType?.mimeType.toLowerCase();
    return mime=='text/html' || mime=='application/json' || mime?.contains('mpegurl')==true;
  }

  static const _max=0x7fffffffffffffff;
  static int _number(String value) {
    final n=int.tryParse(value,radix:10);
    if (n==null || n<0 || !RegExp(r'^\d+$').hasMatch(value)) {
      throw const FormatException('分片数字无效');
    }
    return n;
  }

  static HlsObject part(Uri uri,String? value,HlsObject? previous) {
    if (value==null) return (uri:uri,range:null);
    final fields=value.split('@');
    if (fields.length>2) throw const FormatException('分片范围无效');
    final length=_number(fields.first);
    final int start;
    if (fields.length==2) {
      start=_number(fields.last);
    } else {
      final prior=previous?.range;
      if (previous?.uri!=uri || prior==null) {
        throw const FormatException('分片省略偏移时必须接续同一个文件');
      }
      start=prior.start+prior.length;
    }
    if (length==0 || start>_max-length) throw const FormatException('分片范围越界');
    return (uri:uri,range:(start:start,length:length));
  }

  static final _pair=RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^",]+)(?:,|$)');
  static Map<String,String> attributes(String fields) {
    final attrs=<String,String>{};
    var index=0;
    while (index<fields.length) {
      final match=_pair.matchAsPrefix(fields,index);
      if (match==null || attrs.containsKey(match[1])) {
        throw const FormatException('播放清单属性格式错误');
      }
      final raw=match[2]!;
      attrs[match[1]!]=raw.startsWith('"')?raw.substring(1,raw.length-1):raw;
      index=match.end;
    }
    return attrs;
  }

  static String header(HlsSlice slice)=>
      'bytes='+slice.start.toString()+'-'+(slice.start+slice.length-1).toString();

  static final _request=RegExp(r'^bytes=(\d+)-(\d+)$',caseSensitive:false);
  static HlsSlice? requested(String? value) {
    if(value==null) return null;
    final m=_request.firstMatch(value.trim());
    if(m==null) return null;
    final first=int.tryParse(m[1]!),last=int.tryParse(m[2]!);
    if(first==null || last==null || first<0 || last<first || last>=_max) return null;
    return (start:first,length:last-first+1);
  }

  static final _content=RegExp(r'^bytes\s+(\d+)-(\d+)/(\*|\d+)$',caseSensitive:false);
  static bool matches(HlsSlice range,HttpClientResponse response) {
    if(response.statusCode!=206) return false;
    final content=response.headers['content-range'],encoding=response.headers['content-encoding'];
    if(content==null || content.length!=1 || encoding!=null && encoding.length!=1) return false;
    final match=_content.firstMatch(content.single.trim());
    final end=range.start+range.length-1;
    final coding=encoding?.single.trim().toLowerCase();
    return match!=null && int.tryParse(match[1]!)==range.start && int.tryParse(match[2]!)==end &&
        (match[3]=='*' || (int.tryParse(match[3]!)??0)>end) &&
        (response.contentLength<0 || response.contentLength==range.length) &&
        (coding==null || coding=='identity');
  }
}
