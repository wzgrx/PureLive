part of 'astra_providers.dart';

/// The page sends short JSON rows and byte-counted UTF-8 text rows. A
/// text row may itself contain newlines or finish right before another ID.
/// Collect the rows before resolving forward references in the room data.
final class _DouyinPage {
  _DouyinPage(String html) {
    final raw=StringBuffer();
    for (final marker in _fragment.allMatches(html).take(2048)) {
      final packet=_jsonAt(html,marker.end-1);
      if (packet is List && packet.length>1 && packet.first==1 && packet[1] is String) {
        raw.write(packet[1]);
      }
    }
    text=raw.isEmpty?html:raw.toString();
    if(raw.isNotEmpty) _rowsFromBytes(utf8.encode(text));
  }

  static final _fragment=RegExp(r'__pace_f\.push\(\s*\[');
  static final _pointer=RegExp(r'^\$([a-f0-9]{1,16})$',caseSensitive:false);
  static final _id=RegExp(r'^[a-f0-9]{1,16}$',caseSensitive:false);
  late final String text;
  final _rows=<String,Object?>{};
  final _textIds=<String>{};

  void _rowsFromBytes(List<int> bytes) {
    var pos=0;
    for(int count=0;count<4096 && pos<bytes.length;count++) {
      while(pos<bytes.length && bytes[pos]<=32) {pos++;}
      if(pos>=bytes.length) return;
      final separator=bytes.indexOf(58,pos);
      if(separator<0 || separator+1>=bytes.length) return;
      if(separator-pos>16) {
        final end=bytes.indexOf(10,pos);
        if(end<0) return;
        pos=end+1;
        continue;
      }
      final id=latin1.decode(bytes.sublist(pos,separator)).toLowerCase();
      pos=separator+1;
      if(bytes[pos]==84) {
        final comma=bytes.indexOf(44,pos+1);
        if(comma<0 || comma-pos>9) return;
        final length=int.tryParse(latin1.decode(bytes.sublist(pos+1,comma)),radix:16);
        if(length==null || length<0 || length>bytes.length-comma-1) return;
        pos=comma+1+length;
        if(!_id.hasMatch(id) || _rows.containsKey(id) || length>2097152) continue;
        try {
          _rows[id]=utf8.decode(bytes.sublist(comma+1,pos));
          _textIds.add(id);
        } on FormatException { /* Ignore only this incomplete text field. */ }
        continue;
      }
      final lf=bytes.indexOf(10,pos);
      final end=lf<0?bytes.length:lf;
      final valueStart=bytes[pos]==73?pos+1:pos;
      pos=end+1;
      if(!_id.hasMatch(id) || _rows.containsKey(id) || end<=valueStart) continue;
      try {
        _rows[id]=jsonDecode(utf8.decode(bytes.sublist(valueStart,end)));
      } on FormatException { /* Some rows carry display directives, not JSON. */ }
    }
  }

  int _remaining=64000;
  final _expanded=<String,Object?>{};
  Object? _expand(Object? value,int depth,Set<String> path) {
    if(depth>32 || --_remaining<0) return null;
    if(value is String) {
      if(value.startsWith(r'$$')) return value.substring(1);
      if(value==r'$undefined') return null;
      final id=_pointer.firstMatch(value)?[1]?.toLowerCase();
      if(id==null || !_rows.containsKey(id)) return value;
      if(_textIds.contains(id)) return _rows[id];
      if(_expanded.containsKey(id)) return _expanded[id];
      if(path.length>=8 || !path.add(id)) return null;
      final result=_expand(_rows[id],depth+1,path);
      path.remove(id);
      return _expanded[id]=result;
    }
    if(value is Json) {
      final output=<String,Object?>{};
      for(final pair in value.entries) {
        if(_remaining<=0) break;
        output[pair.key]=_expand(pair.value,depth+1,path);
      }
      return output;
    }
    if(value is List) {
      final output=<Object?>[];
      for(final child in value) {
        if(_remaining<=0) break;
        output.add(_expand(child,depth+1,path));
      }
      return output;
    }
    return value;
  }

  Iterable<Json> _find(String name) sync* {
    var visited=0;
    Iterable<Json> walk(Object? value,int depth) sync* {
      if(++visited>48000 || depth>24) return;
      if(value is Json) {
        if(value.containsKey(name)) yield value;
        for(final inner in value.values) {
          if(visited>48000) break;
          if(inner is Map || inner is List) yield* walk(inner,depth+1);
        }
      } else if(value is List) {
        for(final inner in value) {
          if(visited>48000) break;
          yield* walk(inner,depth+1);
        }
      }
    }
    for(final row in _rows.values) {
      if(visited>48000) break;
      yield* walk(row,0);
    }
  }

  Iterable<Json> get rooms sync* {
    final stores=_find('roomStore').map((v)=>v['roomStore']).followedBy(
      RegExp(r'"roomStore"\s*:\s*\{').allMatches(text).take(12)
          .map((tag)=>_jsonAt(text,tag.end-1)));
    for(final item in stores.take(24)) {
      final store=_map(_expand(item,0,<String>{}));
      final state=_map(store['roomInfo']);
      if(_map(state['room']).isNotEmpty) yield state;
    }
  }

  Iterable<Json> get streams sync* {
    for(final frame in _find('web_stream_url').take(24)) {
      yield {for(final key in ['web_stream_url','stream_url']) key:_expand(frame[key],0,<String>{})};
    }
    for(final state in rooms) {
      final room=_map(state['room']);
      if(room.containsKey('web_stream_url')) yield room;
      if(state.containsKey('web_stream_url')) yield state;
    }
  }
}

Iterable<Json> _roomPayloads(String html)=>_DouyinPage(html).streams;
