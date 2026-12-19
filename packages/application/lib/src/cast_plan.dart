part of 'media_link.dart';

/// Only the sheet owns this selection. Opening a variant for a receiver must
/// never retune the local player or modify its remembered line.
final class CastPlan {
  CastPlan._(this.media,this.index,this.codec,this.publicSource);
  factory CastPlan(StreamInfo media,int index,String codec,Source Function(String)? publicSource) {
    // Keep existing receiver controls available for stopping a previous
    // programme, without making a new single-fragment transfer available.
    if (media.lines[index].fragmentsOnly) return CastPlan._(media,index,codec,null);
    final (direct,slot)=media.forExternal(index);
    return CastPlan._(direct,slot,codec,publicSource);
  }
  final StreamInfo media;
  final int index;
  final String codec;
  final Source Function(String)? publicSource;

  Line get line => media.lines[index];

  static String receiverTitle(Room room) {
    final words=[room.name.trim(),room.title.trim()].where((part)=>part.isNotEmpty);
    return words.toSet().join(' - ');
  }

  static bool sameProgramme(Room sent,Room current) {
    if (sent.id!=current.id) return false;
    if (sent.finitePlayback || current.finitePlayback) {
      return sent.finitePlayback && current.finitePlayback &&
          sent.sameEpisode(current) && sent.timeshift?.start==current.timeshift?.start;
    }
    return FreshLine.sameShow(sent,current);
  }
  static bool _usable(Line item) => item.carousel==null &&
      MediaLink._usable(item) && CastTarget.accepts(item.uri);
  bool get available => _usable(line);
  bool get _live => publicSource!=null && !media.room.finitePlayback &&
      MediaLink.supported(media.room) && media.carousel==null && line.lease==null;
  bool get remoteLevels => _live && media.levels.isNotEmpty;
  bool get remoteRoutes => _live && media.routes.isNotEmpty;

  CastPlan local(int next) => CastPlan(media,next,codec,publicSource);

  Source _source() {
    if (!_live) throw const Failure(Problem.unsupported,'请刷新房间后重新投屏');
    final id=media.room.id.source;
    final provider=publicSource!(id);
    if (provider.id!=id) throw const Failure(Problem.cancelled,'请刷新房间后重新投屏');
    return provider;
  }

  /// A provider may substitute a default tier when a stream is unavailable.
  /// Retain the previous selection in that case instead of mislabelling it.
  Future<CastPlan> variant(String key,{required bool quality}) async {
    final source=_source();
    final options=quality?media.levels:media.routes;
    if (source is! VariantSource || !options.containsKey(key)) {
      throw const Failure(Problem.unsupported,'当前线路不支持投屏');
    }
    final next=await FreshLine.bounded((source as VariantSource).variant(media.room,
        level:quality?key:media.currentLevel,route:quality?media.currentRoute:key,
        codec:codec),const Duration(seconds:12));
    try {
      if (!FreshLine.sameShow(media.room,next.room) || next.carousel!=null ||
          (quality?next.currentLevel:next.currentRoute)!=key ||
          !quality && media.currentLevel.isNotEmpty && next.currentLevel!=media.currentLevel) {
        throw const Failure(Problem.unavailable,'原画质或线路已变化，请重新选择');
      }
      final choices=next.lines.indexed.where((e)=>_usable(e.$2) &&
          e.$2.validity?.expired(DateTime.now())!=true &&
          (quality || media.currentLevel.isNotEmpty || e.$2.sameTier(line)));
      final best=choices.where((e)=>e.$2.formatId==line.formatId &&
          e.$2.codec==line.codec && (line.routeId==null || e.$2.routeId==line.routeId)).firstOrNull
          ?? choices.firstOrNull;
      if (best==null) throw const Failure(Problem.unsupported,'当前线路不支持投屏');
      final result=CastPlan(next,best.$1,codec,publicSource);
      if(!result.available || quality && result.media.currentLevel!=key) {
        throw const Failure(Problem.unsupported,'此画质仅支持应用内播放');
      }
      return result;
    } finally {
      // Only the independent variant response belongs to this sheet.
      // Never release a lease from the playing room's original media.
      if (!identical(next,media)) FreshLine.abandonUnused(next);
    }
  }

  /// Check after confirmation, including a second confirmation if the device
  /// is busy. Do not stop the current programme for an expired replacement.
  Future<CastPlan> ready() async {
    if (!available) throw const Failure(Problem.unsupported,'当前线路不支持投屏');
    final now=DateTime.now();
    final expired=line.validity?.expired(now)==true;
    if (!expired && (!_live || !FreshLine.due(line,now))) return this;
    final hit=await FreshLine.reopen(_source(),media.room,line,codec,before:media);
    try {
      if (!_usable(hit.line) || hit.line.validity?.expired(DateTime.now())==true) {
        throw const Failure(Problem.unavailable,'请刷新房间后重新投屏');
      }
      final result=CastPlan(hit.media,hit.index,codec,publicSource);
      if(!result.available || result.media.currentLevel!=media.currentLevel) {
        throw const Failure(Problem.unavailable,'原画质或线路已变化，请重新选择');
      }
      return result;
    } finally {
      if (!identical(hit.media,media)) FreshLine.abandonUnused(hit.media);
    }
  }
}
