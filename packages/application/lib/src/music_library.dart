import 'dart:math';
import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';

/// Repeated transport presses move the pending target, even when the native
/// player has not answered the previous request. Reversing resets the stride.
final class MusicSeekSteps {
  final _time=Stopwatch()..start();
  int _direction=0,_last=-200,_stride=10;
  int by(int direction) {
    if (direction.abs()!=1) return 0;
    final now=_time.elapsedMilliseconds;
    _stride=direction==_direction && now-_last<200?min(_stride+5,60):10;
    _direction=direction;
    _last=now;
    return direction*_stride;
  }
  void clear() {
    _direction=0;
    _stride=10;
  }
}

/// One opt-in music position shared across windows. Only the owner of the
/// last observed value can advance it. Never restore a video bookmark here.
final class MusicResume {
  MusicResume(this.store):_expected=store.preference(key);
  static const key='media.lastSong.v1';
  static const setting='musicResumeOnOpen';
  final Library store;
  Object? _expected;
  bool _retired=false;

  ({Duration time,String? cid})? forSong(RoomId song) {
    final raw=_expected;
    if (raw is! Json || raw['song']!=song.value) return null;
    final ms=raw['time'],cid=raw['cid'];
    if (ms is! int || ms<=0 || ms>=604800000) return null;
    // Older local imports contain only the song id and elapsed time.
    if (cid!=null && (cid is! String || !RegExp(r'^[1-9]\d{0,19}$').hasMatch(cid))) return null;
    return (time:Duration(milliseconds:ms),cid:cid as String?);
  }

  void save(RoomId song,Duration time,String? cid) {
    if (_retired || time.isNegative || time.inMilliseconds>604800000) return;
    final next=<String,Object?>{'song':song.value,'time':time.inMilliseconds,
        if (cid!=null && cid.isNotEmpty) 'cid':cid};
    if (replacePreferenceGroup(store,{setting:true,key:_expected},{key:next})) {
      _expected=next;
    } else {
      _retired=true;
    }
  }
}

enum MusicOrder {
  sequence('顺序循环'),repeatOne('单曲循环'),shuffle('随机播放');
  const MusicOrder(this.title);
  final String title;
}

class PlaylistBook {
  PlaylistBook(this.store) {
    _load(store.preference(_key));
  }
  Object? _snapshot;
  void Function()? onConflict;
  bool reload() {
    final latest=store.preference(_key);
    if (jsonEncode(_snapshot)==jsonEncode(latest)) return false;
    _load(latest);
    return true;
  }
  void _load(Object? raw) {
    _snapshot=raw;
    _tracks.clear();
    _playlists.clear();
    _likes.clear();
    _recent.clear();
    _queue.clear();
    _artists.clear();
    _albums.clear();
    _now=null;
    if (raw is Map) {
      for (final row in _members(raw['tracks']).take(5000)) {
        try {
          final track=TrackId.convert(Room.read(row),audio:true);
          if (track!=null) _tracks[track.id.value]=track;
        } on FormatException { continue; }
      }
      for (final row in _members(raw['albums']).take(1000)) {
        try {
          final item=TrackId.convert(Room.read(row),audio:true);
          if (item==null) continue;
          final key=TrackId.parse(item);
          if (key!=null && key.$2==1) _albums.putIfAbsent(key.$1,()=>item);
        } on FormatException { continue; }
      }
      for (final row in _members(raw['lists']).take(200)) {
        final name=row['name'];
        if (name is String && _validName(name)) {
          _playlists[name]=_readIds(row['ids']);
        }
      }
      _likes.addAll(_readIds(raw['likes']));
      _recent.addAll(_readIds(raw['recent']).take(200));
      _queue.addAll(_readIds(raw['queue']));
      final choice=raw['now'];
      _now=_queue.contains(choice)?choice as String:_queue.firstOrNull;
      for (final row in _members(raw['artists']).take(512)) {
        final id=row['id'],name=row['name'];
        if (id is String && name is String && RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) {
          _artists[id]=name;
        }
      }
    }
    _restartOrder();
  }
  static const _key='media.localLibrary.v1';
  final Library store;
  final _tracks=<String,Room>{};
  final _playlists=<String,List<String>>{};
  final _likes=<String>[],_recent=<String>[],_queue=<String>[];
  final _artists=<String,String>{};
  final _albums=<String,Room>{};
  List<Room> get albums=>List.unmodifiable(_albums.values);

  bool savedAlbum(String bvid)=>_albums.containsKey(bvid);

  bool toggleAlbum(Room source) {
    final item=TrackId.convert(source,audio:true);
    final key=TrackId.parse(source);
    if (item==null || key==null || key.$2!=1) return false;
    if (!_albums.containsKey(key.$1)) {
      if (_albums.length>=1000) return false;
      final rows={key.$1:item,..._albums};
      _albums..clear()..addAll(rows);
    } else {
      _albums.remove(key.$1);
    }
    return _save();
  }
  final _shuffled=<String>[];
  final _random=Random();
  String? _now;

  Iterable<Json> _members(Object? value)=>value is List?value.whereType<Json>():const [];
  List<String> _readIds(Object? value)=>value is List?
      value.whereType<String>().where(_tracks.containsKey).toSet().take(1000).toList():[];
  bool _validName(String name)=>name.trim().isNotEmpty && name.length<=64 && !name.contains('\u0000');
  List<Room> _list(List<String> ids)=>[for (final key in ids) if (_tracks[key] case final item?) item];
  List<Room> get queue=>_list(_queue);
  List<Room> get recent=>_list(_recent);
  List<Room> get liked=>_list(_likes);
  Map<String,String> get artists=>Map.unmodifiable(_artists);
  Iterable<String> get lists=>_playlists.keys;
  List<Room> playlist(String name)=>_list(_playlists[name]??const []);
  Room? get current=>_tracks[_now];
  MusicOrder get mode=>MusicOrder.values.where((e)=>e.name==store.preference('musicPlayMode')).firstOrNull??
      MusicOrder.sequence;
  void modeTo(MusicOrder value) {
    if (mode==value) return;
    store.setPreference('musicPlayMode',value.name);
    _restartOrder();
  }

  void _restartOrder() {
    _shuffled..clear()..addAll(_queue.where((id)=>id!=_now))..shuffle(_random);
    if (_now case final key?) _shuffled.insert(0,key);
  }

  List<String> _insert(Iterable<Room> source) {
    final values=<String>{};
    for (final item in source.take(1000)) {
      final track=TrackId.convert(item,audio:true);
      if (track==null) continue;
      final key=track.id.value;
      if (!_tracks.containsKey(key) && _tracks.length>=5000) continue;
      _tracks[key]=track;
      values.add(key);
    }
    return values.toList();
  }
  bool likes(Room item)=>_likes.contains(TrackId.convert(item,audio:true)?.id.value);
  bool like(Room item) {
    if (_likes.length>=1000 && !likes(item)) return false;
    final key=_insert([item]).firstOrNull;
    if (key==null) return false;
    if (!_likes.remove(key)) {
      _likes.insert(0,key);
    }
    return _save();
  }
  bool followArtist(String id,String name) {
    if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) return false;
    if (!_artists.containsKey(id) && _artists.length>=512) return false;
    if (_artists.remove(id)==null) _artists[id]=name;
    return _save();
  }
  bool create(String name) {
    name=name.trim();
    if (!_validName(name) || _playlists.containsKey(name) || _playlists.length>=200) return false;
    _playlists[name]=[];
    return _save();
  }
  bool rename(String name,String next) {
    next=next.trim();
    if (!_validName(next) || _playlists.containsKey(next) || !_playlists.containsKey(name)) return false;
    // Renaming a pinned playlist must preserve its position.
    final renamed={for (final e in _playlists.entries) (e.key==name?next:e.key):e.value};
    _playlists..clear()..addAll(renamed);
    return _save();
  }

  /// An edit sheet can outlive a backup restore or a new list with the same
  /// name. Ignore unrelated edits and automatic changes of playing track.
  bool Function() playlistGuard(String name) {
    final source=_playlists[name];
    if (source==null) return ()=>false;
    final original=source.toList(growable:false);
    return () {
      if (!identical(source,_playlists[name]) || source.length!=original.length) return false;
      for (var i=0;i<original.length;i++) {
        if (original[i]!=source[i]) return false;
      }
      return true;
    };
  }

  bool delete(String name)=>_playlists.remove(name)!=null && _save();

  bool pin(String name) {
    final tracks=_playlists[name];
    if (tracks==null) return false;
    if (_playlists.keys.first==name) return true;
    final order={name:tracks,..._playlists};
    _playlists..clear()..addAll(order);
    return _save();
  }
  /// Preflight the complete import before creating or modifying a playlist.
  /// Preserve queue order and existing titles on duplicate tracks.
  int importSongs(String label,Iterable<Room> values) {
    final name=label.trim();
    final old=_playlists[name];
    if (!_validName(name) || old==null && _playlists.length>=200) {
      throw const Failure(Problem.unavailable,'歌单名称无效或数量已达上限');
    }
    final ids=<String>{...?old};
    final additions=<String,Room>{};
    for (final value in values) {
      final track=TrackId.convert(value,audio:true);
      if (track==null || !ids.add(track.id.value)) continue;
      if (ids.length>1000) throw const Failure(Problem.unavailable,'歌单最多容纳 1000 首，未导入');
      additions[track.id.value]=track;
    }
    if (additions.isEmpty) return 0;
    final extra=additions.keys.where((key)=>!_tracks.containsKey(key)).length;
    if (_tracks.length+extra>5000) throw const Failure(Problem.unavailable,'音乐资料库已满，请先整理歌单');
    for (final entry in additions.entries) {
      _tracks.putIfAbsent(entry.key,()=>entry.value);
    }
    _playlists[name]=ids.toList();
    if (!_save()) throw const Failure(Problem.cancelled,'音乐资料已更新，请重新选择');
    return additions.length;
  }

  int add(String name,Iterable<Room> items) {
    if (!_playlists.containsKey(name)) return 0;
    return importSongs(name,items);
  }
  bool forget(String name,Room track)=>_playlists[name]?.remove(track.id.value)==true && _save();

  void start(List<Room> items,Room selected) {
    final value=TrackId.convert(selected,audio:true);
    if (value==null) throw const Failure(Problem.malformed,'此条目没有可播放的音乐分集');
    // Reserve a slot for a choice beyond the first 1,000. Reclaim tracks
    // belonging only to the previous queue before checking library capacity.
    final tracks=<String,Room>{};
    for (final source in items) {
      final item=TrackId.convert(source,audio:true);
      if (item!=null) tracks.putIfAbsent(item.id.value,()=>item);
      if (tracks.length==1000) break;
    }
    if (tracks.length==1000 && !tracks.containsKey(value.id.value)) tracks.remove(tracks.keys.last);
    tracks[value.id.value]=value;
    final keys={...tracks.keys,..._recent,..._likes,..._playlists.values.expand((e)=>e)};
    if (keys.length>5000) {
      throw const Failure(Problem.unavailable,'音乐资料库已满，请先整理歌单');
    }
    _tracks.addAll(tracks);
    _queue..clear()..addAll(tracks.keys);
    _now=value.id.value;
    _restartOrder();
    if (!_save()) throw const Failure(Problem.cancelled,'音乐资料已更新，请重新选择');
  }

  bool jump(Room item) {
    if (!_queue.contains(item.id.value)) return false;
    _now=item.id.value;
    return _save();
  }

  bool removeRecent(Room item) {
    final key=TrackId.convert(item,audio:true)?.id.value;
    if (key==null || !_recent.remove(key)) return false;
    return _save();
  }

  bool clearRecent(List<RoomId> expected) {
    if (_recent.length!=expected.length) return false;
    for (var i=0;i<expected.length;i++) {
      if (_recent[i]!=expected[i].value) return false;
    }
    _recent.clear();
    return _save();
  }
  void opened(Room track) {
    if (track.id.value!=_now) return;
    _recent..remove(_now)..insert(0,track.id.value);
    if (_recent.length>200) _recent.removeLast();
    _save();
  }

  bool enqueue(Room item,{bool next=false}) {
    final track=TrackId.convert(item,audio:true);
    if (track==null) return false;
    final key=track.id.value;
    if (key==_now || !next && _queue.contains(key)) return false;
    if (_queue.length>=1000 && !_queue.contains(key)) return false;
    if (_tracks.length>=5000 && !_tracks.containsKey(key)) return false;
    _tracks[key]=track;
    for (final list in [_queue,_shuffled]) {
      list.remove(key);
      final current=list.indexWhere((e)=>e==_now);
      list.insert(next && current>=0?current+1:list.length,key);
    }
    _now??=key;
    return _save();
  }

  bool remove(Room item) {
    final key=item.id.value;
    final i=_queue.indexOf(key);
    if (i<0) return false;
    final chosen=key==_now;
    _queue.removeAt(i);
    _shuffled.remove(key);
    if (chosen) _now=_queue.isEmpty?null:_queue[min(i,_queue.length-1)];
    return _save() && chosen;
  }
  bool moveAdjacent(RoomId item,RoomId neighbor,{required bool down,String? playlist}) {
    final list=playlist==null?_queue:_playlists[playlist];
    if (list==null) return false;
    final from=list.indexOf(item.value);
    final to=from+(down?1:-1);
    if (from<0 || to<0 || to>=list.length || list[to]!=neighbor.value) return false;
    list[from]=neighbor.value;
    list[to]=item.value;
    return _save();
  }

  Room? advance({bool automatic=false,bool previous=false}) {
    if (_queue.isEmpty) return null;
    final order=mode;
    if (automatic && order==MusicOrder.repeatOne) return current;
    final list=order==MusicOrder.shuffle?_shuffled:_queue;
    var at=list.indexWhere((k)=>k==_now)+(previous?-1:1);
    if (at>=list.length && order==MusicOrder.shuffle && list.length>1) {
      list.shuffle(_random);
      if (list.first==_now) list.add(list.removeAt(0));
      at=0;
    }
    _now=list[at%list.length];
    return _save()?current:null;
  }

  Json _metadata(Room item)=>{
        'platform':'replay','roomId':item.id.value,'title':item.title,'nick':item.name,
        'area':item.group,'userId':item.userId,'broadcast':'replay',
        if (item.cover case final cover? when cover.scheme=='https' && cover.userInfo.isEmpty &&
            !cover.hasQuery && !cover.hasFragment) 'cover':cover.toString(),
      };

  bool _save() {
    final retained={..._queue,..._recent,..._likes,..._playlists.values.expand((e)=>e)};
    _tracks.removeWhere((key,_)=>!retained.contains(key));
    final next=<String,Object?>{
      'tracks':_tracks.values.map(_metadata).toList(),
      'albums':_albums.values.map(_metadata).toList(),
      'artists':[for (final entry in _artists.entries) {'id':entry.key,'name':entry.value}],
      'lists':[for (final entry in _playlists.entries) {'name':entry.key,'ids':entry.value.toList()}],
      'queue':_queue.toList(),'now':_now,'likes':_likes.toList(),'recent':_recent.toList(),
    };
    try {
      if (replacePreferenceGroup(store,{_key:_snapshot},{_key:next})) {
        _snapshot=next;
        return true;
      }
      // A restore or another window has advanced the library. Never write a
      // stale copy back over the new queue, likes, or manually merged lists.
      _load(store.preference(_key));
    } catch (_) {
      _load(_snapshot);
      rethrow;
    }
    onConflict?.call();
    return false;
  }
}

/// Milliseconds on the track clock. Preserve instrumental pauses and explicit
/// line ends so an old lyric is never highlighted across a gap.
final class LyricSheet {
  const LyricSheet._(this.lines,this._ends,{this.title='',this.artist='',this.album=''});
  static const empty=LyricSheet._([],[]);
  final List<(int,String)> lines;
  final List<int?> _ends;
  final String title,artist,album;
  static final _tag=RegExp(r'^\[(offset|ti|ar|al):([^\]]*)\]$',caseSensitive:false);
  static final _token=RegExp(r'\[(\d{1,4}:\d{1,2}(?::\d{1,2})?(?:[.:]\d{1,3})?)(?:,\s*(\d{1,4}:\d{1,2}(?:[.:]\d{1,3})?))?\]\s*');

  static int? _stamp(String text) {
    final fields=text.split(':');
    final hours=fields.length==4 || fields.length==3 && fields.last.contains('.');
    final h=hours?int.parse(fields[0]):0;
    final m=int.parse(fields[hours?1:0]);
    final sec=fields[hours?2:1].split('.');
    final s=int.parse(sec.first);
    if (s>59 || hours && m>59 || sec.length>1 && fields.length>(hours?3:2)) return null;
    final fraction=sec.length==2?sec.last:fields.length>(hours?3:2)?fields.last:'';
    return ((h*60+m)*60+s)*1000+int.parse(fraction.padRight(3,'0'));
  }

  static LyricSheet parse(String input) {
    if (input.length>262144) return empty;
    final tags=<String,String>{};
    final raw=<(int,int?,String)>[];
    for (final item in input.split(RegExp(r'\r\n?|\n')).take(6000)) {
      if (item.length>1024 || raw.length>=6000) continue;
      final row=item.trim();
      final tag=_tag.firstMatch(row);
      if (tag!=null) {
        tags[tag[1]!.toLowerCase()]=tag[2]!.trim();
        continue;
      }
      final points=<(int,int?)>[];
      var cursor=0;
      while (points.length<16) {
        final point=_token.matchAsPrefix(row,cursor);
        if (point==null) break;
        cursor=point.end;
        final begin=_stamp(point[1]!);
        final finish=point[2]==null?null:_stamp(point[2]!);
        if (begin==null || point[2]!=null && (finish==null || finish<=begin)) continue;
        points.add((begin,finish));
      }
      if (points.isEmpty) continue;
      final words=row.substring(cursor).trim();
      for (final (start,end) in points) {
        if (raw.length>=6000) break;
        raw.add((start,end,words));
      }
    }
    final offset=(int.tryParse(tags['offset']??'')??0).clamp(-86400000,86400000);
    final labels=<int,String>{};
    final ends=<int,int?>{};
    for (final (start,end,words) in raw) {
      final time=max(0,start-offset);
      final until=end==null?null:max(0,end-offset);
      if (until!=null && until<=time) continue;
      final prior=labels[time];
      if (prior==null || prior.isEmpty) {
        labels[time]=words;
        ends[time]=until;
      } else if (words.isNotEmpty && prior!=words && !prior.contains('\n')) {
        // A translated line commonly shares the original timestamp.
        labels[time]=prior+'\n'+words;
      }
    }
    if (!labels.values.any((word)=>word.isNotEmpty)) return empty;
    final times=labels.keys.toList()..sort();
    return LyricSheet._([for(final ms in times) (ms,labels[ms]!)],
        [for(final ms in times) ends[ms]],title:tags['ti']??'',
        artist:tags['ar']??'',album:tags['al']??'');
  }

  /// The line before a gap remains the scroll anchor, but loses emphasis.
  int anchor(Duration position) {
    var lo=0,hi=lines.length;
    while(lo<hi) {
      final mid=(lo+hi)~/2;
      if (lines[mid].$1<=position.inMilliseconds) {
        lo=mid+1;
      } else {
        hi=mid;
      }
    }
    return lo-1;
  }

  int at(Duration position) {
    final i=anchor(position);
    if (i<0 || lines[i].$2.isEmpty) return -1;
    final end=_ends[i];
    return end!=null && position.inMilliseconds>=end?-1:i;
  }
}
