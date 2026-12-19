import 'dart:convert';
import 'dart:math';

import 'package:astra_contracts/astra_contracts.dart';

/// Saved metadata only. Audio bytes and queue state belong to the player.
final class SavedMusicFolder {
  const SavedMusicFolder(this.id,this.title,this.savedAt,this.tracks,this.skipped);
  final String id,title;
  final DateTime savedAt;
  final List<Room> tracks;
  final int skipped;
}

typedef MusicCopyProgress=void Function(int folder,int total,int page,int tracks);

/// Resolve the confirmed local owner once per operation. The same profile and
/// snapshot must still be active when writing, even across multiple windows.
final class MusicCopies {
  MusicCopies._(this.api,this.store,this._viewer,this._owner);
  final OnDemandSource api;
  final Library store;
  final int _viewer;
  final String? _owner;
  static final _number=RegExp(r'^[1-9]\d{0,19}$');
  static final _video=RegExp(r'^BV[a-zA-Z0-9]{10}$');
  static const _cap=1000,_total=10000,_folders=200;
  static const _music={130,193,267,28,59};
  static const mix='mix',recent='recent';
  static const _changed=Failure(Problem.cancelled,'账号或页面已切换，请重新打开');
  static const _invalid=Failure(Problem.malformed,'本机收藏夹副本格式异常，原资料已保留');
  static const _full=Failure(Problem.unavailable,'收藏夹超出本机容量，原副本已保留');
  bool get current=>_viewer==api.viewerGeneration;
  bool get signedIn=>_owner!=null;
  String get _key=>'media.musicCopies.v1.'+(_owner??'guest');
  Object? _expected;
  final _saved=<String,SavedMusicFolder>{};
  List<SavedMusicFolder> get folders=>current?List.unmodifiable(_saved.values):const [];
  SavedMusicFolder? folder(String id)=>current?_saved[id]:null;
  String _source=mix,_day='';
  List<Room> _daily=const [];
  final _history=<String>{};
  String get source=>current?_source:mix;
  bool get byFolder=>_saved.containsKey(source);
  String get title=>folder(source)?.title??(source==recent?'最近播放':'平台推荐');
  static String get today=>DateTime.now().toIso8601String().substring(0,10);
  static Future<MusicCopies> open(OnDemandSource api,Library store) async {
    final generation=api.viewerGeneration;
    final owner=api is MusicFolderIdentity?await (api as MusicFolderIdentity).musicOwner():null;
    if (api.viewerGeneration!=generation) throw _changed;
    if (owner!=null && !_number.hasMatch(owner)) throw _invalid;
    final result=MusicCopies._(api,store,generation,owner);
    result._read(store.preference(result._key));
    return result;
  }

  static Uri? _image(Object? raw) {
    if (raw is! String || raw.length>1500) return null;
    final uri=Uri.tryParse(raw);
    if (uri==null || uri.scheme!='https' || uri.host.isEmpty || uri.hasQuery ||
        uri.hasFragment || uri.userInfo.isNotEmpty || uri.hasPort) return null;
    return uri;
  }

  static Json _encode(Room item) {
    final value=TrackId.convert(item,audio:true);
    if (value==null || value.title.length>1024 || value.name.length>256 ||
        value.group.length>80 || value.userId.length>20) throw _invalid;
    return {
      'id':value.id.value,'name':value.name,'title':value.title,'duration':value.group,
      if (_number.hasMatch(value.userId)) 'artist':value.userId,
      if (_image(value.cover?.toString()) case final photo?) 'cover':photo.toString(),
    };
  }

  static List<Room> _decode(Object? raw,int limit) {
    if (raw is! List || raw.length>limit) throw _invalid;
    final result=<RoomId,Room>{};
    for (final row in raw) {
      if (row is! Json) throw _invalid;
      final id=row['id'],title=row['title'],name=row['name'],group=row['duration'];
      final artist=row['artist']??'';
      if (id is! String || !id.startsWith('music:') || id.length>32 || id.contains('\u0000') ||
          title is! String || name is! String || group is! String || artist is! String ||
          title.length>1024 || name.length>256 || group.length>80 ||
          artist.isNotEmpty && !_number.hasMatch(artist)) throw _invalid;
      final room=Room(RoomId('replay',id),name:name,title:title,group:group,
          userId:artist,cover:_image(row['cover']),status:Broadcast.replay);
      if (TrackId.convert(room,audio:true)?.id!=room.id || result.containsKey(room.id)) throw _invalid;
      result[room.id]=room;
    }
    return List.unmodifiable(result.values);
  }

  void _read(Object? raw) {
    _expected=raw;
    if (raw==null) return;
    if (raw is! Json || raw['version']!=1) throw _invalid;
    final rows=raw['folders'],history=raw['history'],choice=raw['source'],date=raw['day'];
    if (rows is! List || rows.length>_folders || !signedIn && rows.isNotEmpty ||
        history is! List || history.length>2000 || choice is! String || date is! String) throw _invalid;
    var count=0;
    for (final row in rows) {
      if (row is! Json) throw _invalid;
      final id=row['id'],name=row['title'],stamp=row['saved'],skipped=row['skipped'];
      if (id is! String || !_number.hasMatch(id) || _saved.containsKey(id) ||
          name is! String || name.trim().isEmpty || name.length>240 || stamp is! String ||
          skipped is! int || skipped<0) throw _invalid;
      final moment=DateTime.tryParse(stamp);
      final tracks=_decode(row['tracks'],_cap);
      count+=tracks.length;
      if (moment==null || count>_total) throw _invalid;
      _saved[id]=SavedMusicFolder(id,name,moment.toLocal(),tracks,skipped);
    }
    if (choice!=mix && choice!=recent && !_saved.containsKey(choice)) throw _invalid;
    _source=choice;
    _day=date;
    _daily=_decode(raw['daily'],30);
    for (final item in history) {
      if (item is! String || !_video.hasMatch(item)) throw _invalid;
      _history.add(item);
    }
  }

  void _check(bool Function() active) {
    if (!current || !active()) throw _changed;
  }

  void _save(bool Function() active,{Map<String,SavedMusicFolder>? folders,
      String? source,String? day,List<Room>? daily,Set<String>? history}) {
    _check(active);
    final entries=folders??_saved;
    if (entries.length>_folders ||
        entries.values.fold<int>(0,(n,e)=>n+e.tracks.length)>_total) throw _full;
    final recentIds=history??_history;
    final data=<String,Object?>{
      'version':1,'source':source??_source,'day':day??_day,
      'daily':(daily??_daily).map(_encode).toList(),
      'history':recentIds.skip(max(0,recentIds.length-2000)).toList(),
      'folders':[for (final f in entries.values) {
        'id':f.id,'title':f.title,'saved':f.savedAt.toUtc().toIso8601String(),
        'skipped':f.skipped,'tracks':f.tracks.map(_encode).toList(),
      }],
    };
    if (utf8.encode(jsonEncode(data)).length>8*1024*1024) throw _full;
    if (!replacePreferenceGroup(store,{_key:_expected},{_key:data})) {
      throw const Failure(Problem.cancelled,'其他窗口已更新音乐资料，请刷新后重试');
    }
    _saved.clear();
    _history.clear();
    _read(data);
  }

  void choose(String id,bool Function() active) {
    _check(active);
    if (id==_source) return;
    if (id!=mix && id!=recent && !_saved.containsKey(id)) throw _changed;
    _save(active,source:id,day:'',daily:const []);
  }

  void remove(String id,bool Function() active) {
    _check(active);
    if (!_saved.containsKey(id)) return;
    final next=Map.of(_saved)..remove(id);
    final selected=_source==id;
    _save(active,folders:next,source:selected?mix:null,day:selected?'':null,daily:selected?const []:null);
  }

  /// Stage every requested folder first. No partial overwrite on failed pages,
  /// loops, cancellation, profile changes or a concurrent edit in another window.
  Future<int> sync({String? id,required bool Function() active,required MusicCopyProgress progress}) async {
    _check(active);
    if (!signedIn) throw const Failure(Problem.login,'请先登录哔哩哔哩账号');
    final index=await api.shelf(MediaSection.folders);
    _check(active);
    if (index.owner!=_owner) throw _changed;
    if (index.next!=null || index.rawCount!=index.items.length) {
      throw const Failure(Problem.malformed,'收藏夹列表不完整，原副本已保留');
    }
    final targets=index.items.where((e)=>e.target==MediaSection.folder &&
        (id==null || id==e.argument)).toList();
    if (targets.isEmpty) throw const Failure(Problem.unavailable,'未找到可同步的收藏夹');
    final next=Map.of(_saved);
    final ids=targets.map((e)=>e.argument).toSet();
    if ({...next.keys,...ids}.length>_folders) throw _full;
    var count=next.values.where((f)=>!ids.contains(f.id)).fold<int>(0,(n,f)=>n+f.tracks.length);
    for (final (i,entry) in targets.indexed) {
      final key=entry.argument;
      if (!_number.hasMatch(key) || entry.room.title.trim().isEmpty || entry.room.title.length>240) {
        throw const Failure(Problem.malformed,'收藏夹信息不完整，原副本已保留');
      }
      final tracks=<RoomId,Room>{};
      final pages=<String?>{};
      final seen=<String>{};
      var received=0;
      String? cursor;
      do {
        _check(active);
        if (!pages.add(cursor)) throw const Failure(Problem.malformed,'收藏夹分页重复，原副本已保留');
        if (pages.length>150) throw _full;
        progress(i+1,targets.length,pages.length,tracks.length);
        final page=await api.shelf(MediaSection.folder,argument:key,cursor:cursor);
        _check(active);
        if (page.owner.isNotEmpty && page.owner!=_owner) throw _changed;
        final raw=page.rawCount;
        if (raw==null || raw<page.items.length || raw==0 && page.next!=null) {
          throw const Failure(Problem.malformed,'收藏夹分页异常，原副本已保留');
        }
        final fingerprint=page.items.map((e)=>e.room.id.key).join('|');
        if (fingerprint.isNotEmpty && !seen.add(fingerprint)) {
          throw const Failure(Problem.malformed,'收藏夹分页重复，原副本已保留');
        }
        received+=raw;
        for (final row in page.items) {
          final room=TrackId.convert(row.room,audio:true);
          if (room!=null) tracks.putIfAbsent(room.id,()=>room);
        }
        if (tracks.length>_cap || count+tracks.length>_total) throw _full;
        cursor=page.next;
      } while (cursor!=null);
      final known=entry.reportedCount;
      if (known!=null && known!=received || known==null && received==0 && _saved[key]?.tracks.isNotEmpty==true) {
        throw const Failure(Problem.malformed,'收藏夹数量已变化，原副本已保留');
      }
      count+=tracks.length;
      next[key]=SavedMusicFolder(key,entry.room.title,DateTime.now(),
          List.unmodifiable(tracks.values),received-tracks.length);
    }
    _save(active,folders:next);
    return targets.length;
  }

  List<Room> get cached=>current && byFolder && _day==today?_daily:const [];

  /// The first eligible item for each seed wins. Never send a second request
  /// when the provider denies access. A single missing seed may be skipped.
  Future<List<Room>> recommend({required bool Function() active,bool refresh=false,
      Room? replace,void Function(int done,int total)? progress}) async {
    _check(active);
    final base=folder(_source);
    if (base==null) throw _changed;
    final date=today;
    final existing=cached;
    if (replace==null && !refresh && existing.isNotEmpty) return existing;
    final index=replace==null?-1:existing.indexWhere((item)=>item.id==replace.id);
    if (replace!=null && index<0) throw const Failure(Problem.cancelled,'推荐已更新，请刷新后重试');
    final used={..._history,for(final item in existing) TrackId.parse(item)!.$1};
    final avoid={for(final item in existing) TrackId.parse(item)!.$1};
    final shuffled=base.tracks.where((item)=>replace==null || !avoid.contains(TrackId.parse(item)!.$1))
        .toList()..shuffle();
    final seeds=shuffled.take(30).toList();
    final result=<Room>[];
    var answered=0;
    Object? failure;
    for (final (i,seed) in seeds.indexed) {
      _check(active);
      if (date!=today) throw _changed;
      progress?.call(i+1,seeds.length);
      final video=TrackId.parse(seed)!.$1;
      try {
        final choices=await api.shelf(MediaSection.related,argument:video);
        _check(active);
        answered++;
        for (final entry in choices.items) {
          if (!_music.contains(entry.categoryId) || entry.durationSeconds<60) continue;
          final item=TrackId.convert(entry.room,audio:true);
          if (item==null) continue;
          final id=TrackId.parse(item)!.$1;
          if (id==video || !used.add(id)) continue;
          result.add(item);
          break;
        }
      } on Failure catch (error) {
        if (error.kind==Problem.cancelled || error.kind==Problem.throttled || error.kind==Problem.login) rethrow;
        failure=error;
      } on Exception catch (error) { failure=error; }
      if (replace!=null && result.isNotEmpty) break;
      if (answered==0 && i>=2) break;
    }
    if (date!=today) throw _changed;
    if (result.isEmpty) {
      if (answered==0 && failure!=null) throw failure;
      if (base.tracks.isEmpty) throw const Failure(Problem.unavailable,'收藏夹内暂无可用曲目');
      throw const Failure(Problem.unavailable,'暂无新的推荐曲目');
    }
    final next=index<0?result:(List<Room>.of(existing)..[index]=result.single);
    _save(active,day:date,daily:next,history:used);
    return cached;
  }
}
