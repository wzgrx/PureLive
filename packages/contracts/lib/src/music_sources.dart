part of '../astra_contracts.dart';

enum MusicService {
  neteasePlaylist('网易云歌单',true),
  kugouPlaylist('酷狗歌单',true),
  tencentPlaylist('QQ 音乐歌单',true),
  rangotecLyric('Rangotec 歌词',false),
  lrcCxLyric('LRC.cx 歌词',false),
  neteaseLyric('网易云歌词',false);
  const MusicService(this.label,this.playlists);
  final String label;
  final bool playlists;

  static Uri? address(Object? raw) {
    if (raw is! String || raw.length>320) return null;
    final value=Uri.tryParse(raw.trim());
    if (value==null || value.scheme!='https' || value.host.isEmpty ||
        value.userInfo.isNotEmpty || value.hasQuery || value.hasFragment) return null;
    return value.replace(path:value.path.replaceFirst(RegExp(r'/+$'),'')+'/');
  }

  Uri? endpoint(Library library) {
    final data=library.preference('musicThirdPartyEndpoints');
    return address(data is Map?data[name]:null);
  }

  void configure(Library library,Uri? endpoint) {
    library.setPreference('musicThirdPartyEndpoints',{
      for (final service in values)
        if (service!=this && service.endpoint(library)!=null) service.name:service.endpoint(library).toString(),
      if (endpoint!=null) name:endpoint.toString(),
    });
  }
}

final class PlaylistRef {
  const PlaylistRef._(this.source,this.id);
  final MusicService source;
  final String id;
  static final _numeric=RegExp(r'^[1-9]\d{0,19}$');
  static final _kugou=RegExp(r'^(?:gcid_[a-z0-9]{1,80}|collection_\d{1,20}_\d{1,20}_\d{1,20}_\d{1,20})$',caseSensitive:false);

  /// Parse the shared text locally. Never fetch a URL supplied via clipboard.
  static PlaylistRef? parse(String text,{MusicService? fallback}) {
    text=text.trim();
    if (text.length>1024) return null;
    PlaylistRef? ref(MusicService? site,String? id) {
      if (site==null || !site.playlists || id==null || !(_numeric.hasMatch(id) ||
          site==MusicService.kugouPlaylist && _kugou.hasMatch(id))) return null;
      return PlaylistRef._(site,id);
    }
    if (_numeric.hasMatch(text)) return ref(fallback,text);
    if (_kugou.hasMatch(text)) return ref(MusicService.kugouPlaylist,text);
    final code=RegExp(r'^(netease|kugou|tencent)\s*:\s*(\w+)$').firstMatch(text);
    if (code!=null) return ref(MusicService.values.byName(code[1]!+'Playlist'),code[2]);
    final link=RegExp(r'https?://[^\s，。；】）]+',caseSensitive:false).firstMatch(text)?[0];
    if (link==null) return null;
    final url=Uri.tryParse(link);
    if (url==null || url.userInfo.isNotEmpty || url.hasPort) return null;
    bool host(String name)=>url.host==name || url.host.endsWith('.'+name);
    // Hash routes are common in shared NetEase links. Only the playlist
    // route owns its ID. Reject ambiguous IDs, song detail pages and partial
    // numeric prefixes instead of showing a different list for confirmation.
    final hash=url.fragment;
    final route=hash.startsWith('/')?Uri.tryParse(hash):null;
    if (route!=null && (route.hasAuthority || route.hasScheme)) return null;
    final ids=<String>{};
    void take(Uri page,String key) {
      ids.addAll(page.queryParametersAll[key]??const <String>[]);
    }
    if (host('music.163.com') || host('y.qq.com')) {
      final netease=host('music.163.com');
      final pattern=RegExp(r'(?:^|/)(?:playlist|songlist)(?:/(\d+))?(?:\.html?)?/?$',caseSensitive:false);
      for (final page in [url,?route]) {
        final path=pattern.firstMatch(page.path);
        if (path!=null) {
          if (path[1]!=null) ids.add(path[1]!);
          take(page,'id');
          if (!netease) take(page,'disstid');
        } else if (!netease && page.path.endsWith('/taoge.html')) {
          take(page,'id');
          take(page,'disstid');
        }
      }
      return ref(netease?MusicService.neteasePlaylist:MusicService.tencentPlaylist,ids.singleOrNull);
    }
    if (host('kugou.com')) {
      for (final page in [url,?route]) {
        for (final segment in page.pathSegments) {
          final id=segment.replaceFirst(RegExp(r'\.html?$'),'');
          if (_kugou.hasMatch(id)) ids.add(id);
        }
        for (final group in page.queryParametersAll.values) {
          ids.addAll(group.where(_kugou.hasMatch));
        }
      }
      return ref(MusicService.kugouPlaylist,ids.singleOrNull);
    }
    return null;
  }
}

typedef ExternalSong=({String name,String artist,int seconds});
typedef LyricOption=({String title,String artist,String text});
