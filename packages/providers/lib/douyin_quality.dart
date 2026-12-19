part of 'astra_providers.dart';

// A supplementary encode can share a tier without sharing its dimensions,
// bit rate or lifetime. Keep those facts with the original transport.
typedef _DouyinLink=({Uri uri,String format,String codec,bool supplemental,
    ({int width,int height})? size,int rate});

/// A provider key, its display name, and the available transports serve
/// different purposes. The presentation order must never rename a stream.
final class _DouyinTier {
  _DouyinTier(this.key,this.label,this.level,this.family,this.rate,this.size);
  final String key,label,family;
  final int level,rate;
  final ({int width,int height})? size;
  final links=<_DouyinLink>[];
  final aliases=<String>{};

  int get fallback=>switch(key) {
    'origin'||'origion'=>6000000,
    'uhd'||'full_hd1'=>5000000,
    'hd'||'hd1'=>4000000,
    'sd2'||'sd'=>3000000,
    'ld'||'sd1'=>2000000,
    'md'=>1000000,
    _=>level>0 ? level*1000000 : rate,
  };

  // A direct sort with pair-dependent comparisons is not transitive.
  // Start with stable historical slots. Only permute the slots belonging
  // to one comparable group, leaving other codec families in place.
  static void order(List<_DouyinTier> tiers) {
    int historical(_DouyinTier a,_DouyinTier b) {
      final order=b.fallback.compareTo(a.fallback);
      return order!=0?order:a.key.compareTo(b.key);
    }
    tiers.sort(historical);
    final buckets=<(String,bool),List<int>>{};
    for (final (i,t) in tiers.indexed) {
      (buckets[(t.family,t.level>0)]??=[]).add(i);
    }
    for(final entry in buckets.entries) {
      final slots=entry.value;
      if (slots.length<2) continue;
      final group=[for(final slot in slots) tiers[slot]];
      final bySize=group.every((tier)=>tier.size!=null);
      final byRate=entry.key.$1.isNotEmpty && group.every((tier)=>tier.rate>0);
      int pixels(_DouyinTier t)=>t.size!.width*t.size!.height;
      group.sort((a,b) {
        if(a.level!=b.level) return b.level.compareTo(a.level);
        if(bySize && pixels(a)!=pixels(b)) return pixels(b).compareTo(pixels(a));
        if(byRate && a.rate!=b.rate) return b.rate.compareTo(a.rate);
        return historical(a,b);
      });
      for (final (i,slot) in slots.indexed) {
        tiers[slot]=group[i];
      }
    }
  }
}

abstract final class _DouyinQuality {
  static final _id=RegExp(r'^[a-z0-9_.-]{1,64}$');
  static final _dimensions=RegExp(r'(\d{2,5})\s*[xX×*]\s*(\d{2,5})');
  static final _audio=RegExp(r'^(?:ao|audio|audio[_.-]?only)$');
  static int _valid(Object? v,int max) {
    final n=_number(v);
    return n>0 && n<=max?n:0;
  }

  static ({int width,int height})? _size(Iterable<Json> sources) {
    ({int width,int height})? accept(Object? x,Object? y) {
      final w=_valid(x,16384),h=_valid(y,16384);
      if(w<120 || h<120 || w/h<.3 || w/h>3.5) return null;
      return (width:w,height:h);
    }
    for (final row in sources) {
      final size=accept(row['width'],row['height']);
      if (size!=null) return size;
      final pair=_dimensions.firstMatch(_str(row['resolution']));
      if(pair!=null) {
        final named=accept(pair[1],pair[2]);
        if (named!=null) return named;
      }
    }
    return null;
  }

  // Some embedded SDK descriptions are wrapped once more as a string.
  // Recover only scalar video hints from malformed descriptions. Never use
  // a partial parse as an address or as evidence for a different tier.
  static final _hint=RegExp(r'"(VCodec|v_codec|vbitrate|width|height|resolution)"\s*:\s*(?:"([a-zA-Z0-9 .×*_+-]{1,40})"|(\d{1,10})\b)');
  static Json hints(Douyin site,Object? input) {
    final parsed=site._streamObject(input);
    if(parsed.isNotEmpty || input is! String || input.length>16384) return parsed;
    final recovered=<String,Object?>{};
    for (final match in _hint.allMatches(input).take(12)) {
      recovered.putIfAbsent(match[1]!,()=>match[2]??match[3]);
    }
    return recovered;
  }

  static bool sameResource(Uri a,Uri b)=>a.host==b.host && a.port==b.port && a.path==b.path;

  static String codec(Object? field)=>switch(_str(field).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'),'')) {
    'h264'||'avc'||'avc1'||'264'=>'avc',
    'h265'||'hevc'||'hvc1'||'hev1'||'bytevc1'||'265'=>'hevc',
    'av1'||'av01'=>'av1',
    'vp9'||'vp09'=>'vp9',
    _=>'',
  };

  static String label(String id,String name) {
    final raw=name.isNotEmpty && name.length<=64 && !name.contains('://') &&
        !RegExp(r'[\x00-\x1f]').hasMatch(name)?name:id;
    return switch(raw.toLowerCase().replaceAll(RegExp(r'[\s_-]'),'')) {
      'origin'||'origion'||'original'||'source'=>'原画',
      'uhd'||'uhd1'||'fullhd'||'fullhd1'||'blue'||'bluray'||'blueray'=>'蓝光',
      'hd'||'hd1'||'fhd'=>'超清','sd2'||'sd'=>'高清','sd1'||'ld'=>'标清',
      'md'=>'流畅','auto'=>'自动',_=>raw,
    };
  }

  static List<Line> read(Douyin site,Json stream) {
    final pull=_map(_map(stream['live_core_sdk_data'])['pull_data']);
    final options=_map(pull['options']);
    final primary=_map(options['default_quality']);
    final defaultId=_firstLabel([primary['sdk_key'],stream['default_resolution']]).toLowerCase();
    final aliases=<String,Set<String>>{};
    String? keyOf(Object? raw) {
      final original=_str(raw),id=original.toLowerCase();
      if (!_id.hasMatch(id) || _audio.hasMatch(id)) return null;
      if (id!=original) (aliases[id]??=<String>{}).add(original);
      return id;
    }
    Map<String,Object?> indexed(Object? raw) {
      final result=<String,Object?>{};
      for (final pair in _map(raw).entries.take(64)) {
        final id=keyOf(pair.key);
        if(id!=null) result.putIfAbsent(id,()=>pair.value);
      }
      return result;
    }
    final metadata=<String,Json>{};
    for (final item in _rows(options['qualities']).take(64)) {
      final id=keyOf(item['sdk_key']);
      if(id!=null) metadata.putIfAbsent(id,()=>item);
    }
    final normal=indexed(site._streamObject(pull['stream_data'])['data']);
    final high=indexed(site._streamObject(pull['stream_data_h265'])['data']);
    final flv=indexed(stream['flv_pull_url']);
    final hls=indexed(stream['hls_pull_url_map']);
    final names=indexed(stream['resolution_name']);
    final tiers=<_DouyinTier>[];

    for (final id in {...normal.keys,...high.keys,...flv.keys,...hls.keys}.take(64)) {
      final main=_map(_map(normal[id])['main']);
      final alternate=_map(_map(high[id])['main']);
      final row=metadata[id]??const <String,Object?>{};
      final sdk=hints(site,main['sdk_params']);
      final highSdk=hints(site,alternate['sdk_params']);
      final family=[sdk['VCodec'],sdk['v_codec'],row['v_codec']]
          .map(codec).where((v)=>v.isNotEmpty).firstOrNull??'';
      final links=<_DouyinLink>[];
      final seen=<Uri>{};
      final descriptorRate=_valid(row['v_bit_rate'],1000000000);
      final baseRate=descriptorRate>0?descriptorRate:_valid(sdk['vbitrate'],1000000000);
      final baseSize=_size([main,sdk,row,if(id==defaultId)primary]);
      final highRate=_valid(highSdk['vbitrate'],1000000000);
      final highSize=_size([alternate,highSdk]);
      void add(Object? source,String format,String encoding,{bool supplemental=false}) {
        final uri=_webUrl(source);
        if(uri==null || uri.userInfo.isNotEmpty) return;
        final only=uri.queryParameters['only_audio']?.toLowerCase();
        if(only=='true' || only=='1') return;
        final url=uri.scheme=='http' && !uri.hasPort && uri.host.endsWith('.douyincdn.com')
            ?uri.replace(scheme:'https'):uri;
        if (!seen.add(url)) return;
        // Reissued query strings can repeat the original AVC rendition in
        // the HEVC block. Such a repeat must not become a new codec choice.
        if (supplemental && links.any((v)=>!v.supplemental && sameResource(v.uri,url))) return;
        links.add((uri:url,format:format,codec:encoding,supplemental:supplemental,
            size:supplemental?highSize:baseSize,rate:supplemental?highRate:baseRate));
      }
      add(main['flv'],'flv',family);
      add(main['hls'],'hls',family);
      add(flv[id],'flv',family);
      add(hls[id],'hls',family);
      final highOnly=links.isEmpty;
      add(alternate['flv'],'flv','hevc',supplemental:true);
      add(alternate['hls'],'hls','hevc',supplemental:true);
      if (links.isEmpty) continue;
      final rate=highOnly?highRate:baseRate;
      final size=highOnly?highSize:baseSize;
      final name=label(id,_firstLabel([row['name'],names[id]]));
      final tier=_DouyinTier(id,name,_valid(row['level'],10000),highOnly?'hevc':family,
          rate,size);
      tier.links.addAll(links);
      tier.aliases.addAll(aliases[id]??const <String>{});
      if(id.toUpperCase()!=id) tier.aliases.add(id.toUpperCase());
      tiers.add(tier);
    }
    _DouyinTier.order(tiers);
    final unique=<String,_DouyinTier>{};
    for (final tier in tiers) {
      // Alias keys in legacy maps often have no matching supplemental
      // block. Compare the base URLs first to keep one selectable tier.
      final base=tier.links.where((item)=>!item.supplemental);
      final urls=(base.isEmpty?tier.links:base).map((e)=>e.uri.toString()).toList()..sort();
      final first=unique.putIfAbsent(jsonEncode(urls),()=>tier);
      if (first!=tier) {
        first.aliases..add(tier.key)..addAll(tier.aliases);
        for (final item in tier.links.where((v)=>v.supplemental)) {
          if (!first.links.any((other)=>sameResource(other.uri,item.uri))) first.links.add(item);
        }
      }
    }
    final output=<Line>[];
    for(final tier in unique.values) {
      for (final line in tier.links) {
        output.add(Line(line.uri,validity:_MediaDeadlines.of('douyin',line.uri,format:line.format),
            headers:site.headers,quality:tier.label,qualityId:tier.key,
            qualityAliases:tier.aliases,formatId:line.format,routeId:line.format,label:line.format,
            codec:line.codec,declaredSize:line.size,
            declaredBitrate:line.rate>0?line.rate:null));
      }
    }
    if (output.isEmpty) {
      final fallback=_webUrl(stream['hls_pull_url']);
      if (fallback!=null && fallback.userInfo.isEmpty &&
          !const {'1','true'}.contains(fallback.queryParameters['only_audio']?.toLowerCase())) {
        site.add(output,fallback,name:'自动',qualityId:'auto',routeId:'hls',label:'hls');
      }
    }
    return output;
  }
}
