part of '../astra_contracts.dart';

/// A local arrangement contains references only. Restore always asks the
/// provider for a new stream. TV keeps display choices without room history.
abstract final class WallMemory {
  static const session='multiview.session', television='tv.multiview.cellOptions';
  static const _modes={'single','dual','stacked','quad','focus','vertical','overlay'};

  static Json? reference(Room? room) {
    if(room==null || room.timeshift!=null || room.status==Broadcast.replay ||
        const {'direct','file','replay','iptv'}.contains(room.id.source)) return null;
    bool stable(String value)=>value.isNotEmpty && value.length<=160 &&
        !RegExp(r'[\x00-\x1f:/\\?&#=]').hasMatch(value);
    if(!stable(room.id.value)) return null;
    return {
      'platform':room.id.source,'roomId':room.id.value,
      if(stable(room.userId)) 'userId':room.userId,
      if(room.name.length<=128 && !room.name.contains('://')) 'nick':room.name,
    };
  }

  static Json _legacyStyle(Json raw) {
    double number(String key,double min,double max,double fallback) {
      final n=raw[key];
      return n is num && n.isFinite && n>=min && n<=max?n.toDouble():fallback;
    }
    final ink=raw['borderArgb'];
    final custom=ink is int && ink>=0 && ink<=0xffffffff;
    return {
      'size':number('scale',.1,.45,.28),'inset':raw['inset']!=false,
      'shape':switch(raw['shape']) {'rectangle'=>'square','circle'=>'circle',_=>'rounded'},
      'margin':number('margin',0,96,8),'radius':number('radius',0,96,8),
      'border':raw['borderEnabled']==true?number('borderWidth',0,8,1):0,
      'themeBorder':!custom,if(custom) 'ink':ink,
      'opacity':number('opacity',.3,1,1),'badge':raw['showBadge']!=false,
      'smallChat':raw['compactDanmaku']!=false,
    };
  }

  /// Translate the former main/auxiliary bindings to positional slots. A
  /// corrupt binding leaves the original room order entirely intact.
  static Json fromNeon(Object? raw,{required bool tv}) {
    if(raw is! Json) return {};
    final key=tv?television:session;
    final data=normalize(raw,tv:tv);
    final result=<String,Object?>{if(data!=null) key:data};
    final overlay=raw['overlay'];
    if(overlay is! Json || overlay['v']!=1) return result;
    final all=overlay['slots'],common=overlay['sharedStyle'];
    if(all is! List || all.length>5 || common is! Json) return result;
    const places=['topRight','bottomRight','topLeft','bottomLeft','center'];
    final used=<String>{};
    final windows=<Json?>[];
    final main=tv?0:overlay['mainIndex']??0;
    if(main is! int || main<0 || main>=9) return result;
    final order=<int>{main};
    for(final item in all) {
      if(item is! Json || item['enabled']!=true) continue;
      final anchor=item['anchor'];
      if(anchor is! String || !places.contains(anchor) || !used.add(anchor)) return result;
      final index=tv?order.length:item['cellIndex']??order.length;
      if(index is! int || index<0 || index>=9 || !order.add(index)) return result;
      final style=item['style'];
      windows.add(style is Json?_legacyStyle(style):null);
    }
    if(used.isEmpty) return result;
    result[tv?'tvWallPlan':'wallPlan']=<String,Object?>{
      'count':used.length,'mode':'custom','common':_legacyStyle(common),
      'anchors':[...used,...places.where((item)=>!used.contains(item))],
      'windows':windows,'fillAvailable':raw['fillAvailable']==true,
    };
    if(overlay['enabled']!=true) return result;
    if(tv) { result['tvWallOverlay']=true; return result; }
    if(data==null) return result;
    order.addAll(List<int>.generate(9,(i)=>i));
    for(final field in ['rooms','cellOptions']) {
      final values=data[field];
      if(values is List) {
        data[field]=[for(final i in order) i<values.length?values[i]:null];
      }
    }
    for(final field in ['active','sound']) {
      final value=data[field];
      if(value is int && value>=0) data[field]=order.toList().indexOf(value);
    }
    data['layout']='overlay';
    return result;
  }

  static Json? normalize(Object? value,{required bool tv}) {
    if(value is! Json) return null;
    final options=value['cellOptions'];
    final cells=<Json>[];
    if(options is List) {
      for(final raw in options.take(9)) {
        final fit=raw is Json?raw['fit']:null;
        cells.add({
          if(fit is int && fit>=0 && fit<6) 'fit':fit,
          if(raw is Json && raw['danmaku']==false) 'danmaku':false,
        });
      }
    }
    final roomList=value['rooms'];
    final unique=<RoomId>{};
    final rooms=<Json?>[];
    if(!tv && roomList is List) {
      for(final raw in roomList.take(9)) {
        Json? ref;
        if(raw is Json) {
          try {
            final room=Room.read(raw);
            if(unique.add(room.id)) ref=reference(room);
          } on FormatException {
            // A malformed slot must not shift its neighbours.
          }
        }
        rooms.add(ref);
      }
    }
    final layout=switch(value['layout']) {
      'duo'=>'dual','grid'=>'quad',final String name when _modes.contains(name)=>name,_=>null,
    };
    final scope=value['danmakuScope'];
    final active=value['active'],sound=value['sound'];
    if(cells.isEmpty && rooms.whereType<Json>().isEmpty && layout==null) return null;
    return {
      'cellOptions':cells,
      'fillAvailable':value['fillAvailable']==true,
      if(!tv)...{
        if(layout!=null) 'layout':layout,
        'rooms':rooms,
        if(active is int && active>=0 && active<rooms.length) 'active':active,
        if(sound is int && sound>=-1 && sound<rooms.length) 'sound':sound,
        'danmaku':value['danmaku']==true,
        'danmakuScope':scope=='all' || scope=='custom' || scope=='audible'?scope:'selected',
      },
    };
  }
}
