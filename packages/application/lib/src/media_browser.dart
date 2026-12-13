import 'dart:math';

import 'package:astra_contracts/astra_contracts.dart';

import 'music_library.dart';

class MediaFolder {
  MediaFolder(this.view,this.query,this.title,this.generation);
  final MediaSection view;
  final String query,title;
  final int generation;
  final _rows=<RoomId,ShelfEntry>{};
  final _cursors=<String>{};
  Iterable<ShelfEntry> get entries=>_rows.values;
  Map<String,String> categories=const {};
  String? next;
  RoomId? last;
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
  final void Function() update;
  final _levels=<MediaFolder>[];
  MediaFolder get folder=>_levels.last;
  bool get nested=>_levels.length>1;
  int _job=0;
  bool busy=false,_disposed=false;

  Future<void> show(MediaSection view,{String query='',String? title,bool push=false}) {
    if (!push) _levels.clear();
    if (_levels.length>=16) _levels.removeAt(1);
    _levels.add(MediaFolder(view,query,title??view.label,api.viewerGeneration));
    return load();
  }

  bool back() {
    if (!nested) return false;
    _job++;
    busy=false;
    _levels.removeLast();
    if (folder.generation!=api.viewerGeneration || !folder.loaded || _local(folder)!=null) {
      refresh();
    } else {
      update();
    }
    return true;
  }

  void refresh() {
    final item=folder;
    final next=MediaFolder(item.view,item.query,item.title,api.viewerGeneration)..last=item.last;
    _levels[_levels.length-1]=next;
    load();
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
    if (at.view==MediaSection.artists) {
      return MediaSlice([for(final e in book.artists.entries)
        ShelfEntry(Room(RoomId('shelf','artist:'+e.key),title:e.value,name:'歌手'),
          target:MediaSection.author,argument:e.key)]);
    }
    return null;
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

  Future<void> load({bool more=false}) async {
    if (_disposed) return;
    final root=folder;
    if (more && (busy || root.next==null)) return;
    final cursor=more?root.next:null;
    final ticket=++_job;
    busy=true;
    root.problem=null;
    update();
    try {
      if (root.generation!=api.viewerGeneration) {
        refresh();
        return;
      }
      final local=_local(root);
      final page=local??await (root.view==MediaSection.daily
          ? _daily() : api.shelf(root.view,argument:root.query,cursor:cursor));
      if (_disposed || ticket!=_job) return;
      if (root.generation!=api.viewerGeneration) {
        root._rows.clear();
        throw const Failure(Problem.cancelled,'账号已更换，请刷新');
      }
      if (cursor==null) {
        root._rows.clear();
        root._cursors.clear();
      } else {
        root._cursors.add(cursor);
      }
      if (page.categories.isNotEmpty) root.categories=page.categories;
      for(final item in page.items) {
        if (root._rows.length>=3000) break;
        root._rows.putIfAbsent(item.room.id,()=>item);
      }
      root.loaded=true;
      root.next=root._rows.length<3000 && !root._cursors.contains(page.next)?page.next:null;
    } catch (error) {
      if (_disposed || ticket!=_job) return;
      if (root.generation!=api.viewerGeneration) root._rows.clear();
      root.problem=error is Failure?error:const Failure(Problem.unavailable,'列表加载失败，请重试');
    } finally {
      if (!_disposed && ticket==_job) {
        busy=false;
        update();
      }
    }
  }
  void dispose(){_disposed=true;_job++;_levels.clear();}
}
