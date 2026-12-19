part of '../astra_application.dart';

/// Temporary quality for the side rail only. A room keeps its original
/// selection when promoted, independently of which cell currently has sound.
final class _WallQuality {
  bool _small=false;
  bool _applied=false;
  bool _manual=false;
  bool _busy=false;
  int? switching;
  String _normalLevel='';
  String _normalTier='';

  void role(WatchSession player,bool small) {
    if (_small==small) return;
    _small=small;
    ready(player);
  }

  static bool _eligible(StreamInfo data) {
    final room=data.room;
    return PlaybackChoices.eligible(room) && !room.finitePlayback &&
        room.status!=Broadcast.replay && room.id.source!='iptv' &&
        data.annotations==null && data.carousel==null && data.lyrics==null &&
        data.lines.every((line)=>line.lease==null && !line.audioOnly);
  }

  // Labels arrive in different orders. Never choose a paid/manual-only
  // tier or confuse a transport name, codec or frame rate with a resolution.
  static final _blocked=RegExp(r'自动|自适应|音频|音声|音质|仅声音|会员|登录|付费|专享|vip|audio|adaptive|auto\b',
      caseSensitive:false);
  static final _resolution=RegExp(r'(?:^|\D)(144|240|270|320|360|480|540|576|720|900|1080|1440|2160|4320)(?:[pP]|\b)');
  static int? _rank(String value) {
    final label=value.trim().toLowerCase();
    if (label.isEmpty || _blocked.hasMatch(label)) return null;
    final match=_resolution.firstMatch(label);
    if (match!=null) return int.parse(match[1]!);
    if (label.contains('流畅') || label=='low') return 360;
    if (label.contains('标清') || label=='sd') return 480;
    if (label.contains('高清') || label=='hd') return 720;
    if (label.contains('超清') || label=='fhd') return 1080;
    if (label.contains('蓝光') || label.contains('原画') || label=='source') return 8000;
    return null;
  }

  static String? _low(StreamInfo data,String normal) {
    final levels=data.levels;
    final labels=levels.isEmpty
        ?{for(final line in data.lines) line.tierKey:line.quality}
        :{for(final e in levels.entries) if(!data.levelNotes.containsKey(e.key) && !data.manualLevels.contains(e.key)) e.key:e.value};
    if (labels.length<2 || !labels.containsKey(normal)) return null;
    var min=_rank(labels[normal]!)??541;
    String? result;
    for(final e in labels.entries) {
      if(e.key==normal || e.key.isEmpty) continue;
      final rank=_rank(e.value);
      if(rank==null || rank>=min || rank>720) continue;
      min=rank;
      result=e.key;
    }
    return result;
  }

  static bool _pinned(StreamChoice choice,StreamInfo data)=>
      choice.level(data)!=null || choice.tier(data)!=null;

  ({String level,String? local}) prepare(WatchSession player,StreamInfo data,
      StreamChoice choice,String normal,String preference) {
    _normalLevel=normal;
    _normalTier=data.lines[player._initial(data,quality:preference)].tierKey;
    _applied=_small;
    if(_small && !_manual && _eligible(data) && !_pinned(choice,data)) {
      if (choice.line!=null && data.lines.any((item)=>item.hlsPair!=null)) {
        // Resolve the saved audio on the normal tier first. On the playing
        // callback _apply can then check it against the smaller rendition.
        _applied=false;
        return (level:normal,local:null);
      }
      final local=data.levels.isEmpty;
      final low=_low(data,local?_normalTier:_normalLevel);
      if(low!=null) return (level:local?normal:low,local:local?low:null);
    }
    return (level:normal,local:null);
  }

  bool _ready(WatchSession player)=>!player._disposed && !_manual && switching==null &&
      player.stage==Stage.playing && player._pausing==null && player.active!=null;

  void ready(WatchSession player) {
    if (_busy || _small==_applied || !_ready(player)) return;
    _busy=true;
    scheduleMicrotask(() async {
      try {
        if (_small!=_applied && _ready(player)) await _apply(player,_small);
      } catch (_) {
        // A role change is optional. On lookup failure retain the live stream
        // and wait for another role change instead of retrying on every frame.
      } finally {
        _busy=false;
        ready(player);
      }
    });
  }

  Future<void> _apply(WatchSession player,bool small) async {
    _applied=small;
    final data=player.info;
    if(data==null || !_eligible(data)) return;
    final choice=player.choices.read(data.room);
    if(_pinned(choice,data)) return;
    final local=data.levels.isEmpty;
    final normal=local?_normalTier:_normalLevel;
    final destination=small?_low(data,normal):normal;
    if(destination==null || destination.isEmpty) return;
    final index=player.selected;
    if(index<0 || index>=data.lines.length) return;
    final line=data.lines[index];
    if(local) {
      if(line.tierKey==destination) return;
      final preferred=player._initial(data,pinned:destination);
      var next=choice.select(data,preferred);
      if(line.routeId?.isNotEmpty==true) {
        final same=data.lines.indexWhere((v)=>v.tierKey==destination &&
            v.routeId==line.routeId && v.codec==data.lines[preferred].codec);
        if(same>=0) next=same;
      }
      final track=line.audioIdentity;
      if (track!=null) {
        final same=data.audioIndex(track,route:line.routeId,tier:destination);
        if (same==null) return;
        next=same;
      }
      if(data.lines[next].tierKey==destination) await player.choose(next);
      return;
    }
    if(destination==data.currentLevel || !data.levels.containsKey(destination) ||
        data.levelNotes.containsKey(destination)) return;
    final source=player.catalog.lookup(data.room.id.source,Capability.playback);
    if(source is! VariantSource) return;
    final epoch=player._epoch, request=player._request;
    final route=player._activeRoute(data);
    late final StreamInfo updated;
    try {
      updated=await (source as VariantSource).variant(data.room,level:destination,
          route:route,codec:player.preferredCodec).timeout(const Duration(seconds:8));
    } finally {
      if (identical(player.info,data) && player._owns(epoch) &&
          (!_ready(player) || player._request!=request || _small!=small)) {
        _applied=!small;
      }
    }
    if(!player._owns(epoch) || player._request!=request || !identical(player.info,data) ||
        !_ready(player) || _small!=small || !FreshLine.sameShow(data.room,updated.room) ||
        !_eligible(updated) || updated.currentLevel!=destination ||
        (data.routes.containsKey(route) && updated.currentRoute!=route)) return;
    final current=player.choices.read(updated.room);
    if(_pinned(current,updated)) return;
    final track=line.audioIdentity;
    final next=track==null?current.select(updated,player._initial(updated)):
        updated.audioIndex(track,route:line.routeId);
    if (next==null) return;
    player.info=updated;
    player.room=updated.room;
    await player.choose(next);
  }
}
