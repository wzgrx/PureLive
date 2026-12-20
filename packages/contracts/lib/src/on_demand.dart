part of '../astra_contracts.dart';

/// A shelf can return a playable item or another shelf. Group identifiers are
/// catalogue-only, never sent to the live room resolver.
enum MediaSection {
  popular('热门'), recommended('推荐'), dynamics('动态'), charts('排行'),
  trending('热搜'), artistUpdates('歌手动态'),
  creatorLists('作者合集'), creatorList('合集作品'),
  videos('视频'), users('用户'), anime('番剧'), movies('影视'),
  cinema('影视库'), season('剧集'), author('作者投稿'), related('相关推荐'),
  following('关注'), later('稍后再看'), folders('收藏夹'), folder('收藏夹内容'),
  onlineHistory('云历史'), animeList('追番'), dramaList('追剧'),
  parts('分集'), partsMusic('音乐分集'), queue('播放队列'), playlists('我的歌单'),
  playlist('歌单内容'), likes('喜欢的音乐'), recent('最近播放'), local('本机历史'),
  daily('每日推荐'), artists('关注的歌手'),
  savedFolders('已同步'), savedFolder('收藏夹副本'), albums('收藏的专辑');
  const MediaSection(this.label);
  final String label;
}

/// Shared display data for an author or a season. An absent follow flag is
/// different from an explicit negative response.
final class MediaProfile {
  const MediaProfile({required this.id,required this.name,this.summary='',this.picture,
    this.followed,this.followers,this.score,this.tags=const [],this.related=const {}});
  final String id,name,summary;
  final Uri? picture;
  final bool? followed;
  final int? followers;
  final double? score;
  final List<String> tags;
  final Map<String,String> related;
}

/// Creator details are optional and must never delay listing their videos.
abstract interface class CreatorProfiles {
  Future<MediaProfile> creatorProfile(String mid);
}

/// A history item belongs to the current signed-in shelf only. Never persist a
/// remote row to the local journal just because the user browsed the cloud.
final class CloudWatch {
  const CloudWatch({required this.subject,required this.series,required this.page,
      required this.cid,required this.episode,required this.positionSeconds,
      required this.durationSeconds,required this.viewedSeconds,required this.finished});
  final String subject,series,cid,episode;
  final int page,positionSeconds,durationSeconds,viewedSeconds;
  final bool finished;
  bool get season=>series.startsWith('ss');
  String get key=>(season?'pgc_':'archive_')+subject;

  // An entry without a verified part may still be browsed and removed.
  // It must never supply a seek offset for a different content id.
  VideoBookmark? get bookmark=>VideoBookmark.parse(series,{
    'cid':cid,'page':page,if (season) 'epId':episode,
    'position':finished?durationSeconds:positionSeconds,
    'duration':durationSeconds,'updatedAt':viewedSeconds,
  },seconds:true);

  /// When history lacks a usable clock, preserve only the identity. The
  /// resolver must still find the CID in the current episode list. This
  /// opening hint cannot be parsed as a persisted position or seek target.
  VideoBookmark? get opening {
    final point=bookmark;
    if (point!=null) return point.resumable?point:point.atStart();
    if (!VideoBookmark._number.hasMatch(cid) || page<1 || page>10000) return null;
    if (season ? !VideoBookmark._season.hasMatch(series) || !VideoBookmark._number.hasMatch(episode)
        : !VideoBookmark._bv.hasMatch(series) || episode.isNotEmpty) return null;
    return VideoBookmark(series:series,cid:cid,episode:episode,page:page,
        positionMs:0,durationMs:0,updated:0);
  }
}

final class ShelfEntry {
  const ShelfEntry(this.room,{this.caption='',this.target,this.argument='',this.artistId='',this.contentId='',this.cloud,
    this.durationSeconds=0,this.categoryId=0,this.categoryName='',this.views=0,this.reportedCount});
  final CloudWatch? cloud;
  final int? reportedCount;
  final int durationSeconds,categoryId,views;
  final String categoryName;
  final Room room;
  final String caption,argument,artistId,contentId;
  final MediaSection? target;
  bool get playable=>target==null;
}

final class MediaSlice {
  const MediaSlice(this.items,{this.next,this.categories=const {},this.owner='',this.rawCount,this.album,this.words=const [],this.profile});
  final MediaProfile? profile;
  // Prompts never enter the list of playable items or the playback queue.
  final List<String> words;
  final Room? album;
  /// Set by account shelves. A page may include deleted or unavailable items.
  final String owner;
  final int? rawCount;
  final List<ShelfEntry> items;
  final String? next;
  final Map<String,String> categories;
}

/// A locally confirmed, public account identifier. Does not require a
/// network request. A guest or unconfirmed profile has no private shelves.
abstract interface class MusicFolderIdentity {
  Future<String?> musicOwner();
}

/// Optional, read-only inventory. Reading it must not interrupt an in-flight write.
abstract interface class SongCacheInventory {
  Future<({int files,int bytes})> usage();
  Future<int> trimKeeping(Uri? Function() active);
}

abstract interface class SongCache {
  Future<Uri?> lookup(String id);
  void keep(String id,Line line,bool Function() current);
  Future<int> trim({bool clear=false});
  void cancel();
}

/// Source timestamps are measured from the start of the part or episode.
/// A part can contain several files. Only the presentation clock is local.
typedef VideoCue=({int fromMs,int untilMs,String text});
typedef VideoComment=({int atMs,int color,String text,String key});
typedef CaptionTrack=({String language,String label,bool automatic,
    Future<List<VideoCue>> Function() load});

/// The clock is shared. Sources expose either fixed segments and subtitle
/// tracks, or a server-driven cursor that carries no caption capability.
sealed class VideoTextSource {}

typedef CommentWindow=({List<VideoComment> rows,int? nextMs});

abstract interface class CursorComments implements VideoTextSource {
  /// At most 1000 messages, in ascending media time. Equal times preserve
  /// source order. nextMs is the server's absolute cursor, not a page size.
  Future<CommentWindow> readFrom(int startMs);
}

/// Metadata for the part being played, never the cumulative view count of
/// its archive. Loading this description does not download a subtitle file.
typedef VideoPartInfo=({int? online,List<CaptionTrack> tracks});
abstract interface class VideoPartSource {
  String get archiveTitle;
  Future<VideoPartInfo> partInfo();
}

abstract interface class VideoAnnotations implements VideoTextSource {
  static const segmentMs=360000;
  int get offsetMs;
  VideoChapter? get chapter;
  String get discussionId;
  bool get current;
  Future<List<CaptionTrack>> captions();
  Future<List<VideoComment>> comments(int segment);
}

enum UploadSort {
  recent('最新发布','pubdate'), views('最多播放','click'), saves('最多收藏','stow');
  const UploadSort(this.title,this.key);
  final String title,key;
}

final class FilmInfo {
  const FilmInfo(this.bvid,this.aid,this.clip,this.summary,this.figures,this.parts,{this.partIds});
  final String bvid,aid,summary,figures;
  final Room clip;
  final int parts;
  final Map<int,String>? partIds;

  /// Only a unique content id establishes the part's current page number.
  /// A missing index is distinct from a confirmed removal.
  VideoBookmark? reconcile(VideoBookmark? mark) {
    if (mark==null || mark.series!=bvid || mark.season) return null;
    final pages=partIds;
    if (pages==null) return mark;
    final matches=pages.entries.where((entry)=>entry.value==mark.cid).take(2).toList();
    return matches.length==1?mark.atPage(matches.single.key):null;
  }
}

typedef FilmRelation=({bool liked,bool saved,int coins});
typedef FilmCollection=({String id,String title,bool contains});
typedef FilmComment=({String id,String author,String content,DateTime? time,
    int likes,int replies,bool pinned,bool liked});
typedef Discussion=({List<FilmComment> rows,int? next});

/// Subject is a numeric archive, creator or season id. Secondary ids select a
/// single folder or comment. No caller chooses a URL, headers or form fields.
enum FilmAction {
  like('点赞'),unlike('取消点赞'),coin('投 1 枚硬币'),
  save('加入收藏夹'),unsave('移出收藏夹'),later('加入稍后再看'),removeLater('移出稍后再看'),
  forget('从云历史移除'),forgetSeason('从云历史移除剧集'),follow('关注创作者'),unfollow('取消关注创作者'),
  subscribe('追番或追剧'),unsubscribe('取消追番或追剧'),
  applaud('点赞评论'),withdraw('取消评论点赞');
  const FilmAction(this.title);
  final String title;
}

/// Bounded, provider-owned destination for a single part. No network
/// address or account secret is exposed to the playback clock.
abstract interface class CloudProgressCommands {
  Object historyBinding(String key);
  Future<void> submitPosition(CloudProgressTarget target,int seconds,bool Function(String owner) enabled);
}

final class CloudProgressTarget {
  CloudProgressTarget(this.channel,this.viewer,this.aid,this.cid,this.episode,this.season)
      :binding=channel.historyBinding(episode.isEmpty?'archive_'+aid:'pgc_'+season);
  final CloudProgressCommands channel;
  final int viewer;
  final Object binding;
  final String aid,cid,episode,season;
  String get key=>episode.isEmpty?'archive_'+aid:'pgc_'+season;
}

abstract interface class FilmCommands {
  Future<void> performFilmAction(FilmAction action,String subject,String target,int viewer);
}

abstract interface class FilmLibrary {
  int get generation;
  Future<FilmInfo> film(String bvid);
  Future<FilmRelation> relation(String bvid);
  Future<List<FilmCollection>> collections(String aid);
  Future<Discussion> discussion(String aid,{bool hot=true,int page=1,String? root});
  Future<void> change(FilmAction action,String subject,int viewer,{String target=''});
}

abstract interface class OnDemandSource {
  FilmLibrary get films;
  SongCache? get audioCache;
  Future<List<ExternalSong>> readPlaylist(PlaylistRef playlist,Uri endpoint);
  Future<List<LyricOption>> readLyrics(MusicService source,Uri endpoint,String title,String artist);
  int get viewerGeneration;
  Future<MediaSlice> shelf(MediaSection page,{String argument='',String? cursor,UploadSort sort=UploadSort.recent});
}

/// Stable media identity contains neither a network address nor an account id.
abstract final class TrackId {
  static final _video=RegExp(r'^(?:bilibili|music):(BV[a-zA-Z0-9]{10})(?:~p([1-9]\d{0,4}))?(?:~s[1-9]\d{0,3})?$');
  static (String,int)? parse(Room item) {
    return parseId(item.id);
  }
  static (String,int)? parseId(RoomId id) {
    if (id.source!='replay') return null;
    final result=_video.firstMatch(id.value);
    if (result==null) return null;
    final page=int.parse(result[2]??'1');
    return page>10000?null:(result[1]!,page);
  }
  static bool music(Room room)=>room.id.source=='replay' && room.id.value.startsWith('music:');
  static Room? convert(Room item,{required bool audio}) {
    final value=parse(item);
    if (value==null) return null;
    final source=audio?'music:':'bilibili:';
    final key=source+value.$1+(value.$2==1?'':'~p'+value.$2.toString());
    return Room(RoomId('replay',key),name:item.name,title:item.title,cover:item.cover,group:item.group,
        started:item.started,status:Broadcast.replay,userId:item.userId,episodeCid:item.episodeCid);
  }
}
