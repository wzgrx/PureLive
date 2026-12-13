import 'dart:convert';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:crypto/crypto.dart';

import '../astra_application.dart' show normalizedCodec;

enum ChoiceField { quality,line }

typedef ChoiceTicket=({String room,ChoiceField field,Object? global,Object? local});

/// The only durable values are digests. IDs never contain the playback URL,
/// short-lived request data or an index into a potentially reordered list.
final class PlaybackChoices {
  const PlaybackChoices(this.library);
  final Library library;
  static const _values='roomPlaybackPreferences';
  static const _epochs='roomPlaybackPreferenceEpochs';
  static const _enabled='rememberRoomPlaybackSelection';
  static String _digest(String name)=>sha256.convert(utf8.encode(name)).toString();
  static String _token(Object data)=>_digest(jsonEncode(data));
  static final _valid=RegExp(r'^[a-f0-9]{64}$');

  bool get enabled=>library.preference(_enabled)!=false;
  int get count=>_map(_values).length;
  Json _map(String key) {
    final raw=library.preference(key);
    return raw is Json?raw:<String,Object?>{};
  }
  void _apply(Json updates) {
    final db=library;
    if(db is PreferenceBatch) {
      (db as PreferenceBatch).setPreferences(updates);
    } else {
      updates.forEach(db.setPreference);
    }
  }

  static bool eligible(Room room)=>room.timeshift==null &&
      !const {'file','direct','replay'}.contains(room.id.source);
  static Object? _generation(Json state,String room,String field) {
    final all=state['rooms'];
    final row=all is Map?all[room]:null;
    return row is Map?row[field]:null;
  }
  ChoiceTicket? begin(Room room,ChoiceField field) {
    if(!enabled || !eligible(room)) return null;
    final key=_digest(room.id.key);
    final state=_map(_epochs);
    return (room:key,field:field,global:state['global'],local:_generation(state,key,field.name));
  }

  StreamChoice read(Room room) {
    if(!enabled || !eligible(room)) return const StreamChoice();
    final raw=_map(_values)[_digest(room.id.key)];
    if(raw is! Map) return const StreamChoice();
    String? field(String key) {
      final v=raw[key];
      return v is String && _valid.hasMatch(v)?v:null;
    }
    return StreamChoice(quality:field('quality'),line:field('line'));
  }

  String? save(ChoiceTicket? ticket,StreamInfo media,int index) {
    if(ticket==null || !enabled || ticket.room!=_digest(media.room.id.key)) return null;
    final field=ticket.field.name;
    final state=_map(_epochs);
    if(state['global']!=ticket.global ||
        _generation(state,ticket.room,field)!=ticket.local) return null;
    final line=media.lines[index];
    final chosen=ticket.field==ChoiceField.quality
        ?StreamChoice.qualityKey(media,line):StreamChoice.lineKey(media,line);
    if(chosen==null) return '本线路缺少稳定标识，仅本次使用';
    if(ticket.field==ChoiceField.line && media.routes.isEmpty &&
        media.lines.where((l)=>l.quality==line.quality && StreamChoice.lineKey(media,l)==chosen)
          .skip(1).isNotEmpty) return '本线路与其他线路标识相同，仅本次使用';
    final values=Map<String,Object?>.of(_map(_values));
    if(!values.containsKey(ticket.room) && values.length>=10000) return '已达到房间偏好数量上限';
    final current=values[ticket.room];
    values[ticket.room]=<String,Object?>{
      if(current is Json) ...current,
      field:chosen,
    };
    library.setPreference(_values,values);
    return null;
  }

  int _next(Object? now)=>now is int && now>=0 && now<0x7fffffff?now+1:1;
  void reset(Room room,ChoiceField field) {
    final key=_digest(room.id.key);
    final epochs=Map<String,Object?>.of(_map(_epochs));
    final saved=Map<String,Object?>.of(_map(_values));
    final before=saved[key];
    if(before is Json) {
      final row=Map<String,Object?>.of(before)..remove(field.name);
      if(row.isEmpty) {saved.remove(key);} else {saved[key]=row;}
    }
    final raw=epochs['rooms'];
    final rooms=raw is Json?Map<String,Object?>.of(raw):<String,Object?>{};
    if(rooms.length>=10000) {
      epochs['global']=_next(epochs['global']);
      rooms.clear();
    }
    final previous=rooms[key];
    final row=previous is Json?Map<String,Object?>.of(previous):<String,Object?>{};
    row[field.name]=_next(row[field.name]);
    rooms[key]=row;
    epochs['rooms']=rooms;
    _apply({_epochs:epochs,_values:saved});
  }

  void configure({bool? on,bool clear=false}) {
    final global=_next(_map(_epochs)['global']);
    _apply({
      _epochs:{'global':global},
      if(clear) _values:<String,Object?>{},
      if(on!=null) _enabled:on,
    });
  }
}

final class StreamChoice {
  const StreamChoice({this.quality,this.line});
  final String? quality,line;
  static String _hash(Object key)=>PlaybackChoices._token(key);
  static String? _codec(String value)=>switch(normalizedCodec(value)) {
    'h264'=>'avc','h265'=>'hevc','av1'=>'av1','vp8'=>'vp8','vp9'=>'vp9',_=>null,
  };

  static String qualityKey(StreamInfo media,Line line) {
    final key=media.currentLevel;
    return _hash(key.isNotEmpty?key:line.qualityId??line.quality);
  }

  static String? lineKey(StreamInfo media,Line line) {
    if(media.routes.containsKey(media.currentRoute) && media.currentRoute.isNotEmpty) {
      return _hash(['route',media.currentRoute]);
    }
    final id=line.routeId;
    if(id==null || id.isEmpty) return null;
    return _hash([id,line.formatId,_codec(line.codec),_codec(line.requestedCodec)]);
  }

  bool _qualityMatches(String key,String label) {
    if(quality==null) return false;
    final numeric=int.tryParse(key);
    return _hash(key)==quality || numeric!=null && _hash(numeric)==quality ||
        _hash(label)==quality || _hash(['label',label])==quality;
  }
  String? level(StreamInfo media) {
    if(quality==null) return null;
    for(final id in media.levels.keys) {
      final n=int.tryParse(id);
      if(_hash(id)==quality || n!=null && _hash(n)==quality) return id;
    }
    for(final e in media.levels.entries) {
      if(_qualityMatches(e.key,e.value)) return e.key;
    }
    return null;
  }
  String? route(StreamInfo media) {
    if(line==null) return null;
    for(final id in media.routes.keys) {
      if(id.isEmpty) continue;
      if(line==_hash(['route',id])) return id;
      // Older clients used the provider CDN tag with format and codec.
      for(final item in media.lines) {
        if(line==_hash([id,item.formatId,_codec(item.codec),_codec(item.requestedCodec)])) return id;
      }
    }
    return null;
  }
  String? label(StreamInfo media) {
    if(quality==null || media.levels.isNotEmpty) return null;
    for(final item in media.lines) {
      if(_qualityMatches(item.qualityId??item.quality,item.quality)) return item.quality;
    }
    return null;
  }
  int select(StreamInfo media,int fallback) {
    if(line==null || media.routes.isNotEmpty) return fallback;
    final group=media.lines[fallback].quality;
    final matches=media.lines.indexed.where((e)=>e.$2.quality==group &&
        lineKey(media,e.$2)==line);
    final candidate=matches.firstOrNull;
    return candidate==null || matches.skip(1).isNotEmpty?fallback:candidate.$1;
  }
}
