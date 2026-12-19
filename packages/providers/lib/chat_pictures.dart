part of 'astra_providers.dart';

/// Convert inclusive Unicode scalar ranges from IRC to UTF-16 offsets once.
/// Never substitute all occurrences of a word just because one is an emote.
List<ChatEmote> _ircPictures(String text,String? tag) {
  if (tag == null || tag.isEmpty || tag.length > 8192 || text.length > 8192) return const [];
  final offsets = <int>[0];
  for (final scalar in text.runes) {
    offsets.add(offsets.last + (scalar > 65535 ? 2 : 1));
  }
  final ranges=<int,ChatEmote>{};
  for (final icon in tag.split('/').take(32)) {
    final at = icon.indexOf(':');
    if (at < 1) continue;
    final id = icon.substring(0,at);
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(id)) continue;
    final url = Uri.https('static-cdn.jtvnw.net','/emoticons/v2/$id/default/dark/2.0');
    for (final indices in icon.substring(at+1).split(',')) {
      final pair = indices.split('-');
      if (pair.length != 2) continue;
      final a = int.tryParse(pair[0],radix:10), b = int.tryParse(pair[1],radix:10);
      if (a == null || b == null || a < 0 || a > b || b >= offsets.length-1 || b-a > 95) continue;
      ranges.putIfAbsent(a,()=>ChatEmote(offsets[a],offsets[b+1],url));
    }
  }
  // Apply the display limit after deduplicating positions. Repeating the
  // same range must not crowd out a later, separately marked occurrence.
  final ordered=ranges.values.toList()..sort((x,y)=>x.start.compareTo(y.start));
  final result=<ChatEmote>[];
  for (final image in ordered) {
    if (result.isNotEmpty && image.start<result.last.end) continue;
    result.add(image);
    if (result.length==24) break;
  }
  return result;
}

Uri? _chatImage(Object? value,List<String> domains) {
  final url = _webUrl(value);
  if (url == null || url.userInfo.isNotEmpty || url.hasPort || url.toString().length > 2048 ||
      !domains.any((d) => url.host == d || url.host.endsWith('.' + d))) return null;
  return url.replace(scheme:'https');
}

class _RoomPictures {
  _RoomPictures(this.table);
  final Map<String,Uri> table;
  late final RegExp codes = RegExp((table.keys.toList()..sort((a,b) => b.length.compareTo(a.length)))
    .map(RegExp.escape).join('|'));
  List<ChatEmote> find(String text) {
    if (table.isEmpty || text.isEmpty || text.length > 8192) return const [];
    return [for (final hit in codes.allMatches(text).take(24))
      ChatEmote(hit.start,hit.end,table[hit[0]]!)];
  }
}

Future<_RoomPictures> _signatureIcons(Soop source,String id) async {
  final table = <String,Uri>{};
  try {
    final raw = await source.http.read(Uri.https(Soop.api,'/api/signature_emoticon_api.php'),
        headers:source.headers,form:{'work':'list','v':'tier','szBjId':id},maxBytes:524288)
        .timeout(const Duration(seconds:3));
    final info = _map(_looseJson(raw));
    final base = _str(info['img_path']);
    if (_number(info['result']) == 1 && base.isNotEmpty) {
      final data = info['data'];
      final groups = data is Map ? data.values : [data];
      for (final entry in groups.expand((v) => _rows(v)).take(512)) {
        final code = _str(entry['title']), name = _str(entry['mobile_img']);
        if (code.isEmpty || code.length > 64 || name.isEmpty) continue;
        final uri = _chatImage(base + name,const ['sooplive.com','afreecatv.com','sooplive.co.kr']);
        if (uri != null) table.putIfAbsent(code,() => uri);
      }
    }
  } catch (_) {
    // Optional room artwork has no effect on the media grant or chat stream.
  }
  return _RoomPictures(table);
}

List<ChatEmote> _chzzkPictures(String text,Object? raw) {
  if (raw is! Map || text.length > 8192) return const [];
  return [for (final hit in RegExp(r'\{:([^{}:\s]{1,90}):\}').allMatches(text).take(24))
    if (_chatImage(raw[hit[1]],const ['pstatic.net','naver.com','navercorp.com']) case final url?)
      ChatEmote(hit.start,hit.end,url)];
}

List<ChatEmote> _biliPictures(String text,Object? style,Json meta) {
  const domains = ['hdslb.com','biliimg.com','bilibili.com'];
  if (style is List && style.length > 13 && style[12] == 1) {
    final uri = _chatImage(_map(style[13])['url'],domains);
    if (uri != null) return [ChatEmote(0,text.length,uri)];
  }
  final extra = _map(_looseJson(meta['extra']));
  final icons = _map(extra['emots']);
  if (icons.isEmpty) return const [];
  return _RoomPictures({
    for (final e in icons.entries.take(64))
      if (e.key.isNotEmpty && e.key.length <= 64 && text.contains(e.key))
        if (_chatImage(_map(e.value)['url'],domains) case final url?) e.key:url,
  }).find(text);
}
