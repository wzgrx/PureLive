part of 'recorder.dart';

/// Preferences are sampled when an attempt starts. Adjusting a limit neither
/// tears down active writers nor changes their clock or chosen source.
final class RecordingPolicy {
  RecordingPolicy(this.store);
  final Library store;
  static const qualities=['原画','蓝光8M','蓝光4M','超清','流畅'];
  Object option(String key) {
    final rule=preferenceRules[key]!;
    final raw=store.preference(rule.client??key);
    return rule.normalize(raw??(rule.client==null?null:store.preference(key)));
  }
  int number(String key)=>option(key) as int;
  bool enabled(String key)=>option(key)==true;
  int get maximum=>number('maxTaskCount');
  bool get polling=>enabled('enable_polling');
  bool get resume=>enabled('auto_start_on_boot');
  bool get retry=>enabled('autoReconnect');
  String get codec=>normalizedCodec(store.preference('preferredVideoCodec')?.toString()??'auto');
  String get quality=>option('default_quality') as String;

  Duration nextDelay(int attempts,{bool retrying=false,bool ended=false}) {
    final initial=ended?2:number(retrying?'retry_delay':'live_check_interval');
    final ceiling=ended?15:number('max_check_interval');
    final shift=enabled('enable_backoff')?attempts.clamp(0,16):0;
    return Duration(seconds:(initial<<shift).clamp(1,ceiling));
  }

  int rank(Iterable<String> names,String preferred) {
    final labels=names.toList();
    if(labels.length<2) return 0;
    String fold(String s)=>s.toLowerCase().replaceAll(RegExp(r'[\s_-]'),'');
    final target=fold(preferred);
    final exact=labels.indexWhere((v)=>fold(v)==target);
    if(exact>=0) return exact;
    final partial=labels.indexWhere((v)=>fold(v).startsWith(target));
    if(partial>=0) return partial;
    final relative=qualities.indexOf(preferred).clamp(0,qualities.length-1);
    return (relative*(labels.length-1)/(qualities.length-1)).round();
  }

  Line select(StreamInfo media,String? override) {
    final video=media.lines.where((l)=>!l.audioOnly).toList();
    final options=video.isEmpty?media.lines:video;
    final labels=options.map((l)=>l.quality).toSet().toList();
    final desired=labels[rank(labels,override??quality)];
    final matching=options.where((l)=>l.quality==desired);
    final preferred=codec;
    if(preferred!='auto') {
      for(final candidate in matching) {
        if(normalizedCodec(candidate.codec)==preferred) return candidate;
      }
    }
    return matching.first;
  }
}

enum _Intent { user, monitor, resume, reconnect }

final class _Due {
  _Due(this.task,this.intent,this.at,this.ticket);
  final RecordTask task;
  final _Intent intent;
  final DateTime at;
  final int ticket;
  bool get manual=>intent==_Intent.user;
}
