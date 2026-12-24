part of '../astra_contracts.dart';

/// The layout selector, editor and delayed cell writes share the same
/// version. Keep mobile and TV independent, including when a peer imports
/// just a selector with no saved rooms or cell options.
final class WallLayoutSession {
  WallLayoutSession(this._store,{required this.tv}) {
    _values=_read();
  }
  final Library _store;
  final bool tv;
  late Json _values;
  bool _stale=false;
  String get _memoryKey=>tv?WallMemory.television:WallMemory.session;
  String get _planKey=>tv?'tvWallPlan':'wallPlan';
  String get _layoutKey=>tv?'tvMultiviewLayout':'wallLayout';
  String get _flagKey=>tv?'tvWallOverlay':'wallVertical';

  Object? get memory=>_values[_memoryKey];
  Object? get plan=>_values[_planKey];
  Object? get layout=>_values[_layoutKey];
  bool get overlay=>tv && _values[_flagKey]==true;
  bool get vertical=>!tv && _values[_flagKey]==true;

  Json _read() {
    final keys={_memoryKey,_planKey,_layoutKey,_flagKey};
    final store=_store;
    if(store is PreferenceGroupReader) return (store as PreferenceGroupReader).readPreferences(keys);
    return {for(final key in keys) key:store.preference(key)};
  }

  bool get current {
    if(_stale) return false;
    final latest=_read();
    return _values.keys.every((key)=>jsonEncode(latest[key])==jsonEncode(_values[key]));
  }

  bool save(Json cells,{String? layout,Json? plan}) {
    if(_stale) return false;
    final updates=<String,Object?>{
      _memoryKey:cells,
      if(plan!=null) _planKey:plan,
      if(layout!=null && tv) ...{
        if(layout!='overlay') _layoutKey:switch(layout) {
          'grid'=>'quad','duo'=>'dual',_=>layout,
        },
        _flagKey:layout=='overlay',
      },
      if(layout!=null && !tv) ...{
        _layoutKey:layout,
        if(vertical) _flagKey:false,
      },
    };
    if(!replacePreferenceGroup(_store,_values,updates)) {
      _stale=true;
      return false;
    }
    _values.addAll(updates);
    return true;
  }
}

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
    // Neon represented an expanded focus layout by its number of cells.
    // Keep empty positions as well. A smaller device clamps the count when
    // rendering, without changing the imported layout on disk.
    final rooms=data?['rooms'],cells=data?['cellOptions'];
    final count=rooms is List && rooms.isNotEmpty?rooms.length:cells is List?cells.length:0;
    final expanded=!tv && data?['layout']=='focus' && count>4;
    if (expanded) result['wallPlan']=<String,Object?>{'railCount':count};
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
      if (expanded) 'railCount':count,
      'anchors':[...used,...places.where((item)=>!used.contains(item))],
      'smallCellsLowQuality':raw['smallCellsLowQuality']==true,
      'windows':windows,'fillAvailable':raw['fillAvailable']==true,
    };
    if(overlay['enabled']!=true) return result;
    if(tv) { result['tvWallOverlay']=true; return result; }
    if(data==null) {
      result['wallLayout']='overlay';
      return result;
    }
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
    if(cells.isEmpty && rooms.whereType<Json>().isEmpty && layout==null &&
        value['fillAvailable']!=true && value['danmaku']!=true &&
        value['smallCellsLowQuality']!=true && !const {'audible','all','custom'}.contains(scope)) return null;
    return {
      'cellOptions':cells,
      'fillAvailable':value['fillAvailable']==true,
      'smallCellsLowQuality':value['smallCellsLowQuality']==true,
      if(!tv)...{
        if(layout!=null) 'layout':layout,
        'rooms':rooms,
        if(active is int && active>=0 && active<rooms.length) 'active':active,
        if(sound is int && sound>=-1 && sound<rooms.length) 'sound':sound,
      },
      'danmaku':value['danmaku']==true,
      'danmakuScope':scope=='all' || scope=='custom' || scope=='audible'?scope:'selected',
    };
  }
}

enum WallOrder { ordered, reverse, shuffled }
enum WallPool { following, queue, history, popular, iptv, tag }

/// A source is pinned to its platform or tag, independently of panel browsing.
typedef WallList = ({WallPool pool,String argument});

final class WallRule {
  const WallRule(this.source,this.order,{this.enabled=true});
  static const mobileKey='wallRotation.v1',tvKey='tvWallRotation.v1';

  /// Called under the same database lock as the tag assignments. Removing
  /// an assigned tag removes just its slots, never broadens to all follows.
  static List<Json>? remapTag(Object? raw,String before,String? after) {
    if (raw is! List) return null;
    final mapped=<Json>[];
    var changed=false;
    for (final row in raw) {
      if (row is! Json) return null;
      if (row['pool']!=WallPool.tag.name || row['argument']!=before) {
        mapped.add(row);
      } else {
        changed=true;
        if (after!=null) mapped.add({...row,'argument':after});
      }
    }
    return changed?mapped:null;
  }

  final WallList source;
  final WallOrder order;
  final bool enabled;
  WallRule copy({WallList? source,WallOrder? order,bool? enabled}) =>
      WallRule(source??this.source,order??this.order,enabled:enabled??this.enabled);

  Json encode(int slot)=><String,Object?>{
    'slot':slot,'pool':source.pool.name,'argument':source.argument,
    'order':order.name,'enabled':enabled,
  };

  static Map<int,WallRule> read(Object? raw) {
    final result=<int,WallRule>{};
    if (raw is! List) return result;
    for (final cell in raw.take(9).whereType<Json>()) {
      final slot=cell['slot'],arg=cell['argument'];
      if (slot is! int || slot<0 || slot>=9 || arg is! String || arg.length>80 ||
          arg.contains('\u0000') || cell['enabled'] is! bool) continue;
      final pool=WallPool.values.where((v)=>v.name==cell['pool']).firstOrNull;
      final order=WallOrder.values.where((v)=>v.name==cell['order']).firstOrNull;
      if (pool==null || order==null) continue;
      final named=pool==WallPool.tag || pool==WallPool.popular;
      if (named!=arg.trim().isNotEmpty) continue;
      result[slot]=WallRule((pool:pool,argument:arg.trim()),order,enabled:cell['enabled']==true);
    }
    return result;
  }
}
