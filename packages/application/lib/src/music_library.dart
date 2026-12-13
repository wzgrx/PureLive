import 'dart:math';

import 'package:astra_contracts/astra_contracts.dart';

enum MusicOrder {
  sequence('顺序循环'),repeatOne('单曲循环'),shuffle('随机播放');
  const MusicOrder(this.title);
  final String title;
}

class PlaylistBook {
  PlaylistBook(this.store) {
    final raw=store.preference(_key);
    if (raw is Map) {
      for (final row in _members(raw['tracks']).take(5000)) {
        try {
          final track=TrackId.convert(Room.read(row),audio:true);
          if (track!=null) _tracks[track.id.value]=track;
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
    final key=_insert([item]).firstOrNull;
    if (key==null) return false;
    if (!_likes.remove(key)) {
      if (_likes.length>=1000) return false;
      _likes.insert(0,key);
    }
    _save();
    return true;
  }
  void followArtist(String id,String name) {
    if (!RegExp(r'^[1-9]\d{0,19}$').hasMatch(id)) return;
    if (_artists.remove(id)==null && _artists.length<512) _artists[id]=name;
    _save();
  }
  bool create(String name) {
    name=name.trim();
    if (!_validName(name) || _playlists.containsKey(name) || _playlists.length>=200) return false;
    _playlists[name]=[];
    _save();
    return true;
  }
  bool rename(String name,String next) {
    next=next.trim();
    if (!_validName(next) || _playlists.containsKey(next) || !_playlists.containsKey(name)) return false;
    _playlists[next]=_playlists.remove(name)!;
    _save();
    return true;
  }
  void delete(String name) {
    if (_playlists.remove(name)!=null) _save();
  }
  void pin(String name) {
    final order={if (_playlists.containsKey(name)) name:_playlists[name]!,..._playlists};
    _playlists..clear()..addAll(order);
    _save();
  }
  int add(String name,Iterable<Room> items) {
    final list=_playlists[name];
    if (list==null) return 0;
    final count=list.length;
    for (final key in _insert(items)) {
      if (list.length>=1000) break;
      if (!list.contains(key)) list.add(key);
    }
    _save();
    return list.length-count;
  }
  void forget(String name,Room track) {
    if (_playlists[name]?.remove(track.id.value)==true) _save();
  }

  void start(List<Room> items,Room selected) {
    final value=TrackId.convert(selected,audio:true);
    if (value==null) return;
    // Reserve one place for the selected track even near the queue limit.
    final initial=items.take(1000).where((e)=>TrackId.convert(e,audio:true)?.id!=value.id);
    final list=_insert([value,...initial]);
    if (!list.contains(value.id.value)) throw const Failure(Problem.unavailable,'音乐资料库已满，请先整理歌单');
    final at=items.indexWhere((r)=>TrackId.convert(r,audio:true)?.id==value.id);
    if (at>0) {
      final first=list.removeAt(0);
      list.insert(min(at,list.length),first);
    }
    _queue..clear()..addAll(list);
    _now=value.id.value;
    _restartOrder();
    _save();
  }

  void jump(Room item) {
    if (!_queue.contains(item.id.value)) return;
    _now=item.id.value;
    _save();
  }
  void clearRecent() {
    _recent.clear();
    _save();
  }
  void opened(Room track) {
    if (track.id.value!=_now) return;
    _recent..remove(_now)..insert(0,track.id.value);
    if (_recent.length>200) _recent.removeLast();
    _save();
  }

  bool enqueue(Room item,{bool next=false}) {
    final key=_insert([item]).firstOrNull;
    if (key==null || key==_now || !next && _queue.contains(key)) return false;
    if (_queue.length>=1000 && !_queue.contains(key)) return false;
    for (final list in [_queue,_shuffled]) {
      list.remove(key);
      final current=list.indexWhere((e)=>e==_now);
      list.insert(next && current>=0?current+1:list.length,key);
    }
    _now??=key;
    _save();
    return true;
  }

  bool remove(Room item) {
    final key=item.id.value;
    final i=_queue.indexOf(key);
    if (i<0) return false;
    final chosen=key==_now;
    _queue.removeAt(i);
    _shuffled.remove(key);
    if (chosen) _now=_queue.isEmpty?null:_queue[i%_queue.length];
    _save();
    return chosen;
  }
  void move(int from,int to,{String? playlist}) {
    final list=playlist==null?_queue:_playlists[playlist];
    if (list==null || from<0 || to<0 || from>=list.length || to>=list.length || from==to) return;
    list.insert(to,list.removeAt(from));
    _save();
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
    _save();
    return current;
  }

  void _save() {
    final retained={..._queue,..._recent,..._likes,..._playlists.values.expand((e)=>e)};
    _tracks.removeWhere((key,_)=>!retained.contains(key));
    store.setPreference(_key,{
      'tracks':[for (final item in _tracks.values) {
        'platform':'replay','roomId':item.id.value,'title':item.title,'nick':item.name,
        'area':item.group,'userId':item.userId,'broadcast':'replay',
        if (item.cover case final cover? when cover.scheme=='https' && cover.userInfo.isEmpty &&
            !cover.hasQuery && !cover.hasFragment) 'cover':cover.toString(),
      }],
      'artists':[for (final entry in _artists.entries) {'id':entry.key,'name':entry.value}],
      'lists':[for (final entry in _playlists.entries) {'name':entry.key,'ids':entry.value}],
      'queue':_queue,'now':_now,'likes':_likes,'recent':_recent,
    });
  }
}

/// LRC can repeat a line at multiple times and carry a file-wide offset.
final class LyricSheet {
  const LyricSheet._(this.lines);
  static const empty=LyricSheet._([]);
  final List<(int,String)> lines;
  static LyricSheet parse(String input) {
    if (input.length>262144) return empty;
    final stamps=RegExp(r'\[(\d{1,4}):([0-5]\d)(?:[.:](\d{1,3}))?\]');
    final shift=RegExp(r'\[offset:\s*([+-]?\d{1,6})\]',caseSensitive:false).firstMatch(input);
    final offset=int.tryParse(shift?[1]??'')??0;
    final byTime=<int,String>{};
    for(final row in input.split('\n').take(6000)) {
      if (row.length>1024) continue;
      final points=stamps.allMatches(row).take(16).toList();
      if (points.isEmpty) continue;
      final text=row.substring(points.last.end).trim();
      if (text.isEmpty) continue;
      for (final point in points) {
        final time=(int.parse(point[1]!)*60+int.parse(point[2]!))*1000+
            int.parse((point[3]??'').padRight(3,'0'))-offset;
        byTime.putIfAbsent(max(0,time),()=>text);
      }
      if (byTime.length>6000) break;
    }
    final times=byTime.keys.toList()..sort();
    return LyricSheet._([for(final ms in times) (ms,byTime[ms]!)]);
  }

  int at(Duration position) {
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
}
