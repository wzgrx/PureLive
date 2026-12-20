import 'dart:math' as math;

import 'package:astra_contracts/astra_contracts.dart';

/// Room levels use Neon's original, case-preserving key. Gain follows the
/// canonical room identity. Never let an explicit 0 dB inherit a global boost.
final class RoomAudio {
  const RoomAudio(this.store);
  final Library store;
  bool get silent => store.preference('globalVolumeMute') == true;
  int get globalTrim => preferenceRules['volumeBoostDb']!
      .normalize(store.preference('volumeBoostDb')) as int;
  String _key(RoomId id) => 'room_vol_' + id.source + '_' + id.value;
  Map<String,Object?> _map(String key)=>_entries(store.preference(key));
  Map<String,Object?> _entries(Object? raw) {
    if (raw is! Map) return {};
    return {for (final entry in raw.entries)
      if (entry.key is String) entry.key as String:entry.value};
  }

  double defaultLevel(bool desktop) {
    final key=desktop?'defaultDesktopVolume':'defaultMobileVolume';
    return (preferenceRules[key]!.normalize(store.preference(key)) as num).toDouble()*100;
  }
  double? _old(RoomId id) {
    final old=store.preference('volume.'+id.key);
    return old is num && old.isFinite?old.clamp(0.0,150.0).toDouble():null;
  }
  double level(RoomId id,{required bool desktop,required bool television}) {
    final saved=_map('roomVolumes')[_key(id)];
    if (saved is num && saved.isFinite) return saved.clamp(0,1).toDouble()*100;
    final old=_old(id);
    if (old!=null) return math.min(old,100.0);
    // Respect the handset's system level when no app default was selected.
    if (television || (!desktop && store.preference('defaultMobileVolume')==null)) return 100;
    return defaultLevel(desktop);
  }

  int? overrideFor(RoomId id) {
    final entries=_map('roomVolumeGains');
    final value=entries[id.key];
    if(value is num && value.isFinite) return value.round().clamp(-12,12);
    final old=_old(id);
    if (old!=null && old>100 && !_map('roomVolumes').containsKey(_key(id))) {
      return (20*math.log(old/100)/math.ln10).round().clamp(0,12);
    }
    return null;
  }
  int trim(RoomId id)=>overrideFor(id)??globalTrim;
  void setTrim(RoomId id,int? value,{double? level}) =>
      _write(id,writeTrim:true,trim:value,level:level);

  void save(RoomId id,double percent) {
    if (percent.isFinite) _write(id,level:percent);
  }

  void _write(RoomId id,{bool writeTrim=false,int? trim,double? level}) {
    // A second window can change another room in either map. Retry the
    // read/merge once, keeping a legacy boost and its level in one commit.
    for(var attempt=0;attempt<2;attempt++) {
      final before=<String,Object?>{
        for(final key in ['roomVolumes','roomVolumeGains','volume.'+id.key])
          key:store.preference(key),
      };
      final volumes=_entries(before['roomVolumes']);
      final gains=_entries(before['roomVolumeGains']);
      final legacy=before['volume.'+id.key];
      final boost=legacy is num && legacy.isFinite && legacy>100 && !volumes.containsKey(_key(id))
          ?legacy.clamp(100,150):null;
      final updates=<String,Object?>{};
      if(writeTrim) {
        if(trim==null) {
          gains.remove(id.key);
          if(boost!=null) {
            volumes[_key(id)]=1.0;
            updates['roomVolumes']=volumes;
          }
        } else {
          gains[id.key]=trim.clamp(-12,12);
        }
        updates['roomVolumeGains']=gains;
      } else if(boost!=null && !gains.containsKey(id.key)) {
        gains[id.key]=(20*math.log(boost/100)/math.ln10).round().clamp(0,12);
        updates['roomVolumeGains']=gains;
      }
      if(level!=null) {
        volumes[_key(id)]=level.clamp(0,100).round()/100;
        updates['roomVolumes']=volumes;
      }
      if(replacePreferenceGroup(store,before,updates)) return;
    }
    throw StateError('Room audio was updated by another window');
  }
}

/// At most one audio command is in the native queue for this decoder.
/// A newer intent coalesces all intermediate positions of a dragged slider.
final class SessionAudio {
  SessionAudio(this.decoder);
  final Decoder decoder;
  Future<bool>? _pending;
  (double,int)? _desired;
  bool _closed=false;
  void close() { _closed=true; _desired=null; }

  Future<bool> apply(double percent,int trim) {
    _desired=(percent.clamp(0.0,100.0).toDouble(),trim.clamp(-12,12));
    return _pending??=Future.microtask(_flush);
  }

  Future<bool> _flush() async {
    var accepted=true;
    try {
      while (!_closed && _desired!=null) {
        final (level,db)=_desired!;
        _desired=null;
        final device=decoder;
        try {
          if(device is AudioTrim) {
            accepted=await device.output(level,db);
          } else {
            await device.volume(level);
            accepted=db==0;
          }
        } catch (_) {
          if(_desired==null) rethrow;
          // The new intent (especially mute) must survive an earlier error.
        }
      }
      return accepted;
    } finally {
      _pending=null;
    }
  }
}
