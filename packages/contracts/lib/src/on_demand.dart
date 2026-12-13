part of '../astra_contracts.dart';

/// A shelf can return a playable item or another shelf. Group identifiers are
/// catalogue-only, never sent to the live room resolver.
enum MediaSection {
  popular('热门'), recommended('推荐'), dynamics('动态'), charts('排行'),
  videos('视频'), users('用户'), anime('番剧'), movies('影视'),
  cinema('影视库'), season('剧集'), author('作者投稿'), related('相关推荐'),
  following('关注'), later('稍后再看'), folders('收藏夹'), folder('收藏夹内容'),
  onlineHistory('云历史'), animeList('追番'), dramaList('追剧'),
  parts('分集'), partsMusic('音乐分集'), queue('播放队列'), playlists('我的歌单'),
  playlist('歌单内容'), likes('喜欢的音乐'), recent('最近播放'), local('本机历史'),
  daily('每日推荐'), artists('关注的歌手');
  const MediaSection(this.label);
  final String label;
}

final class ShelfEntry {
  const ShelfEntry(this.room,{this.caption='',this.target,this.argument='',this.artistId=''});
  final Room room;
  final String caption,argument,artistId;
  final MediaSection? target;
  bool get playable=>target==null;
}

final class MediaSlice {
  const MediaSlice(this.items,{this.next,this.categories=const {}});
  final List<ShelfEntry> items;
  final String? next;
  final Map<String,String> categories;
}

abstract interface class SongCache {
  Future<Uri?> lookup(String id);
  void keep(String id,Line line,bool Function() current);
  Future<int> trim({bool clear=false});
  void cancel();
}

abstract interface class OnDemandSource {
  SongCache? get audioCache;
  Future<List<ExternalSong>> readPlaylist(PlaylistRef playlist,Uri endpoint);
  Future<List<LyricOption>> readLyrics(MusicService source,Uri endpoint,String title,String artist);
  int get viewerGeneration;
  Future<MediaSlice> shelf(MediaSection page,{String argument='',String? cursor});
}

/// Stable media identity contains neither a network address nor an account id.
abstract final class TrackId {
  static final _video=RegExp(r'^(?:bilibili|music):(BV[a-zA-Z0-9]{10})(?:~p([1-9]\d{0,4}))?(?:~s[1-9]\d{0,3})?$');
  static (String,int)? parse(Room item) {
    if (item.id.source!='replay') return null;
    final result=_video.firstMatch(item.id.value);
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
        started:item.started,status:Broadcast.replay,userId:item.userId);
  }
}
