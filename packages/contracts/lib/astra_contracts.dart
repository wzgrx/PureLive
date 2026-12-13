library;
import 'dart:typed_data';
import 'dart:convert';
part 'src/preferences.dart';
part 'src/danmaku_look.dart';
part 'src/videos.dart';
part 'src/on_demand.dart';
part 'src/music_sources.dart';
part 'src/room_order.dart';
part 'src/playback_output.dart';
part 'src/network_options.dart';
part 'src/diagnostics.dart';
part 'src/releases.dart';
part 'src/interactions.dart';
part 'src/station.dart';
part 'src/wall_memory.dart';
part 'src/search_memory.dart';
part 'src/tag_directory.dart';
part 'src/related_change.dart';
part 'src/room_share.dart';
part 'src/preference_rules.dart';

typedef Json = Map<String, Object?>;

/// The spelling is preserved for provider requests. Only the identity used
/// for equality and persistence is folded, for sources known to allow it.
final class RoomId {
  RoomId(String platform, String room)
    : source = platform.trim().toLowerCase(),
      value = room.trim() {
    if (!RegExp(r'^[a-z0-9_.-]+$').hasMatch(source) ||
        value.isEmpty ||
        value.contains('\u0000')) {
      throw const FormatException('无效的直播间标识');
    }
  }
  static const folded = {
    'douyu',
    'kuaishou',
    'twitch',
    'soop',
    'picarto',
    'twitcasting',
    'kick',
    'tiktok',
    'bigo',
    'pandalive',
  };
  final String source, value;
  String get key =>
      '$source:${folded.contains(source) ? value.toLowerCase() : value}';
  @override
  bool operator ==(Object other) => other is RoomId && other.key == key;
  @override
  int get hashCode => key.hashCode;
}

const shortRoomHosts={
  'b23.tv','bili2233.cn','v.douyin.com','v.kuaishou.com','xhslink.com','www.xhslink.com',
};
bool isShortRoomLink(Uri uri)=>shortRoomHosts.contains(uri.host) &&
    const {'https','http'}.contains(uri.scheme) && uri.userInfo.isEmpty && !uri.hasPort &&
    uri.path.length>=2 && uri.toString().length<=4096;

/// Only explicit public room routes are eligible for external handoff.
/// Never pass a user-entered media URL, request headers or session state.
extension GuestRoomPage on RoomId {
  Uri? get publicPage {
    if (source == 'replay') {
      final pair = value.split(':');
      if (pair.length==2 && pair[1].isNotEmpty) {
        final media=pair[1].split('~s').first;
        if (pair.first=='episode' && RegExp(r'^[1-9]\d{0,19}$').hasMatch(media)) {
          return Uri.https('www.bilibili.com','/bangumi/play/ep'+media);
        }
        final id=media.split('~p').first;
        return publicVideoPage(pair[0]=='music'?'bilibili':pair[0],id);
      }
    }
    if (source == 'soop' && RegExp(r'^[a-zA-Z0-9_]{2,32}$').hasMatch(value)) {
      return Uri.https('play.sooplive.com','/'+value);
    }
    if (source == 'bilibili' && RegExp(r'^[1-9]\d{0,17}$').hasMatch(value)) {
      return Uri.https('live.bilibili.com','/'+value);
    }
    if (source == 'douyu' && RegExp(r'^[1-9]\d{0,15}$').hasMatch(value)) {
      return Uri.https('www.douyu.com','/'+value);
    }
    if (source == 'tiktok' && RegExp(r'^[a-zA-Z0-9_][a-zA-Z0-9._]{0,23}$').hasMatch(value) &&
        !value.endsWith('.')) return Uri.https('www.tiktok.com','/@'+value+'/live');
    if (source == 'youtube') {
      if (RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(value)) {
        return Uri.https('www.youtube.com','/watch',{'v':value});
      }
      if (RegExp(r'^@[a-zA-Z0-9_.-]{1,60}$').hasMatch(value)) {
        return Uri.https('www.youtube.com','/'+value+'/live');
      }
      if (RegExp(r'^UC[a-zA-Z0-9_-]{22}$').hasMatch(value)) {
        return Uri.https('www.youtube.com','/channel/'+value+'/live');
      }
    }
    if (source == 'twitch' && RegExp(r'^[A-Za-z0-9_]{1,25}$').hasMatch(value)) {
      return Uri.https('www.twitch.tv','/'+value);
    }
    return null;
  }
}

enum Broadcast { unknown, live, replay, offline }

/// A hint on a public list card, never an entitlement or a playback decision.
/// The individual source rechecks the current broadcast when it is opened.
enum ListingNotice {
  password('需要口令'), paid('付费场次'), subscribers('限订阅者'), carousel('轮播');
  const ListingNotice(this.label);
  final String label;
}

final class Room {
  const Room(
    this.id, {
    required this.name,
    required this.title,
    this.cover,
    this.avatar,
    this.started,
    this.lookupHint = false,
    this.status = Broadcast.unknown,
    this.listingNotice,
    this.link,
    this.group = '',
    this.areaId = '',
    this.userId = '',
    this.broadcastId = '',
    this.online,this.popularity,
    this.programmeId = '',
    this.playlist = '',
    this.station = const Station(),
    this.timeshift,
  });
  final RoomId id;
  /// A syntactically valid address has not necessarily returned a room.
  /// Only useful while matching a query. Never persist this flag.
  final bool lookupHint;
  final String name, title, group, areaId, programmeId, playlist, userId;

  /// Stable local identity stays in id. Only a confirmed new occurrence of
  /// the same host can redirect the transport and its message subscription.
  final String broadcastId;
  final int? online,popularity;

  // Heat, cumulative plays, follows and concurrent viewers are different.
  // Do not coerce missing, negative or threshold strings ("100+") to counts.
  static int? count(Object? raw) {
    final value = raw?.toString().trim().replaceAll(',','') ?? '';
    final match = RegExp(r'^(\d{1,13}(?:\.\d{1,4})?)\s*([万萬亿億kKmM]?)$').firstMatch(value);
    if (match==null) return null;
    final unit = switch(match[2]) {
      '万' || '萬'=>10000,'亿' || '億'=>100000000,
      'k' || 'K'=>1000,'m' || 'M'=>1000000,_=>1,
    };
    final result = double.parse(match[1]!) * unit;
    return result<=1000000000000 && result==result.roundToDouble() ? result.toInt() : null;
  }
  RoomId get chatRoom => id.source=='xiaohongshu' && userId.isNotEmpty &&
      RegExp(r'^[1-9]\d{0,19}$').hasMatch(broadcastId) ? RoomId(id.source,broadcastId) : id;
  final Station station;
  final Programme? timeshift;

  /// Finite media are allowed to end. The same distinction drives the
  /// timeline, rewind cache, and recovery in single and multi-room views.
  // A broadcaster's rerun may still be a rolling, non-seekable stream.
  bool get finitePlayback => timeshift != null ||
      id.source == 'replay' || link?.scheme == 'file' ||
      (id.source == 'direct' && RegExp(r'\.(mp4|mov|mkv|webm|mp3|m4a)$',
          caseSensitive:false).hasMatch(link?.path ?? ''));
  Room atProgramme(Programme? selection) => Room(id,name:name,title:title,group:group,
      areaId:areaId,playlist:playlist,programmeId:programmeId,link:link,avatar:avatar,cover:cover,
      userId:userId,started:started,status:status,station:station,timeshift:selection,
      online:online,popularity:popularity);
  final DateTime? started;
  final Broadcast status;
  final ListingNotice? listingNotice;
  final Uri? cover, avatar, link;
  Json toJson() => {
    'platform': id.source,
    'roomId': id.value,
    if (userId.isNotEmpty) 'userId': userId,
    if (broadcastId.isNotEmpty && id.source=='xiaohongshu') 'broadcastId':broadcastId,
    'nick': name,
    'title': title,
    'broadcast': status.name,
    'status': status == Broadcast.live,
    'isRecord': status == Broadcast.replay,
    if (listingNotice!=null) 'listingNotice':listingNotice!.name,
    if (online!=null && status==Broadcast.live) 'onlineViewers':online,
    if (popularity!=null && status==Broadcast.live) 'popularity':popularity,
    if (cover != null) 'cover': cover.toString(),
    if (avatar != null) 'avatar': avatar.toString(),
    if (link != null) 'link': link.toString(),
    if (started != null) 'startedAt': started!.toIso8601String(),
    if (playlist.isNotEmpty) 'playlist': playlist,
    if (id.source == 'iptv' && station.data.isNotEmpty) 'station':station.data,
    if (group.isNotEmpty) 'area': group,
    if (areaId.isNotEmpty) 'areaId': areaId,
    if (programmeId.isNotEmpty) 'epgId': programmeId,
  };
  factory Room.read(Json map) {
    String field(String k) => switch (map[k]) {
      String s => s.trim(),
      num n => n.toString(),
      _ => '',
    };
    final id = RoomId(field('platform'), field('roomId'));
    Uri? uri(String k) => field(k).isEmpty ? null : Uri.tryParse(field(k));
    final name = field('nick');
    return Room(
      id,
      name: name.isEmpty ? id.value : name,
      listingNotice:ListingNotice.values.asNameMap()[field('listingNotice')],
      online:count(map['onlineViewers']),popularity:count(map['popularity']),
      title: field('title'),
      status:
          Broadcast.values.asNameMap()[field('broadcast')] ??
          (map['isRecord'] == true
              ? Broadcast.replay
              : map['status'] == true
              ? Broadcast.live
              : Broadcast.unknown),
      cover: uri('cover'),
      avatar: uri('avatar'),
      link: uri('link'),
      group: field('area'),
      areaId: field('areaId'),
      userId: field('userId').isEmpty ? field('uid') : field('userId'),
      broadcastId: id.source=='xiaohongshu'?field('broadcastId'):'',
      programmeId: field('epgId'),
      playlist: field('playlist'),
      station:id.source == 'iptv' && map['station'] is Json ? Station.read(map['station'] as Json) : const Station(),
      started: DateTime.tryParse(field('startedAt')),
    );
  }
}

enum Capability { directory, search, playback, chat, replay, guide, categories }

enum Problem {
  offline,
  unsupported,
  login,
  unavailable,
  throttled,
  transport,
  malformed,
  decoder,
  cancelled,
}

final class Failure implements Exception {
  const Failure(this.kind, this.description);
  final Problem kind;
  final String description;
  @override
  String toString() => description;
}

/// Each consumer releases its own hold exactly once. A recording can outlive
/// the player that selected the line.
abstract interface class MediaLease {
  void Function() acquire();
}

/// Hosts can serve scoped playlists without giving a native decoder cookies.
abstract interface class LocalPlaylist {
  Uri get entry;
  Future<void> close();
}
abstract interface class PlaylistRelay {
  Future<LocalPlaylist> open(Uri entry, {required bool Function(Uri) accepts,
      required Map<String,String> Function(Uri) headers});
}

/// Transient media authorization never belongs in the room snapshot.
final class Line {
  Line(
    this.uri, {
    this.quality = '原画',
    this.qualityId,
    this.routeId,
    this.formatId,
    this.audioOnly = false,
    this.lease,
    this.codec = '',
    this.requestedCodec = '',
    this.label = '',
    Map<String, String> headers = const {},
  }) : headers = Map.unmodifiable(headers);
  final Uri uri;
  final String quality, codec, label,requestedCodec;
  // Stable, provider-declared identifiers only. The media URI remains transient.
  final String? qualityId,routeId,formatId;
  final bool audioOnly;
  final MediaLease? lease;
  final Map<String, String> headers;
}

final class StreamInfo {
  StreamInfo(
    this.room,
    Iterable<Line> options, {
    Map<String, String> levels = const {},
    this.currentLevel = '',
    Map<String, String> routes = const {},
    this.currentRoute = '',
    this.episodes,
    this.previewFrames,
    this.lyrics,
    this.cacheAudio,
  }) : levels = Map.unmodifiable(levels),
       routes = Map.unmodifiable(routes),
       lines = List.unmodifiable(options) {
    if (lines.isEmpty) throw const Failure(Problem.unavailable, '暂无可播放线路');
  }
  final Room room;
  final List<Line> lines;
  final Map<String, String> levels, routes;
  final String currentLevel, currentRoute;
  final Future<List<Room>> Function()? episodes;
  final Future<FrameIndex?> Function()? previewFrames;
  /// Only requested while displaying synchronized lyrics.
  final Future<String?> Function()? lyrics;
  final void Function(Line selected,bool Function() current)? cacheAudio;
}

/// Fetch a newly authorized media URL only when the user requests a variant.
abstract interface class PreferredPlayback implements Source {
  Future<StreamInfo> resolveWith(Room room,String codec);
}

abstract interface class VariantSource {
  Future<StreamInfo> variant(
    Room room, {
    required String level,
    required String route,
    required String codec,
  });
}

/// The server returns all followed channels in a single account snapshot.
abstract interface class AccountSnapshotSource implements StatusSource {}

abstract interface class BroadcastMatch {
  Future<Room> matchBroadcast(Room saved, Room current);
}

abstract interface class StatusSource {
  Future<Room> status(Room room);
  Future<Map<RoomId, Room>> statusBatch(List<Room> rooms);
}

abstract interface class JsonPoster {
  Future<String> postJson(
    Uri uri,
    Json body, {
    required Map<String, String> headers,
  });
}

abstract interface class PublicStreams implements Transport {
  Stream<List<int>> chunks(Uri url,{required Map<String,String> headers,required Duration silence});
}

/// An immutable, isolate-sendable codec with no transport or user state.
abstract interface class ChatInflaters {
  List<int> zlibFrame(List<int> input,int limit);
  Uint8List brotliFrame(List<int> input,int limit);
  List<int> gzipFrame(Uint8List input,int limit);
}

abstract interface class CompressedSockets implements Sockets {
  ChatInflaters get detachedCodec;
  Uint8List brotliFrame(List<int> input,int limit);
  Uint8List rawFrame(List<int> input,int limit);
  Future<Duplex> guest(Uri source,Uri target,{required String name,required Map<String,String> headers});
}

/// A provider can ask about the active session without receiving raw cookies.
abstract interface class AccountContext implements Transport {
  int get generation;
  Future<String?> deviceId();
  Future<bool> hasLogin();
  Transport get anonymous;
}

abstract interface class Transport {
  Future<String> read(
    Uri url, {
    Map<String, String> headers,
    Map<String, String>? form,
    int maxBytes,
  });
}

final class HostMatch {
  const HostMatch(this.room,{this.followers});
  final Room room;
  final int? followers;
}

abstract interface class HostSearch implements Source {
  Future<List<HostMatch>> findHosts(String query,{required int page});
}

abstract interface class Source {
  String get id;
  String get title;
  Set<Capability> get capabilities;
  Room? recognize(String input);
  Future<List<Room>> browse({String keyword, int page});
  Future<StreamInfo> resolve(Room room);
}

/// Keys are opaque within their provider. A bookmark must store both.
/// Two-part display labels use the separator " · " for the parent tab.
abstract interface class AreaSource implements Source {
  Future<Map<String,String>> categories();
  Future<List<Room>> area(String area, int page);
}

abstract interface class SearchableAreas implements AreaSource {
  Future<Map<String,String>> searchAreas(String keyword);
}

typedef CoverRequest = ({Future<Uint8List?> image, void Function() release});
typedef ImageStorage=({int memory,int count,int bytes,int files,bool available});

abstract interface class ManagedCovers implements RefreshableCovers {
  CoverRequest renew(Uri uri);
  Future<ImageStorage> usage({bool clear=false});
}

abstract interface class RefreshableCovers implements Covers {
  Stream<void> get refreshes;
  int get refreshRevision;
  void refreshVisible({bool manual=false});
}

abstract interface class Covers {
  CoverRequest watch(Uri uri);
  void dispose();
}

typedef RoomNotes = ({Map<String,String> notes, Map<String,List<String>> labels});
abstract interface class FollowNotes {
  RoomNotes loadFollowNotes();
}

typedef RecentVisit = ({Room room,DateTime? seen});

final class WatchObservation {
  const WatchObservation({required this.at,required this.stopped,required this.platform,
      required this.roomHash,required this.label,required this.session,this.reason = ''});
  final DateTime at;
  final bool stopped;
  final String platform,roomHash,label,session,reason;
}

abstract interface class WatchJournal {
  List<RecentVisit> recentVisits();
  void removeRecent(RoomId id);
  void historyCapacity(int limit,{required List<String> expectedRemoved});
  void observe(Room room,DateTime at,String session,{String? reason});
  List<WatchObservation> observations();
  void clearObservations();
  String exportObservations();
}

abstract interface class FollowWriter {
  int writeFollowing(Iterable<Room> rooms,{required bool remove});
}

abstract interface class PreferenceBatch {
  void setPreferences(Map<String,Object?> values);
}

/// The production store commits as one transaction. Simpler in-memory
/// libraries only have the single-key operation.
void savePreferenceGroup(Library store,Json values) {
  if(store is PreferenceBatch) {
    (store as PreferenceBatch).setPreferences(values);
    return;
  }
  values.forEach(store.setPreference);
}

abstract interface class QueueWriter {
  void saveQueue(List<Json> rooms,{required Object? expected});
}

abstract interface class Library {
  List<Room> get favorites;
  List<Room> get history;
  bool follows(RoomId id);
  void favorite(Room room, bool value);
  void refreshRoom(Room room);
  void watched(Room room, DateTime at);
  void clearHistory();
  Object? preference(String key);
  void setPreference(String key, Object? value);
  void setTags(Iterable<String> identities, String tag, {required bool remove});
  List<String> tagsFor(RoomId id);
  String note(RoomId id);
  void annotate(Room room,String text,{required String expected});
  List<Room> related(RoomId id);
  void connectRooms(RelatedChange change);
  void disconnect(RoomId id,{required Set<RoomId> expected});
  ({int visits, DateTime? last}) visits(RoomId id);
}

/// One decoder per attempt. Opening a file is not evidence of a visible frame.
abstract interface class ReplayDirectory {
  Set<String> get sites;
  Future<List<Room>> archives(Room room, int page);
}

/// Video plane dimensions can arrive after the first frame or change mid-show.
abstract interface class InputMeter implements Decoder {
  /// Bytes per second read by this playback session, or null if unavailable.
  Future<double?> inputRate();
}

/// An instantaneous reading. No source URLs, account metadata or playback
/// headers are part of this contract.
final class VideoMetrics {
  const VideoMetrics({required this.engine,this.output,this.hardware,this.requested,this.decoder,
    this.width,this.height,this.codec,this.audio,this.rate,this.sampleRate,
    this.channels,this.buffered,this.bytesPerSecond,this.dropped,this.decoded,this.estimated=false});
  final String engine;
  final String? output,hardware,requested,decoder,codec,audio;
  final int? width,height,sampleRate,channels,dropped,decoded;
  final double? rate,buffered,bytesPerSecond;
  final bool estimated;
}

abstract interface class MediaMetrics implements Decoder {
  Future<VideoMetrics?> metrics();
}

abstract interface class VideoFrameReader implements Decoder {
  Future<Uint8List?> frame();
}

abstract interface class DirectVideoOutput implements Decoder {
  void preferSurface(bool enabled);
  Future<void> useTexture();
}

abstract interface class VideoGeometry implements Decoder {
  void Function() watchSize(void Function(int width,int height) changed);
}

abstract interface class MediaCompletion {
  Stream<void> get completed;
}

/// The window is relative to the current media, never to the device clock.
final class LiveWindow {
  const LiveWindow(this.first,this.position,this.edge,{this.bytes,this.limit,this.capped=false});
  final Duration first,position,edge;
  final int? bytes,limit;
  final bool capped;
  Duration get span=>edge-first;
  Duration get delay=>edge-position;
  bool get valid=>first>=Duration.zero && first<=position && position<=edge &&
      span>=const Duration(seconds:3);
}

abstract interface class LiveBuffer {
  void enableRewind(int mebibytes);
  Future<LiveWindow?> readWindow();
  /// Recompute the range on release. Zero means return to the live edge.
  Future<bool> moveBehind(Duration behind);
}

abstract interface class Timeline {
  Future<({Duration position, Duration length})> readPosition();
  Future<void> seek(Duration target);
  Future<void> rate(double value);
}

/// A device can decline gain while still applying the requested base level.
/// Percent is the user fader (0..100). The trim is a separate signed dB value.
abstract interface class AudioTrim implements Decoder {
  Future<bool> output(double percent, int decibels);
}

/// Changes only the video track of an already open session. A decoder must
/// decline a request for sound if the current media has no audio track.
abstract interface class ListeningOutput implements Decoder {
  Future<bool> listenOnly(bool enabled);
}

abstract interface class AudioFocusOutput implements Decoder {
  void singleSession({required bool allowMixing, required void Function() interrupted});
}

/// Only the normal single-room route may borrow a stopped player. A decoder
/// remains single-use. Its network, events and UI belong to that one room.
abstract interface class StandbyOutput {
  void allowReuse();
  Future<void> retireForReuse();
}

abstract interface class Decoder {
  Future<void> open(Line line);
  Future<void> get rendered;
  Stream<Failure> get failures;
  Future<void> pause(bool paused);
  Future<void> volume(double percent);
  Future<void> close();
}

final class SenderMark {
  const SenderMark(this.platform,this.id,{this.name = '',this.style = 'accent',this.note = ''});
  final String platform, id, name, style, note;
  String get key => '$platform:$id';
  bool get valid => RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(platform) &&
      RegExp(r'^[a-zA-Z0-9_.@-]{1,128}$').hasMatch(id) &&
      !['0','null','undefined','-1'].contains(id) &&
      name.runes.length <= 120 && note.runes.length <= 120;
  Json get data => {
    'platform':platform, 'userId':id,'name':name,'style':style,if(note.isNotEmpty) 'note':note,
  };
  static Iterable<SenderMark> clean(Object? value) sync* {
    if (value is! List) return;
    final seen = <String>{};
    for (final item in value.whereType<Json>().take(8192)) {
      final source = item['platform'], id = item['userId'], style = item['style'];
      if (source is! String || id is! String) continue;
      final name = item['name'], note = item['note'];
      final mark = SenderMark(source.trim().toLowerCase(),id.trim(),
        name:name is String ? name.trim() : '', note:note is String ? note.trim() : '',
        style:style is String && ['warm','cool','rose'].contains(style) ? style : 'accent');
      if (mark.valid && seen.add(mark.key)) yield mark;
      if (seen.length >= 4096) return;
    }
  }
}

enum ChatKind { connected, text, gift, highlight, deletion, system, local, audience, waiting }

enum GiftTier { regular, valuable, premium }

/// Gift prices are expressed in the integer units reported by the service.
/// An absent price is unknown, not a free gift. Combo counts are cumulative.
final class GiftDetail {
  const GiftDetail({required this.count, this.icon, this.unitPrice, this.currency = '', this.combo = ''});
  final int count;
  final Uri? icon;
  final int? unitPrice;
  final String currency, combo;
  int? get total {
    final unit=unitPrice;
    if (unit==null || count<1 || unit<0 || unit>0x7fffffffffffffff~/count) return null;
    return unit*count;
  }

  static const _domestic=<String,int>{
    '元':1,'分':100,'抖币':10,'AC币':10,'金瓜子':1000,'钻':10,'钻石':10,'星币':100,
  };
  // Foreign units participate only in visual tiers. Display the original
  // amount rather than presenting a ranking weight as a currency quote.
  static const _ranking=<String,double>{
    'Bits':14,'Kicks':14,'奶酪':190,'星气球':1.7,'爱心':1.7,'点':21,
  };
  double? get estimatedYuan {
    final price=total;
    final scale=_domestic[currency];
    return price==null || scale==null?null:price/scale;
  }
  GiftTier get tier {
    final price=total;
    final scale=_domestic[currency]??_ranking[currency];
    if (price==null || scale==null || price<=0) return GiftTier.regular;
    if (price>=100*scale) return GiftTier.premium;
    if (price>=10*scale) return GiftTier.valuable;
    return GiftTier.regular;
  }
  String displayValue({required bool asYuan}) {
    final price = total;
    if (price == null || price<=0 || currency.isEmpty) return '';
    final estimate = estimatedYuan;
    if (asYuan && currency!='元' && estimate != null && estimate>=.01) {
      return '约 ¥' + estimate.toStringAsFixed(2);
    }
    return '$price $currency';
  }
}

/// Half-open character offsets in the message text. Images are optional
/// presentation details. Copying and local archives keep the original words.
final class ChatEmote {
  const ChatEmote(this.start,this.end,this.url,{this.asset,this.range});
  final int start,end;
  final Uri url;
  final String? asset;
  /// Offset and byte count in a bundled artwork pack, independent of the text offsets.
  final (int,int)? range;
}

/// sRGB values without alpha. The theme supplies contrast at paint time.
final class BadgePalette {
  const BadgePalette(this.start, {this.end, this.edge});
  final int start;
  final int? end, edge;
}

enum BulletinField { introduction, schedule }

/// An empty value removes only its own section. Never append these updates to
/// the chat list, the text recording, viewer statistics or the flying overlay.
final class RoomBulletin {
  const RoomBulletin(this.field,this.value,this.broadcast,this.version,{this.initial=false});
  final BulletinField field;
  final String value,broadcast;
  final int version;
  final bool initial;
}

final class ChatEvent {
  const ChatEvent(
    this.kind,
    this.text, {
    this.author = '',
    this.id = '',
    this.color = 0xffffff,
    this.badge = '',
    this.amount = 0,
    this.gift,
    this.senderId = '',
    this.userLevel,
    this.fansLevel,
    this.badgePalette,
    this.automated = false,
    this.localStyle = const {},
    this.emotes = const [],
    this.clearRoom = false,
    this.expiresAt,
    this.paidMinor,
    this.bulletin,
    this.membership=false,
  });
  final RoomBulletin? bulletin;
  final bool membership;
  final ChatKind kind;
  final GiftDetail? gift;
  final String senderId;
  final int? userLevel, fansLevel;
  final BadgePalette? badgePalette;
  final bool automated;
  final Json localStyle;
  final List<ChatEmote> emotes;
  final bool clearRoom;

  ChatEvent withPictures(List<ChatEmote> images) => ChatEvent(kind,text,
    id:id,author:author,senderId:senderId,color:color,badge:badge,amount:amount,gift:gift,
    userLevel:userLevel,fansLevel:fansLevel,badgePalette:badgePalette,automated:automated,
    localStyle:localStyle,clearRoom:clearRoom,expiresAt:expiresAt,paidMinor:paidMinor,
    emotes:images,bulletin:bulletin,membership:membership);

  bool withdraws(ChatEvent previous) {
    if (kind != ChatKind.deletion || previous.kind == ChatKind.local) return false;
    if (clearRoom) return true;
    if (id.isNotEmpty) return previous.id == id;
    return senderId.isNotEmpty && previous.senderId == senderId;
  }

  Iterable<ChatEmote> get pictures sync* {
    var pos = 0;
    for (final e in emotes.take(24)) {
      if (e.start < pos || e.start >= e.end || e.end > text.length) continue;
      pos = e.end;
      yield e;
    }
  }

  String get withoutPictures {
    if (emotes.isEmpty) return text;
    final plain = StringBuffer();
    var i = 0;
    for (final e in pictures) {
      plain.write(text.substring(i,e.start));
      i = e.end;
    }
    return (plain..write(text.substring(i))).toString();
  }
  final DateTime? expiresAt;
  final int? paidMinor;
  int get cents => paidMinor ?? amount * 100;
  final String text, author, id, badge;
  final int color, amount;
}

/// Only public user-facing data crosses the guest-page boundary.
abstract interface class LiveTextPages implements PublicLivePages {
  Stream<Json> comments(RoomId id);
}

abstract interface class TikTokDirectory {
  Future<Json> publicLive(String category);
}

abstract interface class PublicLivePages {
  Future<Json> directory({String? category, String cursor});
  Stream<Json> messages(String room);
}

abstract interface class LiveChat {
  Stream<ChatEvent> listen(RoomId id);
}

abstract interface class Duplex {
  Stream<List<int>> get frames;
  void write(List<int> data);
  Future<void> close();
}

abstract interface class TextDuplex implements Duplex {
  void sendText(String text);
}

abstract interface class ProtocolSockets implements Sockets {
  Future<Duplex> negotiated(Uri url, {required List<String> protocols, Map<String,String> headers});
}

abstract interface class Sockets {
  Future<Duplex> dial(Uri url, {Map<String, String> headers});
  List<int> inflate(List<int> compressed, {required int maxBytes});
}

final class Programme {
  const Programme(this.start, this.end, this.name, {this.detail = '',this.catchupId = ''});
  final String catchupId;
  final DateTime start, end;
  final String name, detail;
  bool contains(DateTime instant) =>
      !instant.isBefore(start) && instant.isBefore(end);
  List<Object> encode() => [
    start.millisecondsSinceEpoch,
    end.millisecondsSinceEpoch,
    name,
    detail,
    if (catchupId.isNotEmpty) catchupId,
  ];
  factory Programme.decode(List data) => Programme(
    DateTime.fromMillisecondsSinceEpoch(data[0] as int),
    DateTime.fromMillisecondsSinceEpoch(data[1] as int),
    data[2] as String,
    detail: data[3] as String,
    catchupId:data.length > 4 && data[4] is String ? data[4] as String : '',
  );
}

abstract interface class GuideSubscriptions {
  Future<void> syncSources({bool manual=false});
  String? get syncReport;
}

abstract interface class GuideEvents {
  Stream<RoomId?> get guideChanges;
}

abstract interface class ScopedGuide {
  List<String> namesFor(Room channel);
  Future<void> refreshFor(Room channel);
}

abstract interface class PlaylistNavigation {
  String get popular;
  void showPopular(String key);
  List<Room> listFor(String key);
}

extension PlaylistSelection on Guide {
  String get popularKey=>this is PlaylistNavigation?(this as PlaylistNavigation).popular:current;
  void selectPopular(String key) {
    if (this is PlaylistNavigation) {
      (this as PlaylistNavigation).showPopular(key);
    } else {
      select(key);
    }
  }
  List<Room> forChannel(Room room) {
    if (room.playlist.isNotEmpty && this is PlaylistNavigation) {
      return (this as PlaylistNavigation).listFor(room.playlist);
    }
    return channels;
  }
}

abstract interface class Guide {
  Future<void> ensureChannels();
  Future<void> sync(String key);
  Map<String, String> get playlists;
  String get current;
  void select(String key);
  List<String> get guideIds;
  List<Room> get channels;
  void map(Room room, String? name);
  List<Programme> programmes(Room channel);
  int get count;
  String? get error;
  Future<void> reload({required bool channels});
}

enum RecordPhase { idle, waiting, starting, recording, stopping, saved, failed }

final class CapturedFile {
  const CapturedFile(
    this.id,
    this.roomKey,
    this.name,
    this.created,
    this.size, {
    this.incomplete = false,
  });
  final String id, roomKey, name;
  final DateTime created;
  final int size;
  final bool incomplete;
}

abstract interface class CaptureHandle {
  int get bytes;
  Future<CapturedFile> get result;
  void stop();
}

/// Optional completion details. A finite playlist, explicit stop and loss
/// of a continuous connection have different scheduling consequences.
abstract interface class CaptureOutcome {
  bool get limited;
  bool get unexpectedEnd;
  Failure? get failure;
}

final class ArchiveCleanup {
  const ArchiveCleanup(this.folder,this.count,this.bytes,this.apply);
  final String folder;
  final int count,bytes;
  final Future<int> Function() apply;
}

abstract interface class ArchiveStorage {
  Future<ArchiveCleanup> previewCleanup(bool Function(String id) protect);
  bool get canChooseFolder;
  String get folderPath;
  Future<bool> changeFolder({required bool reset});
  Future<int> prune(int targetBytes,bool Function(String id) protect);
}

abstract interface class ArchivePort {
  CaptureHandle begin(
    Room room,
    Line line, {
    required int limit,
    Stream<ChatEvent>? messages,
    required bool gifts,
  });
  Future<List<CapturedFile>> list();
  Room open(CapturedFile file);
  Future<CapturedFile> remux(CapturedFile file);
  Future<void> remove(CapturedFile file);
}

enum WindowMode { normal, floating, dismissed, fullscreen, minimized, restored }
enum CloseChoice { cancel, minimize, exit }

typedef OutputScreen = ({String id,String label,bool current});

abstract interface class DisplayLink {
  List<OutputScreen> screens();
  Future<void> connect(String target,void Function(String? reason) ended);
  void select(Line? line,{required bool paused,required String fit});
  Future<void> disconnect();
}

abstract interface class DesktopHost {
  DisplayLink createDisplayLink();
  Future<List<String>> mediaPrograms();
  Future<String?> chooseMediaProgram();
  Future<void> openMediaProgram(String path,Line line);
  void playbackKeys(Object scope,bool enabled);
  bool get systemFull;
  bool get miniature;
  bool get traySupported;
  bool get secondary;
  bool get supportsMenuIcon;
  bool? get launchAtLogin;
  void changeLoginLaunch(bool enabled);
  bool setMenuIcon(bool visible);
  Future<void> newWindow({Room? room});
  Future<CloseChoice> Function(bool exiting)? confirm;
  void Function()? records;
  void Function(WindowMode mode)? modeChanged;
  void show();
  Future<void> requestExit();
  Future<void> toggleSystem();
  Future<bool> enterMiniature();
  void restoreVideo();
  void pin(bool yes);
}

abstract interface class RefreshHints {
  Future<void> refresh({required bool high,double? frameRate});
}

abstract interface class ScreenControls {
  Future<double?> volume([double? level]);
  Future<double?> brightness([double? level]);
  Future<void> reset();
  Future<int?> battery();
  Future<void> enterVideo(Object owner,{required bool wasWide,required String target});
  Future<void> leaveVideo(Object owner);
}

enum TransportAction { play, pause, stop, unavailable }

abstract interface class OverlayOptions {
  Future<bool> allowed();
  Future<bool> manage();
}

abstract interface class VideoSurfaceIdentity {
  int? get outputId;
}

abstract interface class PhonePlayback implements PlaybackWindow {
  void playback(Object owner, Decoder? decoder,{bool playing=false,bool background=false,int pipRatio=1778,bool systemPip=true,double windowScale=1,
      bool mixing=false,void Function(TransportAction)? control});
}

abstract interface class PlaybackWindow {
  Stream<WindowMode> get modes;
  bool get canFloat;
  void active(
    Object owner, {
    required bool on,
    required bool auto,
    required bool awake,
  });
  Future<bool> enter();
}

abstract interface class SecretBoxStore {
  Future<Uint8List> seal(String purpose,String value);
  Future<String> open(String purpose,Uint8List bytes);
}

abstract interface class ForegroundBackup {
  void foreground(bool active,void Function(String) notify);
  void dispose();
}

enum CastCommand { play,pause,stop,state }
final class ReceiverOccupied implements Exception {
  const ReceiverOccupied();
}
abstract interface class CastTarget {
  String get title;
  String get address;
  Future<void> load(Uri source,String name,{bool replace = false});
  Future<String> command(CastCommand action);
  static bool accepts(Uri uri) {
    final host = uri.host.toLowerCase();
    return {'http','https'}.contains(uri.scheme) && host.isNotEmpty && uri.userInfo.isEmpty &&
        !host.startsWith('127.') && !host.startsWith('::ffff:127.') &&
        !{'0.0.0.0','::','::1','localhost','localhost.'}.contains(host) && !host.endsWith('.localhost');
  }
}

typedef ResumeAfterMirror = Future<void> Function();

/// The receiver can request named player operations only on the currently
/// visible page. A new room or closed route invalidates previous target IDs.
final class MediaControls {
  (String,Json)? Function()? snapshot;
  Future<bool> Function(String,double?,bool Function())? perform;
  Future<bool> Function(String,bool Function())? share;
  Future<bool> Function(int,String)? enter;
  Future<ResumeAfterMirror?> Function()? suspendForMirror;
  void Function()? stop;
  void detach() {
    snapshot = null;
    perform = null;
    share = null;
    enter = null;
    suspendForMirror=null;
    stop?.call();
  }
}

final class FrameIndex {
  const FrameIndex(this.images,this.milliseconds,this.columns,this.rows,this.width,this.height,this.headers);
  final List<Uri> images;
  final List<int> milliseconds;
  final int columns,rows,width,height;
  final Map<String,String> headers;

  ({Uri url,int row,int column,int time})? find(int target) {
    int low = 0, high = milliseconds.length;
    while (low < high) {
      final mid = (low+high) ~/ 2;
      if (milliseconds[mid] <= target) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    if (low == 0) return null;
    final index = low-1;
    return (url:images[index ~/ (rows*columns)],row:index ~/ columns % rows,
      column:index % columns,time:milliseconds[index]);
  }
}
