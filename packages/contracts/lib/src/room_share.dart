part of '../astra_contracts.dart';

/// External handoffs use a broadcast that was confirmed for this presenter.
/// Keep the original key for follows, local notes and playback history.
extension SharedOccurrence on Room {
  RoomId get shareId {
    if (id.source=='youtube') {
      final video=YouTubeAddress.selected(this);
      if (video.isNotEmpty) return RoomId(id.source,video);
      if (YouTubeAddress.channel.hasMatch(userId)) return RoomId(id.source,userId);
    }
    if (id.source=='bigo' || id.source=='xiaohongshu') return chatRoom;
    return id;
  }
}

/// The public handle may change while an existing follow retains its key.
/// A numeric owner is not itself a replacement handle or a broadcast ID.
abstract final class BigoAddress {
  static final _owner=RegExp(r'^[1-9][0-9]{0,19}$');
  static final _handle=RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}$');
  static const _reserved={'about','download','index','live','login','search','signup'};

  static bool owner(String value)=>_owner.hasMatch(value);
  static bool valid(String value)=>_handle.hasMatch(value) && !_reserved.contains(value.toLowerCase());

  static RoomId current(Room room) {
    final channel=room.facts?.channel??'';
    if (room.id.source!='bigo' || room.lookupHint || !owner(room.userId) ||
        !valid(channel)) return room.id;
    final handle=RoomId('bigo',channel);
    return handle.publicPage==room.link?handle:room.id;
  }
}

/// The spelling of a saved room is part of its address. A redirect
/// supplies the internal number used by playback and chat, not a rename.
abstract final class DouyuAddress {
  static const _hosts={'douyu.com','www.douyu.com','m.douyu.com'};
  static const _reserved={'search','category','categories','directory','directories',
    'game','games','video','videos','user','users','index','topic','topics',
    'downloads','settings','login','signup','room','member','cms','betard',
    'about','home','download','register','passport','account','client','help'};
  static final _number=RegExp(r'^[1-9][0-9]{0,17}$');
  static final _handle=RegExp(r'^[a-zA-Z0-9_-]{1,64}$');
  static bool number(String value)=>_number.hasMatch(value);
  static bool alias(String value) {
    if (!_handle.hasMatch(value) || !RegExp(r'[A-Za-z]').hasMatch(value)) return false;
    final lower=value.toLowerCase();
    return !lower.startsWith('g_') && !_reserved.contains(lower);
  }
  static bool valid(String value)=>number(value) || alias(value);

  static String? parse(Uri uri) {
    if (!_hosts.contains(uri.host) || uri.userInfo.isNotEmpty || uri.hasPort ||
        uri.scheme!='https' && uri.scheme!='http') return null;
    try {
      final parts=uri.pathSegments.where((part)=>part.isNotEmpty).toList();
      final query=uri.queryParametersAll['rid'];
      if (query!=null && (query.length!=1 || !number(query.single))) return null;
      if (parts.isEmpty || parts.length==1 && parts.first=='room' ||
          parts.length==2 && parts.first=='room' && parts.last=='share') return query?.single;
      final id=switch(parts) {
        ['room','share',final value] when number(value)=>value,
        ['room',final value] when number(value)=>value,
        [final value] when valid(value)=>value,
        _=>null,
      };
      return query==null || query.single==id?id:null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

/// A YouTube channel can have several simultaneous programmes in the feed.
/// Follow the verified presenter once. Playback, history, chat and handoff
/// retain the selected video. An existing exact legacy follow always wins.
abstract final class FollowIdentity {
  static RoomId followKey(Library store,Room room) {
    final id=room.id;
    if (id.source!='youtube') return RedLiveLink.followKey(store,room);
    if (store.follows(id) || !YouTubeAddress.video.hasMatch(id.value) ||
        !YouTubeAddress.channel.hasMatch(room.userId)) return id;
    final owner=RoomId('youtube',room.userId);
    final selected=room.broadcastId==id.value && YouTubeAddress.parse(room.link)==id.value &&
        !room.lookupHint && room.status==Broadcast.live;
    final verified=room.facts?.channel==owner.value && room.facts?.anchorId==owner.value;
    // A userId copied from an old export alone is not proof of ownership.
    if (selected || verified && store.follows(owner)) return owner;
    return id;
  }

  static bool followed(Library store,Room room)=>store.follows(followKey(store,room));

  static Room? target(Library store,Room room,RoomId key,{Map<RoomId,Room>? saved}) {
    if (room.id==key) return room;
    if (store.follows(key)) {
      return saved==null?store.favorites.where((r)=>r.id==key).firstOrNull:saved[key];
    }
    if (key.source!='youtube' || key.value!=room.userId || key!=followKey(store,room)) return null;
    return Room(key,name:room.name,title:room.title,group:room.group,areaId:room.areaId,
        userId:room.userId,publicHandle:room.publicHandle,broadcastId:room.broadcastId,
        status:room.status,started:room.started,link:room.link,listingNotice:room.listingNotice,
        avatar:room.avatar,cover:room.cover,online:room.online,popularity:room.popularity,facts:room.facts);
  }
}

/// A channel is durable; a watch link pins one particular programme.
/// Never use a query string, title or thumbnail as a channel identity.
abstract final class YouTubeAddress {
  static final video=RegExp(r'^[a-zA-Z0-9_-]{11}$');
  static final channel=RegExp(r'^UC[a-zA-Z0-9_-]{20,30}$');
  static final _handle=RegExp(r'^@[a-zA-Z0-9_.-]{1,60}$');
  static final _legacy=RegExp(r'^(?:c|user)/[a-zA-Z0-9_.-]{1,100}$');

  static bool valid(String value)=>video.hasMatch(value) || channel.hasMatch(value) ||
      _handle.hasMatch(value) || _legacy.hasMatch(value) && !const {'.','..'}.contains(value.split('/').last);

  static Uri? page(String value) {
    if (!valid(value)) return null;
    const host='www.youtube.com';
    if (video.hasMatch(value)) return Uri.https(host,'/watch',{'v':value});
    final path=channel.hasMatch(value)?'channel/'+value:value;
    return Uri.https(host,'/'+path+'/live');
  }

  static String? parse(Uri? url) {
    if (url==null || !const {'https','http'}.contains(url.scheme) ||
        url.hasFragment || url.hasPort || url.userInfo.isNotEmpty) return null;
    final host=url.host;
    if (host!='youtu.be' && host!='youtube.com' && !host.endsWith('.youtube.com') &&
        host!='youtube-nocookie.com' && !host.endsWith('.youtube-nocookie.com')) return null;
    try {
      final parts=url.pathSegments.where((s)=>s.isNotEmpty).toList();
      if (parts.isEmpty || parts.any((s)=>s=='.' || s=='..' || s.contains('/'))) return null;
      String? parameter(String key)=>url.queryParametersAll[key]?.singleOrNull;
      String? asVideo(String? value)=>value!=null && video.hasMatch(value)?value:null;
      if (host=='youtu.be') return parts.length==1?asVideo(parts.single):null;
      if (parts.length==1 && parts.first=='watch') return asVideo(parameter('v'));
      if (parts.length==2 && parts.first=='embed' && parts.last=='live_stream') {
        final target=parameter('channel');
        return target!=null && channel.hasMatch(target)?target:null;
      }
      if (parts.length==2 && const {'embed','v','live'}.contains(parts.first)) return asVideo(parts.last);
      if (parts.last=='live') parts.removeLast();
      if (parts.length==1 && _handle.hasMatch(parts.single)) return parts.single;
      if (parts.length!=2) return null;
      if (parts.first=='channel') return channel.hasMatch(parts.last)?parts.last:null;
      final legacy=parts.join('/');
      return _legacy.hasMatch(legacy)?legacy:null;
    } on FormatException {return null;}
      on ArgumentError {return null;}
  }

  static String selected(Room room) {
    if (room.id.source!='youtube') return '';
    if (video.hasMatch(room.broadcastId)) return room.broadcastId;
    final linked=parse(room.link);
    if (linked!=null) {
      if (video.hasMatch(linked)) return linked;
      if (channel.hasMatch(linked) && linked==room.userId) return '';
    }
    return video.hasMatch(room.id.value)?room.id.value:'';
  }
}

/// Explicit sharing and opening the official web page are separate from
/// automatic system surfaces such as lock screen metadata and shortcuts.
extension SharedPage on RoomId {
  Uri? get sharePage {
    // Huya's live page uses the public room number. Never forward the
    // transport URL, the presenter ID or a playback query to a browser.
    if (source=='huya' && RegExp(r'^[1-9]\d{0,17}$').hasMatch(value)) {
      return Uri.https('www.huya.com','/'+value);
    }
    if (source=='cc' && RegExp(r'^[1-9]\d{0,15}$').hasMatch(value)) {
      return Uri.https('cc.163.com','/'+value+'/');
    }
    if (source!='xiaohongshu') return publicPage;
    return RedLiveLink.page(value);
  }
}

/// A LIVE share contains a broadcast ID. It is not a username, even when
/// the number would also pass the username syntax check. Temporary show
/// keys are resolved to a public channel before saving or playing a room.
abstract final class TikTokLiveLink {
  static const _hosts={'tiktok.com','m.tiktok.com','www.tiktok.com'};
  static final _username=RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}$');
  static final _show=RegExp(r'^[1-9]\d{14,24}$');
  static final _code=RegExp(r'^[a-zA-Z0-9_-]{1,128}$');
  static bool username(String text)=>_username.hasMatch(text) && !text.endsWith('.');
  // TikTok's user ID and live room ID have different domains. In
  // particular an old account can have only three decimal digits.
  static final _owner=RegExp(r'^[1-9]\d{0,24}$');
  static String owner(Object? raw) {
    if (raw is! String && raw is! int) return '';
    final value=raw.toString().trim();
    return _owner.hasMatch(value)?value:'';
  }

  static String number(Object? raw) {
    if (raw is! String && raw is! int) return '';
    final value=raw.toString().trim();
    return _show.hasMatch(value)?value:'';
  }
  static bool broadcast(String key)=>key.startsWith('show-') && _show.hasMatch(key.substring(5));

  /// Build the browser fallback from the same validated public route as
  /// the catalogue. A literal dot inside the tag is part of its name.
  static Uri? directory(String category) {
    if (category.isEmpty) return Uri.https('www.tiktok.com','/live');
    final address=DirectoryArea('tiktok',category);
    if (!address.valid || category!=category.trim() || address.code!=address.code.trim()) return null;
    return Uri.https('www.tiktok.com','/live/category/'+address.route.replaceFirst('.','/'));
  }

  static List<String> _parts(Uri uri) {
    if (uri.hasPort || uri.userInfo.isNotEmpty || uri.hasFragment ||
        !const {'https','http'}.contains(uri.scheme) || uri.toString().length>4096) return const [];
    try {
      final path=uri.pathSegments.toList();
      if (path.isNotEmpty && path.last.isEmpty) path.removeLast();
      return path;
    } on FormatException {
      return const [];
    }
  }

  static bool short(Uri uri) {
    if (!const {'vm.tiktok.com','vt.tiktok.com'}.contains(uri.host) && !_hosts.contains(uri.host)) return false;
    final parts=_parts(uri);
    if (parts.isEmpty || !_code.hasMatch(parts.last)) return false;
    return _hosts.contains(uri.host)?parts.length==2 && parts.first=='t':parts.length==1;
  }

  static String? parse(Uri uri) {
    if (!_hosts.contains(uri.host)) return null;
    final path=_parts(uri);
    if (path.length==3 && path[0].toLowerCase()=='share' && path[1].toLowerCase()=='live' &&
        _show.hasMatch(path[2])) return 'show-'+path[2];
    if (path.isEmpty || !path[0].startsWith('@') || path.length>2 ||
        path.length==2 && path[1].toLowerCase()!='live') return null;
    final slug=path.first.substring(1).toLowerCase();
    return username(slug)?slug:null;
  }
}

/// The public short number, presenter and individual show have distinct
/// namespaces. Reconstruct an official page from validated path components.
/// The user's input may include a port, query or fragment. None is forwarded.
abstract final class LiveMeLink {
  static final longId=RegExp(r'^[1-9]\d{12,23}$');
  static final shortId=RegExp(r'^[1-9]\d{4,11}$');
  static final _locale=RegExp(r'^[a-z]{2}(?:-[a-z]{2,4}|_[a-z]{2})?$');
  static ({String key,Uri page})? parse(Uri? uri,{bool published=false}) {
    if (uri==null || uri.scheme!='https' && uri.scheme!='http' ||
        uri.userInfo.isNotEmpty || published && (uri.hasPort || uri.scheme!='https') ||
        !const {'liveme.com','www.liveme.com'}.contains(uri.host) || uri.path.length>160) return null;
    try {
      final parts=[for (final part in uri.pathSegments) if (part.isNotEmpty) part.toLowerCase()];
      final language=parts.isNotEmpty && _locale.hasMatch(parts.first)?parts.removeAt(0):null;
      if (!published) {
        for (var i=0;i<parts.length;i++) {
          parts[i]=parts[i].trim();
        }
      }
      final key=switch (parts) {
        ['livehot','streaming',final code] when shortId.hasMatch(code)=>code,
        ['u',final uid] when longId.hasMatch(uid)=>'u-'+uid,
        ['v',final vid] || ['m','v',final vid,'index.html'] when longId.hasMatch(vid)=>'v-'+vid,
        _=>null,
      };
      if (key==null) return null;
      final path=[if (language!=null) language,...parts].join('/');
      return (key:key,page:Uri.https(uri.host,'/'+path));
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  static ({String key,Uri page})? target(Uri from,String raw) {
    if (raw.isEmpty || raw.length>4096) return null;
    final path=raw.split(RegExp(r'[?#]')).first;
    if (path.isEmpty || RegExp(r'[%\\\x00-\x20\x7f]').hasMatch(path) ||
        path.split('/').any((s)=>s=='.' || s=='..')) return null;
    try {
      return parse(from.resolve(raw),published:true);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

/// A shared page can name a presenter, a single broadcast, or a public
/// landing page whose canonical target is known only to the site.
abstract final class KilaLink {
  static const _rooms={'live.kilakila.cn','www.hongdoufm.com'};
  static final _id=RegExp(r'^[1-9]\d{0,31}$');
  static final _opaque=RegExp(r'^[a-zA-Z0-9_+/\-]{22,4096}={0,2}$');
  // Uri normalizes escaped unreserved letters and dot segments. A
  // canonical room prefix must be literal before that transformation.
  // An escaped dynamic ID and ordinary query parameters are still valid.
  static bool validRouteSpelling(Uri target,String raw) {
    if (!_rooms.contains(target.host) && target.host!='live.hongrenshuo.com.cn') return true;
    final value=raw.split(RegExp(r'[?#]')).first;
    final path=value.replaceFirst(RegExp(r'^(?:[a-zA-Z][a-zA-Z0-9+.-]*:)?//[^/]*'),'');
    if (path.isEmpty) return true;
    final parts=path.split('/');
    for (final piece in parts.indexed) {
      final segment=piece.$2;
      if (segment=='.' || segment=='..' ||
          segment.contains('%') && (piece.$1!=parts.length-1 ||
          target.path.startsWith('/PcLive/') ||
          RegExp(r'^(?:%2[eE]|\.){1,2}$').hasMatch(segment))) return false;
    }
    return true;
  }
  static ({String? code,bool hosted})? parse(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort || uri.hasFragment ||
        uri.toString().length>8192 || !const {'http','https'}.contains(uri.scheme)) return null;
    final profile=uri.host=='live.hongrenshuo.com.cn' && uri.scheme=='https';
    if (!profile && !_rooms.contains(uri.host)) return null;
    try {
      final q=uri.queryParametersAll;
      if (q.values.any((v)=>v.length!=1)) return null;
      final parts=uri.pathSegments;
      String? token;
      var author=false;
      if (profile) {
        if (parts case ['index','roomuser','uid',final who]) {
          token=who;
          author=true;
        } else {
          return null;
        }
      } else if (parts case ['zhubo',final who]) {
        if (uri.hasQuery) return null;
        token=who;
        author=true;
      } else if (parts case ['room',final show]) {
        token=show;
      } else if (uri.path=='/PcLive/index/detail' || uri.path=='/PcLive/index/detail/' ||
          uri.path=='/' || uri.path.isEmpty) {
        if (q.containsKey('uid') || q.containsKey('id') && q.containsKey('roomId')) return null;
        if (q.containsKey('_specific_parameter')) {
          // External share sheets can append tracking fields. They cannot
          // supply another room identity or replace the hosted reference.
          if (!uri.path.startsWith('/PcLive/') || q.length>16 ||
              q.containsKey('id') || q.containsKey('roomId') || q.containsKey('sign')) return null;
          final value=q['_specific_parameter']!.single;
          return _opaque.hasMatch(value)?(code:null,hosted:true):null;
        }
        final show=q['roomId']?.singleOrNull??q['id']?.singleOrNull;
        return show!=null && _id.hasMatch(show)?(code:'show-'+show,hosted:false):null;
      }
      if (token==null || q.containsKey('id') || q.containsKey('uid') ||
          q.containsKey('roomId') || q.containsKey('_specific_parameter')) return null;
      if (_id.hasMatch(token)) return (code:author?token:'show-'+token,hosted:false);
      return _opaque.hasMatch(token) && !_digitsOnly.hasMatch(token) && !token.contains('/')
          ?(code:null,hosted:true):null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
  static final _digitsOnly=RegExp(r'^\d+$');
}

/// Explicit recovery of a public share whose first, static response did
/// not identify the room. Never use this for arbitrary URLs, ordinary
/// keywords, background imports or a rejected account or paid stream.
final class PublicSharePage {
  const PublicSharePage._(this.site,this.uri);
  final String site;
  final Uri uri;

  static PublicSharePage? from(Uri? uri) {
    if (uri==null) return null;
    if (KilaLink.parse(uri)?.hosted==true) {
      return PublicSharePage._('kilakila',uri.replace(scheme:'https'));
    }
    final video=LiveMeLink.parse(uri);
    if (video!=null && video.key.startsWith('v-')) return PublicSharePage._('liveme',video.page);
    return null;
  }

  bool permits(Uri? address) {
    if (address==null || address.scheme!='https' || address.userInfo.isNotEmpty ||
        address.hasPort || address.hasFragment) return false;
    if (site=='kilakila') return KilaLink.parse(address)!=null;
    final next=LiveMeLink.parse(address,published:true);
    if (next==null) return false;
    // A move between desktop, localized and mobile versions must keep
    // the original video. An account/short URL is only a candidate.
    return !next.key.startsWith('v-') || next.key==LiveMeLink.parse(uri)?.key;
  }

  /// A final URL is useful only if it names a room or presenter directly.
  /// A still-opaque page may instead publish its destination after loading.
  Uri? destination(Uri? address) {
    if (address==null || !permits(address)) return null;
    if (site=='kilakila') {
      final id=KilaLink.parse(address)?.code;
      return id==null?null:RoomId(site,id).publicPage;
    }
    final page=LiveMeLink.parse(address,published:true);
    return page==null || page.key.startsWith('v-')?null:page.page;
  }
}

/// A Weibo public link identifies a broadcast, never the presenter's
/// permanent profile. The media centre uses a query instead of a path.
abstract final class WeiboLink {
  static final _code=RegExp(r'^\d{3,8}:[a-zA-Z0-9]{16,48}$');
  static bool valid(String code)=>_code.hasMatch(code);
  static bool _ordinary(Uri url)=>const {'http','https'}.contains(url.scheme) &&
      url.userInfo.isEmpty && !url.hasPort && url.toString().length<=4096;
  static Uri? short(Uri url) {
    if (url.host!='t.cn' || !_ordinary(url)) return null;
    final code=RegExp(r'^/([0-9a-zA-Z]{4,16})/?$').firstMatch(url.path)?[1];
    return code==null?null:Uri.https('t.cn','/'+code);
  }

  static String? parse(Uri url) {
    if (!_ordinary(url)) return null;
    try {
      String? key;
      if (url.host=='live.media.weibo.com' && url.path=='/live/show') {
        key=url.queryParametersAll['id']?.singleOrNull;
      } else if (const {'weibo.com','www.weibo.com','m.weibo.cn'}.contains(url.host)) {
        final path=url.pathSegments;
        if (path.length!=5 && !(path.length==6 && path.last.isEmpty)) return null;
        if (path[0]!='l' || path[1]!='wblive' || (path[2]!='m' && path[2]!='p') || path[3]!='show') return null;
        key=path[4];
      }
      return key!=null && valid(key)?key:null;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
  }
}

/// A Twitch player can also embed an archive. Only a single, explicit
/// channel in a live embed or a channel page identifies a live room.
abstract final class TwitchLink {
  static final _name=RegExp(r'^[a-zA-Z0-9_]{1,25}$');
  static const _pages={'directory','downloads','settings','subscriptions','turbo',
    'inventory','videos','search','login','signup','jobs','p','store','wallet',
    'friends','drops','prime','following','messages','moderator','payments',
    'popout','about','help','account','logout','browse','products','clips'};
  static bool valid(String name)=>_name.hasMatch(name) && !_pages.contains(name.toLowerCase());

  static String? parse(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort || !const {'http','https'}.contains(uri.scheme)) return null;
    try {
      final String name;
      if (uri.host=='player.twitch.tv') {
        final query=uri.queryParametersAll;
        final channels=query['channel'];
        if (channels==null || channels.length!=1 || query.containsKey('video') ||
            query.containsKey('collection')) return null;
        name=channels.single;
      } else {
        if (!const {'twitch.tv','www.twitch.tv','m.twitch.tv','go.twitch.tv'}.contains(uri.host)) return null;
        final parts=uri.pathSegments;
        if (parts.isEmpty) return null;
        if (parts.first.toLowerCase()=='popout') {
          if (parts.length<3 || parts[2].toLowerCase()!='chat') return null;
          name=parts[1];
        } else {
          name=parts.first;
        }
      }
      return valid(name)?name.toLowerCase():null;
    } on FormatException {
      return null;
    }
  }
}

/// SOOP station links and app shares point at the presenter. Old AfreecaTV
/// links still occur in search results. Never treat a player or VOD route,
/// a broadcast number or an embedded redirect as the presenter.
abstract final class SoopLink {
  static final _name=RegExp(r'^[a-zA-Z0-9_-]{1,32}$');
  static const _pages={'live','vod','main','my','all','player','station',
    'search','login','logout','signup','settings','help','about','category',
    'directory','index','videos','download','account','notice','event'};
  static final _host=RegExp(r'^(?:(?:www|play|ch|bj|m)\.)?(?:sooplive\.com|sooplive\.co\.kr|afreecatv\.com)$');
  static bool valid(String name)=>_name.hasMatch(name) && !_pages.contains(name.toLowerCase());

  static String? parse(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort) return null;
    try {
      final String name;
      if (uri.scheme=='sooplive') {
        if (uri.host!='player' || uri.path.toLowerCase()!='/live' ||
            uri.hasFragment || uri.toString().length>8192) return null;
        final ids=uri.queryParametersAll['user_id'];
        if (ids==null || ids.length!=1) return null;
        name=ids.single;
      } else {
        if (!const {'http','https'}.contains(uri.scheme) || !_host.hasMatch(uri.host)) return null;
        final parts=uri.pathSegments;
        if (parts.isEmpty) return null;
        if (parts.first.toLowerCase()=='station') {
          if (parts.length<2) return null;
          name=parts[1];
        } else {
          name=parts.first;
        }
      }
      return valid(name)?name.toLowerCase():null;
    } on FormatException {
      return null;
    }
  }
}

abstract final class RedLiveLink {
  static final _number=RegExp(r'^[1-9][0-9]{0,19}$');
  static final _presenter=RegExp(r'^[a-f0-9]{24}$',caseSensitive:false);
  static final _web=RegExp(r'^/livestream/(?:dynpath[a-zA-Z0-9]{8}/)?([1-9][0-9]{0,19})(?:/[a-zA-Z0-9_-]{1,64})?/?$');
  static final _hina=RegExp(r'^/hina/livestream/([1-9][0-9]{0,19})(?:/[a-zA-Z0-9_-]{1,64})?/?$');

  static bool valid(String number)=>_number.hasMatch(number);
  static String presenter(String value)=>_presenter.hasMatch(value)?value.toLowerCase():'';

  /// A portable pair is only a hint until both the original presenter and
  /// the replacement page have been checked. Never infer one from a name.
  static String candidate(RoomId original,String user,String number)=>
      original.source=='xiaohongshu' && valid(original.value) && valid(number) &&
      original.value!=number && presenter(user).isNotEmpty?number:'';
  static String successor(Room room)=>candidate(room.id,room.userId,room.broadcastId);

  static Json reference(Room room) {
    if (room.id.source!='xiaohongshu' || !valid(room.id.value)) return const {};
    final host=presenter(room.userId);
    final next=successor(room);
    return {
      if (host.isNotEmpty) 'userId':host,
      if (next.isNotEmpty) 'broadcastId':next,
    };
  }

  /// This lookup is for follow controls only. The rest of the library keeps
  /// exact keys for refresh guards, labels, history and automatic actions.
  static RoomId followKey(Library store,Room room) {
    if (room.id.source!='xiaohongshu' || store.follows(room.id)) return room.id;
    final saved=store is RedFollowSource
        ?(store as RedFollowSource).redFollow(room)
        :RedFollowIndex(store.favorites).match(room);
    return saved?.id??room.id;
  }
  static bool followed(Library store,Room room)=>store.follows(followKey(store,room));
  static Uri? page(String number)=>valid(number)?Uri.https('www.xiaohongshu.com','/livestream/'+number):null;

  static String? webNumber(Uri uri) {
    if (uri.userInfo.isNotEmpty || uri.hasPort ||
        !const {'http','https'}.contains(uri.scheme) ||
        !const {'xiaohongshu.com','www.xiaohongshu.com','live-room.xiaohongshu.com'}.contains(uri.host)) return null;
    return (_web.firstMatch(uri.path)??_hina.firstMatch(uri.path))?.group(1);
  }

  // Only the room number from a pasted app link is actionable. Ignore
  // embedded media, presenter claims, tracking data and preload parameters.
  static String? appNumber(Uri uri) {
    if (uri.scheme!='xhsdiscover' || uri.host!='live_audience' ||
        uri.path.isNotEmpty || uri.userInfo.isNotEmpty || uri.hasPort ||
        uri.hasFragment || uri.toString().length>8192) return null;
    try {
      final query=uri.queryParametersAll;
      final numbers=query['room_id'];
      if (numbers==null || numbers.length!=1 || query.containsKey('roomId')) return null;
      return valid(numbers.single)?numbers.single:null;
    } on FormatException {
      return null;
    }
  }
}

abstract interface class RedFollowSource {
  Room? redFollow(Room room);
}

/// Existing duplicate keys are kept intact. An ambiguous broadcast can
/// block another insertion but cannot choose which follow to remove.
final class RedFollowIndex {
  RedFollowIndex(Iterable<Room> rooms) {
    for (final room in rooms) { add(room); }
  }
  final _direct=<String,Room>{};
  final _broadcasts=<String,Room?>{};

  void add(Room room) {
    if (room.id.source!='xiaohongshu' || !RedLiveLink.valid(room.id.value)) return;
    _direct[room.id.value]=room;
    if (!room.redHostVerified) return;
    final number=RedLiveLink.successor(room);
    if (number.isEmpty) return;
    _broadcasts.update(number,(old)=>old?.id==room.id?room:null,ifAbsent:()=>room);
  }

  String _current(Room room)=>room.redHostVerified?RedLiveLink.successor(room):'';
  Room? match(Room room) {
    if (room.id.source!='xiaohongshu' || !RedLiveLink.valid(room.id.value)) return null;
    final exact=_direct[room.id.value];
    if (exact!=null) return exact;
    final next=_current(room);
    final saved=next.isEmpty?_broadcasts[room.id.value]:_direct[next]??_broadcasts[next];
    if (saved==null) return null;
    if (room.userId.isNotEmpty && saved.userId.isNotEmpty &&
        RedLiveLink.presenter(room.userId)!=RedLiveLink.presenter(saved.userId)) return null;
    return saved;
  }

  bool contains(Room room) {
    if (room.id.source!='xiaohongshu') return false;
    final next=_current(room);
    return _direct.containsKey(room.id.value) || _broadcasts.containsKey(room.id.value) ||
        next.isNotEmpty && (_direct.containsKey(next) || _broadcasts.containsKey(next));
  }
}

/// Interoperable room references. Only p/r determine the destination.
/// Imported addresses, artwork, cookies and playback fields are never used.
abstract final class RoomShare {
  static String _label(String value,int length) {
    if(value.contains('://')) return '';
    return String.fromCharCodes(value.runes.take(length))
        .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),' ').trim();
  }

  static String encode(Room room) {
    final target=room.shareId;
    if(!RelatedChange.supports(target) || target.source=='xiaohongshu' && !RedLiveLink.valid(target.value)) return '';
    final data=<String,String>{
      'm':'pure_live','p':target.source,'r':target.value,
      'ti':_label(room.title,120),'n':_label(room.name,64),
      'l':target.sharePage?.toString()??'','c':'','a':'',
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
      if(!RelatedChange.supports(id) || id.source=='xiaohongshu' && !RedLiveLink.valid(id.value)) return null;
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
