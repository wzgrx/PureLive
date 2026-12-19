part of 'recorder.dart';

/// Preferences are sampled when an attempt starts. Adjusting a limit neither
/// tears down active writers nor changes their clock or chosen source.
final class RecordingPolicy {
  RecordingPolicy(this.store);
  final Library store;
  static const qualities=QualityOrder.preferences;
  Object option(String key) {
    final rule=preferenceRules[key]!;
    final raw=store.preference(rule.client??key);
    return rule.normalize(raw??(rule.client==null?null:store.preference(key)));
  }
  int number(String key)=>option(key) as int;
  bool enabled(String key)=>option(key)==true;
  int get maximum=>number('maxTaskCount');
  // Resolve at most three rooms at a time, even when more writers may run.
  static const resolutionLimit=3;
  bool get polling=>enabled('enable_polling');
  bool get resume=>enabled('auto_start_on_boot');
  bool get retry=>enabled('autoReconnect');
  String get codec=>store.playbackCodec;
  String get quality=>option('default_quality') as String;

  Duration nextDelay(int attempts,{bool retrying=false,bool ended=false}) {
    final initial=ended?2:number(retrying?'retry_delay':'live_check_interval');
    final ceiling=ended?15:number('max_check_interval');
    final shift=enabled('enable_backoff')?attempts.clamp(0,16):0;
    return Duration(seconds:(initial<<shift).clamp(1,ceiling));
  }

  int rank(Iterable<String> names,String preferred)=>QualityOrder.rankLabels(names,preferred);

  Line select(StreamInfo media,String? override,{String? pinned}) =>
      media.lines[QualityOrder.initialLine(media,codec,quality:override??quality,pinned:pinned)];
}

enum _Intent { user, monitor, resume, reconnect }

final class _Due {
  _Due(this.task,this.intent,this.at,this.ticket,this.order);
  final RecordTask task;
  final _Intent intent;
  final DateTime at;
  final int ticket,order;
  bool get manual=>intent==_Intent.user;
  int get priority=>switch(intent) {
    _Intent.user=>0,
    _Intent.reconnect || _Intent.resume=>1,
    _Intent.monitor=>2,
  };
}
