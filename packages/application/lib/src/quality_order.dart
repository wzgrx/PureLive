part of '../astra_application.dart';

/// Keep stable tier identity separate from its localized caption and its
/// list of CDN transports. Shared by the player, wall, recording and cast.
abstract final class QualityOrder {
  static const preferences=['原画','蓝光8M','蓝光4M','超清','流畅'];

  static int lineNumber(StreamInfo data,int index) {
    final route=data.routes.keys.toList().indexOf(data.currentRoute);
    if(route>=0) return route+1;
    final line=data.lines[index];
    return 1+data.lines.take(index).where(line.sameTier).length;
  }

  static String caption(List<Line> lines,int index) {
    final line=lines[index];
    final namesakes=lines.where((v)=>v.quality==line.quality && !v.sameTier(line));
    if(namesakes.isEmpty) return line.quality;
    int? pixels(Line option) {
      final size=option.declaredSize;
      if(size==null) return null;
      return size.width<size.height?size.width:size.height;
    }
    final height=pixels(line);
    if(height!=null && !namesakes.any((v)=>pixels(v)==height)) {
      return line.quality+' · '+height.toString()+'p';
    }
    // Keep the compact control readable when a master declares two
    // renditions at the same height. Never label distinct bitrates alike.
    String? bandwidth(Line option) {
      final value=option.declaredBitrate;
      if (value==null || value<=0) return null;
      return value>=1000000?(value/1000000).toStringAsFixed(2)+' Mbps':
          (value/1000).round().toString()+' kbps';
    }
    final rate=bandwidth(line);
    if (rate!=null && !namesakes.any((other)=>bandwidth(other)==rate)) {
      return line.quality+' · '+rate;
    }
    final keys=lines.where((v)=>v.quality==line.quality)
        .map((v)=>(v.tierKey,v.audioOnly)).toSet().toList();
    return line.quality+' · '+(1+keys.indexOf((line.tierKey,line.audioOnly))).toString();
  }

  static bool _compatible(String raw,String preferred) {
    if(preferred=='auto') return true;
    final codec=normalizedCodec(raw);
    return codec==preferred || !const {'h264','h265','av1','vp9','vp8'}.contains(codec);
  }

  static int _penalty(Line line,String codec) {
    if (codec=='auto' || normalizedCodec(line.codec)==codec) return 0;
    if (!_compatible(line.codec,codec)) return 3;
    return normalizedCodec(line.requestedCodec)==codec?1:2;
  }

  /// Values are actual decoder indices. Repeated origins and codecs within
  /// a tier do not move the position of the next quality in the menu.
  static Map<String,int> groups(List<Line> lines,String codec,{int? selected}) {
    final result=<String,int>{};
    for(final (i,line) in lines.indexed) {
      final key=line.tierKey;
      final previous=result[key];
      if(previous==null || i==selected || previous!=selected &&
          _penalty(line,codec)<_penalty(lines[previous],codec)) {
        result[key]=i;
      }
    }
    return result;
  }

  /// When manually changing tiers, keep the working transport when that
  /// tier has a unique equivalent. A saved explicit line takes precedence.
  static int switchTier(List<Line> lines,int selected,int target) {
    final current=lines[selected],desired=lines[target];
    final codec=normalizedCodec(current.codec);
    if(current.routeId==null && current.formatId==null) return target;
    final matches=lines.indexed.where((item) {
      final line=item.$2;
      return line.sameTier(desired) && line.routeId==current.routeId &&
          line.formatId==current.formatId && normalizedCodec(line.codec)==codec;
    });
    final first=matches.firstOrNull;
    return first==null || matches.skip(1).isNotEmpty?target:first.$1;
  }

  static int rankLabels(Iterable<String> labels,String desired) =>
      _rank(labels.toList(),desired,(_)=>true);

  static int _rank(List<String> labels,String desired,bool Function(int) allowed) {
    final exact=_preferred(labels,desired);
    final count=labels.length;
    if(exact!=null && allowed(exact)) return exact;
    final tier=preferences.indexOf(desired);
    final position=tier<=0?0:((count-1)*tier/(preferences.length-1)).round();
    for(int distance=0;distance<count;distance++) {
      final better=position-distance;
      if(better>=0 && allowed(better)) return better;
      final lower=position+distance;
      if(distance>0 && lower<count && allowed(lower)) return lower;
    }
    return exact??position;
  }

  static int? _preferred(List<String> labels,String preference) {
    if (preference.isEmpty) return null;
    String fold(String value)=>value.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'),'');
    final target=fold(preference);
    final exact=labels.indexWhere((name)=>fold(name)==target);
    if(exact>=0) return exact;
    final pattern=switch(preference) {
      '流畅'=>r'流畅|标清|(?:^|\D)(?:360|480)p?(?:\D|$)|\blow\b',
      '超清'=>r'超清|720p?|\bhigh\b',
      '蓝光4M'=>r'(?:^|\D)(?:4\s*m(?:bps)?|4000\s*k)',
      '蓝光8M'=>r'(?:^|\D)(?:8\s*m(?:bps)?|8000\s*k)',
      _=>null,
    };
    if(pattern==null) return null;
    final index=labels.indexWhere(RegExp(pattern,caseSensitive:false).hasMatch);
    return index<0?null:index;
  }

  static String? initialLevel(StreamInfo data,String quality,String codec) {
    if(data.levels.isEmpty || quality.isEmpty) return null;
    final candidates=data.levels.keys.where((id)=>!data.manualLevels.contains(id) &&
        !data.levelNotes.containsKey(id) && id!='auto' && id!='hls:auto' && id!='dash:auto').toList();
    if(candidates.isEmpty) return null;
    final labels=[for (final id in candidates) data.levels[id]!];
    // A replay can use a format menu (e.g. MP4 / HLS) rather than a
    // quality ladder. Preserve the provider choice for unrelated labels.
    if (data.room.finitePlayback || data.annotations!=null) {
      final i=_preferred(labels,quality);
      return i==null?null:candidates[i];
    }
    final index=_rank(labels,quality,(i) {
      final hints=data.levelCodecs[candidates[i]];
      return hints==null || hints.isEmpty || hints.any((v)=>_compatible(v,codec));
    });
    return candidates[index];
  }

  static int initialLine(StreamInfo data,String codec,{String quality='',String? pinned}) {
    final lines=data.lines;
    if(lines.length==1) return 0;
    final groupsById=groups(lines,codec);
    final manual=groupsById[pinned];
    if(manual!=null) return manual;
    // 17LIVE supplies H.264 as a distinct tier, not another codec in the
    // source tier. Preserve an explicit saved tier or lower quality choice.
    if (data.room.id.source=='17live' && codec=='h264' && (quality.isEmpty || quality=='原画')) {
      final avc=groupsById['h264'];
      if (avc!=null && normalizedCodec(lines[avc].codec)=='h264') return avc;
    }
    final video=[for(final i in groupsById.values) if(!lines[i].audioOnly) i];
    final available=video.isEmpty?groupsById.values.toList():video;
    if(available.length==1) return available.first;
    final labels=[for(final i in available) lines[i].quality];
    final pos=_rank(labels,quality,(i)=>_compatible(lines[available[i]].codec,codec));
    return available[pos];
  }
}
