library;
import 'dart:typed_data';
import 'dart:collection' show UnmodifiableMapView;
import 'dart:convert';
import 'package:crypto/crypto.dart' show sha256;
import 'package:pinyindart/pinyindart.dart' show getPinyin;
part 'src/preferences.dart';
part 'src/danmaku_look.dart';
part 'src/public_comment.dart';
part 'src/videos.dart';
part 'src/on_demand.dart';
part 'src/archive_catalog.dart';
part 'src/replay_marks.dart';
part 'src/video_bookmark.dart';
part 'src/video_segments.dart';
part 'src/vod_sequence.dart';
part 'src/carousel.dart';
part 'src/old_recordings.dart';
part 'src/music_sources.dart';
part 'src/room_order.dart';
part 'src/display_order.dart';
part 'src/playback_output.dart';
part 'src/playback_capacity.dart';
part 'src/media_validity.dart';
part 'src/network_options.dart';
part 'src/diagnostics.dart';
part 'src/releases.dart';
part 'src/interactions.dart';
part 'src/station.dart';
part 'src/wall_memory.dart';
part 'src/wall_layout_backup.dart';
part 'src/search_memory.dart';
part 'src/tag_directory.dart';
part 'src/related_change.dart';
part 'src/room_share.dart';
part 'src/text_address.dart';
part 'src/shared_document.dart';
part 'src/preference_rules.dart';
part 'src/translation_preferences.dart';
part 'src/translation_models.dart';
part 'src/translation_providers.dart';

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
bool isShortRoomLink(Uri uri)=>TikTokLiveLink.short(uri) || WeiboLink.short(uri)!=null ||
    KilaLink.parse(uri)?.hosted==true || shortRoomHosts.contains(uri.host) &&
    const {'https','http'}.contains(uri.scheme) && uri.userInfo.isEmpty && !uri.hasPort &&
    uri.path.length>=2 && uri.toString().length<=4096;

/// Only explicit public room routes are eligible for external handoff.
/// Never pass a user-entered media URL, request headers or session state.
extension GuestRoomPage on RoomId {
  Uri? get publicPage {
    if (source == 'replay') {
      final pair=value.split(':');
      if (pair.length!=2 || pair.last.isEmpty) return null;
      final site=pair.first, key=pair.last;
      // Share the public part, never the decoder's internal file number,
      // local playhead, or original tracking parameters.
      if (site=='bilibili' || site=='music') {
        final track=TrackId.parseId(this);
        if (track==null) return null;
        final page=publicVideoPage('bilibili',track.$1);
        return track.$2==1?page:page?.replace(queryParameters:{'p':track.$2.toString()});
      }
      if (site=='episode') {
        final episode=RegExp(r'^([1-9]\d{0,19})(?:~s[1-9]\d{0,3})?$').firstMatch(key);
        return episode==null?null:Uri.https('www.bilibili.com','/bangumi/play/ep'+episode[1]!);
      }
      if (site=='soop') {
        final recording=RegExp(r'^([1-9]\d{0,18})(?:~f[1-9]\d{0,5})?$').firstMatch(key);
        return recording==null?null:Uri.https('vod.sooplive.com','/player/'+recording[1]!);
      }
      if (site=='chzzk' && RegExp(r'^[1-9]\d{0,18}$').hasMatch(key)) {
        return Uri.https('chzzk.naver.com','/video/'+key);
      }
      return publicVideoPage(site,key);
    }
    if (source=='acfun' && RegExp(r'^[1-9]\d{0,19}$').hasMatch(value)) {
      return Uri.https('live.acfun.cn','/live/'+value);
    }
    if (source=='inke' && RegExp(r'^[1-9]\d{0,17}$').hasMatch(value)) {
      return Uri.https('www.inke.cn','/liveroom/index.html',{'uid':value});
    }
    if (source=='kilakila' && RegExp(r'^(?:show-)?[1-9]\d{0,31}$').hasMatch(value)) {
      if (value.startsWith('show-')) return Uri.https('live.kilakila.cn','/room/'+value.substring(5));
      return Uri.https('live.hongrenshuo.com.cn','/index/roomuser/uid/'+value);
    }
    if (source=='looklive' && RegExp(r'^[1-9]\d{1,17}$').hasMatch(value)) {
      return Uri.https('look.163.com','/live',{'id':value});
    }
    if (source=='yy' && RegExp(r'^[1-9]\d{0,15}$').hasMatch(value)) {
      return Uri.https('www.yy.com','/'+value);
    }
    if (source=='liveme') {
      if (RegExp(r'^[1-9]\d{4,11}$').hasMatch(value)) {
        return Uri.https('www.liveme.com','/livehot/streaming/'+value);
      }
      if (RegExp(r'^[uv]-[1-9]\d{12,23}$').hasMatch(value)) {
        return Uri.https('www.liveme.com','/'+value[0]+'/'+value.substring(2));
      }
    }
    if (source=='bigo' && BigoAddress.valid(value)) {
      return Uri.https('www.bigo.tv','/'+value);
    }
    if (source == 'soop' && SoopLink.valid(value)) {
      return Uri.https('play.sooplive.com','/'+value);
    }
    if (source == 'bilibili' && RegExp(r'^[1-9]\d{0,17}$').hasMatch(value)) {
      return Uri.https('live.bilibili.com','/'+value);
    }
    if (source=='douyu' && DouyuAddress.valid(value)) {
      return Uri.https('www.douyu.com','/'+value);
    }
    if (source=='tiktok' && TikTokLiveLink.username(value)) {
      return Uri.https('www.tiktok.com','/@'+value.toLowerCase()+'/live');
    }
    if (source=='youtube') return YouTubeAddress.page(value);
    if (source=='kick' && RegExp(r'^[a-zA-Z0-9_-]{1,100}$').hasMatch(value)) {
      return Uri.https('kick.com','/'+value.toLowerCase());
    }
    if (source=='niconico' && RegExp(r'^(?:lv[1-9]\d{0,17}|(?:ch|user/)[1-9]\d{0,18})$').hasMatch(value)) {
      return Uri.https('live.nicovideo.jp','/watch/'+value);
    }
    if (source=='fc2live' && RegExp(r'^[1-9]\d{0,11}$').hasMatch(value)) {
      return Uri.https('live.fc2.com','/'+value+'/');
    }
    if (source=='jdlive' && RegExp(r'^[1-9]\d{4,17}$').hasMatch(value)) {
      return Uri.https('lives.jd.com','/').replace(fragment:'/'+value);
    }
    if (source=='baidulive' && RegExp(r'^[1-9]\d{5,19}$').hasMatch(value)) {
      return Uri.https('live.baidu.com','/m/room/'+value);
    }
    if (source=='kugoulive' && RegExp(r'^[1-9]\d{2,10}$').hasMatch(value)) {
      return Uri.https('fanxing.kugou.com','/'+value);
    }
    if (source=='sixroom' && RegExp(r'^[1-9]\d{1,11}$').hasMatch(value)) return Uri.https('v.6.cn','/'+value);
    if (source=='steambroadcast' && RegExp(r'^7656119\d{10}$').hasMatch(value)) {
      return Uri.https('steamcommunity.com','/broadcast/watch/'+value);
    }
    if (source=='weibo' && WeiboLink.valid(value)) return Uri.https('weibo.com','/l/wblive/p/show/'+value);
    if (source=='17live' && RegExp(r'^[1-9][0-9]{0,11}$').hasMatch(value)) {
      return Uri.https('17.live','/en/live/'+value);
    }
    if (source=='pandalive' && (RegExp(r'^[A-Za-z0-9_]{1,64}(?:@[A-Za-z0-9_]{2,16})?$').hasMatch(value) ||
        RegExp(r'^[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,63}$').hasMatch(value))) {
      return Uri.https('www.pandalive.co.kr','/play/'+value);
    }
    if (source=='twitcasting' && RegExp(r'^(?:(?:c|g|f|ig):)?[a-zA-Z0-9_]{1,64}$').hasMatch(value)) {
      return Uri.https('twitcasting.tv','/'+value);
    }
    if (source=='showroom') {
      if (RegExp(r'^[1-9]\d{0,18}$').hasMatch(value)) {
        return Uri.https('www.showroom-live.com','/room/profile',{'room_id':value});
      }
      final alias=RegExp(r'^key\.\d{1,128}$').hasMatch(value)?value.substring(4):value;
      if (RegExp(r'^[a-zA-Z0-9_-]{1,128}$').hasMatch(alias)) {
        return Uri.https('www.showroom-live.com','/r/'+alias);
      }
    }
    if (source=='picarto' && RegExp(r'^[a-zA-Z0-9_]{1,50}$').hasMatch(value)) {
      return Uri.https('picarto.tv','/'+value);
    }
    if (source=='chzzk' && RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(value)) {
      return Uri.https('chzzk.naver.com','/live/'+value.toLowerCase());
    }
    if (source == 'twitch' && TwitchLink.valid(value)) {
      return Uri.https('www.twitch.tv','/'+value);
    }
    return null;
  }
}

enum Broadcast { unknown, live, replay, offline }

/// A hint on a public list card, never an entitlement or a playback decision.
/// The individual source rechecks the current broadcast when it is opened.
enum ListingNotice {
  password('需要口令'), paid('付费场次'), subscribers('限订阅者'), carousel('轮播'), restricted('观看受限'),
  noRecording('暂无回放'), noStream('未取得公开线路');
  const ListingNotice(this.label);
  final String label;
}

/// Short-lived public facts about the resolved broadcaster. Neither the
/// alternate channel number nor the current notice is a saved identity.
final class LiveRoomFacts {
  const LiveRoomFacts({required this.channel,this.totalViewers,this.followers,this.scheduledFor,this.upcoming=false,this.paused=false,this.anchorId='',
    this.displayedViews='',
      this.introduction='',this.notice=''});
  final String channel,introduction,notice,anchorId;
  final int? totalViewers,followers;
  // A platform-supplied display value can include a rounded unit or a
  // lower bound. It is never used for sorting or concurrent viewers.
  final String displayedViews;
  /// An announced start belongs to the preview, never to elapsed live time.
  final DateTime? scheduledFor;
  /// A platform can announce a stream before publishing its exact time.
  final bool upcoming;
  /// Temporarily paused by the presenter, distinct from local playback.
  final bool paused;
  bool get hasText=>introduction.isNotEmpty || notice.isNotEmpty || scheduledFor!=null;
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
    this.fromArchive = false,
    this.archivePart='',
    this.episodeCid='',
    this.status = Broadcast.unknown,
    this.listingNotice,
    this.link,
    this.group = '',
    this.areaId = '',
    this.userId = '',
    this.publicHandle = '',
    this.broadcastId = '',
    this.redHostVerified = false,
    this.online,this.popularity,this.facts,
    this.programmeId = '',
    this.playlist = '',
    this.station = const Station(),
    this.timeshift,
    this.videoResume,
    this.startVideoOver=false,
    this.probeRecordedAudio=false,
    this.libraryTimeMs,
  });
  // One-shot playback directives. Neither is part of a saved room or a URL.
  final VideoBookmark? videoResume;
  final bool startVideoOver;
  /// Local recording hint, never an instruction to disable the video track.
  final bool probeRecordedAudio;
  /// Only the library may mark a saved channel shortcut. Null means a
  /// direct selection. Zero means the original visit time is unknown.
  /// Never take this value from a shared link or a serialized room.
  final int? libraryTimeMs;
  bool get hasVideoPosition=>startVideoOver || videoResume!=null;
  Room videoAtStart({bool request=true}) {
    if (id.source!='replay' || !(id.value.startsWith('episode:') ||
        id.value.startsWith('bilibili:'))) return this;
    return Room(id,name:name,title:title,cover:cover,avatar:avatar,link:link,userId:userId,
        group:group,status:status,started:started,fromArchive:fromArchive,
        episodeCid:episodeCid,videoResume:videoResume?.atStart(),startVideoOver:request);
  }
  final RoomId id;
  /// A syntactically valid address has not necessarily returned a room.
  /// Only useful while matching a query. Never persist this flag.
  final bool lookupHint;
  /// The same video can be opened from uploads or from a broadcast archive.
  /// The latter exposes the creator's replay catalogue in the episode sheet.
  final bool fromArchive;
  /// Optional one-shot catalogue selection. Never written to history.
  final String archivePart;
  /// A confirmed episode picked from a provider menu. Unlike archivePart,
  /// this is a binding, not a hint. Never hydrate it from a shared link,
  /// backup or history row. Page ordinals may change between requests.
  final String episodeCid;

  bool sameEpisode(Room other) {
    if (episodeCid.isEmpty || other.episodeCid.isEmpty) return id==other.id;
    if (episodeCid!=other.episodeCid) return false;
    final series=ReplayParts.of(id);
    if (series==null || series.soop) return id==other.id;
    return series.root==ReplayParts.of(other.id)?.root;
  }
  final String name, title, group, areaId, programmeId, playlist, userId;
  /// The public Douyin display id, distinct from the room number and uid.
  final String publicHandle;
  static String displayHandle(Object? raw) {
    final handle=raw is String?raw.trim():'';
    return RegExp(r'^[a-zA-Z0-9_.-]{1,64}$').hasMatch(handle) && handle!='0'?handle:'';
  }

  /// Stable local identity stays in id. Only a confirmed new occurrence of
  /// the same host can redirect the transport and its message subscription.
  final String broadcastId;
  /// Only a public room check or the local library may assert this. Never
  /// trust the claim in a shared link, search result or portable backup.
  final bool redHostVerified;
  static final _broadcastCode=RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static bool validOccurrence(String code)=>code!='0' && _broadcastCode.hasMatch(code);
  String get liveOccurrence {
    if(status!=Broadcast.live) return '';
    if(id.source=='xiaohongshu') {
      if (RedLiveLink.presenter(userId).isEmpty) return '';
      final current=chatRoom.value;
      return RedLiveLink.valid(current)?current:'';
    }
    return validOccurrence(broadcastId)?broadcastId:'';
  }
  /// A rolling rerun has viewers but must not trigger a live alert.
  bool get channelRerun=>status==Broadcast.replay && (id.source=='twitch' || id.source=='cc');
  bool get hasCurrentAudience=>status==Broadcast.live || channelRerun;

  /// Separate reruns without changing the stable channel or alert identity.
  String get streamOccurrence {
    if (channelRerun) {
      if (id.source=='twitch' && validOccurrence(broadcastId)) return 'rerun:'+broadcastId;
      final start=started;
      if (id.source=='cc' && start!=null && start.millisecondsSinceEpoch>0) {
        return 'rerun:'+start.millisecondsSinceEpoch.toString();
      }
    }
    return liveOccurrence;
  }

  /// Room keys survive switches between a live show and a channel rerun.
  /// Null leaves the decision to the provider's ordinary occurrence code.
  bool? channelChangeFrom(Room previous) {
    if (previous.id!=id || (id.source!='twitch' && id.source!='cc') ||
        !previous.hasCurrentAudience || !hasCurrentAudience) return null;
    final before=previous.started,after=started;
    // A CC directory may have multiple presenters in the same internal
    // room at the same second. A local shortcut is not a fresh observation.
    if (id.source=='cc' && (libraryTimeMs!=null || lookupHint)) return false;
    if (id.source=='twitch' && streamOccurrence.isNotEmpty && previous.streamOccurrence.isNotEmpty) {
      if (previous.streamOccurrence==streamOccurrence) return false;
      // Do not let an older saved shortcut displace a current player.
      if (libraryTimeMs!=null && (after==null || before==null || !after.isAfter(before))) return false;
      return true;
    }
    if (before!=null && after!=null && after.isBefore(before)) return false;
    if (previous.status!=status) return true;
    if (before!=null && after!=null && after.isAfter(before)) return true;
    if (id.source=='cc') {
      bool differs(String? left,String? right)=>left!=null && right!=null &&
          _streamNumber.hasMatch(left) && _streamNumber.hasMatch(right) && left!=right;
      // Public room number, channel number and presenter ID are distinct.
      // A partial search hit should not evict a known player by omission.
      if (differs(previous.userId,userId) ||
          differs(previous.facts?.anchorId,facts?.anchorId)) return true;
    }
    return null;
  }
  final int? online,popularity;
  final LiveRoomFacts? facts;

  // Heat, cumulative plays, follows and concurrent viewers are different.
  // Do not coerce missing, negative or threshold strings ("100+") to counts.
  static int? count(Object? raw) {
    if (raw is int) return raw>=0 && raw<=1000000000000?raw:null;
    final text=raw?.toString().trim()??'';
    if (text.length>32) return null;
    // Only grouped thousands may contain separators. Reject lower bounds,
    // fractions of a viewer and malformed values instead of rounding them.
    final match=RegExp(r'^(\d{1,13}|\d{1,3}(?:,\d{3}){1,4})(?:\.(\d{1,4}))?\s*([万萬亿億kKmM]?)$').firstMatch(text);
    if (match==null) return null;
    final unit = switch(match[3]) {
      '万' || '萬'=>10000,'亿' || '億'=>100000000,
      'k' || 'K'=>1000,'m' || 'M'=>1000000,_=>1,
    };
    final whole=int.parse(match[1]!.replaceAll(',',''));
    if (whole>1000000000000~/unit) return null;
    final fraction=int.parse((match[2]??'').padRight(4,'0'))*unit;
    if (fraction%10000!=0) return null;
    final result=whole*unit+fraction~/10000;
    return result<=1000000000000?result:null;
  }
  RoomId get chatRoom {
    if (id.source=='bigo') return BigoAddress.current(this);
    final channel=facts?.channel;
    if (id.source=='douyu' && channel!=null && channel!=id.value &&
        DouyuAddress.number(channel)) return RoomId(id.source,channel);
    if ((id.source=='bilibili' || id.source=='showroom') && channel!=null && channel!=id.value &&
        RegExp(r'^[1-9]\d{0,19}$').hasMatch(channel)) return RoomId(id.source,channel);
    if (redHostVerified && id.source=='xiaohongshu') {
      final current=RedLiveLink.successor(this);
      if (current.isNotEmpty) return RoomId(id.source,current);
    }
    return id;
  }
  final Station station;
  final Programme? timeshift;
  String get playbackTitle {
    final programme=timeshift?.name.trim();
    return programme==null || programme.isEmpty?title:programme;
  }

  bool sameChannelSelection(Room other)=>id==other.id && playlist==other.playlist &&
      (timeshift?.sameSlot(other.timeshift)??other.timeshift==null);

  // The original room remains the follow/share target. A numeric broadcast
  // ID is present only when the platform also identified a particular VOD.
  bool get huyaRecording=>id.source=='huya' && status==Broadcast.replay;
  bool get hasHuyaVideo=>huyaRecording && RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(broadcastId);

  bool get weiboReplay=>id.source=='weibo' && status==Broadcast.replay;
  // A JD URL is scoped to the broadcast. Baidu can replace the public
  // recording behind a room, so only a verified replay id can resume it.
  bool get baiduReplay=>id.source=='baidulive' && status==Broadcast.replay;
  bool get hasBaiduRecording=>baiduReplay && validOccurrence(broadcastId);
  bool get jdRecording=>id.source=='jdlive' && status==Broadcast.replay;
  bool get roomRecording=>huyaRecording || weiboReplay || baiduReplay || jdRecording;

  /// Finite media are allowed to end. The same distinction drives the
  /// timeline, rewind cache, and recovery in single and multi-room views.
  // A broadcaster's rerun may still be a rolling, non-seekable stream.
  bool get finitePlayback => timeshift != null || roomRecording ||
      id.source == 'replay' || link?.scheme == 'file' ||
      (id.source=='iptv' && const {'vod','series'}.contains(station.type)) ||
      (id.source == 'direct' && RegExp(r'\.(mp4|mov|mkv|webm|mp3|m4a)$',
          caseSensitive:false).hasMatch(link?.path ?? ''));
  /// Apply a confirmed category without serializing out transient data.
  Room inArea(String code,String label) => Room(id,name:name,title:title,group:label,
      areaId:code,playlist:playlist,programmeId:programmeId,link:link,avatar:avatar,cover:cover,
      userId:userId,fromArchive:fromArchive,publicHandle:publicHandle,started:started,status:status,station:station,timeshift:timeshift,
      online:online,popularity:popularity,broadcastId:broadcastId,redHostVerified:redHostVerified,listingNotice:listingNotice,
      facts:facts,videoResume:videoResume,startVideoOver:startVideoOver,
      archivePart:archivePart,episodeCid:episodeCid,
      probeRecordedAudio:probeRecordedAudio,lookupHint:lookupHint,libraryTimeMs:libraryTimeMs);

  Room atProgramme(Programme? selection) => Room(id,name:name,title:title,group:group,
      areaId:areaId,playlist:playlist,programmeId:programmeId,link:link,avatar:avatar,cover:cover,
      userId:userId,fromArchive:fromArchive,publicHandle:publicHandle,started:started,status:status,station:station,timeshift:selection,
      online:online,popularity:popularity,facts:facts,
      episodeCid:episodeCid,archivePart:archivePart,videoResume:videoResume,startVideoOver:startVideoOver);
  /// Stable channel identity and rotating programme ID are separate. Keep
  /// stream IDs out of portable room records and never use them as addresses.
  Room onAir(String occurrence) => Room(id,name:name,title:title,group:group,
      areaId:areaId,playlist:playlist,programmeId:programmeId,link:link,avatar:avatar,cover:cover,
      userId:userId,fromArchive:fromArchive,publicHandle:publicHandle,started:started,status:Broadcast.live,station:station,timeshift:timeshift,
      online:online,popularity:popularity,broadcastId:occurrence,listingNotice:listingNotice,facts:facts,
      redHostVerified:redHostVerified && occurrence==broadcastId);

  // An observation belongs to the local library. Use it to tell a new
  // broadcast from a repeated poll, never as a share or playback address.
  // These providers publish decimal programme IDs. Keep all digits.
  static final _streamNumber=RegExp(r'^[1-9][0-9]{0,31}$');
  static final _liveMeVideo=RegExp(r'^[1-9][0-9]{12,23}$');
  static String _observedStream(String site,Broadcast state,String code) {
    if (state!=Broadcast.live && !(site=='twitch' && state==Broadcast.replay)) return '';
    return switch (site) {
      'twitch' when _streamNumber.hasMatch(code)=>code,
      'liveme' when _liveMeVideo.hasMatch(code)=>code,
      'tiktok'=>TikTokLiveLink.number(code),
      _=>'',
    };
  }

  // A short owner label from the TikTok directory has meaning only
  // alongside that page's observed live room. Do not bind a portable
  // follow to the label after its programme observation is discarded.
  static bool _directoryOwner(RoomId room,String value) =>
      room.source=='tiktok' && TikTokLiveLink.owner(value).isNotEmpty &&
      TikTokLiveLink.number(value).isEmpty;

  Json get localObservation {
    if (lookupHint || finitePlayback) return const {};
    final stream=_observedStream(id.source,status,broadcastId);
    final owner=facts?.anchorId??'';
    return {
      if (stream.isNotEmpty) '_observedStream':stream,
      if (stream.isNotEmpty && _directoryOwner(id,userId)) 'userId':userId,
      if (id.source=='twitch' && facts?.channel==id.value && _streamNumber.hasMatch(owner))
        '_observedOwner':owner,
    };
  }

  final DateTime? started;
  final Broadcast status;
  final ListingNotice? listingNotice;
  final Uri? cover, avatar, link;
  // A favourite follows the room. Only a history entry points at the
  // specific Baidu video that the viewer chose. Never store media URLs.
  Json get replayReference => {
    if (hasBaiduRecording || jdRecording) ...{
      'broadcast':Broadcast.replay.name,
      if (hasBaiduRecording) 'baiduRecordingId':broadcastId,
      if (jdRecording && fromArchive) 'fromArchive':true,
      if (started!=null) 'startedAt':started!.toIso8601String(),
    },
  };
  Json toJson({bool history=false}) => {
    'platform': id.source,
    'roomId': id.value,
    if (id.source=='xiaohongshu') ...RedLiveLink.reference(this)
    else if (userId.isNotEmpty && !_directoryOwner(id,userId)) 'userId': userId,
    if ((id.source=='replay' || jdRecording) && fromArchive) 'fromArchive':true,
    if (id.source=='douyin' && publicHandle.isNotEmpty) 'publicHandle':publicHandle,
    if (history && hasBaiduRecording) 'baiduRecordingId':broadcastId,
    if (id.source=='youtube' && status==Broadcast.live && YouTubeAddress.video.hasMatch(broadcastId))
      'broadcastId':broadcastId,
    if (id.source=='youtube' && status==Broadcast.offline && facts?.upcoming==true) ...{
      'upcoming':true,
      if (facts?.scheduledFor case final date?) 'scheduledFor':date.toUtc().toIso8601String(),
    },
    'nick': name,
    'title': title,
    'broadcast': status.name,
    'status': status == Broadcast.live,
    'isRecord': status == Broadcast.replay,
    if (listingNotice!=null) 'listingNotice':listingNotice!.name,
    if (online!=null && hasCurrentAudience) 'onlineViewers':online,
    if (popularity!=null && hasCurrentAudience) 'popularity':popularity,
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
  factory Room.read(Json map,{int? libraryTimeMs,bool redHostVerified=false,bool localSnapshot=false}) {
    String field(String k) => switch (map[k]) {
      String s => s.trim(),
      num n => n.toString(),
      _ => '',
    };
    final id = RoomId(field('platform'), field('roomId'));
    Uri? uri(String k) => field(k).isEmpty ? null : Uri.tryParse(field(k));
    final name = field('nick');
    final state=Broadcast.values.asNameMap()[field('broadcast')] ??
        (map['isRecord']==true?Broadcast.replay:map['status']==true?Broadcast.live:Broadcast.unknown);
    final rawUser=field('userId').isEmpty?field('uid'):field('userId');
    final notice=ListingNotice.values.asNameMap()[field('listingNotice')];
    // Earlier Astra builds hid playable CC reruns behind the carousel filter.
    // Narrow the repair to that exact combination when loading old cards.
    final oldCcRerun=id.source=='cc' && state==Broadcast.replay && notice==ListingNotice.carousel;
    final red=id.source=='xiaohongshu';
    // Neon represented a missing Baidu presenter using the room number.
    // That placeholder may be replaced by host.uk on first refresh. Keep
    // all distinct owner IDs so an actual presenter change is still caught.
    final baiduPlaceholder=id.source=='baidulive' && rawUser==id.value &&
        RegExp(r'^[1-9]\d{5,19}$').hasMatch(id.value);
    final youtube=id.source=='youtube';
    final saved=field('broadcastId');
    final observation=localSnapshot && map['_observedStream'] is String
        ?_observedStream(id.source,state,field('_observedStream')):'';
    final looseOwner=observation.isEmpty && _directoryOwner(id,rawUser);
    final user=red?RedLiveLink.presenter(rawUser):baiduPlaceholder || looseOwner?'':rawUser;
    final twitchOwner=localSnapshot && id.source=='twitch' && map['_observedOwner'] is String
        ?field('_observedOwner'):'';
    final link=uri('link');
    final video=youtube?YouTubeAddress.parse(link):null;
    final occurrence=youtube && state==Broadcast.live
        ?[saved,video,id.value].nonNulls.where(YouTubeAddress.video.hasMatch).firstOrNull
        :null;
    final recording=map['baiduRecordingId'] is String?field('baiduRecordingId'):'';
    final boundVideo=id.source=='baidulive' && state==Broadcast.replay && validOccurrence(recording);
    final channel=YouTubeAddress.channel.hasMatch(id.value)?id.value:user;
    return Room(
      id,
      name: name.isEmpty ? id.value : name,
      libraryTimeMs:youtube || observation.isNotEmpty || id.source=='cc' && localSnapshot
          ?libraryTimeMs:null,
      listingNotice:oldCcRerun?null:notice,
      online:count(map['onlineViewers']),popularity:count(map['popularity']),
      title: field('title'),
      status:state,
      facts:youtube && state==Broadcast.offline && map['upcoming']==true &&
          YouTubeAddress.channel.hasMatch(channel)
          ?LiveRoomFacts(channel:channel,anchorId:channel,upcoming:true,
              scheduledFor:DateTime.tryParse(field('scheduledFor')))
          :_streamNumber.hasMatch(twitchOwner)?LiveRoomFacts(channel:id.value,anchorId:twitchOwner):null,
      cover: uri('cover'),
      avatar: uri('avatar'),
      link:link,
      group: field('area'),
      areaId: field('areaId'),
      userId:user,
      fromArchive:map['fromArchive']==true &&
          (id.source=='replay' || id.source=='jdlive' && state==Broadcast.replay),
      publicHandle:id.source=='douyin'?displayHandle(map['publicHandle']):'',
      broadcastId:red?RedLiveLink.candidate(id,user,saved):boundVideo?recording:occurrence??observation,
      redHostVerified:red && redHostVerified && user.isNotEmpty && RedLiveLink.valid(id.value),
      programmeId: field('epgId'),
      playlist: field('playlist'),
      station:id.source == 'iptv' && map['station'] is Json ? Station.read(map['station'] as Json) : const Station(),
      started: DateTime.tryParse(field('startedAt')),
    );
  }
}

enum Capability { directory, search, playback, chat, replay, guide, categories }

/// An explicit local refusal differs from a stale command or a timeout.
final class RemoteDeclined implements Exception {
  const RemoteDeclined();
}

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
  const Failure(this.kind, this.description,{this.httpStatus,this.roomDetails,this.joinRetryLimit,
      this.unresolvedShare=false,this.playbackCode=PlaybackCode.unknown});
  final PlaybackCode playbackCode;
  /// The site recognized a public share but has not identified its owner.
  /// Only the interactive caller may offer an explicit visit to that page.
  final bool unresolvedShare;
  /// Optional limit on consecutive rejected chat subscriptions. This may
  /// shorten the user's automatic retry policy, never enlarge it.
  final int? joinRetryLimit;
  /// A source may have verified public room metadata while finding no
  /// playable media. This is presentation data only, never a playable line.
  final Room? roomDetails;
  // Numeric response only. Never parse provider state from translated text.
  final int? httpStatus;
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
/// Carries only the prepared local playback input. Never exposes upstream credentials.
abstract interface class PreparedTranslationInput {
  void bindTranslationInput(LocalPlaylist? relay, Uri? localFile);
}

/// An optional, single-reader FLV relay that keeps the original container.
/// The watch session owns disposal and retries the direct line on failure.
abstract interface class FlvAudioRelayProvider implements PreparedTranslationInput {
  Future<LocalPlaylist?> prepareFlvAudio(Line source);
}

abstract interface class LocalPlaylist {
  Uri get entry;
  Future<void> close();
}
/// The platform decoder requires the remuxed MP4. Retrying its original
/// FLV URL directly would feed it a container it cannot read.
abstract interface class RemuxedFlv implements LocalPlaylist {}

/// Throttle optional live reads without interrupting ordinary playback,
/// recording, or an explicitly enabled rewind producer.
abstract interface class LiveReadControl implements LocalPlaylist {
  void suspendReads(bool suspended);
}

/// The player sees only loopback entries. The segment index and origin URLs
/// remain inside the relay and disappear when the decoder is retired.
typedef ArchiveSlice = ({Uri entry, Duration offset, Duration start});
abstract interface class ArchivePlaylist implements LocalPlaylist {
  Duration get length;
  ArchiveSlice locate(Duration target);
}

/// A native demuxer may silently skip the first unavailable TS segment
/// and report a plausible position relative to the next one.
abstract interface class ArchiveOriginMonitor implements ArchivePlaylist {
  bool skippedOrigin(Duration offset);
}

/// A finite index can recover a broken TS clock without asking the old
/// demuxer to cross the same discontinuity again.
abstract interface class ArchiveBoundaryIndex implements ArchivePlaylist {
  /// A native indexed load may need to avoid even one preceding segment
  /// when the source omits its discontinuity tag.
  @override
  ArchiveSlice locate(Duration target, {bool preroll = true});

  /// First segment after [position], without preroll. Unmarked cuts are
  /// eligible only when the caller observed a timestamp wrap or a running clock reset.
  ArchiveSlice? restartAfter(Duration position, {required bool wrapped});
}

/// Optional decoder-side check for a rendered picture during video replays.
/// Set before opening the media. Audio-only and background output are exempt.
abstract interface class ReplayFrameMonitor {
  void watchReplayFrames();
}

abstract interface class ArchiveDecoder implements Timeline {
  /// Replace media on the existing output without restoring play by default.
  Future<void> enterArchive(ArchiveSlice slice);
}

/// A decoder whose native in-place seek can follow a different timestamp
/// epoch even within one indexed window. Reload the same entry with a new
/// start time rather than reusing its demuxer clock.
abstract interface class ReloadingArchiveDecoder implements ArchiveDecoder {}

/// Optional disk usage for a live relay. Only completed media fragments are
/// counted. The native timeline remains the authority for seekability.
typedef RewindUsage = ({int bytes, int limit, bool limited, bool disabled});
abstract interface class BufferedPlaylist implements LocalPlaylist {
  RewindUsage? get usage;
}

/// A rolling relay has a background producer. It can fail independently
/// of the decoder, including while the player is paused.
abstract interface class RollingPlaylist implements BufferedPlaylist {
  Future<bool>? get producerLost;
}

/// Optional live relays can accept a verified successor without throwing
/// away the local playback timeline. An offer never changes a playing URL
/// by itself and is invalid once the originating watch session changes.
abstract interface class RefreshablePlaylist implements LocalPlaylist {
  void offer(Line line, bool Function() current);
}

/// A separate delivery is required for every media consumer. Reopening the
/// same room for a recording must not borrow the player's local endpoint.
abstract interface class DedicatedInput implements MediaLease {
  void abandon();
}

/// An optional, length-preserving media packet format. It belongs to one
/// revision of a media playlist, not to the host or the player. The relay
/// passes an owned copy of just the bytes intersecting the declared prefix.
abstract interface class HlsPacketLayout {
  String get identity;
  int get prefixLength;
  void normalize(int offset,Uint8List bytes);
}

/// Ordinary HLS playlists have no custom tag and flow through unchanged.
abstract interface class HlsPacketReader {
  String get tag;
  HlsPacketLayout read(String attributes);
}

/// Stable selection metadata plus a decoder-local entry. The provider
/// never needs the individual network addresses of the playlist's media.
typedef LocalRendition=({String id,Uri entry,int width,int height,int bandwidth,String codec});

/// A direct live master, not an archive or a provider-selected rendition.
/// The player supplies a ranking before any media request is issued.
abstract interface class DirectLivePlaylist implements LocalPlaylist {
  void rankVariants(int Function(List<String> labels) choose);
  /// Progress of the active passive tap. No payload is exposed here.
  int get observedBytes;
}

abstract interface class SelectablePlaylist implements LocalPlaylist {
  Future<List<LocalRendition>> renditions();
}

abstract interface class PlaylistRelay {
  Future<LocalPlaylist> open(Uri entry, {required bool Function(Uri) accepts,
      required Map<String,String> Function(Uri) headers,HlsPacketReader? packets});
}

/// This is a property of a platform-supplied line, not a bandwidth
/// measurement. An original-quality tier alone does not prove raw video.
enum SourceEncoding {
  candidate('Raw 候选'), converted('转码标记');
  const SourceEncoding(this.label);
  final String label;
}

/// Steam identifies a media tree by account and a path number distinct
/// from the broadcast ID. Both child manifests and fragments belong to it.
abstract final class SteamMedia {
  static final _account=RegExp(r'^7656119\d{10}$');
  static final _tree=RegExp(r'^[1-9]\d{0,19}$');
  static final _server=RegExp(r'^(?:[a-z0-9-]+\.)*steamserver\.net$');

  static bool _origin(Uri uri) {
    if (uri.scheme!='https' || uri.port!=443 || uri.userInfo.isNotEmpty || uri.hasFragment ||
        uri.toString().length>16384 ||
        !(uri.host=='steamcontent.com' || uri.host.endsWith('.steamcontent.com'))) return false;
    final origin=uri.queryParametersAll['broadcast_origin']?.singleOrNull?.toLowerCase();
    return origin!=null && origin.length<=255 && _server.hasMatch(origin);
  }

  static bool master(Uri uri,{String? account}) {
    if (!_origin(uri)) return false;
    final p=uri.pathSegments;
    return p.length==7 && p[0]=='broadcast' && _account.hasMatch(p[1]) &&
        (account==null || p[1]==account) && _tree.hasMatch(p[2]) && p[3]=='hls_manifest' &&
        p[4]=='0' && p[5].toLowerCase()==uri.host && p[6]=='master.m3u8';
  }

  static bool contains(Uri root,Uri child,{bool playlistOnly=false}) {
    if (!master(root) || child.host!=root.host || !_origin(child)) return false;
    if (child==root) return !playlistOnly;
    // Steam's fragment endpoints include a trailing slash, unlike .m3u8 files.
    final raw=child.pathSegments,base=root.pathSegments;
    final p=raw.length==8 && raw[3]=='segment' && raw.last.isEmpty?raw.take(7).toList():raw;
    if (p.length<7 || p[0]!=base[0] || p[1]!=base[1] || p[2]!=base[2] ||
        p.any((s)=>s.isEmpty || s=='.' || s=='..' || s.contains('/') || s.contains(r'\'))) return false;
    if (p[3]=='hls_manifest') {
      return p[4]=='0' && p[5].toLowerCase()==root.host && p.last.endsWith('.m3u8');
    }
    return !playlistOnly && p.length==7 && p[3]=='segment' && (p[4]=='audio' || p[4]=='video');
  }
}

/// Only public media manifests for the selected broadcast qualify.
abstract final class TwitCastingMedia {
  static final _playlist=RegExp(r'^/tc\.livehls/v1/streams/([1-9]\d{0,31})/hls/[0-9]+\.[0-9]+/media\.m3u8$');
  static String? stream(Uri uri) {
    if (uri.scheme!='https' || uri.port!=443 || uri.hasFragment || uri.userInfo.isNotEmpty ||
        uri.toString().length>16384 || !(uri.host=='twitcasting.tv' || uri.host.endsWith('.twitcasting.tv'))) return null;
    return _playlist.firstMatch(uri.path)?[1];
  }
}

/// A transient choice from one master response. Keep the provider's master
/// as Line.uri so a receiver without local selection support retains audio.
/// The decoder consumes both selected playlists through a single local root.
final class HlsPair {
  const HlsPair({required this.video,required this.audio,required this.bandwidth,
      required this.name,this.language='',this.frameRate=0,this.codecs='',
      this.width=0,this.height=0,this.version=0,this.independent=false});
  final Uri video,audio;
  final String name,language,codecs;
  final int bandwidth,width,height,version;
  final double frameRate;
  final bool independent;
  // A paired selection follows only the same published media families as
  // the live decoder, including child playlists, maps and media redirects.
  static bool permits(String site,Uri uri,{Uri? master}) {
    if (site=='steambroadcast') return master!=null && SteamMedia.contains(master,uri);
    if(uri.scheme!='https' || uri.port!=443 || uri.userInfo.isNotEmpty || uri.hasFragment ||
        uri.toString().length>16384) return false;
    final zones=switch(site) {
      'youtube'=>const ['googlevideo.com','youtube.com','youtube-nocookie.com'],
      'twitch'=>const ['ttvnw.net','live-video.net','twitch.tv','twitchcdn.net'],
      'chzzk'=>const ['akamaized.net'],
      'picarto'=>const ['picarto.tv'],
      _=>const <String>[],
    };
    return zones.any((host)=>uri.host==host || uri.host.endsWith('.'+host));
  }
}

/// Only the declared name and language identify a chosen soundtrack.
typedef AudioIdentity=({String language,String name});

/// Transient media authorization never belongs in the room snapshot.
final class Line {
  Line(
    this.uri, {
    this.quality = '原画',
    this.qualityId,
    Iterable<String> qualityAliases=const [],
    this.declaredSize,
    this.declaredBitrate,
    this.routeId,
    this.formatId,
    this.hlsPair,
    this.audioFile,
    this.vodSequence,
    this.audioOnly = false,
    this.mayBeVoice = false,
    this.lease,
    this.validity,
    this.codec = '',
    this.requestedCodec = '',
    this.carousel,
    this.origin,
    this.label = '',
    Map<String, String> headers = const {},
  }) : headers = Map.unmodifiable(headers),
       qualityAliases=List.unmodifiable(qualityAliases) {
    final audio=audioFile;
    if (audio!=null && (audioOnly || mayBeVoice || hlsPair!=null || vodSequence!=null ||
        carousel!=null || lease!=null || uri==audio || !validTrack(uri) || !validTrack(audio) ||
        headers.keys.any((k)=>!const {'user-agent','referer','accept','origin'}.contains(k.toLowerCase())))) {
      throw const Failure(Problem.malformed,'视频与音轨不匹配');
    }
  }

  static bool validTrack(Uri url)=>url.scheme=='https' && url.userInfo.isEmpty &&
      url.host.isNotEmpty && !url.hasPort && !url.hasFragment && url.toString().length<=8192 &&
      !url.path.toLowerCase().endsWith('.m3u8') && !url.path.toLowerCase().endsWith('.mpd') &&
      const ['bilivideo.com','bilivideo.cn','bilibili.com','hdslb.com','akamaized.net'].any(
        (zone)=>url.host==zone || url.host.endsWith('.'+zone));
  final Uri uri;
  final String quality, codec, label,requestedCodec;
  final CarouselSlot? carousel;
  final SourceEncoding? origin;
  // Stable, provider-declared identifiers only. The media URI remains transient.
  final String? qualityId,routeId,formatId;
  final HlsPair? hlsPair;
  /// A separate, complete audio file from the same on-demand response.
  /// Both tracks share one player clock. Never export the video by itself.
  final Uri? audioFile;
  bool get needsAssembly=>fragmentsOnly || audioFile!=null;
  // A track is independent of the video codec, child playlist addresses
  // and display order. A delivery attempt, in contrast, uses all three URLs.
  AudioIdentity? get audioIdentity {
    final pair=hlsPair;
    return pair==null?null:(language:pair.language.toLowerCase(),name:pair.name.trim());
  }
  Object get deliveryKey {
    if (audioFile case final sound?) return (uri,sound);
    final pair=hlsPair;
    return pair==null?uri:(uri,pair.video,pair.audio,audioIdentity);
  }

  // If offered, uri is the whole-file fallback at this exact quality.
  // Otherwise it identifies the sequence and is never a standalone input.
  final VodSequence? vodSequence;
  bool get fragmentsOnly=>vodSequence!=null && uri==vodSequence!.first;
  final List<String> qualityAliases;
  /// Provider metadata only. Decoder output is measured separately.
  final ({int width,int height})? declaredSize;
  final int? declaredBitrate;
  String get tierKey=>qualityId?.isNotEmpty==true?qualityId!:quality;
  bool sameTier(Line other)=>tierKey==other.tierKey && audioOnly==other.audioOnly;

  /// Refresh a live manifest only within the selected transport. A different
  /// origin, codec, route, or set of headers requires a separate connection.
  bool canContinue(Line original)=>
      audioFile==null && original.audioFile==null &&
      vodSequence==null && original.vodSequence==null &&
      hlsPair==null && original.hlsPair==null && _sameTransport(original);

  bool canContinueCapture(Line original) {
    final current=hlsPair,old=original.hlsPair;
    if(current==null || old==null) return canContinue(original);
    bool same(Uri a,Uri b)=>a.scheme=='https' && b.scheme=='https' &&
        a.origin==b.origin && a.path==b.path && a.userInfo.isEmpty && b.userInfo.isEmpty;
    return _sameTransport(original) && current.name==old.name && current.language==old.language &&
        current.width==old.width && current.height==old.height && current.codecs==old.codecs &&
        current.frameRate==old.frameRate && same(current.video,old.video) && same(current.audio,old.audio);
  }

  bool _sameTransport(Line original)=>
      lease==null && original.lease==null && carousel==null && original.carousel==null && sameTier(original) &&
      routeId==original.routeId && formatId==original.formatId && codec==original.codec &&
      requestedCodec==original.requestedCodec &&
      const {'http','https'}.contains(uri.scheme) && uri.scheme==original.uri.scheme &&
      uri.userInfo.isEmpty && original.uri.userInfo.isEmpty &&
      uri.host.isNotEmpty && original.uri.host.isNotEmpty &&
      uri.origin==original.uri.origin && uri.path==original.uri.path &&
      headers.length==original.headers.length &&
      headers.entries.every((e)=>original.headers[e.key]==e.value);
  bool get isFlvStream {
    final path=uri.path.toLowerCase();
    if(path.endsWith('.m3u8') || formatId=='hls') return false;
    return formatId=='flv' || path.endsWith('.flv') ||
        label=='flv' || label.startsWith('flv · ');
  }
  bool get isLivePlaylist {
    final path=uri.path.toLowerCase();
    if (isFlvStream || path.endsWith('.ts') || path.endsWith('.m4s') || path.endsWith('.mp4')) return false;
    return formatId=='hls' || const {'hls','ts','fmp4'}.contains(label) || path.endsWith('.m3u8');
  }
  final bool audioOnly;
  /// The provider supports both speech and video on the same delivery.
  /// Still require rendered video if the actual media contains a video track.
  final bool mayBeVoice;
  final MediaLease? lease;
  final MediaValidity? validity;
  final Map<String, String> headers;
}

final class StreamInfo {
  StreamInfo(
    this.room,
    Iterable<Line> options, {
    Map<String, String> levels = const {},
    Map<String, String> levelNotes = const {},
    Map<String,Set<String>> levelCodecs=const {},
    Map<String,Set<String>> levelAliases=const {},
    Set<String> manualLevels=const {},
    Set<String> internalLevels=const {},
    Set<String> unavailableLevels=const {},
    this.currentLevel = '',
    this.replayFallback=false,
    this.unratedFallback=false,
    Map<String, String> routes = const {},
    this.currentRoute = '',
    this.episodes,
    this.videoFiles,this.episodeContentIds=const {},
    this.previewFrames,
    this.annotations,
    this.cursorComments,
    this.lyrics,
    this.cacheAudio,
    this.cloudProgress,
    this.initialLevel,
    this.externalSelection,
    this.progressive,
  }) : levels = Map.unmodifiable(levels),
       levelNotes = Map.unmodifiable(levelNotes),
       levelAliases=Map.unmodifiable({
         for(final row in levelAliases.entries) row.key:Set<String>.unmodifiable(row.value),
       }),
       levelCodecs=Map.unmodifiable({
         for(final row in levelCodecs.entries) row.key:Set<String>.unmodifiable(row.value),
       }),
       manualLevels=Set.unmodifiable(manualLevels),
       internalLevels=Set.unmodifiable(internalLevels),
       unavailableLevels=Set.unmodifiable(unavailableLevels),
       routes = Map.unmodifiable(routes),
       lines = List.unmodifiable(options) {
    if (lines.isEmpty) throw const Failure(Problem.unavailable, '暂无可播放线路');
  }
  /// Use a freshly parsed playlist for initial selection only. A later manual
  /// switch or failure recovery must go through the provider again.
  factory StreamInfo.renditions(Room room,Map<String,List<Line>> alternatives,String chosen,
      {bool Function()? current,Future<List<Room>> Function()? episodes,bool replayFallback=false,
      bool reuseInitialLevels=true,
      CursorComments? cursorComments,
      Map<String,({String label,String reason})> unavailable=const {}}) {
    final levels=<String,String>{};
    final candidates=<String,List<Line>>{};
    for (final entry in alternatives.entries) {
      if (entry.value.isEmpty) continue;
      levels[entry.key]=entry.value.first.quality;
      candidates[entry.key]=List.unmodifiable(entry.value);
    }
    // Notes can also describe playable options. Only an explicit absence
    // of a permitted rendition makes the corresponding menu item disabled.
    final disabled=<String,String>{};
    for (final entry in unavailable.entries) {
      if (candidates.containsKey(entry.key)) continue;
      levels[entry.key]=entry.value.label;
      disabled[entry.key]=entry.value.reason;
    }
    final locked=disabled.keys.toSet();
    final lines=candidates[chosen];
    if (lines==null) throw const Failure(Problem.unavailable,'选择的画质未返回播放线路');
    final codecs=<String,Set<String>>{
      for(final item in candidates.entries) item.key:{for(final line in item.value) line.codec},
    };
    // A remembered selection may refer to a tier other than the one
    // currently playing. Carry identities, never the other delivery URLs.
    final aliases=<String,Set<String>>{};
    for (final entry in candidates.entries) {
      final previous=entry.value.expand((l)=>l.qualityAliases).where((v)=>v.isNotEmpty).toSet();
      if (previous.isNotEmpty) aliases[entry.key]=previous;
    }
    final manual=<String>{
      for(final item in candidates.entries) if(item.value.every((line)=>line.audioOnly)) item.key,
    };
    // Receivers need an actual playable file or master, never the first
    // fragment of a recording or a decoder-local audio/video selection.
    final internal=<String>{
      for (final e in candidates.entries)
        if (e.value.every((line)=>line.needsAssembly)) e.key,
    };
    final privateInputs=candidates.values.any((items)=>
        items.any((line)=>line.hlsPair!=null || line.needsAssembly));
    (StreamInfo,int) external(Line selected) {
      final usable=<String,List<Line>>{};
      String? key;
      int index=0;
      for(final entry in candidates.entries) {
        final direct=entry.value.where((line)=>line.hlsPair==null && !line.needsAssembly).toList();
        if(direct.isEmpty) continue;
        usable[entry.key]=direct;
        final slot=direct.indexWhere((line)=>selected.hlsPair==null
            ?identical(line,selected):line.uri==selected.uri);
        if(slot>=0 && key==null) { key=entry.key;index=slot; }
      }
      if(key==null) throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
      return (StreamInfo.renditions(room,usable,key,current:current,episodes:episodes,reuseInitialLevels:reuseInitialLevels,
          cursorComments:cursorComments),index);
    }
    final age=Stopwatch()..start();
    return StreamInfo(room,lines,levels:levels,currentLevel:chosen,levelAliases:aliases,
        cursorComments:cursorComments,levelNotes:disabled,unavailableLevels:locked,
        levelCodecs:codecs,manualLevels:manual,internalLevels:internal,episodes:episodes,replayFallback:replayFallback,
        externalSelection:privateInputs?external:null,
        currentRoute:lines.first.routeId??'',initialLevel:reuseInitialLevels?(key) {
      if (current!=null && !current()) throw const Failure(Problem.cancelled,'播放来源已更换');
      final other=candidates[key];
      if (other==null || age.elapsed>const Duration(seconds:10)) return null;
      return StreamInfo(room,other,levels:levels,currentLevel:key,levelAliases:aliases,
          cursorComments:cursorComments,levelNotes:disabled,unavailableLevels:locked,
          levelCodecs:codecs,manualLevels:manual,internalLevels:internal,episodes:episodes,replayFallback:replayFallback,
          externalSelection:privateInputs?external:null,
          currentRoute:other.first.routeId??'');
    }:null);
  }
  final StreamInfo? Function(String key)? initialLevel;
  final (StreamInfo,int) Function(Line line)? externalSelection;
  /// Optional, on-demand request for a complete file at this same quality.
  /// The result is never added to the original set of separate tracks.
  final Future<StreamInfo> Function()? progressive;
  Future<StreamInfo> independentVideo() async {
    final fetch=progressive;
    if (fetch==null) {
      if (videoFiles!=null || lines.any((line)=>line.audioFile!=null)) {
        throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
      }
      return this;
    }
    final result=await fetch().timeout(const Duration(seconds:12));
    if (!room.sameEpisode(result.room) || currentLevel!=result.currentLevel ||
        result.videoFiles!=null || result.lines.any((line)=>line.needsAssembly || line.audioOnly)) {
      throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
    }
    return result;
  }

  (StreamInfo,int) forExternal(int index) {
    if (videoFiles!=null || lines[index].needsAssembly) {
      throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
    }
    return externalSelection?.call(lines[index])??(this,index);
  }
  // Prefer the exact delivery when multiple CDNs carry the same track.
  // Never treat a default soundtrack as a match for a missing selection.
  int? audioIndex(AudioIdentity track,{String? route,String? tier}) {
    int? first;
    for (final (index,line) in lines.indexed) {
      if (line.audioIdentity!=track || tier!=null && line.tierKey!=tier) continue;
      if (route!=null && route.isNotEmpty && line.routeId==route) return index;
      first??=index;
    }
    return first;
  }

  CarouselSlot? get carousel=>lines.first.carousel;
  final Room room;
  final List<Line> lines;
  final Map<String, String> levels, routes, levelNotes;
  final Map<String,Set<String>> levelCodecs;
  final Map<String,Set<String>> levelAliases;
  final Set<String> manualLevels;
  final Set<String> internalLevels;
  final Set<String> unavailableLevels;
  final String currentLevel, currentRoute;
  /// Re-resolve one other public rendition on a failed start, when the
  /// provider guarantees that both refer to the same finite recording.
  final bool replayFallback;
  /// A last-resort playlist with no verifiable quality. An automatic repair
  /// can cross this boundary without changing a user's saved tier.
  final bool unratedFallback;
  final Future<List<Room>> Function()? episodes;
  final VideoFiles? videoFiles;
  final Map<RoomId,String> episodeContentIds;

  // A page selection has a current ordinal, but a saved CID may predate
  // a reorder. Index the current response once for playback and the menu.
  // Season episodes have their own stable episode ID even if files repeat.
  late final Set<String> _sharedPageCids=_findSharedPages();
  Set<String> _findSharedPages() {
    if (episodeContentIds.length<2) return const {};
    final seen=<String>{},shared=<String>{};
    for (final entry in episodeContentIds.entries) {
      if (entry.key.source=='replay' && entry.key.value.startsWith('bilibili:') &&
          entry.value.isNotEmpty && !seen.add(entry.value)) shared.add(entry.value);
    }
    return shared;
  }

  bool sharedPageFile(String? cid)=>cid!=null && _sharedPageCids.contains(cid);
  bool get sharedVideoPage=>sharedPageFile(episodeContentIds[room.id]??
      annotations?.chapter?.cid??videoFiles?.cid??room.episodeCid);

  /// Current provider response only. Never resolve a page from a stored
  /// music position or use the queue's page number as a content id.
  String? get songContentId=>videoFiles?.cid??annotations?.chapter?.cid??
      episodeContentIds[room.id]??cloudProgress?.cid;
  final Future<FrameIndex?> Function()? previewFrames;
  final VideoAnnotations? annotations;
  final CloudProgressTarget? cloudProgress;
  final CursorComments? cursorComments;
  VideoTextSource? get timedText=>annotations??cursorComments;
  /// Only requested while displaying synchronized lyrics.
  final Future<String?> Function()? lyrics;
  final void Function(Line selected,bool Function() current)? cacheAudio;
}

/// Fetch a newly authorized media URL only when the user requests a variant.
abstract interface class PreferredPlayback implements Source {
  Future<StreamInfo> resolveWith(Room room,String codec);
}

/// A status check or catalogue entry can prewarm an initial playback.
/// A consumer renewing a previous selection must read the current detail.
abstract interface class FreshPlaybackSource implements Source {
  Future<StreamInfo> resolveFresh(Room room,String codec);
}

/// A public channel may restart under the same stable presenter. This
/// capability is only for the foreground live player after a transport
/// failure. Recording and chat stay bound to their original broadcast.
abstract interface class PresenterRecovery implements Source {
  Future<StreamInfo> refreshPresenter(Room previous);
}

/// A presenter may have several directory entries for the same show.
/// Pass the failed routes along so the first such entry cannot hide the
/// only remaining delivery on a later page.
abstract interface class PresenterLineRecovery implements PresenterRecovery {
  Future<StreamInfo> refreshPresenterLine(Room previous,Line selected,Set<Object> failed);
}

/// Recovery can skip optional codec discovery while retaining the user's tier.
abstract interface class RecoverySource {
  Future<StreamInfo> recover(Room room,{required String level,required String route,required String codec});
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
abstract interface class AccountSnapshotSource implements BatchStatusSource {}

abstract interface class BroadcastMatch {
  Future<Room> matchBroadcast(Room saved, Room current);
}

abstract interface class StatusSource {
  Future<Room> status(Room room);
}

/// An unattended check only needs to know whether an existing room is
/// broadcasting. Explicit follow refreshes can also verify the presenter.
abstract interface class LiveCheckSource implements StatusSource {
  Future<Room> checkLive(Room room);
}

/// A partial map is permitted. Only entries keyed by their requested
/// identity can be used without an individual lookup.
abstract interface class BatchStatusSource implements StatusSource {
  Future<Map<RoomId, Room>> statusBatch(List<Room> rooms);
}

abstract interface class JsonPoster {
  Future<String> postJson(
    Uri uri,
    Json body, {
    required Map<String, String> headers,
  });
}

/// Bounded, read-only bytes from the public transport. A media playlist
/// or account is never passed to the packet decoder.
abstract interface class PublicBytes {
  Future<Uint8List> readPublicBytes(Uri url,{required Map<String,String> headers,required int maxBytes});
}

/// Stateless binary calls to public provider endpoints only.
abstract interface class PublicBinaryPoster {
  Future<Uint8List> postBinary(Uri uri, Uint8List body, {
    required Map<String,String> headers,
    required int maxBytes,
    required Duration timeout,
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
  Future<Duplex> guest(Uri source,Uri target,{required String name,required Map<String,String> headers,
      void Function()? ensureSubscribed});
}

/// A provider can ask about the active session without receiving raw cookies.
abstract interface class AccountContext implements Transport {
  int get generation;
  Future<String?> deviceId();
  Future<bool> hasLogin();
  Transport get anonymous;
}

/// A room page may redirect to a public numeric address. The client
/// resolves only the first response and never navigates to that location.
abstract interface class DouyuRoomPages {
  Future<String?> douyuRoomNumber(String name,{required bool redirectOnly});
}

/// Expand only known public short-link formats. The caller must still
/// recognize the returned room on the intended platform.
abstract interface class PublicRoomRedirects {
  Future<Uri?> expandedRoomLink(Uri source,{Uri? Function(Uri,String)? canonicalPage});
}

abstract interface class Transport {
  Future<String> read(
    Uri url, {
    Map<String, String> headers,
    Map<String, String>? form,
    int maxBytes,
  });
}

/// A single monotonic deadline shared by account selection, connecting
/// and reading a response. An expired optional lookup may not start a
/// second request or change the result of a later fallback.
final class RequestDeadline {
  RequestDeadline(this.limit);
  final Duration limit;
  final Stopwatch _elapsed=Stopwatch()..start();
  Duration get remaining=>limit-_elapsed.elapsed;
  bool get expired=>remaining<=Duration.zero;
}

abstract interface class DeadlineTransport implements Transport {
  @override
  Future<String> read(Uri url,{Map<String,String> headers,Map<String,String>? form,
      int maxBytes,RequestDeadline? deadline});
}

final class HostMatch {
  const HostMatch(this.room,{this.followers,this.description=''});
  factory HostMatch.fromRoom(Room room)=>HostMatch(room,
      followers:room.facts?.followers,description:room.facts?.introduction??'');
  final Room room;
  final int? followers;
  final String description;
}

/// A filtered provider page can be empty even when its underlying catalogue
/// has a next page. A reader belongs to one query, separate from the home feed.
typedef RoomSearchPage=({List<Room> rooms,bool more});
typedef RoomQuery=Future<RoomSearchPage> Function(int page);

/// Normalized inputs captured by a directory reader. Category names depend
/// on the catalog language only. Broadcast selection affects room lists.
abstract interface class LocalizedDirectory implements Source {
  String get catalogLanguage;
  String get broadcastFilter;
}

/// The primary directory and each category get independent readers even
/// when they originate from the same provider instance.
abstract interface class PagedRoomDirectory implements Source {
  RoomQuery openDirectory({String? area});
}

/// Some feeds repeat a host with revised public details on subsequent
/// pages. A null result withdraws an ambiguous identity for that reader.
abstract interface class ListingRevisions implements Source {
  Room? reviseListing(Room previous,Room incoming,{required bool search});
}

abstract interface class PagedRoomSearch implements Source {
  RoomQuery openRoomSearch(String keyword);
}

abstract interface class HostSearch implements Source {
  Future<List<HostMatch>> findHosts(String query,{required int page});
}

/// Some hosts can be found only while one of their programmes is live.
/// Keep the original feed continuation even when a page has no such hosts.
abstract interface class PagedHostSearch implements HostSearch {
  RoomQuery openHostSearch(String keyword);
}

/// A URL may identify one broadcast rather than a durable room. A provider
/// can resolve that identity on explicit submission, never while typing.
abstract interface class SharedRoomSource implements Source {
  Future<Room> resolveSharedRoom(Room candidate);
}

/// Presenter directories where a search can expand a share, walk a feed
/// and read a profile. Both tabs use the same underlying presenter query.
/// Check before issuing another request, without stopping any shared read.
abstract interface class ScopedPresenterLookup implements SharedRoomSource,
    PagedRoomSearch, PagedHostSearch {
  @override
  RoomQuery openRoomSearch(String keyword,{bool Function()? current});
  @override
  Future<Room> resolveSharedRoom(Room candidate,{bool Function()? current});
}

abstract interface class Source {
  String get id;
  String get title;
  Set<Capability> get capabilities;
  Room? recognize(String input);
  Future<List<Room>> browse({String keyword, int page});
  Future<StreamInfo> resolve(Room room);
}

/// Reconcile old game numbers with directory slugs within one import or
/// saved list. A caption, list position or numeric ID alone proves no alias.
final class TwitchAreaIndex {
  TwitchAreaIndex(Iterable<Json> rows) {
    for (final row in rows) {
      if ((row['platform']??row['source']).toString().trim().toLowerCase()!='twitch') continue;
      final id=DirectoryArea.twitchNumber(row);
      if (id.isEmpty) continue;
      final area=DirectoryArea.stored('twitch',row);
      if (!area.valid || area.code==id) continue;
      _names.update(id,(v)=>v==area.code?v:'',ifAbsent:()=>area.code);
      _numbers.update(area.code,(v)=>v==id?v:'',ifAbsent:()=>id);
    }
  }

  // Only an explicit one-to-one pair from the same public category can
  // complete a number-only bookmark. Never infer a slug from a title.
  factory TwitchAreaIndex.directory(AreaLabels labels,Iterable<Json> saved) =>
      TwitchAreaIndex([
        ...saved,
        for (final pair in labels.gameIds.entries)
          if (labels.containsKey(pair.key) && DirectoryArea._gameSlug.hasMatch(pair.key) &&
              DirectoryArea._gameNumber.hasMatch(pair.value) && pair.key!=pair.value)
            {'source':'twitch','code':pair.key,'legacyGameId':pair.value},
      ]);

  final _names=<String,String>{};
  final _numbers=<String,String>{};

  // Never overwrite a conflicting pair, and leave unknown numbers available
  // for export rather than sending them to a slug-only directory endpoint.
  Json enrich(Json row) {
    final address=DirectoryArea.stored('twitch',row);
    if (!address.valid) return row;
    final source=DirectoryArea.twitchNumber(row);
    final id=source.isEmpty?_numbers[address.code]??'':source;
    if (id.isEmpty) return row;
    final slug=_names[id]??'';
    if (slug.isEmpty || _numbers[slug]!=id) return row;
    if (source.isEmpty) return {...row,'legacyGameId':id};
    if (address.code==id) return {...row,'shortName':slug};
    return row;
  }
}

/// Keys are opaque within their provider. A bookmark must store both.
/// Two-part display labels use the separator " · " for the parent tab.

class DirectoryArea {
  const DirectoryArea._(this.site,this.code,this.type,[this.youtubeReference='']);

  /// These public directories have exactly one browsable official section.
  static const single=<String,({String type,String code,String label})>{
    'steambroadcast':(type:'community',code:'trending',label:'热门社区直播'),
    'bigo':(type:'public',code:'72',label:'公开推荐'),
    'jdlive':(type:'official',code:'featured',label:'精选直播购物'),
    'weibo':(type:'recommendation',code:'live',label:'公开推荐'),
  };
  final String site, code, type;
  /// A public category destination, separate from the stable local key.
  /// Preview-only shelves and older hash-only bookmarks have no destination.
  final String youtubeReference;

  static const sections=<String,({String type,Map<String,String> labels})>{
    'sixroom':(type:'official',labels:{'all':'全部','song':'歌区','dance':'舞区','talk':'脱口秀','face':'星颜','party':'派对'}),
    'fc2live':(type:'public',labels:{'all':'全部公开直播','1':'闲聊','2':'游戏 / 作业','4':'视频','9':'音频','5':'其他'}),
    '17live':(type:'region',labels:{'JP':'日本','TW':'台湾','HK':'香港'}),
    'niconico':(type:'recent',labels:{'common':'综合','try':'创作与挑战','live':'游戏',
      'req':'视频介绍','face':'露脸直播','totu':'连麦互动','vtuber':'VTuber'}),
    'pandalive':(type:'directory',labels:{'public':'公开直播','newbj':'新人主播'}),
    'kilakila':(type:'timeline',labels:{'0':'热门直播','107':'萌星推荐'}),
  };

  /// Client URLs encode the directory kind. Legacy databases store it in a
  /// separate column. Keep that column on export, including for same-ID tabs.
  static String youtubeKey(String browse,String params)=>
      'yt.'+sha256.convert(utf8.encode(jsonEncode([browse,params]))).toString();
  static final _youtubeHash=RegExp(r'^yt\.[a-f0-9]{64}$');
  static final _youtubeBrowse=RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _youtubeParams=RegExp(r'^[A-Za-z0-9_+/=-]{1,1024}$');

  /// An optional address may enrich a bookmark, never redirect it.
  DirectoryArea withYoutubeReference(String? reference) {
    if (site!='youtube' || youtubeReference.isNotEmpty || !_youtubeHash.hasMatch(code) ||
        reference==null || reference.isEmpty || reference.length>1153) return this;
    final parsed=DirectoryArea(site,reference,type);
    return parsed.youtubeReference.isNotEmpty && parsed.code==code?parsed:this;
  }

  // Neon used areaId for the numeric game ID and shortName for the
  // slug. Astra's savedAreas uses code for routing. Keep the platform
  // number for lossless export, separate from bookmark and playback keys.
  static final _gameNumber=RegExp(r'^[1-9][0-9]{0,23}$');
  static final _gameSlug=RegExp(r'^[a-z0-9][a-z0-9._-]{0,95}$');
  static String twitchNumber(Json row) {
    final original=(row['legacyGameId']??row['areaId']??row['code']??'').toString().trim();
    return _gameNumber.hasMatch(original)?original:'';
  }

  factory DirectoryArea.stored(String site,Json row) {
    final raw=(row['areaId']??row['code']??'').toString().trim();
    final type=(row['areaType']??'').toString().trim();
    if (site=='youtube') {
      final saved=row['code'],reference=row['youtubeReference'];
      // Merged records can carry both a local hash and a legacy areaId.
      // A conflicting legacy endpoint cannot replace the local identity.
      final area=saved is String && _youtubeHash.hasMatch(saved)
          ?DirectoryArea(site,saved,type).withYoutubeReference(raw)
          :DirectoryArea(site,raw,type);
      return reference is String?area.withYoutubeReference(reference):area;
    }
    if (site=='twitch' && _gameNumber.hasMatch(raw)) {
      final short=row['shortName'];
      if (short is String && short.trim().isNotEmpty) {
        final name=short.trim().toLowerCase();
        return DirectoryArea(site,_gameSlug.hasMatch(name)?name:'',type);
      }
    }
    return DirectoryArea(site,raw,type);
  }

  factory DirectoryArea(String platform,String raw,[String kind='']) {
    final site=platform.trim().toLowerCase();
    var code=raw.trim();
    var type=kind.trim();
    if(site=='youtube') {
      // Neon persisted browseId/params and repeated browseId in areaType.
      // Split once because the public parameter can itself contain slashes.
      final slash=code.length<=1153?code.indexOf('/'):-1;
      if(slash>0 && slash<=128) {
        final browse=code.substring(0,slash),params=code.substring(slash+1);
        if((type.isEmpty || type==browse) && browse!='preview' &&
            _youtubeBrowse.hasMatch(browse) && _youtubeParams.hasMatch(params)) {
          return DirectoryArea._(site,youtubeKey(browse,params),'',code);
        }
      }
    }
    if (site=='cc') {
      // Stored CC specials use a colon, while the original Astra route
      // used a hyphen. They refer to one bookmark, never to a game id.
      if (code.startsWith('official:')) code='official-'+code.substring(9);
      if (code.startsWith('official-') && type.isEmpty) type='official';
    }
    if (site=='twitch') code=code.toLowerCase();
    if (site=='kick') {
      code=code.toLowerCase();
      if (type.isEmpty) type='subcategory';
    }
    if (site=='twitcasting' && (type.isEmpty || type=='category')) type='directory';
    if (site=='inke' && type.isEmpty) type='showcase';
    if (site=='baidulive' && type.isEmpty) type='official';
    if (site=='17live') code=code.toUpperCase();
    if (site=='fc2live' && code=='3') code='2';
    final tabs=sections[site];
    if (tabs!=null && type.isEmpty && tabs.labels.containsKey(code)) type=tabs.type;
    final section=single[site];
    if (section!=null && code==section.code && type.isEmpty) type=section.type;
    if (site=='acfun') {
      final parts=code.split(',');
      if (parts.length==2 && (type.isEmpty || type==parts.first)) {
        type=parts.first;
        code=parts.last;
      }
    } else if (site=='chzzk') {
      // Neon writes type and slug separately to backups and comma-joins
      // them on room cards. Keep their identity equal in both directions.
      final split=code.indexOf(',');
      if (split>0) {
        final prefix=code.substring(0,split);
        if (type.isEmpty || type==prefix) {
          type=prefix;
          code=code.substring(split+1);
        } else {
          type=''; // disagreeing type and category key
        }
      } else if (code=='popular' && type.isEmpty) {
        type='directory';
      }
    } else if (site=='kugoulive' && type.isEmpty) {
      type='official';
    } else if (site=='showroom' && type.isEmpty) {
      type='genre';
    } else if (site=='picarto' && type.isEmpty) {
      type=code=='live'?'directory':'category';
    } else if (site=='missevan' || site=='tiktok') {
      final scopes=site=='missevan' ? const {'catalog','list','tag'} :
          const {'gaming','lifestyle','action'};
      type=type.toLowerCase();
      if (site=='missevan') {
        type=switch(type) {'catalog_id'=>'catalog','tag_id'=>'tag','type'||'list_type'=>'list',_=>type};
      }
      final dot=code.indexOf('.');
      if (dot>0 && dot<code.length-1) {
        final prefix=code.substring(0,dot).toLowerCase();
        if (scopes.contains(prefix) && (type.isEmpty || type==prefix)) {
          type=prefix;
          code=code.substring(dot+1);
        }
      }
      if (type.isEmpty && site=='missevan') type='catalog';
    }
    return DirectoryArea._(site,code,type);
  }

  Uri? get officialPage {
    if (site!='cc' || type!='official' || !valid) return null;
    return Uri.https('cc.163.com','/'+code.substring(9)+'/',
        const {'open':'blizzardtv','from':'8382','platform':'ds'});
  }
  String get backupCode=>youtubeReference.isNotEmpty?youtubeReference:
      officialPage==null?code:'official:'+code.substring(9);
  String get backupType=>youtubeReference.isEmpty?type:
      youtubeReference.substring(0,youtubeReference.indexOf('/'));

  bool get scoped=>site=='missevan' || site=='tiktok' || site=='chzzk' || site=='acfun';
  String get key=>site+':'+(scoped?type+':':'')+
      (site=='tiktok' && type=='gaming' ? code.replaceAll(RegExp(r'\s+'),'_') : code);
  String get route {
    if (youtubeReference.isNotEmpty) return youtubeReference;
    if (!scoped || type.isEmpty) return code;
    if (site=='acfun') return type+','+code;
    if (site=='chzzk') return type=='directory'?code:type+','+code;
    final path=site=='tiktok' && type=='gaming' ? code.replaceAll(RegExp(r'\s+'),'_') : code;
    return type+'.'+path;
  }

  bool get valid {
    if (!RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(site) ||
        !RegExp(r'^[\w,.-]{0,96}$').hasMatch(type)) return false;
    final section=single[site];
    if (section!=null) return code==section.code && type==section.type;
    final tabs=sections[site];
    if (tabs!=null) return type==tabs.type && tabs.labels.containsKey(code);
    if (site=='youtube') return type.isEmpty && _youtubeHash.hasMatch(code);
    if (site=='baidulive') return type=='official' && RegExp(r'^[a-z][a-z0-9_]{0,31}$').hasMatch(code);
    if (site=='inke') return type=='showcase' &&
        (code=='Live_top_pc' || RegExp(r'^[a-zA-Z0-9]{1,64}$').hasMatch(code));
    if (site=='xiaohongshu') return RegExp(r'^\d{1,8}$').hasMatch(code);
    if (site=='cc') {
      if (type=='official') return RegExp(r'^official-[1-9]\d{0,15}$').hasMatch(code);
      return (type.isEmpty || RegExp(r'^\d{1,16}$').hasMatch(type)) &&
          RegExp(r'^(?:live|0|[1-9]\d{0,15})$').hasMatch(code);
    }
    if (site=='twitch') return _gameSlug.hasMatch(code);
    if (site=='kick') return type=='subcategory' && RegExp(r'^[a-z0-9:+_-]{1,100}$').hasMatch(code);
    if (site=='twitcasting') return type=='directory' && code.length<=100 &&
        RegExp(r'^[a-zA-Z0-9_]+(?:\.[a-zA-Z0-9_]+)*$').hasMatch(code);
    if (site=='acfun') {
      return (type.isEmpty || RegExp(r'^\d{1,12}$').hasMatch(type)) && RegExp(r'^[1-9]\d{0,11}$').hasMatch(code);
    }
    if (site=='kugoulive') return type=='official' && RegExp(r'^\d{1,8}$').hasMatch(code) &&
        !const {'3001','3009','3014','3015'}.contains(code);
    if (site=='chzzk') {
      if (type=='directory') return code=='popular';
      return RegExp(r'^[A-Za-z_]{1,32}$').hasMatch(type) && code.isNotEmpty && code.length<=128 &&
          !const {'.','..'}.contains(code) && !RegExp(r'[\s/\\%?#,\x00-\x1f\x7f]').hasMatch(code);
    }
    if (site=='showroom') return type=='genre' && RegExp(r'^(?:0|[1-9]\d{0,17})$').hasMatch(code);
    if (site=='picarto') return type=='directory' && code=='live' ||
        type=='category' && RegExp(r'^[1-9]\d{0,17}$').hasMatch(code);
    if (site=='missevan') {
      return const {'catalog','list','tag'}.contains(type) && RegExp(r'^[1-9]\d{0,17}$').hasMatch(code);
    }
    if (site=='tiktok') {
      if (type.isEmpty) return const {'gaming','lifestyle','action'}.contains(code);
      return const {'gaming','lifestyle','action'}.contains(type) &&
          code.isNotEmpty && code.runes.length<=128 && !RegExp(r'[/\\%?#\x00-\x1f\x7f]').hasMatch(code) &&
          !const {'.','..'}.contains(code);
    }
    return RegExp(r'^[\w,.-]{1,96}$').hasMatch(code);
  }
}

/// An immutable directory response. The picture and parent belong to the
/// same response as the label, including paged searches and partial loads.
final class AreaLabels extends UnmodifiableMapView<String,String> {
  AreaLabels(Map<String,String> values,Map<String,Uri> images,
      {Map<String,String> parents=const {},Map<String,String> references=const {},
       Map<String,String> gameIds=const {}})
      : artwork=Map.unmodifiable(images),types=Map.unmodifiable(parents),
        references=Map.unmodifiable(references),gameIds=Map.unmodifiable(gameIds),
        super(Map<String,String>.unmodifiable(values));
  final Map<String,Uri> artwork;
  final Map<String,String> types,references;
  /// Slug to catalog number. The numeric identifier is for backup/restore
  /// and can never be used directly to browse a Twitch game.
  final Map<String,String> gameIds;
}

abstract interface class AreaSource implements Source {
  Future<Map<String,String>> categories();
  Future<List<Room>> area(String area, int page);
}

/// Resolve a navigation title from the provider's latest public channel
/// list. An individual programme's subject tag can be more specific.
abstract interface class ChannelLabels implements AreaSource {
  String? channelLabel(String code);
}

/// Groups are additional filters, never part of an area's saved identity.
/// Categories and memberships must come from the same directory snapshot.
typedef AreaIndex=({Map<String,String> categories,Map<String,Set<String>> groups});

abstract interface class GroupedAreas implements AreaSource {
  Future<AreaIndex> groupedCategories();
}

/// A continuation belongs to this exact group, query and account. The
/// same continuation may be retried after a transport error.
typedef AreaNext=Future<AreaPage> Function();

final class AreaPage {
  const AreaPage(this.index,{this.next,this.discovered});
  /// Some searches filter a locally expanded default catalog. A complete
  /// unfiltered snapshot and its own next cursor travel together. Remote
  /// search results that are independent of the directory leave this null.
  final AreaPage? discovered;
  final AreaIndex index;
  final AreaNext? next;
}

/// A tag identifies a filter only. A game retains the same slug in search,
/// in a filtered list and when used as a fallback on another device.
final class AreaCatalog {
  const AreaCatalog({required this.first,required this.tags,required this.byTag,required this.find});
  final AreaPage first;
  final Map<String,String> tags;
  final Future<AreaPage> Function(String) byTag,find;
}

abstract interface class PagedAreas implements GroupedAreas {
  Future<AreaCatalog> openAreas();
}

/// An official directory shortcut opens its room without an empty grid.
abstract interface class RoomAreaSource implements AreaSource {
  Room? roomForArea(String code);
}

abstract interface class SearchableAreas implements AreaSource {
  Future<Map<String,String>> searchAreas(String keyword);
}

typedef AreaReference=({String code,String name,String parent});

/// Douyin category links encode one or more (type,id) pairs. The directory
/// API takes (id,type); type zero is a real category, not an absent value.
abstract final class DouyinPartition {
  static final _id=RegExp(r'^[1-9][0-9]{0,23}$');
  static final _type=RegExp(r'^[0-9]{1,3}$');

  static AreaReference? parse(String input,{String name=''}) {
    if (input.length>4096) return null;
    var text=input.trim().replaceAll('，',',');
    if (text.contains('://')) {
      final uri=Uri.tryParse(text);
      if (uri==null || !const {'https','http'}.contains(uri.scheme) ||
          !const {'live.douyin.com','www.douyin.com'}.contains(uri.host) || uri.userInfo.isNotEmpty ||
          uri.hasPort && uri.port!=80 && uri.port!=443) return null;
      final segments=uri.pathSegments.where((s)=>s.isNotEmpty).toList();
      if (uri.host=='live.douyin.com' && segments.length==2 &&
          const {'category','categorynew'}.contains(segments.first)) {
        text=segments.last;
      } else {
        final params=uri.queryParametersAll;
        final numbers=params['partition']??params['partition_id'];
        final types=params['partition_type'];
        if (numbers==null || numbers.length!=1 || types==null || types.length!=1) return null;
        text=numbers.single+','+types.single;
      }
    }
    final comma=text.split(',');
    final pieces=comma.length==2?[comma.last.trim(),comma.first.trim()]:text.split('_');
    if (pieces.length<2 || pieces.length>12 || pieces.length.isOdd) return null;
    for (var i=0;i<pieces.length;i+=2) {
      if (!_type.hasMatch(pieces[i]) || !_id.hasMatch(pieces[i+1])) return null;
    }
    final code=pieces.last+','+pieces[pieces.length-2];
    return (code:code,name:name.trim().isEmpty?code:name.trim(),
        parent:pieces.length>2?pieces[1]+','+pieces[0]:'');
  }
}

abstract interface class RoomPartitionSource implements SearchableAreas {
  Future<AreaReference?> partitionForRoom(Room room);
}

typedef CoverRequest = ({Future<Uint8List?> image, void Function() release});
typedef ImageStorage=({int memory,int count,int bytes,int files,bool available});

/// Release only disposable memory. Mounted views keep their current images
/// and must not schedule another fetch in response to a pressure signal.
abstract interface class ReclaimableCovers {
  void trimMemory();
}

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
/// A read stamp covers every input to a follow listing, including notes,
/// sort preferences and watch lengths. Null means do not reuse a projection.
abstract interface class FollowListRevision {
  Object? get followListRevision;
}

abstract interface class FollowNotes {
  RoomNotes loadFollowNotes();
}

typedef RecentVisit = ({Room room,DateTime? seen});

final class WatchObservation {
  // Keep the local event namespace separate from the live provider registry.
  // The room hash still includes the replay prefix and exact part identifier.
  static const _live={
    'bilibili','douyu','huya','douyin','kuaishou','cc','twitch',
    'soop','yy','acfun','picarto','twitcasting','missevan','inke',
    'kilakila','xiaohongshu','niconico','weibo','showroom','chzzk','kick',
    'liveme','tiktok','youtube','bigo','pandalive','fc2live','steambroadcast',
    'jdlive','kugoulive','baidulive','sixroom','looklive','17live','iptv',
  };

  static bool supported(String site)=>_live.contains(site) || videoSites.containsKey(site) || site=='replay';

  static String? origin(RoomId room) {
    if (room.source!='replay') return _live.contains(room.source)?room.source:null;
    final separator=room.value.indexOf(':');
    if (separator<1 || separator==room.value.length-1) return null;
    final site=room.value.substring(0,separator);
    if (site=='episode' || site=='music') return 'bilibili';
    return videoSites.containsKey(site) || const {'chzzk','soop','jdlive'}.contains(site)?site:null;
  }

  bool refersTo(RoomId room)=>platform==room.source || platform==origin(room);

  const WatchObservation({required this.at,required this.stopped,required this.platform,
      required this.roomHash,required this.label,required this.session,this.reason = ''});
  final DateTime at;
  final bool stopped;
  final String platform,roomHash,label,session,reason;
}

typedef ReplayFootprint=({int visits,int positions});

abstract interface class VideoProgressHistory {
  String videoPositionVersion();
  bool clearVideoPositions(String expected);
}

abstract interface class ReplayHistory {
  ReplayFootprint douyuFootprint();
  void clearDouyuReplays();
}

typedef RoomVisitEvent=({DateTime at,bool stopped});
abstract interface class JournalEditing {
  void removeVisits(List<RecentVisit> expected);
  void removeEvents(List<WatchObservation> expected);
  String exportEvents(List<WatchObservation> events,Map<String,Room> links,
      {bool showNames=false,bool showTitles=false,bool showRoomIds=false,bool showHandles=false});
}

/// Project the chosen fields before formatting or sending a document to a
/// worker. A numeric alias is scoped to this snapshot, never to the library.
abstract interface class JournalDocuments implements JournalEditing {
  List<Json> journalRows(List<WatchObservation> events,Map<String,Room> links,
      {bool aliases=false,bool showNames=false,bool showTitles=false,
      bool showRoomIds=false,bool showHandles=false});
}

/// Resolve journal links locally, without exporting or storing a reverse
/// lookup table of room hashes. The recent visit list is already in memory.
abstract interface class JournalFollows {
  Iterable<Room> followsForEvents(Set<String> hashes);
}

abstract interface class RoomJournalKeys {
  String observationKey(RoomId room);
}

/// Optional narrow read for a room journal. It must not materialize
/// other rooms or expire unrelated records while opening the page.
abstract interface class RoomObservationReader implements RoomJournalKeys {
  List<WatchObservation> observationsFor(RoomId room);
}

abstract interface class RoomJournal {
  List<RoomVisitEvent> eventsFor(RoomId room);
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

/// A row read for a single refresh. Its write is conditional on the stored
/// follow still being the same selection with the same room data.
typedef FollowRead=({Room room,bool Function(Room) apply});

/// Apply a synchronous slice of guarded follow updates. Observers and
/// navigation must run only after this call returns successfully.
abstract interface class FollowCommit {
  void commitRefresh(void Function() apply);
}

abstract interface class FollowReader {
  Iterable<FollowRead> readForRefresh(Set<RoomId>? only);
}

/// Read selected follows in library order. Keys are opaque, not room IDs:
/// retain the saved casing, aliases and metadata from the current snapshot.
abstract interface class FollowSubset {
  Iterable<Room> selectedFollows(Set<String> keys);
}

enum StoredShelf { follow, history }

/// Read the saved order independently of individual room snapshots.
/// Keys are opaque, including folded identities.
abstract interface class LibraryIndex {
  int countFor(StoredShelf shelf);
  Iterable<String> orderedKeys(StoredShelf shelf);
  Room? roomByKey(StoredShelf shelf,String key);
  List<Room> liveRows({RoomId? anchor});
}

/// Scan one cycle in saved order. Live-only navigation retains an offline
/// anchor. For all follows, only accepted channels anchor the order.
/// The synchronous predicate must not mutate the library.
abstract interface class FollowCursor {
  Room? findAdjacentFollow(RoomId anchor,{required bool forward,required bool liveOnly,
      required bool Function(Room) accept});
}

extension LibrarySummary on Library {
  int get favoriteCount=>_sizeOf(StoredShelf.follow);
  int get recentRoomCount=>_sizeOf(StoredShelf.history);

  /// Preserve the current row as the ordering anchor even if it went
  /// offline. An explicit recheck of all follows still uses favorites.
  List<Room> liveFavorites({RoomId? anchor}) {
    final db=this;
    if (db is LibraryIndex) return (db as LibraryIndex).liveRows(anchor:anchor);
    return [for (final r in favorites) if (r.status==Broadcast.live || r.id==anchor) r];
  }

  int _sizeOf(StoredShelf shelf) {
    final db=this;
    if (db is LibraryIndex) return (db as LibraryIndex).countFor(shelf);
    return shelf==StoredShelf.follow?favorites.length:history.length;
  }
}

final class FollowSelectionChanged implements Exception {
  const FollowSelectionChanged();
}

abstract interface class FollowWriter {
  // A confirmed batch must still match every requested addition or removal
  // under the same lock as the write. Background merges stay idempotent.
  int writeFollowing(Iterable<Room> rooms,{required bool remove,bool requireAll=false});
}

/// Read one room's setting without retaining the entire profile in memory.
/// Missing entries and explicitly stored nulls differ for legacy volume boosts.
typedef RoomSetting = ({Object? value});

abstract interface class RoomSettingReader {
  RoomSetting? roomSetting(String field,String key);
}

RoomSetting? roomSettingFromMap(Object? raw,String field,String key) {
  final values=PortablePreferences.localRoomMap(field,raw);
  return values!=null && values.containsKey(key)?(value:values[key],):null;
}

RoomSetting? readRoomSetting(Library store,String field,String key) {
  if (store is RoomSettingReader) return (store as RoomSettingReader).roomSetting(field,key);
  return roomSettingFromMap(store.preference(field),field,key);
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

/// A group read sees one SQLite snapshot even if a peer imports a layout.
abstract interface class PreferenceGroupReader {
  Json readPreferences(Set<String> keys);
}

/// Production compares and commits under the same SQLite write lock.
abstract interface class ConditionalPreferences {
  bool replacePreferences(Json expected,Json updates);
}

bool replacePreferenceGroup(Library store,Json expected,Json updates) {
  if (store is ConditionalPreferences) {
    return (store as ConditionalPreferences).replacePreferences(expected,updates);
  }
  for (final row in expected.entries) {
    if (jsonEncode(store.preference(row.key))!=jsonEncode(row.value)) return false;
  }
  savePreferenceGroup(store,updates);
  return true;
}

abstract interface class QueueWriter {
  void saveQueue(List<Json> rooms,{required Object? expected});
}

/// Optional notifications while a failed player is waiting for evidence.
/// Listeners may read the just-committed snapshot. Playback changes and
/// network checks must be deferred until after the notification returns.
enum SwitchInput { follows,queue,preferences }

abstract interface class SwitchInputs {
  Stream<SwitchInput> get switchInputs;
}

/// A null set invalidates the full shelf. Otherwise only these rooms
/// changed in this commit. Other connections are tracked independently.
typedef SwitchUpdate = ({SwitchInput input, Set<RoomId>? rooms});

abstract interface class SwitchDeltas implements SwitchInputs, FollowSubset {
  Stream<SwitchUpdate> get switchUpdates;
  int get externalFollowVersion;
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

/// Decoder-reported waits for media, distinct from user pauses, frame
/// drops and low frame rates. Subscribe only while the output is active.
abstract interface class BufferingEvents implements Decoder {
  bool get waitingForMedia;
  Stream<bool> get bufferingChanges;
}

abstract interface class InputMeter implements Decoder {
  /// Bytes per second read by this playback session, or null if unavailable.
  Future<double?> inputRate();
}

/// An instantaneous reading. No source URLs, account metadata or playback
/// headers are part of this contract.
final class VideoMetrics {
  static double? validRate(double? value)=>
      value!=null && value.isFinite && value>=10 && value<=240?value:null;
  const VideoMetrics({required this.engine,this.output,this.hardware,this.requested,this.decoder,
    this.audioOutput,this.gpuContext,this.interop,this.mpvVersion,this.ffmpegVersion,
    this.width,this.height,this.codec,this.audio,this.rate,this.sampleRate,
    this.channels,this.buffered,this.bytesPerSecond,this.dropped,this.decoded,this.estimated=false,
    this.dropCounts,this.waitingForCache,this.frames,this.mediaPositionMs});
  final String engine;
  final String? output,hardware,requested,decoder,codec,audio;
  /// Read from the running player. A missing value conveys no evidence of a
  /// selected backend, even when a particular output was requested.
  final String? audioOutput,gpuContext,interop,mpvVersion,ffmpegVersion;
  final int? width,height,sampleRate,channels,dropped,decoded;
  /// Independent cumulative counters. Null means the stage did not report.
  final ({int? output,int? decoder})? dropCounts;
  /// Playback actually stopped for cache refill, independent of buffer depth.
  final bool? waitingForCache;
  final double? rate,buffered,bytesPerSecond;
  final int? mediaPositionMs;
  /// Monotonic output counters. Rendered buffers are not display refreshes.
  final ({int clock,int epoch,int rendered,int dropped,double speed})? frames;
  final bool estimated;
}

abstract interface class MediaMetrics implements Decoder {
  Future<VideoMetrics?> metrics();
}

/// Format changes after the first frame, including a transition to unknown.
abstract interface class FrameRateUpdates implements MediaMetrics {
  Stream<double?> get videoRates;
}

abstract interface class VideoFrameReader implements Decoder {
  Future<Uint8List?> frame();
}

/// Optional hint for small background posters. An ordinary frame() call
/// still requests the original resolution, including on older decoders.
abstract interface class PreviewFrameReader implements VideoFrameReader {
  @override
  Future<Uint8List?> frame({int? maxEdge});
}

abstract interface class DirectVideoOutput implements Decoder {
  void preferSurface(bool enabled);
  Future<void> useTexture();
}

abstract interface class VideoGeometry implements Decoder {
  void Function() watchSize(void Function(int width,int height) changed);
}

/// A user closed the decoder's own window. This is neither EOF nor an
/// interruption that should recover automatically.
abstract interface class WindowedOutput {
  bool get standalone;
  set onWindowDismissed(void Function()? callback);
}

abstract interface class MediaCompletion {
  Stream<void> get completed;
}

/// The window is relative to the current media, never to the device clock.
final class LiveWindow {
  const LiveWindow(this.first,this.position,this.edge,{this.bytes,this.limit,this.capped=false,this.mediaTime});
  final Duration first,position,edge;
  /// A continuous clock for comparing two samples from this decoder. On a
  /// sliding playlist 'position' alone resets every time the start advances.
  /// Null when no stable origin is reported. Never persist this value.
  final Duration? mediaTime;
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

/// The media clock is tied to this decoder session only. A player must
/// reject a retired target rather than silently substituting newer footage.
abstract interface class ClockedLiveBuffer implements LiveBuffer {
  Future<bool> moveToClock(Duration mediaTime);
}

/// A native player may recover from an expired sliding window without
/// replacing its decoder. Confirmed recoveries invalidate old seek snapshots.
abstract interface class LiveWindowRecovery {
  Stream<void> get liveWindowResets;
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
abstract interface class DetectedVoiceInput implements Decoder {
  bool get audioOnlyInput;
}

/// The output was created with video disabled. This is independent of
/// whether a recording or the source itself contains a video track.
abstract interface class FixedAudioOutput implements Decoder {
  bool get videoDisabled;
}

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
  static const limit=10000;
  static String identity(String platform,String id) {
    final source=platform.trim().toLowerCase(), value=id.trim();
    return source+':'+(source=='soop'||source=='twitch' ? value.toLowerCase() : value);
  }
  String get key => identity(platform,id);
  bool get valid => RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(platform) &&
      platform!='unknown' && id.isNotEmpty && id.runes.length<=128 &&
      !RegExp(r'[\s\x00-\x1f\x7f]').hasMatch(id) && !id.contains('://') &&
      !const {'0','null','undefined','-1'}.contains(id.toLowerCase()) &&
      name.runes.length <= 120 && note.runes.length <= 120;
  Json get data => {
    'platform':platform, 'userId':id,'name':name,'style':style,if(note.isNotEmpty) 'note':note,
  };
  static Iterable<SenderMark> clean(Object? value,{bool strict=false}) sync* {
    if (value is! List) return;
    final seen = <String>{};
    for (final item in value.whereType<Json>()) {
      final source = item['platform'], id = item['userId'], style = item['style'];
      if (source is! String || id is! String) continue;
      final name = item['name'], note = item['note'];
      final mark = SenderMark(source.trim().toLowerCase(),id.trim(),
        name:name is String ? name.trim() : '', note:note is String ? note.trim() : '',
        style:style is String && ['warm','cool','rose'].contains(style) ? style : 'accent');
      if (!mark.valid || !seen.add(mark.key)) continue;
      if (seen.length>limit) {
        if (strict) throw const FormatException('标记用户总数超过上限');
        return;
      }
      yield mark;
    }
  }
}

enum ChatKind { connected, text, gift, highlight, deletion, system, local, audience, waiting }

enum GiftTier { regular, valuable, premium }

/// Gift prices are expressed in the integer units reported by the service.
/// An absent price is unknown, not a free gift. Providers can distinguish
/// per-delivery quantities from platform-issued running counts.
final class GiftDetail {
  const GiftDetail({required this.count, this.icon, this.unitPrice, this.currency = '', this.combo = '',
      this.name='',this.batch='',this.summary=false,this.receiver='',
      this.productId='',this.perDelivery=false,this.detailsOnly=false,
      this.deliveryScope='',this.hasLabel=false,this.comboTotal,this.seriesKey,this.seriesDelta});
  final int count;
  /// A delivery can carry both its own [count] and the platform's running
  /// count. When supplied, a new transaction can restart that counter.
  /// [inSeries] consumes this hint and exposes only the resolved count.
  final int? comboTotal;
  final Uri? icon;
  final int? unitPrice;
  final String currency, combo;
  /// A batch may contain individual sends followed by a cumulative summary.
  /// The provider folds those into one running [combo] for every consumer.
  final String name,batch,receiver,productId;
  final bool summary,perDelivery;
  /// A provider may send one receipt twice, with the batch id missing from
  /// either copy. The scope still identifies room, sender, recipient and SKU.
  final String deliveryScope;
  final bool hasLabel;
  /// A repeat with richer metadata may amend a pending row only.
  final bool detailsOnly;
  /// Local identity of a single accepted gift run. Used only for display
  /// continuity when replacing a notification. Never persisted or sent.
  final Object? seriesKey;
  /// Units accepted with this notification, before any downstream filters.
  /// A recording may flush a pending row while the same run is still live.
  /// An amendment contributes zero. Raw provider events have no delta.
  final int? seriesDelta;
  static const deliveryGap=Duration(seconds:5);

  /// Shared identity horizon for cumulative notifications. A new group
  /// after this period must not replace the previous line in room history.
  static const seriesGap=Duration(seconds:15);
  GiftDetail inSeries(int number,{int? total,bool amend=false,String? stable,
      String? title,String? recipient,Uri? artwork,bool? explicitTitle,
      String? resolvedBatch,Object? seriesKey,int? seriesDelta}) => GiftDetail(
    count:total??count,icon:artwork??icon,unitPrice:unitPrice,currency:currency,
    combo:number.toString()+':'+(stable??combo),name:title??name,batch:resolvedBatch??batch,
    seriesKey:seriesKey??this.seriesKey,seriesDelta:amend?0:seriesDelta,
    summary:summary,receiver:recipient??receiver,
    productId:productId,detailsOnly:amend,hasLabel:explicitTitle??hasLabel,
    perDelivery:perDelivery,deliveryScope:deliveryScope,
  );
  bool get unnamed=>name.isEmpty || name=='礼物' || productId.isNotEmpty && name=='礼物 '+productId;
  // Public visitor pages carry platform coins as exact integers. The
  // quantity and unit price can both be valid while their product is not.
  static const maxExactCoins=9007199254740991;
  int get quantityLimit=>currency=='平台币'?maxExactCoins:0x7fffffff;
  int? get total {
    final unit=unitPrice;
    final ceiling=currency=='平台币'?maxExactCoins:0x7fffffffffffffff;
    if (unit==null || count<1 || unit<0 || count>ceiling || unit>ceiling~/count) return null;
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
  // The word is a known platform reaction, but no image address is
  // available. Keep offsets and plain-text filtering identical to artwork.
  ChatEmote.symbol(int start,int end):this(start,end,_noImage);
  static final _noImage=Uri();
  bool get symbolOnly=>url==_noImage;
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
    this.clearAudience = false,
    this.expiresAt,
    this.estimatedStart,
    this.sentAt,
    this.paidMinor,
    this.priceLabel='',
    this.bulletin,
    this.membership=false,
    this.interfaceNotice=false,
    this.replayed=false,
  });
  final RoomBulletin? bulletin;
  final bool membership;
  /// A client-generated status is translated on display. An identically
  /// worded viewer message or platform notice always stays verbatim.
  final bool interfaceNotice;
  bool get attributedNotice=>kind==ChatKind.system &&
      (membership || senderId.isNotEmpty || author.isNotEmpty && id.isNotEmpty);
  /// Already on the board when joining. Visible in the room, never a new sale.
  final bool replayed;
  final ChatKind kind;
  final GiftDetail? gift;
  final String senderId;
  final int? userLevel, fansLevel;
  final BadgePalette? badgePalette;
  final bool automated;
  final Json localStyle;
  final List<ChatEmote> emotes;
  final bool clearRoom;
  /// A previously reported metric is no longer present. An observed zero
  /// is a real count and must remain distinguishable from a missing field.
  final bool clearAudience;

  ChatEvent withPictures(List<ChatEmote> images) => _copy(images,expiresAt);
  ChatEvent withCardDeadline(DateTime deadline)=>_copy(emotes,deadline);
  ChatEvent asHistory()=>_copy(emotes,expiresAt,history:true);
  ChatEvent withGift(GiftDetail value,String label,{String? id,String? sender})=>
      _copy(emotes,expiresAt,detail:value,label:label,delivery:id,displayAuthor:sender);
  /// Merge a second copy of the same product without changing its count,
  /// delivery id, rank, timestamp or position in a held transcript.
  ChatEvent fillGiftDetails(ChatEvent update) {
    final item=gift,other=update.gift;
    if (item==null || other==null || !other.detailsOnly || item.combo.isEmpty ||
        item.combo!=other.combo || senderId!=update.senderId || item.productId!=other.productId ||
        item.seriesKey!=null && !identical(item.seriesKey,other.seriesKey) ||
        item.batch.isNotEmpty && other.batch.isNotEmpty && item.batch!=other.batch) return this;
    final batch=item.batch.isEmpty && id.isNotEmpty && id==update.id?other.batch:item.batch;
    final replaceTitle=!item.hasLabel && other.hasLabel || item.unnamed && !other.unnamed;
    final title=replaceTitle?other.name:item.name;
    final sender=author.isEmpty?update.author:author;
    final receiver=item.receiver.isEmpty?other.receiver:item.receiver;
    final artwork=item.icon??other.icon;
    if (!replaceTitle && sender==author && receiver==item.receiver && artwork==item.icon &&
        batch==item.batch) return this;
    final enriched=GiftDetail(count:item.count,icon:artwork,unitPrice:item.unitPrice,currency:item.currency,
        combo:item.combo,name:title,batch:batch,summary:item.summary,receiver:receiver,productId:item.productId,
        seriesKey:item.seriesKey,seriesDelta:item.seriesDelta,
        perDelivery:item.perDelivery,deliveryScope:item.deliveryScope,
        hasLabel:replaceTitle?other.hasLabel:item.hasLabel);
    return _copy(emotes,expiresAt,detail:enriched,displayAuthor:sender,
        label:title==item.name?text:'送出 '+title+' ×'+item.count.toString());
  }
  ChatEvent _copy(List<ChatEmote> images,DateTime? end,{bool? history,GiftDetail? detail,String? label,
      String? delivery,String? displayAuthor})=>
      ChatEvent(kind,label??text,replayed:history??replayed,
    id:delivery??id,author:displayAuthor??author,senderId:senderId,color:color,badge:badge,amount:amount,gift:detail??gift,
    userLevel:userLevel,fansLevel:fansLevel,badgePalette:badgePalette,automated:automated,
    localStyle:localStyle,clearRoom:clearRoom,clearAudience:clearAudience,expiresAt:end,paidMinor:paidMinor,priceLabel:priceLabel,
    emotes:images,bulletin:bulletin,membership:membership,interfaceNotice:interfaceNotice,
    estimatedStart:estimatedStart,sentAt:sentAt);

  // An initially unnamed receipt can later acquire a blocked product or
  // sender. Only a local, previously accepted run can be invalidated. Do
  // not interpret this as a provider deletion or a sender-wide clear.
  ChatEvent? get rejectedGiftRun {
    final detail=gift;
    if (kind!=ChatKind.gift || detail==null || !detail.perDelivery ||
        detail.seriesKey==null || !detail.detailsOnly &&
        (detail.seriesDelta==null || detail.seriesDelta!>=detail.count)) return null;
    return ChatEvent(ChatKind.deletion,'',gift:detail);
  }

  bool withdraws(ChatEvent previous) {
    if (kind != ChatKind.deletion || previous.kind == ChatKind.local) return false;
    if (clearRoom) return true;
    final run=gift?.seriesKey;
    if (run!=null) return previous.kind==ChatKind.gift && identical(previous.gift?.seriesKey,run);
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
  /// Estimated from a board's total duration and remaining seconds. Never
  /// used as a stable map key: overlapping time windows are not transitive.
  final DateTime? estimatedStart;
  /// A public message timestamp, when declared. The renderer, replays,
  /// activity statistics and recording offsets all use local clocks.
  final DateTime? sentAt;

  bool sameHighlight(ChatEvent other) {
    if (kind != ChatKind.highlight || other.kind != ChatKind.highlight) return false;
    if (id.isNotEmpty || other.id.isNotEmpty) return id.isNotEmpty && other.id == id;
    final a = estimatedStart, b = other.estimatedStart;
    final end = expiresAt, otherEnd = other.expiresAt;
    return a != null && b != null && end != null && otherEnd != null &&
        text == other.text && author == other.author && cents == other.cents &&
        (senderId.isEmpty || other.senderId.isEmpty || senderId == other.senderId) &&
        a.isBefore(otherEnd) && b.isBefore(end);
  }

  /// Verbatim provider purchase label, kept separate from viewer-authored text.
  final String priceLabel;
  final int? paidMinor;
  int get cents => paidMinor ?? amount * 100;
  final String text, author, id, badge;
  final int color, amount;
}

/// Only public user-facing data crosses the guest-page boundary.
abstract interface class LiveTextPages implements PublicLivePages {
  Stream<Json> comments(RoomId id);
}

/// Each live programme has a separate public page. Sharing is permitted
/// between consumers of the same programme, including an active recording.
abstract interface class ProgrammeTextPages implements LiveTextPages {
  Stream<Json> commentsFor(ChatBroadcast programme);
}

/// One bounded public list. The site owns its paging state and media.
/// Only displayed card fields and accessible channel labels leave the page.
abstract interface class BaiduDirectory {
  Future<Json> publicBaidu(String category);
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

/// Public room IDs may outlive a channel. A reconnect must still belong to
/// the programme the player (or the recording) actually opened. This record
/// contains no media URL, headers or long-lived provider object.
typedef ChatBroadcast = ({RoomId room,String channel,String anchor,String occurrence,DateTime? started,bool replay});

abstract interface class BroadcastChat implements LiveChat {
  /// Null for services that only support a stable room number.
  ChatBroadcast? address(Room playback);
  Stream<ChatEvent> listenFor(ChatBroadcast broadcast);
}

extension PlaybackChat on LiveChat {
  ChatBroadcast? addressFor(Room playback) {
    final service=this;
    return service is BroadcastChat?service.address(playback):null;
  }

  Stream<ChatEvent> openChat(RoomId id,ChatBroadcast? target) {
    if (target==null) return listen(id);
    final service=this;
    if (target.room!=id || service is! BroadcastChat) {
      throw const Failure(Problem.cancelled,'直播场次已变化，请刷新房间');
    }
    return service.listenFor(target);
  }
}

abstract interface class Duplex {
  Stream<List<int>> get frames;
  void write(List<int> data);
  Future<void> close();
}

abstract interface class TextDuplex implements Duplex {
  void sendText(String text);
}

/// Some public feeds use separate encodings for text and binary frames.
/// Subscribe to either messages or frames, never both on the same wire.
abstract interface class MessageDuplex implements TextDuplex {
  Stream<Object> get messages;
}

/// Read-only Twitch access is independent of the profile used for playback.
/// No credential or account field is exposed to a source or UI here.
abstract interface class TwitchChatAccess {
  /// True when the platform has refused access and guests must resume.
  Stream<bool> get changes;
  Future<TwitchChatReader?> prepare();
}

abstract interface class TwitchChatReader {
  /// Send the initial IRC identity only on the designated secure transport.
  TwitchChatReader? identify(TextDuplex wire);
  bool refused();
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
  // Local visits and recording tasks keep the same interval. A guide's
  // catch-up key may be a temporary URL, so never copy it into either.
  List<int> get slotUs=>[start.microsecondsSinceEpoch,end.microsecondsSinceEpoch];
  static Programme? readSlot(Object? data,{String name=''}) {
    const max=8640000000000000000;
    if (data case [int start,int end] when start>=-max && end<=max && end>start) {
      return Programme(DateTime.fromMicrosecondsSinceEpoch(start),
          DateTime.fromMicrosecondsSinceEpoch(end),name);
    }
    return null;
  }

  bool sameSlot(Programme? other) => other!=null &&
      start.isAtSameMomentAs(other.start) && end.isAtSameMomentAs(other.end);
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

/// An imported address may only be fetched by an explicit action. A channel
/// pinned to a local XMLTV file has no remote refresh action at all.
typedef GuideAvailability=({bool automatic,bool refresh,String? hint});
/// The playlist may have changed since a card or player opened. Display
/// replay controls from the same station that supplied the guide aliases.
typedef ChannelSchedule=({Room channel,List<Programme> entries});
abstract interface class GuideSchedules {
  ChannelSchedule scheduleFor(Room channel);
}

abstract interface class GuideSelection {
  /// Local selection identity only. No source address is exposed to the UI.
  Object? selectionFor(Room channel);
}

abstract interface class GuideRefreshPolicy {
  GuideAvailability availabilityFor(Room channel);
}

abstract interface class ScopedGuide {
  List<String> namesFor(Room channel);
  Future<void> refreshFor(Room channel);
}

/// Channel catalogue changes, independent of programme or schedule updates.
abstract interface class PlaylistEvents {
  Stream<void> get playlistChanges;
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

extension RecordingPreferences on Library {
  /// Neon attempted a conversion on completion. Retain an explicit opt-out.
  bool get remuxOnFinish {
    final value=preference('remuxMP4');
    return value==null || value==true;
  }
}

enum RecordPhase { idle, waiting, starting, recording, stopping, saved, failed }

/// The file is shared by the original recording and its MP4 copy.
enum TranscriptFormat {
  xml('xml'), jsonLines('jsonl');
  const TranscriptFormat(this.extension);
  final String extension;
}

typedef TranscriptInfo=({TranscriptFormat format,int bytes,DateTime modified,
    int? messages,int? gifts,int? highlights,bool partial});

abstract interface class TranscriptArchive {
  Future<Uri> transcriptFor(CapturedFile file);
}

/// Runtime-only information, published after both tracks have been written.
abstract interface class CaptureAudioStatus {
  String? get recordedTrack;
}

abstract interface class CaptureChatStatus {
  int get chatEntries;
  String? get chatWarning;
}

final class CapturedFile {
  const CapturedFile(
    this.id,
    this.roomKey,
    this.name,
    this.created,
    this.size, {
    this.incomplete = false,
    this.pendingRemux = false,
    this.probeAudio = false,
    this.recoveryBytes = 0,
    this.modified,
    this.recovered = false,
    this.transcript,
    this.importIdentity,
    this.importOrder='',
  });
  /// True only for the original identified by a private, durable export notice.
  final bool pendingRemux;
  final bool probeAudio;
  /// Nonzero only after matching a local receipt to the joined source.
  /// The original still contains every byte, including any unverified tail.
  final int recoveryBytes;
  /// Snapshot of the concrete file, independent of the original recording
  /// date preserved by legacy imports. Never serialized as an identity.
  final DateTime? modified;
  final bool recovered;
  final TranscriptInfo? transcript;
  /// Local digest of a legacy source stamp, never the path to that file.
  final String? importIdentity;
  /// Original date/time and basename within the recording group. Never
  /// use this display order to open a file or persist an absolute path.
  final String importOrder;

  // Keep the full filename, including the extension. A new container may
  // have a different timeline, even when its take and transcript are shared.
  static RoomId playbackId(String fileId)=>RoomId('direct','clip-'+fileId);
  static String positionKey(String fileId)=>'resume.'+playbackId(fileId).key;

  String get importedName=>importIdentity==null || importOrder.isEmpty?'':importOrder.split('/').last;
  final String id, roomKey, name;
  final DateTime created;
  final int size;
  final bool incomplete;
}

/// Optional stable local association for a capture whose process may
/// terminate before the writer returns its final extension.
abstract interface class CaptureIdentity {
  String get takeKey;
}

abstract interface class RenewableCapture {
  void offerRecording(Line next,bool Function() current);
}

/// Optional progress during a segmented capture's final join. Single-file
/// recordings and exporters without byte counts leave this value unset.
abstract interface class CaptureFinalization {
  double? get joinProgress;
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
  const ArchiveCleanup(this.folder,this.count,this.bytes,this.apply,{this.removedIds=const {}});
  /// Only successful deletions, including partial batches. A missing volume
  /// or an incomplete directory listing is never a deletion receipt.
  final Set<String> removedIds;
  final String folder;
  final int count,bytes;
  final Future<int> Function() apply;
}

abstract interface class ArchiveRetention implements ArchiveStorage {
  bool inFolder(String take,String folder);
  Future<ArchiveCleanup> prepareRetention(int targetBytes,bool Function(String id) protect);
}

abstract interface class ArchiveStorage {
  Future<ArchiveCleanup> previewCleanup(bool Function(String id) protect);
  bool get canChooseFolder;
  String get folderPath;
  Future<bool> changeFolder({required bool reset});
  Future<int> prune(int targetBytes,bool Function(String id) protect);
}

/// A writer with independent playlist ownership and audio/video alignment.
abstract interface class PairedHlsArchive implements ArchivePort {}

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

typedef DesktopSize=({int width,int height});

abstract final class DesktopSizing {
  static const minWidth=440,minHeight=320,maximum=16384;
  static const presets=<DesktopSize>[
    (width:960,height:540),(width:1080,height:720),(width:1280,height:720),
    (width:1440,height:900),(width:1600,height:900),(width:1920,height:1080),
    (width:2560,height:1440),
  ];
  static bool accepts(DesktopSize size)=>size.width>=minWidth && size.height>=minHeight &&
      size.width<=maximum && size.height<=maximum;
  static DesktopSize initial(Library store) {
    int read(String key,int fallback,int minimum) {
      final value=store.preference(key);
      return value is num && value.isFinite?value.round().clamp(minimum,maximum).toInt():fallback;
    }
    return (width:read('window_width',1280,minWidth),height:read('window_height',720,minHeight));
  }
  static double miniWidth(String? mode)=>switch(mode) {
    'small'=>320.0,'large'=>576.0,_=>432.0
  };
}

typedef TrayLabels=({String show,String hide,String recordings,String exit,String count});

/// The shell may be created before Flutter has loaded a locale. Keep only
/// resolved application labels in the host, never a BuildContext or a room.
abstract interface class LocalizedTray {
  void updateTrayLabels(TrayLabels labels);
}

/// Optional one-shot feedback for the next desktop close choice. A hide
/// is effective only once the window has moved. Exit preferences must be
/// flushed before native teardown. If the system rejects that handoff the
/// same callback receives cancel so that the draft can be rolled back.
abstract interface class DesktopCloseFeedback {
  set closeApplied(void Function(CloseChoice choice)? value);
}

/// Retire only the window request that belongs to this retiring room.
/// Explicit restore commands remain available on DesktopHost.
abstract interface class DesktopVideoRelease {
  void releaseVideo(Object owner);
}

/// Available only when the native host can distinguish session privacy
/// from keyboard focus. A null snapshot retains the lifecycle fallback.
abstract interface class DesktopSessionMonitor {
  bool? get sessionLocked;
  set sessionChanged(void Function()? listener);
}

abstract interface class DesktopHost {
  DisplayLink createDisplayLink();
  Future<List<String>> mediaPrograms();
  Future<String?> chooseMediaProgram();
  Future<void> openMediaProgram(String path,Line line);
  void playbackKeys(Object scope,bool enabled);
  /// Last confirmed minimize or tray-hide state. A new route can miss the
  /// corresponding event, and merely losing focus does not count.
  bool get playbackHidden;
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
  Future<void> requestClose();
  Future<void> requestExit();
  Future<void> toggleSystem();
  Future<bool> enterMiniature();
  void caption(Object owner,String? label);
  bool get pinned;
  bool setPinned(bool yes);
  String? takeRelocation();
  Future<DesktopSize?> resizeWindow(DesktopSize requested);
  void resizeMiniature(String size);
  void resetMiniature();
  void restoreVideo();
  void pin(bool yes);
}

abstract interface class RefreshHints {
  Future<void> refresh({required bool high,double? frameRate});
}

/// Hosts which can temporarily release a player brightness override while
/// the owning scene is inactive. Explicit reset always forgets that override.
abstract interface class SceneBrightness {
  Future<void> suspendBrightness();
  Future<void> resumeBrightness();
}

abstract interface class ScreenControls {
  Future<double?> volume([double? level]);
  Future<double?> brightness([double? level]);
  Future<void> reset();
  Future<int?> battery();
  Future<void> enterVideo(Object owner,{required bool wasWide,required String target});
  Future<void> leaveVideo(Object owner);
}

enum TransportAction { play, pause, stop, mute, unmute, interrupt, resume, removed, unavailable }

/// Ephemeral presentation only. The callback belongs to one already visible
/// application overlay. OS-managed PiP never receives this data.
/// A paint returns the picture numbers still needed by visible lines. A
/// frame returns its own number only while a further frame is wanted.
/// Null retires the binding, including any asynchronous picture work.
typedef OverlayPaint = Future<List<int>?> Function(Json);

abstract interface class OverlayChatSink {
  OverlayPaint? bindOverlayChat(Object owner);
  bool overlayVisible(Object owner);
}

abstract interface class OverlayOptions {
  Future<bool> allowed();
  Future<bool> manage();
}

/// Opt in before creating a single-room video surface. Never pass the media
/// location, credentials or network headers to the system picture window.
abstract interface class PictureOutput {
  void enablePicture();
  int? get pictureTexture;
}

/// The native texture can be registered after the playback report, or
/// replaced by the platform while the same decoder continues rendering.
/// The unsubscribe function must be called when the owner changes.
abstract interface class PictureTextureChanges implements PictureOutput {
  void Function()? listenPicture(void Function() changed);
}

abstract interface class VideoSurfaceIdentity {
  int? get outputId;
}

/// Text permitted on external system surfaces. Local media, personal lists
/// and arbitrary URLs never contribute labels, paths or addresses.
typedef SystemMedia=({String title,String subtitle,bool live,Uri? artwork});

SystemMedia systemMediaFor(Room room,String platform) {
  const generic='PureLive';
  final live=!room.finitePlayback;
  if (room.id.publicPage==null || room.link?.scheme=='file' ||
      const {'iptv','direct','file','recording'}.contains(room.id.source)) {
    return (title:generic,subtitle:'',live:live,artwork:null);
  }
  String label(String text,int limit) {
    if (text.contains('://') || text.contains('\\') || text.startsWith('/') ||
        text.startsWith('data:') || text.startsWith('content:')) return '';
    final safe=text.replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'),' ').trim();
    return String.fromCharCodes(safe.runes.take(limit));
  }
  final source=label(platform,36),name=label(room.name,64),title=label(room.title,120);
  final heading=title.isNotEmpty?title:name.isNotEmpty?name:generic;
  final art=room.cover??room.avatar;
  final visible=art!=null && (art.scheme=='https' || art.scheme=='http') &&
      art.host.isNotEmpty && art.userInfo.isEmpty && !art.hasFragment && !art.hasPort &&
      art.toString().length<=8192;
  return (title:heading,subtitle:[
    if (source.isNotEmpty && source!=heading) source,
    if (name.isNotEmpty && name!=heading && name!=source) name,
  ].join(' · '),live:live,artwork:visible?art:null);
}

/// System controls receive a bounded public label and elapsed milliseconds.
/// The owner and decoder are checked before routing any transport request.
/// Position reporting and queue navigation are independent. A one-part video
/// can be scrubbed without advertising a previous or next episode.
typedef SystemTrack=({int positionMs,int lengthMs,double rate,bool music,
    bool previous,bool next});

/// Store a fraction of the usable window, never pixels from a previous
/// display. A tucked position keeps its edge instead of the hidden x value.
abstract final class MiniPlacement {
  static String scaleKey(bool vertical)=>vertical?'floatWindowPortraitScale':'floatWindowLandscapeScale';
  static double preset(Object? name)=>switch(name) {'small'=>.8,'large'=>1.25,_=>1.0};

  static ({String? edge,double x,double y})? parse(Object? raw) {
    if (raw is! String || raw.length>=80) return null;
    final pair=raw.split(',');
    if (pair.length!=2) return null;
    final edge=switch(pair.first){'left'||'right'=>pair.first,_=>null};
    final x=edge==null?double.tryParse(pair.first):(edge=='left'?0.0:1.0);
    final y=double.tryParse(pair.last);
    if (x==null || y==null || !x.isFinite || !y.isFinite) return null;
    return (edge:edge,x:x.clamp(0.0,1.0).toDouble(),y:y.clamp(0.0,1.0).toDouble());
  }

  static String encode(double x,double y,String? edge) {
    String fraction(double value)=>value.clamp(0.0,1.0).toStringAsFixed(4);
    return (edge=='left'||edge=='right'?edge!:fraction(x))+','+fraction(y);
  }
}

typedef OverlayPlacement=({String anchor,double preset});

abstract interface class PhonePlayback implements PlaybackWindow {
  void playback(Object owner, Decoder? decoder,{bool playing=false,bool background=false,int pipRatio=1778,bool systemPip=true,double windowScale=1,
      bool mixing=false,bool waiting=false,Object? waitingFor,bool? muted,SystemMedia? media,void Function(TransportAction)? control,
      SystemTrack? track,void Function(int direction)? skip,void Function(Duration value)? seek,
      OverlayPlacement? placement,void Function(String anchor,double factor)? placed});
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
  /// Opaque identity scoped to a receiver, independent of display names.
  String get receiverId;
  String get title;
  String get address;
  Future<void> load(Uri source,String name,{bool replace=false,
      void Function()? check,void Function()? stopped,void Function()? assigned});
  Future<String> command(CastCommand action,{void Function()? check});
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
  const FrameIndex(this.images,this.milliseconds,this.columns,this.rows,this.width,this.height,this.headers,
      {this.readSheet});
  final List<Uri> images;
  final List<int> milliseconds;
  final int columns,rows,width,height;
  final Map<String,String> headers;

  /// The provider accepts only sheets explicitly listed for this part.
  /// Timelines without a public reader can still display the target time.
  final Future<Uint8List> Function(Uri)? readSheet;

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
    if (rows<=0 || columns<=0 || width<=0 || height<=0) return null;
    final index = low-1;
    final sheet = index ~/ (rows*columns);
    if (sheet>=images.length) return null;
    return (url:images[sheet],row:index ~/ columns % rows,
      column:index % columns,time:milliseconds[index]);
  }
}
