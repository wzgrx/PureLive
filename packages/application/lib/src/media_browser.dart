import 'dart:async';
import 'dart:math';

import 'package:astra_contracts/astra_contracts.dart';

import 'music_library.dart';
import 'music_folders.dart';

class MediaFolder {
  MediaFolder(this.view,this.query,this.title,this.generation,{this.sort=UploadSort.recent,CloudWatch? history})
      :_history=history;
  CloudWatch? _history;
  CloudWatch? get history=>_history;
  void consumeHistory() { _history=null; }

  // Finishing a cloud-only episode may leave the local library empty
  // both before and after playback. Consume only this folder's entry.
  void completedEpisode(VideoChapter chapter) {
    final point=_history;
    if (point!=null && point.series==chapter.series && point.episode==chapter.episode &&
        point.cid==chapter.cid) consumeHistory();
  }
  final UploadSort sort;
  final MediaSection view;
  final String query,title;
  final int generation;
  final _rows=<RoomId,ShelfEntry>{};
  final _cursors=<String>{};
  final _removed=<RoomId>{};
  final _historyKeys=<String>{};
  Iterable<ShelfEntry> get entries=>_rows.values;
  Map<String,String> categories=const {};
  List<String> words=const [];
  List<String>? _artists;
  final _missingArtists=<String>{};
  int get missedArtists=>_missingArtists.length;
  String? next;
  RoomId? last;
  Room? album;
  MediaProfile? profile;
  bool _readingProfile=false;
  bool? _confirmed;

  // A page number can be reused after the author reorders their uploads.
  // Never restore an old progress marker using that number alone.
  bool matchesProgress(ShelfEntry row,VideoBookmark mark) {
    if (row.contentId!=mark.cid || row.contentId.isEmpty) return false;
    if (view==MediaSection.season) {
      return mark.season && mark.series=='ss'+query &&
          row.room.id.value=='episode:'+mark.episode;
    }
    if (view!=MediaSection.parts || mark.season || mark.series!=query ||
        TrackId.parse(row.room)?.$1!=query) return false;
    // Reused media files are selectable by hand, but are not unique
    // destinations for a saved time. Match the provider's lookup rule.
    return !_rows.values.any((item)=>item.room.id!=row.room.id && item.contentId==mark.cid);
  }

  int? totalTracks;
  bool loaded=false;
  Failure? problem;
  ShelfEntry? operator [](RoomId id)=>_rows[id];
}

/// Each level keeps its own cursor and selected card. Network completion,
/// account changes and navigation all invalidate the previous request ticket.
class MediaBrowser {
  MediaBrowser(this.api,this.store,this.update,{this.music});
  final OnDemandSource api;
  final Library store;
  final PlaylistBook? music;
  MusicCopies? _copies;
  MusicCopies? get copies=>_copies?.current==true?_copies:null;
  (int,int)? progress;
  void cancelLoading() {
    if (!busy || _disposed) return;
    ++_job;
    busy=false;
    progress=null;
    update();
  }
  final void Function() update;
  final _levels=<MediaFolder>[];
  MediaFolder get folder=>_levels.last;
  bool get nested=>_levels.length>1;
  int _job=0;
  bool busy=false,_disposed=false;

  Future<void> show(MediaSection view,{String query='',String? title,bool push=false,RoomId? restore,CloudWatch? history}) {
    if (!push) _levels.clear();
    if (_levels.length>=16) _levels.removeAt(1);
    final origin=history!=null && (view==MediaSection.season && history.series=='ss'+query ||
        view==MediaSection.parts && history.series==query)?history:null;
    _levels.add(MediaFolder(view,query,title??view.label,api.viewerGeneration,history:origin)..last=restore);
    return load();
  }

  /// Keep the originating tab when sync was launched by a nested picker.
  void showSavedFolders() {
    if (_disposed || folder.view!=MediaSection.folders) return;
    _levels.last=MediaFolder(MediaSection.savedFolders,'',
        nested?MediaSection.savedFolders.label:folder.title,api.viewerGeneration);
    load();
  }

  bool back() {
    if (!nested) return false;
    _job++;
    busy=false;
    _levels.removeLast();
    if (folder.generation!=api.viewerGeneration || !folder.loaded || _local(folder)!=null ||
        folder.view==MediaSection.savedFolders || folder.view==MediaSection.daily) {
      refresh();
    } else {
      update();
    }
    return true;
  }

  Future<void> _creatorHeader(MediaFolder at) async {
    final reader=api;
    if (reader is! CreatorProfiles || at.profile!=null || at._readingProfile) return;
    at._readingProfile=true;
    try {
      final info=await (reader as CreatorProfiles).creatorProfile(at.query);
      if (!_disposed && _levels.contains(at) && at.generation==api.viewerGeneration &&
          info.id==at.query) at.profile=info;
    } catch (_) {
      // Creator cards may be unavailable while the uploads are still usable.
    } finally {
      at._readingProfile=false;
      if (!_disposed && at==folder && at.generation==api.viewerGeneration) update();
    }
  }

  void otherSeason(String id) {
    if (_disposed || folder.view!=MediaSection.season || folder.generation!=api.viewerGeneration) return;
    final name=folder.profile?.related[id];
    if (name==null) return;
    _levels.last=MediaFolder(MediaSection.season,id,name,api.viewerGeneration);
    load();
  }

  bool? get followed {
    final at=folder;
    if (at.generation!=api.viewerGeneration) return null;
    final value=at._confirmed??at.profile?.followed;
    if (value!=null) return value;
    if (!nested) return null;
    final parent=_levels[_levels.length-2];
    if (parent.generation!=at.generation || !parent.loaded) return null;
    final mine=at.view==MediaSection.author?parent.view==MediaSection.following:
        at.view==MediaSection.season &&
            (parent.view==MediaSection.animeList || parent.view==MediaSection.dramaList);
    return mine && parent.entries.any((e)=>e.target==at.view && e.argument==at.query)?true:null;
  }

  /// Invalidate any visible ancestor whose membership or dynamic feed changed.
  void confirmFollow(MediaFolder at,bool value) {
    if (_disposed || at.generation!=api.viewerGeneration) return;
    final affected=at.view==MediaSection.author?
        {MediaSection.following,MediaSection.dynamics}:{MediaSection.animeList,MediaSection.dramaList};
    for (final level in _levels) {
      if (level.generation!=at.generation) continue;
      if (level.view==at.view && level.query==at.query) level._confirmed=value;
      if (affected.contains(level.view)) level.loaded=false;
    }
    if (affected.contains(folder.view)) {
      refresh();
    } else {
      update();
    }
  }

  void sortUploads(UploadSort choice) {
    if (_disposed || folder.view!=MediaSection.author || choice==folder.sort) return;
    _replace(choice,keepSelection:false);
  }

  void refresh()=>_replace(folder.sort,keepSelection:true);

  void _replace(UploadSort sort,{required bool keepSelection}) {
    final item=folder;
    final next=MediaFolder(item.view,item.query,item.title,api.viewerGeneration,sort:sort,
        history:item.generation==api.viewerGeneration?item.history:null);
    if (item.generation==next.generation) {
      if (keepSelection) next.last=item.last;
      if (!keepSelection && item.view==MediaSection.author) {
        next.profile=item.profile;
        next._confirmed=item._confirmed;
      }
    }
    _levels[_levels.length-1]=next;
    load();
  }

  // An edit can affect both the open shelf and its ancestors. Retain scroll
  // position after a single removal and lazily renew other affected shelves.
  void edited(MediaFolder at,Set<MediaSection> affected,{RoomId? remove}) {
    if (_disposed || folder!=at || at.generation!=api.viewerGeneration) return;
    for (final level in _levels) {
      if (!affected.contains(level.view)) continue;
      if (level==at && remove!=null) {
        final keys=level._rows.keys.toList();
        final index=keys.indexOf(remove);
        if (index<0) continue;
        level._rows.remove(remove);
        level._removed.add(remove);
        level.last=level._rows.isEmpty?null:level._rows.keys.elementAt(min(index,level._rows.length-1));
      } else {
        level.loaded=false;
      }
    }
    if (!at.loaded && affected.contains(at.view)) {
      refresh();
    } else {
      update();
    }
  }

  MediaSlice? _local(MediaFolder at) {
    if (at.view==MediaSection.local) {
      return MediaSlice([for(final r in store.history)
        if (r.id.source=='replay' && (r.id.value.startsWith('bilibili:') || r.id.value.startsWith('episode:')))
          ShelfEntry(r,caption:r.group,artistId:r.userId)]);
    }
    final book=music;
    if (book==null) return null;
    final songs=switch(at.view){
      MediaSection.queue=>book.queue,
      MediaSection.likes=>book.liked,
      MediaSection.recent=>book.recent,
      MediaSection.playlist=>book.playlist(at.query),
      _=>null,
    };
    if (songs!=null) return MediaSlice([for(final row in songs)
      ShelfEntry(row,caption:row.group,artistId:row.userId)]);
    if (at.view==MediaSection.playlists) {
      final cards=<ShelfEntry>[];
      for (final name in book.lists) {
        final songs=book.playlist(name);
        cards.add(ShelfEntry(Room(RoomId('shelf','playlist:'+name),title:name,
          name:'我的歌单',cover:songs.firstOrNull?.cover),
          caption:songs.length.toString()+' 首',target:MediaSection.playlist,argument:name));
      }
      return MediaSlice(cards);
    }
    if (at.view==MediaSection.albums) {
      return MediaSlice([for (final item in book.albums)
        ShelfEntry(item,caption:item.group,target:MediaSection.partsMusic,
            artistId:item.userId,argument:TrackId.parse(item)!.$1)]);
    }
    if (at.view==MediaSection.artists) {
      return MediaSlice([for(final e in book.artists.entries)
        ShelfEntry(Room(RoomId('shelf','artist:'+e.key),title:e.value,name:'歌手'),
          target:MediaSection.author,argument:e.key)]);
    }
    return null;
  }

  Future<MediaSlice> _musicPage(MediaFolder root,int ticket) async {
    bool active()=>!_disposed && ticket==_job && root.generation==api.viewerGeneration;
    final data=await MusicCopies.open(api,store);
    if (!active()) throw const Failure(Problem.cancelled,'账号或页面已切换，请重新打开');
    _copies=data;
    if (root.view==MediaSection.daily) {
      if (data.byFolder) {
        final entries=await data.recommend(active:active,progress:(i,n) {
          if (!active()) return;
          progress=(i,n);
          update();
        });
        return _songs(entries);
      }
      if (data.source==MusicCopies.recent) return _songs(music!.recent);
      return _daily();
    }
    if (!data.signedIn) throw const Failure(Problem.login,'请先登录哔哩哔哩账号');
    if (root.view==MediaSection.savedFolder) {
      final entry=data.folder(root.query);
      if (entry==null) throw const Failure(Problem.unavailable,'本机副本已移除');
      return _songs(entry.tracks);
    }
    return MediaSlice([for (final entry in data.folders)
      ShelfEntry(Room(RoomId('shelf','saved:'+entry.id),title:entry.title,
        name:entry.savedAt.toString().substring(0,16),cover:entry.tracks.firstOrNull?.cover),
        argument:entry.id,target:MediaSection.savedFolder)]);
  }

  MediaSlice _songs(Iterable<Room> tracks)=>MediaSlice([for(final row in tracks)
    ShelfEntry(row,caption:row.group,artistId:row.userId)]);

  // A change to a local follow should invalidate ancestor shelves as well.
  void artistsChanged() {
    if (_disposed) return;
    for (final item in _levels) {
      if (item.view==MediaSection.artistUpdates) item.loaded=false;
    }
    if (folder.view==MediaSection.artistUpdates) refresh();
  }

  Future<MediaSlice> _artistPage(MediaFolder root,String? cursor,int ticket,{bool retry=false}) async {
    final artists=retry?root._missingArtists.take(8).toList():
        (root._artists??=music!.artists.keys.toList().reversed.toList());
    final offset=retry?0:int.tryParse(cursor??'0')??0;
    final end=min(offset+8,artists.length);
    final items=<ShelfEntry>[];
    final failed=<String>{};
    bool active()=>!_disposed && _job==ticket && root.generation==api.viewerGeneration;
    void check() {
      if (!active()) throw const Failure(Problem.cancelled,'账号或页面已切换，请重新打开');
    }
    Failure? last,stop;
    // Fetch two creators at a time. Opening a different pane stops the rest.
    for (var i=offset;i<end;i+=2) {
      check();
      await Future.wait([for (final mid in artists.getRange(i,min(i+2,end))) () async {
        try {
          final posts=await api.shelf(MediaSection.author,argument:mid);
          items.addAll(posts.items.where((item)=>item.playable && item.artistId==mid));
        } catch (error) {
          failed.add(mid);
          last=error is Failure?error:const Failure(Problem.unavailable,'列表加载失败，请重试');
          if (last?.kind==Problem.throttled || last?.kind==Problem.login) stop=last;
        }
      }()]);
      check();
      if (stop!=null) {
        failed.addAll(artists.getRange(min(i+2,end),end));
        break;
      }
    }
    check();
    if (!retry && end>offset && failed.length==end-offset && last!=null) throw (stop??last!);
    if (retry) root._missingArtists.removeAll(artists);
    root._missingArtists.addAll(failed);
    return MediaSlice(items,next:retry?root.next:end<artists.length?end.toString():null);
  }

  void _orderUpdates(MediaFolder root) {
    final sorted=root._rows.values.toList()..sort((a,b) {
      final time=(b.room.started?.millisecondsSinceEpoch??0)
          .compareTo(a.room.started?.millisecondsSinceEpoch??0);
      return time!=0?time:a.room.id.value.compareTo(b.room.id.value);
    });
    root._rows..clear()..addEntries(sorted.map((row)=>MapEntry(row.room.id,row)));
  }

  Future<MediaSlice> _daily() async {
    final local=music!;
    MediaSlice list;
    try {
      list=await api.shelf(MediaSection.charts,argument:'3');
    } catch (_) {
      if (local.liked.isEmpty && local.recent.isEmpty) rethrow;
      list=const MediaSlice([]);
    }
    final tracks=<RoomId,ShelfEntry>{
      for(final row in list.items) row.room.id:row,
      for(final room in [...local.liked,...local.recent].take(80))
        if (TrackId.convert(room,audio:false) case final media?) media.id:ShelfEntry(media,caption:media.group),
    }.values.toList();
    final now=DateTime.now();
    tracks.shuffle(Random(now.year*10000+now.month*100+now.day));
    return MediaSlice(tracks.take(30).toList());
  }

  // Mixed history can contain pages made up entirely of articles, live
  // rooms or deleted videos. Bound the work per gesture and retain a cursor
  // for a deliberate second request. Never follow a repeated cursor.
  Future<MediaSlice> _cloudPage(MediaFolder root,String? cursor,int ticket) async {
    final consumed=<String>{};
    final initial=cursor==null;
    for (var i=0;i<3;i++) {
      if (cursor!=null) consumed.add(cursor);
      final page=await api.shelf(MediaSection.onlineHistory,argument:root.query,cursor:cursor);
      if (_disposed || _job!=ticket || root.generation!=api.viewerGeneration) {
        throw const Failure(Problem.cancelled,'账号或页面已切换，请重新打开');
      }
      final fresh=page.items.where((row)=>row.cloud!=null &&
          (initial || !root._historyKeys.contains(row.cloud!.key) && !root._rows.containsKey(row.room.id)) &&
          !root._removed.contains(row.room.id)).toList();
      cursor=page.next;
      if (consumed.contains(cursor) || !initial && root._cursors.contains(cursor)) cursor=null;
      if (fresh.isNotEmpty || cursor==null || i==2) {
        if (initial) root._cursors.clear();
        root._cursors.addAll(consumed);
        return MediaSlice(fresh,next:cursor);
      }
    }
    return const MediaSlice([]);
  }

  Future<void> load({bool more=false,bool retryArtists=false}) async {
    if (_disposed) return;
    final root=folder;
    if (retryArtists && (busy || more || root.view!=MediaSection.artistUpdates ||
        music==null || root._missingArtists.isEmpty || root.problem!=null)) return;
    if (more && (busy || root.next==null)) return;
    final cursor=more?root.next:null;
    final ticket=++_job;
    progress=null;
    busy=true;
    root.problem=null;
    update();
    try {
      if (root.generation!=api.viewerGeneration) {
        refresh();
        return;
      }
      if (root.view==MediaSection.author && cursor==null) unawaited(_creatorHeader(root));
      final local=_local(root);
      final libraryPage=music!=null && const {
        MediaSection.daily,MediaSection.savedFolders,MediaSection.savedFolder,
      }.contains(root.view);
      final cloud=root.view==MediaSection.onlineHistory;
      final page=local??await (cloud?_cloudPage(root,cursor,ticket):
          root.view==MediaSection.artistUpdates && music!=null
          ? _artistPage(root,cursor,ticket,retry:retryArtists) : libraryPage
          ? _musicPage(root,ticket) : api.shelf(root.view,argument:root.query,cursor:cursor,sort:root.sort));
      if (_disposed || ticket!=_job) return;
      if (root.generation!=api.viewerGeneration) {
        root._rows.clear();
        throw const Failure(Problem.cancelled,'账号已更换，请刷新');
      }
      if (!retryArtists && cursor==null) {
        root._rows.clear();
        if (cloud) { root._historyKeys.clear(); } else { root._cursors.clear(); }
      } else if (cursor!=null) {
        root._cursors.add(cursor);
      }
      if (root.view==MediaSection.trending) root.words=page.words;
      if (root.view==MediaSection.season && page.profile?.id==root.query) root.profile=page.profile;
      if (page.categories.isNotEmpty) root.categories=page.categories;
      if (root.view==MediaSection.partsMusic) {
        root.album=page.album;
        root.totalTracks=page.rawCount;
      }
      for(final item in page.items) {
        if (root._rows.length>=3000) break;
        if (item.cloud!=null && !root._historyKeys.add(item.cloud!.key)) continue;
        if (!root._removed.contains(item.room.id)) root._rows.putIfAbsent(item.room.id,()=>item);
      }
      if (root.view==MediaSection.artistUpdates) _orderUpdates(root);
      root.loaded=true;
      root.next=root._rows.length<3000 && !root._cursors.contains(page.next)?page.next:null;
    } catch (error) {
      if (_disposed || ticket!=_job) return;
      if (root.generation!=api.viewerGeneration) root._rows.clear();
      root.problem=error is Failure?error:const Failure(Problem.unavailable,'列表加载失败，请重试');
    } finally {
      if (!_disposed && ticket==_job) {
        progress=null;
        busy=false;
        update();
      }
    }
  }
  void dispose(){_disposed=true;_job++;_levels.clear();}
}
