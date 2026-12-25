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
  static const _epochs=RoomPlaybackRevision.key;
  static const _enabled='rememberRoomPlaybackSelection';
  static String _digest(String name)=>sha256.convert(utf8.encode(name)).toString();
  static String _token(Object data)=>_digest(jsonEncode(data));
  static final _valid=RegExp(r'^[a-f0-9]{64}$');

  bool get enabled=>library.preference(_enabled)!=false;
  int get count=>PortablePreferences.localRoomMap(_values,library.preference(_values))?.length??0;
  static bool eligible(Room room)=>room.timeshift==null && !room.roomRecording &&
      room.listingNotice!=ListingNotice.carousel &&
      !const {'file','direct','replay'}.contains(room.id.source);
  static Object? _generation(Json state,String room,String field) {
    final all=state['rooms'];
    final row=all is Map?all[room]:null;
    return row is Map?row[field]:null;
  }
  ChoiceTicket? begin(Room room,ChoiceField field) {
    if(!enabled || !eligible(room)) return null;
    final key=_digest(room.id.key);
    final raw=library.preference(_epochs);
    final state=raw is Json?raw:const <String,Object?>{};
    return (room:key,field:field,global:state['global'],local:_generation(state,key,field.name));
  }

  StreamChoice read(Room room) {
    if(!enabled || !eligible(room)) return const StreamChoice();
    final raw=readRoomSetting(library,_values,_digest(room.id.key))?.value;
    if(raw is! Map) return const StreamChoice();
    String? field(String key) {
      final v=raw[key];
      return v is String && _valid.hasMatch(v)?v:null;
    }
    return StreamChoice(quality:field('quality'),line:field('line'));
  }

  /// Read, compare and write the three preference keys together. There may
  /// be several player windows, each with its own SQLite connection.
  void _edit(Json Function(Json current,Json epochs,bool enabled) operation) {
    for(var attempt=0;attempt<4;attempt++) {
      final before=<String,Object?>{
        for(final key in const [_epochs,_values,_enabled]) key:library.preference(key),
      };
      final saved=before[_values],state=before[_epochs];
      final changes=operation(
        PortablePreferences.localRoomMap(_values,saved)??const <String,Object?>{},
        state is Json?state:const <String,Object?>{},
        before[_enabled]!=false,
      );
      if (changes.isEmpty || replacePreferenceGroup(library,before,changes)) return;
    }
    throw const Failure(Problem.unavailable,'房间播放偏好已变化，请重新选择');
  }

  String? save(ChoiceTicket? ticket,StreamInfo media,int index) {
    if(ticket==null || !eligible(media.room) || ticket.room!=_digest(media.room.id.key) ||
        index<0 || index>=media.lines.length) return null;
    final field=ticket.field.name;
    final line=media.lines[index];
    final quality=ticket.field==ChoiceField.quality;
    if (quality && media.unratedFallback) return null;
    final base=quality?StreamChoice.qualityKey(media,line):StreamChoice.lineKey(media,line);
    final chosen=quality?base:StreamChoice._distinctLine(media,line,base);
    final repeated=base!=null && chosen==null;
    String? notice;
    _edit((values,state,on) {
      notice=null;
      if (!on || state['global']!=ticket.global ||
          _generation(state,ticket.room,field)!=ticket.local) return {};
      final current=values[ticket.room];
      if (chosen==null || repeated) {
        // An unnamed (or ambiguous) selection must not inherit the old CDN
        // on the next visit. Keep its independent quality selection intact.
        notice=repeated?'本线路与其他线路标识相同，仅本次使用':'本线路缺少稳定标识，仅本次使用';
        return _remove(values,state,ticket.room,ticket.field);
      }
      if(!values.containsKey(ticket.room) && values.length>=10000) {
        notice='已达到房间偏好数量上限';
        return {};
      }
      if(current is Json && current[field]==chosen) return {};
      return {
        _values:<String,Object?>{
          ...values,
          ticket.room:<String,Object?>{if(current is Json) ...current,field:chosen},
        },
      };
    });
    return notice;
  }

  Json _remove(Json saved,Json state,String key,ChoiceField field) {
    final updates=<String,Object?>{};
    final before=saved[key];
    if(before is Json && before.containsKey(field.name)) {
      final row=Map<String,Object?>.of(before)..remove(field.name);
      final values=Map<String,Object?>.of(saved);
      if(row.isEmpty) {values.remove(key);} else {values[key]=row;}
      updates[_values]=values;
    }
    final raw=state['rooms'];
    final rooms=raw is Json?Map<String,Object?>.of(raw):<String,Object?>{};
    if(rooms.length>=10000 && !rooms.containsKey(key)) {
      updates[_epochs]=RoomPlaybackRevision.advance(state);
    } else {
      final previous=rooms[key];
      final row=previous is Json?Map<String,Object?>.of(previous):<String,Object?>{};
      row[field.name]=RoomPlaybackRevision.next(row[field.name]);
      rooms[key]=row;
      updates[_epochs]=<String,Object?>{...state,'rooms':rooms};
    }
    return updates;
  }

  void reset(Room room,ChoiceField field) {
    if (!eligible(room)) return;
    final key=_digest(room.id.key);
    _edit((values,state,_)=>_remove(values,state,key,field));
  }

  void configure({bool? on,bool clear=false}) {
    _edit((values,state,_)=>{
      _epochs:RoomPlaybackRevision.advance(state),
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
    return _hash(key.isNotEmpty?key:line.tierKey);
  }

  static String? lineKey(StreamInfo media,Line line) {
    if(media.routes.containsKey(media.currentRoute) && media.currentRoute.isNotEmpty) {
      return _hash(['route',media.currentRoute]);
    }
    final id=line.routeId;
    if(id==null || id.isEmpty) return null;
    return _hash([id,line.formatId,_codec(line.codec),_codec(line.requestedCodec)]);
  }

  // Some providers label every alternative of a tier simply FLV or HLS.
  // An already unique label must survive host rebalancing. Only ambiguous
  // ones need a host discriminator, never a path, query or transient index.
  static String? _edge(Line item,String? base) {
    final uri=item.hlsPair?.video??item.uri;
    if(base==null || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.scheme!='https' && uri.scheme!='http') return null;
    return _hash(['edge-v1',base,uri.host.toLowerCase()]);
  }

  static String? _distinctLine(StreamInfo media,Line item,String? base) {
    if(base==null || media.routes.isNotEmpty) return base;
    final similar=media.lines.where((other)=>other.sameTier(item) &&
        lineKey(media,other)==base).toList(growable:false);
    final track=item.audioIdentity;
    if (track!=null && media.lines.where((other)=>other.sameTier(item) &&
        other.audioIdentity==track).length==1) {
      return _hash(['hls-audio-v1',track.language,track.name]);
    }
    if(similar.length<=1) return base;
    final edge=_edge(item,base);
    return edge!=null && similar.where((v)=>_edge(v,base)==edge).length==1?edge:null;
  }

  bool _levelId(String key,{bool alias=false}) {
    if (quality==null) return false;
    if (_hash(key)==quality) return true;
    final numeric=int.tryParse(key);
    // Aliases can be display names too. Only canonical integers can
    // represent a prior provider's JSON number, never a padded label.
    return numeric!=null && (!alias || numeric.toString()==key) && _hash(numeric)==quality;
  }

  bool _qualityMatches(String key,String label) => quality!=null &&
      (_levelId(key) || _hash(label)==quality || _hash(['label',label])==quality);
  String? level(StreamInfo media) {
    if(quality==null) return null;
    for(final id in media.levels.keys) {
      if (_levelId(id)) return id;
    }
    String? prior;
    for (final entry in media.levelAliases.entries) {
      if (!media.levels.containsKey(entry.key) || media.unavailableLevels.contains(entry.key) ||
          !entry.value.any((alias)=>_levelId(alias,alias:true))) continue;
      if (prior!=null && prior!=entry.key) return null;
      prior=entry.key;
    }
    if (prior!=null) return prior;
    // Mobile YY presets predate the desktop gear list. Desktop levels
    // are ordered by bitrate. Their numeric gear IDs are not a ranking.
    if (media.room.id.source=='yy' && media.levels.isNotEmpty &&
        media.levels.keys.every((key)=>int.tryParse(key)!=null)) {
      if (_hash('mobile-hls:4000')==quality) return media.levels.keys.first;
      if (_hash('mobile-hls:1200')==quality) return media.levels.keys.last;
    }
    // Some earlier backups stored a tagged display label. Treat that as
    // weaker than a tier or exact ID alias. If two frame rates once shared
    // the label, neither is a safe choice.
    final labels=<String>{};
    for (final entry in media.levels.entries) {
      if (_qualityMatches(entry.key,entry.value) ||
          media.levelAliases[entry.key]?.any((alias)=>_hash(['label',alias])==quality)==true) {
        labels.add(entry.key);
      }
    }
    return labels.singleOrNull;
  }

  // Neon persisted the CDN, transport and codec together. In particular
  // Douyu's HEVC variant used a distinct ID, even on the same CDN.
  bool _legacyRoute(StreamInfo media,String id,Line item) {
    final codec=_codec(item.codec);
    final requested=_codec(item.requestedCodec);
    if (line==_hash([id,item.formatId,codec,requested])) return true;
    return media.room.id.source=='douyu' && codec=='hevc' &&
        line==_hash(['douyu:$id:hevc',item.formatId,codec,requested]);
  }

  String? route(StreamInfo media) {
    if(line==null) return null;
    for(final id in media.routes.keys) {
      if(id.isEmpty) continue;
      if(line==_hash(['route',id])) return id;
      // Older clients used the provider CDN tag with format and codec.
      for(final item in media.lines) {
        if (_legacyRoute(media,id,item)) return id;
      }
    }
    return null;
  }
  String? tier(StreamInfo media) {
    if(quality==null || media.levels.isNotEmpty) return null;
    final labels=<String>{};
    final aliases=<String>{};
    for (final item in media.lines) {
      final id=item.tierKey;
      if (_levelId(id)) return id;
      if(item.qualityAliases.any((key)=>_levelId(key,alias:true))) aliases.add(id);
      if(_qualityMatches(id,item.quality) ||
          item.qualityAliases.any((alias)=>_hash(['label',alias])==quality)) labels.add(id);
    }
    // A former label shared by two actual tiers is not a stable selection.
    if(aliases.isNotEmpty) return aliases.length==1?aliases.single:null;
    return labels.length==1?labels.single:null;
  }
  String? label(StreamInfo media) {
    final id=tier(media);
    return id==null?null:media.lines.where((v)=>v.tierKey==id).firstOrNull?.quality;
  }
  // Older TikTok preferences named a codec and tier together, and the
  // earliest also named the transport. The menu now groups by tier. Restore
  // the distinction within the chosen tier without persisting a media URL.
  int _tikTokChoice(StreamInfo media,int fallback) {
    if (quality==null || media.room.id.source!='tiktok' ||
        fallback<0 || fallback>=media.lines.length) return fallback;
    final current=media.lines[fallback];
    final id=current.tierKey;
    if (id.isEmpty || _hash(id)==quality) return fallback;
    String? codec,format;
    for (final candidate in const ['h264','h265']) {
      final key='$candidate:$id';
      if (_hash(key)==quality) {
        codec=candidate;
        break;
      }
      for (final protocol in const ['flv','hls']) {
        if (_hash('$key:$protocol')==quality) {
          codec=candidate;
          format=protocol;
          break;
        }
      }
      if (codec!=null) break;
    }
    // A tagged label may be shared by two tiers or frame rates. A new
    // plain quality label must not implicitly request a different codec.
    if (codec==null) {
      final names=media.lines.where((v)=>v.sameTier(current) &&
          normalizedCodec(v.codec)=='h265').map((v)=>v.quality+' · H.265').toSet();
      if (!names.any((label)=>_hash(['label',label])==quality || _hash(label)==quality) ||
          tier(media)!=id) return fallback;
      codec='h265';
    }
    int? first;
    for (final (index,item) in media.lines.indexed) {
      if (!item.sameTier(current) || normalizedCodec(item.codec)!=codec) continue;
      first??=index;
      if (format!=null && item.formatId==format) return index;
    }
    if (normalizedCodec(current.codec)==codec) return fallback;
    return first??fallback;
  }

  int select(StreamInfo media,int fallback) {
    if(fallback<0 || fallback>=media.lines.length) return fallback;
    final group=media.lines[fallback];
    if (media.routes.isNotEmpty) {
      final id=media.currentRoute;
      if (line==null || !media.routes.containsKey(id) || id.isEmpty ||
          line==_hash(['route',id])) return fallback;
      // A remote route may contain multiple encodings. Only restore the
      // original variant when the returned route still has a unique match.
      return media.lines.indexed.where((pair) {
        final item=pair.$2;
        return item.routeId==id && item.sameTier(group) && _legacyRoute(media,id,item);
      }).singleOrNull?.$1??fallback;
    }
    if(line==null) return _tikTokChoice(media,fallback);
    final matches=media.lines.indexed.where((e) {
      final item=e.$2;
      if (!item.sameTier(group)) return false;
      final base=lineKey(media,item);
      if (base==line || _edge(item,base)==line) return true;
      final track=item.audioIdentity;
      if (track!=null) {
        if (line==_hash(['hls-audio-v1',track.language,track.name])) return true;
        // Older selections included the video codec. A change of codec
        // must not change the language. Ambiguous matches still fall back.
        for (final codec in const ['avc','hevc','vp9','vp8','av1',null]) {
          final old=_hash([item.routeId,item.formatId,codec,_codec(item.requestedCodec)]);
          if (line==old || line==_edge(item,old)) return true;
        }
      }
      // Earlier Twitch versions stored the hostname, HLS format and codec.
      // Reject ambiguous hosts and never choose a different language based
      // on the host of a video-only rendition.
      if (media.room.id.source=='twitch' && track==null && item.formatId=='hls' &&
          item.routeId=='twitch.hls' && item.uri.host.isNotEmpty &&
          line==_hash([item.uri.host,'hls',_codec(item.codec),null])) return true;
      // Early Astra auto used a single unlabelled Huya web FLV. Keep
      // its CDN on the default AVC sibling, never guess native or HEVC.
      final route=item.routeId;
      const avc='|flv|web|avc';
      if (media.room.id.source=='huya' && route!=null && route.endsWith(avc) &&
          line==_hash([route.substring(0,route.length-avc.length)+'|flv|web|unknown','flv',null,null])) {
        return true;
      }
      // Early Astra SOOP lines omitted the preset codec. The old unknown
      // codec may match a known one, never the other way around.
      if (media.room.id.source=='soop' && item.routeId?.isNotEmpty==true &&
          item.formatId=='hls' && line==_hash([item.routeId,'hls',null,null])) return true;
      // Earlier CC builds stored the CDN as a remote route selector.
      final code=item.routeId;
      return media.room.id.source=='cc' && code!=null && code.isNotEmpty &&
          line==_hash(['route',code]);
    });
    final candidate=matches.firstOrNull;
    if (candidate!=null) return matches.skip(1).isEmpty?candidate.$1:fallback;
    // An unavailable old line does not erase a separately saved codec.
    if (media.room.id.source=='tiktok') return _tikTokChoice(media,fallback);
    // Earlier Bilibili picks only knew host, protocol, format and codec.
    // Exact current choices always win. Never restore a weak match to
    // another tier, or guess which candidate an ambiguous key referred to.
    if (media.room.id.source!='bilibili' || group.qualityId!='10000') return fallback;
    const suffix='|candidate';
    int? legacy;
    for (final (index,item) in media.lines.indexed) {
      final id=item.routeId;
      if (!item.sameTier(group) || item.origin!=SourceEncoding.candidate ||
          id==null || !id.endsWith(suffix)) continue;
      final previous=id.substring(0,id.length-suffix.length);
      final old=_hash([previous,item.formatId,_codec(item.codec),_codec(item.requestedCodec)]);
      if (line!=old && line!=_edge(item,old)) continue;
      if (legacy!=null) return fallback;
      legacy=index;
    }
    return legacy??fallback;
  }
}
