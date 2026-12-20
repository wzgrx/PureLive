part of 'astra_providers.dart';

/// Only the explicitly selected service receives the public list ID or
/// the song being looked up. Browsing a collection never contacts a mirror.
final class _MusicSources {
  _MusicSources(Transport web,Uri url):_web=web is AccountContext?web.anonymous:web,
      _base=MusicService.address(url.toString())??(throw const Failure(Problem.malformed,'音乐服务地址无效'));
  final Transport _web;
  final Uri _base;
  Future<String> _get(String route,Map<String,String> query) =>
      _web.read(_base.resolve(route).replace(queryParameters:query),
        maxBytes:route.contains('playlist') || route.endsWith('songList')?6291456:524288)
        .timeout(const Duration(seconds:12));
  Future<Json> _fetch(String route,Map<String,String> query) async =>
      _map(jsonDecode(await _get(route,query)));
  String _short(Object? raw)=>String.fromCharCodes(_str(raw).trim().runes.take(128));
  String _artists(Object? list)=>_rows(list).take(6).map((e)=>_short(e['name'])).where((e)=>e.isNotEmpty).join('、');

  Future<List<ExternalSong>> playlist(PlaylistRef ref) async {
    var id=ref.id;
    final result=<ExternalSong>{};
    void insert(Object? raw,String artist,int seconds) {
      final name=_short(raw);
      if (name.isEmpty || result.length>=1000) return;
      result.add((name:name,artist:_short(artist),seconds:seconds>0 && seconds<604800?seconds:0));
    }
    switch(ref.source) {
      case MusicService.neteasePlaylist:
        final data=await _fetch('playlist/track/all',{'id':id});
        if (_number(data['code'])==200) {
          for (final row in _rows(data['songs']).take(1000)) {
            insert(row['name'],_artists(row['ar']),_number(row['dt'])~/1000);
          }
        }
      case MusicService.tencentPlaylist:
        final data=await _fetch('music/tencent/songList',{'disstid':id});
        if (_number(data['errno'])==0) {
          for (final row in _rows(_map(data['data'])['songlist']).take(1000)) {
            insert(row['songname'],_artists(row['singer']),_number(row['interval']));
          }
        }
      case MusicService.kugouPlaylist:
        if (id.toLowerCase().startsWith('gcid_')) {
          final page=await _web.read(Uri.https('www.kugou.com','/songlist/'+id+'/'),
              maxBytes:2097152).timeout(const Duration(seconds:10));
          final key=RegExp(r'"list_create_gid"\s*:\s*"([a-zA-Z0-9_]{1,96})"').firstMatch(page)?[1];
          if (key==null) throw const Failure(Problem.unavailable,'请使用歌单编号或完整的酷狗歌单链接');
          id=key;
        }
        const incomplete=Failure(Problem.unavailable,'歌单读取不完整，请重试');
        var received=0,total=0;
        final visited=<String>{};
        for (var page=1;received<1000;page++) {
          if (page>20) throw incomplete;
          final root=await _fetch('playlist/track/all',{'id':id,'pagesize':'300','page':page.toString()});
          if (_number(root['status'])!=1) throw incomplete;
          final data=_map(root['data']);
          final count=_number(data['count']);
          if (count>0) {
            if (total>0 && total!=count) throw incomplete;
            total=count;
          }
          if (data['info'] is! List) throw incomplete;
          final songs=_rows(data['info']).toList();
          if (songs.length!=(data['info'] as List).length) throw incomplete;
          if (songs.isEmpty) {
            if (received<total) throw incomplete;
            break;
          }
          if (songs.length>300 || total>0 && received+songs.length>total) throw incomplete;
          final signature=jsonEncode([for (final song in songs)
            [song['hash'],song['name'],song['timelen']]]);
          final fingerprint=_identity(signature);
          if (!visited.add(fingerprint)) throw incomplete;
          for (final song in songs.take(1000-received)) {
            final label=_short(song['name']);
            final split=label.indexOf(' - ');
            final artists=_artists(song['singerinfo']);
            insert(split<0?label:label.substring(split+3),
                artists.isNotEmpty || split<0?artists:label.substring(0,split),_number(song['timelen'])~/1000);
          }
          // Count source rows before de-duplication, including unavailable tracks.
          received+=songs.length;
          if (total>0?received>=total:songs.length<300) break;
        }
      default: throw const Failure(Problem.malformed,'请选择歌单来源');
    }
    if (result.isEmpty) throw const Failure(Problem.unavailable,'该歌单为空、未公开或服务未返回歌曲');
    return result.toList();
  }

  Future<List<LyricOption>> lyrics(MusicService source,String title,String artist) async {
    final matches=<LyricOption>[];
    title=_short(title);
    artist=_short(artist);
    if (title.isEmpty) return const [];
    void add(Object? raw,{String? name,String? singer}) {
      if (raw is! String || raw.length>262144 || !RegExp(r'\[\d{1,4}:\d{1,2}').hasMatch(raw)) return;
      matches.add((title:name==null || name.isEmpty?title:name,
          artist:singer==null || singer.isEmpty?artist:singer,text:raw));
    }
    final query={'title':title,'artist':artist};
    switch(source) {
      case MusicService.lrcCxLyric: add(await _get('lyrics',query));
      case MusicService.rangotecLyric:
        final rows=(await _fetch('api/anon/lrc',query))['data'];
        for(final row in _rows(rows is List?rows:[rows]).take(6)) {
          add(row['lrc'],name:_short(row['title']),singer:_short(row['artist']));
        }
      case MusicService.neteaseLyric:
        final search=await _fetch('api/search/get/web',{'s':title+' '+artist,'type':'1','limit':'3'});
        for (final song in _rows(_map(search['result'])['songs']).take(3)) {
          final id=_str(song['id']);
          if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) continue;
          final lyric=await _fetch('api/song/lyric',{'id':id,'lv':'1','kv':'1','tv':'-1'});
          add(_map(lyric['lrc'])['lyric'],name:_short(song['name']),singer:_artists(song['artists']));
        }
      default: throw const Failure(Problem.malformed,'请选择歌词来源');
    }
    return matches;
  }
}
