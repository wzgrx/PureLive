part of '../astra_contracts.dart';

/// Manual layout transfer has its own allow-list. A local wall can contain
/// a room history, unlike the portable description of its cells.
abstract final class WallLayoutBackup {
  static const section='astraWallLayout';
  static const mobileKeys=<String>{
    WallMemory.session,'wallLayout','wallPlan',WallRule.mobileKey,
  };
  static const televisionKeys=<String>{
    WallMemory.television,'tvMultiviewLayout','tvWallPlan','tvWallOverlay',WallRule.tvKey,
  };
  static const _anchors={'topRight','bottomRight','topLeft','bottomLeft','center'};
  static const _labels={'upperLeft','upperRight','lowerLeft','lowerRight'};
  static const _styles={'rail','singleCorner','fourCorners','fivePoints','custom'};
  static const _shapes={'square','rounded','circle'};

  static Json? capture(Library store) {
    final keys={...mobileKeys,...televisionKeys,'wallPeriod'};
    final clean=_values({for (final key in keys) key:store.preference(key)});
    if (clean.isEmpty) return null;
    return {'version':1,'values':clean};
  }

  static Json decode(Object? data) {
    if (data is! Json || data['version']!=1) return {};
    final raw=data['values'];
    return raw is Json?_values(raw):{};
  }

  static Json _values(Json raw) {
    final result=<String,Object?>{};
    for (final tv in [false,true]) {
      final cellsKey=tv?WallMemory.television:WallMemory.session;
      final layoutKey=tv?'tvMultiviewLayout':'wallLayout';
      final planKey=tv?'tvWallPlan':'wallPlan';
      final ruleKey=tv?WallRule.tvKey:WallRule.mobileKey;
      final cells=raw[cellsKey];
      final layout=raw[layoutKey]??(cells is Json?cells['layout']:null);
      if (layout is String && (WallMemory._modes.contains(layout) ||
          layout=='duo' || layout=='grid')) result[layoutKey]=layout;

      // Rebuild the list by position, including holes. Never pass the actual
      // room bindings, selected cell, audio focus or a display ID to an encoder.
      if (cells is Json) {
        final rows=cells['cellOptions'];
        final options=<Json>[];
        if (rows is List && rows.length<=9) {
          for (final row in rows) {
            final fit=row is Json?row['fit']:null;
            options.add({
              if (fit is int && fit>=0 && fit<6) 'fit':fit,
              if (row is Json && row['danmaku']==false) 'danmaku':false,
            });
          }
        }
        final scope=cells['danmakuScope'];
        final chat=cells['danmaku']==true;
        final low=cells['smallCellsLowQuality']==true;
        final hasScope=const {'audible','all','custom'}.contains(scope);
        if (options.any((row)=>row.isNotEmpty) || cells['fillAvailable']==true || chat || low || hasScope) {
          result[cellsKey]=<String,Object?>{
            'cellOptions':options,'fillAvailable':cells['fillAvailable']==true,
            if (low) 'smallCellsLowQuality':true,
            if (chat) 'danmaku':true,
            if (hasScope) 'danmakuScope':scope,
          };
        }
      }
      final plan=_plan(raw[planKey]);
      if (plan!=null) result[planKey]=plan;
      if (tv && raw['tvWallOverlay'] is bool &&
          (plan!=null || result.containsKey(layoutKey))) result['tvWallOverlay']=raw['tvWallOverlay'];
      final rules=WallRule.read(raw[ruleKey]);
      final allowed=<Json>[];
      for (final entry in rules.entries) {
        final source=entry.value.source;
        if (source.pool==WallPool.popular &&
            !RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(source.argument)) continue;
        if (source.pool==WallPool.tag &&
            (source.argument.contains('://') || RegExp(r'[\x00-\x1f\x7f]').hasMatch(source.argument))) continue;
        allowed.add(entry.value.encode(entry.key));
      }
      if (allowed.isNotEmpty) result[ruleKey]=allowed;
    }
    final seconds=raw['wallPeriod'];
    if ((result.containsKey(WallRule.mobileKey) || result.containsKey(WallRule.tvKey)) &&
        seconds is int && seconds>=15 && seconds<=3600) result['wallPeriod']=seconds;
    return result;
  }

  static Json? _look(Object? raw) {
    if (raw is! Json) return null;
    final result=<String,Object?>{};
    for (final (key,min,max) in const [
      ('size',.1,.45),('margin',0.0,96.0),('radius',0.0,96.0),
      ('border',0.0,8.0),('opacity',.3,1.0),
    ]) {
      final value=raw[key];
      if (value is num && value.isFinite && value>=min && value<=max) result[key]=value;
    }
    for (final key in const ['inset','badge','smallChat','themeBorder']) {
      if (raw[key] is bool) result[key]=raw[key];
    }
    final ink=raw['ink'];
    if (ink is int && ink>=0 && ink<=0xffffffff) result['ink']=ink;
    if (_shapes.contains(raw['shape'])) result['shape']=raw['shape'];
    return result.isEmpty?null:result;
  }

  static Json _caption(Object? raw) {
    if (raw is! Json) return const {};
    return {
      if (_labels.contains(raw['place'])) 'place':raw['place'],
      if (raw['titles'] is bool) 'titles':raw['titles'],
      if (raw['autoHide'] is bool) 'autoHide':raw['autoHide'],
      if (raw['keepCaption'] is bool) 'keepCaption':raw['autoHide']!=true && raw['keepCaption']==true,
    };
  }

  static Json? _plan(Object? raw) {
    if (raw is! Json) return null;
    final count=raw['count'],rail=raw['railCount'];
    final common=_look(raw['common']);
    final fullCaption=_caption(raw['fullCaption']);
    final anchors=raw['anchors'],order=raw['order'],windows=raw['windows'];
    final clean=<String,Object?>{
      if (count is int && count>=1 && count<=5) 'count':count,
      if (rail is int && rail>=4 && rail<=9) 'railCount':rail,
      if (_styles.contains(raw['mode'])) 'mode':raw['mode'],
      ..._caption(raw),
      // Omission identifies an older shared style. Let the client copy the
      // regular placement and visibility when it first opens that layout.
      if (fullCaption.isNotEmpty) 'fullCaption':fullCaption,
      for (final key in const ['fillAvailable','smallCellsLowQuality'])
        if (raw[key] is bool) key:raw[key],
      if (common!=null) 'common':common,
      if (windows is List && windows.length<=5 && windows.isNotEmpty)
        'windows':[for (final entry in windows) _look(entry)],
      if (anchors is List && anchors.length==5 && anchors.toSet().length==5 &&
          anchors.every(_anchors.contains)) 'anchors':List<String>.of(anchors.cast<String>()),
      if (order is List && order.length==5 && order.toSet().length==5 &&
          order.every((i)=>i is int && i>=1 && i<=5)) 'order':List<int>.of(order.cast<int>()),
    };
    return clean.isEmpty?null:clean;
  }
}
