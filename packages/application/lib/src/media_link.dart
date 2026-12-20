import 'package:astra_contracts/astra_contracts.dart';
import '../astra_application.dart' show QualityOrder;
import 'fresh_line.dart';

part 'cast_plan.dart';

/// The chooser is deliberately independent of a running WatchSession. A
/// variant request here must not change the active decoder or its preferences.
final class MediaLink {
  MediaLink._(this.source,this.stream,this.codec,this.index);
  final Source source;
  final StreamInfo stream;
  final String codec;
  final int index;
  static const _scopedSources={'fc2live','niconico','bigo'};
  static const _privateSources={'file','iptv',..._scopedSources};
  static bool requiresClient(Room room)=>_scopedSources.contains(room.id.source);
  static bool supported(Room room)=>!_privateSources.contains(room.id.source) &&
      room.link?.scheme!='file' && room.timeshift==null;
  static bool _usable(Line line) {
    final uri=line.uri;
    if (line.needsAssembly || line.lease!=null || !const {'https','http'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty || uri.host.isEmpty || uri.hasFragment ||
        const {'localhost','::1','0.0.0.0'}.contains(uri.host.toLowerCase()) ||
        uri.host.startsWith('127.') || uri.toString().length>16384) return false;
    return !line.headers.keys.any((name)=>const {'authorization','proxy-authorization','cookie'}.contains(name.toLowerCase()));
  }

  static MediaLink _from(Source source,StreamInfo value,String codec) {
    final index=value.lines.indexWhere(_usable);
    if (index<0) throw const Failure(Problem.unsupported,'该来源需要应用内的播放会话，请使用直播间链接');
    final (direct,slot)=value.forExternal(index);
    if(!_usable(direct.lines[slot])) throw const Failure(Problem.unsupported,'该线路不支持独立播放');
    return MediaLink._(source,direct,codec,slot);
  }

  static Future<MediaLink> resolve(Source source,Room room,String codec) async {
    if (!supported(room) || room.id.source!=source.id) {
      throw const Failure(Problem.unsupported,'此内容不支持复制独立的播放地址');
    }
    final info=await (source is PreferredPlayback?source.resolveWith(room,codec):source.resolve(room))
        .timeout(const Duration(seconds:18));
    if (info.room.id.source!=room.id.source) throw const Failure(Problem.cancelled,'来源已变化，请重新选择');
    return _from(source,await info.independentVideo(),codec);
  }

  Line get _selected=>stream.lines[index];
  Uri get url=>_selected.uri;

  /// Only the independent, public resolver may refresh a copyable address.
  /// Keep the chosen CDN and reject answers that require an application session.
  Future<MediaLink> forCopy() async {
    if (!FreshLine.due(_selected, DateTime.now())) return this;
    final hit = await FreshLine.reopen(source, stream.room, _selected, codec, before: stream);
    if (!_usable(hit.line)) {
      throw const Failure(Problem.unsupported,'该线路不支持独立播放');
    }
    final (direct,index)=hit.media.forExternal(hit.index);
    if(!_usable(direct.lines[index]) || direct.currentLevel!=stream.currentLevel) {
      throw const Failure(Problem.unavailable,'原画质或线路已变化，请重新选择');
    }
    return MediaLink._(source,direct,codec,index);
  }
  bool get requiresHeaders=>_selected.headers.isNotEmpty;
  String _quality(Line line)=>line.tierKey;
  String get level=>stream.levels.isEmpty?_quality(_selected):stream.currentLevel;
  String get route=>stream.routes.isEmpty?index.toString():stream.currentRoute;
  String get qualityLabel=>levels[level]??_selected.quality;
  Map<String,String> get levels=>stream.levels.isNotEmpty?stream.levels:{
    for (final (i,line) in stream.lines.indexed)
      if (_usable(line)) _quality(line):QualityOrder.caption(stream.lines,i),
  };
  Map<String,String> get routes {
    if (stream.routes.isNotEmpty) return stream.routes;
    final output=<String,String>{};
    final visited=<Uri>{};
    for (final (i,line) in stream.lines.indexed) {
      if (!_usable(line) || !line.sameTier(_selected) || !visited.add(line.uri)) continue;
      output[i.toString()]=[line.label,line.codec,line.uri.host].where((v)=>v.isNotEmpty).join(' · ');
    }
    return output;
  }

  String? restriction(String key) {
    if (stream.unavailableLevels.contains(key)) return stream.levelNotes[key]??'平台未开放此画质';
    if (stream.internalLevels.contains(key)) return '此画质仅支持应用内播放';
    return null;
  }

  Future<MediaLink> choose(String key,{required bool quality}) async {
    final actual=quality?levels:routes;
    if (!actual.containsKey(key)) throw const Failure(Problem.malformed,'选项已变化，请重新选择');
    if (key==(quality?level:route)) return this;
    final reason=quality?restriction(key):null;
    if (reason!=null) throw Failure(Problem.unsupported,reason);
    if ((quality?stream.levels:stream.routes).isEmpty) {
      final first=quality?stream.lines.indexWhere((line)=>_usable(line) && _quality(line)==key):int.parse(key);
      final same=quality && first>=0?QualityOrder.switchTier(stream.lines,index,first):first;
      final next=same>=0 && same<stream.lines.length && _usable(stream.lines[same])?same:first;
      if (next<0 || next>=stream.lines.length || !_usable(stream.lines[next])) {
        throw const Failure(Problem.unavailable,'该线路不支持独立播放');
      }
      return MediaLink._(source,stream,codec,next);
    }
    final provider=source;
    if (provider is! VariantSource) throw const Failure(Problem.unsupported,'当前来源不支持切换');
    final data=await (provider as VariantSource).variant(stream.room,
      level:quality?key:stream.currentLevel,route:quality?stream.currentRoute:key,codec:codec)
        .timeout(const Duration(seconds:15));
    if (!FreshLine.sameVariant(stream.room,data.room)) throw const Failure(Problem.cancelled,'直播间已变更，请重新获取');
    if ((quality?data.currentLevel:data.currentRoute)!=key) {
      throw const Failure(Problem.unavailable,'平台未分配所选档位，已保留上一次的选择');
    }
    final chosen=_from(source,await data.independentVideo(),codec);
    if(quality && chosen.level!=key) throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
    return chosen;
  }
}
