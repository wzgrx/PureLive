import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'dart:convert';
import 'package:xml/xml.dart' as xml;
import 'package:html/parser.dart' as htmlParser;
import 'package:html/dom.dart' as htmlDom;

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show AesCbc, MacAlgorithm, SecretKey, SecretBox, Mac;
export 'translation_providers.dart';
part 'station_playlist.dart';

part 'bilibili.dart';
part 'bili_playback.dart';
part 'douyu.dart';
part 'huya.dart';
part 'huya_chat.dart';
part 'huya_board.dart';
part 'huya_playback.dart';
part 'douyu_chat.dart';
part 'chat.dart';
part 'bili_gifts.dart';
part 'chat_art.dart';
part 'chat_pictures.dart';
part 'guest.dart';
part 'media_deadlines.dart';
part 'search_pages.dart';
part 'douyin_search.dart';
part 'douyin_quality.dart';
part 'douyin_page.dart';
part 'yy.dart';
part 'yy_areas.dart';
part 'yy_streams.dart';
part 'yy_chat.dart';
part 'twitch.dart';
part 'bigo.dart';
part 'bigo_media.dart';
part 'bigo_chat.dart';
part 'liveme.dart';
part 'liveme_page.dart';
part 'registry.dart';
part 'text_chat.dart';
part 'session_chats.dart';
part 'poll_chat.dart';
part 'youtube_messages.dart';
part 'youtube_catalog.dart';
part 'youtube_playback.dart';
part 'youtube_room.dart';
part 'tiktok_catalog.dart';
part 'fm_chat.dart';
part 'nico_chat.dart';
part 'cc.dart';
part 'cc_chat.dart';
part 'cc_gifts.dart';
part 'visitor_channels.dart';
part 'kuaishou_chat.dart';
part 'wire.dart';
part 'frame_lane.dart';
part 'douyin_chat.dart';
part 'douyin_updates.dart';
part 'niconico.dart';
part 'control.dart';
part 'cn_catalog.dart';
part 'look.dart';
part 'look_chat.dart';
part 'kugou_chat.dart';
part 'six_chat.dart';
part 'baidu.dart';
part 'baidu_chat.dart';
part 'seventeen_chat.dart';
part 'replay.dart';
part 'huya_replay.dart';
part 'replay_collections.dart';
part 'douyu_directory.dart';
part 'douyu_recordings.dart';
part 'timed_video.dart';
part 'douyu_comments.dart';
part 'on_demand.dart';
part 'bili_vod_tracks.dart';
part 'video_library.dart';
part 'music_sources.dart';
part 'catalog_api.dart';
part 'video_sources.dart';
part 'video_pages.dart';
part 'youtube_videos.dart';
part 'douyu_catalog.dart';
part 'portal.dart';
part 'html_video.dart';
part 'hls_choices.dart';
part 'web_channels.dart';
part 'more_channels.dart';
part 'room_shares.dart';
part 'kila_metadata.dart';
part 'red_broadcast.dart';
part 'red_chat.dart';
part 'page_comments.dart';
part 'jd_chat.dart';
part 'acfun.dart';
part 'ac_chat.dart';
part 'soop.dart';
part 'global_channels.dart';
part 'douyu_video.dart';
part 'cn_streams.dart';
part 'international.dart';
part 'showroom.dart';
part 'picarto.dart';
part 'chzzk.dart';
part 'naver_timeline.dart';
part 'chzzk_replay.dart';

String _identity(String value) => sha256.convert(utf8.encode(value)).toString();
bool _safe(Uri? uri) =>
    uri != null &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    const {'http','https'}.contains(uri.scheme);

// Keep the last dot on an actual named Douyin room (#246). A numeric
// room followed by a full stop in a sentence still means the numeric ID.
bool _roomDot(Uri uri) {
  if (uri.host!='live.douyin.com' || uri.hasQuery || uri.hasFragment) return false;
  final alias=uri.pathSegments.singleOrNull;
  return alias!=null && Douyin._isPublic(alias) && RegExp('[a-zA-Z_-]').hasMatch(alias);
}

final _shareAddress=RegExp(
  r'''(?<![\w.@/-])(?:[a-z][a-z0-9+.-]*://|(?<!:)(?:[a-z0-9-]+\.)+[a-z]{2,20}(?=[:/?#]))[^\s<>"'，。、；！？：【】（）「」『』《》“”‘’]+''',
  caseSensitive:false,
);
final _shareScheme=RegExp(r'^[a-z][a-z0-9+.-]*://',caseSensitive:false);
final _badShareEscape=RegExp(r'%(?![0-9a-fA-F]{2})');
final _shareSuffix=RegExp(r'[\])}!,;:?]+$');
final _shareDots=RegExp(r'\.+$');

/// Tokenize share prose once per input. Keep the original query spelling
/// when processing the path, including embedded URLs and escaped separators.
Iterable<Uri> shareLinks(String input,{bool webOnly=false}) sync* {
  for (final match in _shareAddress.allMatches(input)) {
    var text=match[0]!;
    if (!_shareScheme.hasMatch(text)) text='https://'+text;
    if (text.contains('\\') || _badShareEscape.hasMatch(text)) continue;
    try {
      // A standalone transport address can end in an IPv6 closing bracket
      // or a literal stream name suffix. Only strip punctuation from prose.
      final standalone=match.start==0 && match.end==input.length;
      final scheme=text.substring(0,text.indexOf(':')).toLowerCase();
      final transport=standalone && scheme!='http' && scheme!='https' &&
          Station.mediaSchemes.contains(scheme);
      final query=text.indexOf('?');
      if (!transport && (!standalone || query<0 || query==text.length-1)) {
        text=text.replaceFirst(_shareSuffix,'');
      }
      var link=Uri.tryParse(text);
      if (link==null) continue;
      if (!transport && text.endsWith('.') && query<0 && !_roomDot(link)) {
        if (text.endsWith('/.') || text.endsWith('/..')) {
          if (const {'xhslink.com','www.xiaohongshu.com','xiaohongshu.com',
              'weibo.com','www.weibo.com'}.contains(link.host)) continue;
        }
        link=Uri.tryParse(text.replaceFirst(_shareDots,''));
        if (link==null) continue;
      }
      // Dart accepts malformed UTF-8 in escaped components until accessed.
      // Reject just that candidate, leaving later links in the text usable.
      if (link.pathSegments.any((v)=>v.contains('\u0000')) ||
          link.queryParametersAll.entries.any((entry)=>entry.key.contains('\u0000') ||
              entry.value.any((v)=>v.contains('\u0000')))) continue;
      if (link.scheme=='sooplive' || link.scheme=='xhsdiscover') {
        if (text.length>8192) continue;
        if (link.scheme=='sooplive') {
          final name=SoopLink.parse(link);
          if (name!=null) yield Uri.https('play.sooplive.com','/'+name);
        } else {
          final number=RedLiveLink.appNumber(link);
          if (number!=null) yield RedLiveLink.page(number)!;
        }
        continue;
      }
      if ((webOnly?_safe(link):Station.isMediaUri(link)) &&
          KilaLink.validRouteSpelling(link,text)) yield link;
    } on FormatException {
      continue;
    } on ArgumentError {
      continue;
    }
  }
}

final class DirectSource implements Source {
  const DirectSource();
  @override
  String get id => 'direct';
  @override
  String get title => '媒体直链';
  @override
  Set<Capability> get capabilities => const {Capability.playback};
  static Room media(Uri uri, {String? name}) {
    if (!Station.isMediaUri(uri) && uri.scheme != 'file')
      throw const FormatException('播放地址不支持');
    final display =
        name ??
        (uri.pathSegments.lastOrNull?.isNotEmpty == true
            ? uri.pathSegments.last
            : uri.host);
    return Room(
      RoomId('direct', _identity(uri.toString())),
      name: display,
      title: uri.scheme == 'file' ? '本地视频' : uri.host,
      link: uri,
      status: Broadcast.live,
    );
  }

  @override
  Room? recognize(String input) {
    for (final uri in shareLinks(input)) {
      if (!{'http', 'https'}.contains(uri.scheme) ||
          RegExp(
            r'\.(m3u8|flv|mp4|mkv|mp3|ts|aac|webm|mov|mpd|m4a|m4v)$',
            caseSensitive: false,
          ).hasMatch(uri.path)) {
        return media(uri);
      }
    }
    return null;
  }

  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async =>
      const [];
  @override
  Future<StreamInfo> resolve(Room room) async {
    final link = room.link;
    if (link == null || (!Station.isMediaUri(link) && link.scheme != 'file'))
      throw const Failure(Problem.malformed, '地址已失效');
    final probe=room.probeRecordedAudio && link.scheme=='file' && room.id.source==id &&
        room.id.value.startsWith('clip-');
    return StreamInfo(room, [Line(link,quality:'原始',label:link.host,mayBeVoice:probe)]);
  }
}

final class PlaylistSource implements Source {
  PlaylistSource(this.channels,{this.defaults,this.currentChannel,this.programmes});
  final List<Programme> Function(Room)? programmes;
  final Room Function(Room)? currentChannel;
  final Map<String,String> Function()? defaults;
  final List<Room> Function() channels;
  @override
  String get id => 'iptv';
  @override
  String get title => '网络电视';
  @override
  Set<Capability> get capabilities => const {
    Capability.directory,
    Capability.search,
    Capability.playback,
    Capability.guide,
  };
  @override
  Room? recognize(String input) => null;
  @override
  Future<List<Room>> browse({String keyword = '', int page = 1}) async {
    final query = keyword.trim().toLowerCase();
    return channels()
        .where((r) => (r.group + ' ' + r.name).toLowerCase().contains(query))
        .skip((page - 1) * 50)
        .take(50)
        .toList();
  }

  @override
  Future<StreamInfo> resolve(Room requested) async {
    var room = currentChannel?.call(requested) ?? requested;
    if (!requested.sameChannelSelection(room)) {
      throw const Failure(Problem.unavailable,'节目单已更新，请重新选择');
    }
    // History and recording recovery share the current playlist and guide.
    // Never guess between two entries or substitute a live stream.
    final slot=room.timeshift;
    if (slot!=null && room.station.needsProgrammeId && programmes!=null) {
      // A retry may retain the previous response, including an expired
      // address. Resolve the slot again even if the earlier key is present.
      final matches=programmes!(room).where(slot.sameSlot).take(2).toList();
      if (matches.length!=1) {
        throw const Failure(Problem.unsupported,'节目单已更新，请重新选择');
      }
      room=room.atProgramme(matches.single);
    }
    final link = room.link;
    if (link == null || !_validChannel(link))
      throw const Failure(Problem.malformed, '频道缺少有效播放地址');
    final selected = room.timeshift;
    final uri = selected == null ? link : room.station.playback(link,selected,DateTime.now());
    final headers = link.host == uri.host && link.scheme == uri.scheme && link.port == uri.port
        ? room.station.headers : const <String,String>{};
    return StreamInfo(room,[Line(uri,quality:selected == null ? '原始' : '节目回看',headers:{...?defaults?.call(),...headers})]);
  }

  static String identifier(String name) => _identity(name.trim());

  static bool _validChannel(Uri uri)=>Station.isMediaUri(uri);

  static ({List<Room> rooms,int skipped}) inspect(String raw,String playlist,{Uri? base}) =>
      _StationPlaylist(playlist,base).read(raw);

  /// Preserve the public inspector while extracting the imported format
  /// during the existing worker scan, even for mislabeled files.
  static Future<({List<Room> rooms,int skipped,String format})> inspectImport(
      String raw,String playlist,{Uri? base})=>Isolate.run(() {
    final reader=_StationPlaylist(playlist,base);
    final data=reader.read(raw);
    return (rooms:data.rooms,skipped:data.skipped,format:reader.format);
  });

  static Future<({List<Room> rooms,int skipped})> inspectAsync(String raw,String playlist,{Uri? base}) =>
      Isolate.run(()=>inspect(raw,playlist,base:base));

  static List<Room> parse(String raw, String playlist,{Uri? base}) =>
      inspect(raw,playlist,base:base).rooms;
}
