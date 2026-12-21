part of '../astra_contracts.dart';

/// Per-channel options stay in the local playlist. Only playback headers
/// needed by the player are carried across, never authentication headers.
final class Station {
  /// Absolute network addresses handed to the player. Subscriptions, artwork,
  /// programme feeds and public room pages retain their own HTTP(S) checks.
  static const mediaSchemes=<String>{
    'http','https','rtmp','rtmps','rtsp','rtsps','srt','udp','rtp','mms',
  };
  static bool isMediaUri(Uri? uri)=>uri!=null && mediaSchemes.contains(uri.scheme) &&
      uri.host.isNotEmpty && uri.userInfo.isEmpty && uri.toString().length<=16384;

  const Station({this.mode = '',this.template = '',this.days,this.correction = 0,
      this.headers = const {},this.hidden = false,this.number,this.alias = '',this.type='live',this.autoUpdate=true});
  final String mode,template,alias,type;
  final bool autoUpdate;
  final double? days;
  final double correction;
  final Map<String,String> headers;
  final bool hidden;
  final int? number;
  Json get data => {
    if (mode.isNotEmpty) 'mode':mode,
    if (template.isNotEmpty) 'template':template,
    if (days != null) 'days':days,
    if (correction != 0) 'adjust':correction,
    if (headers.isNotEmpty) 'headers':headers,
    if (hidden) 'hidden':true,
    if (alias.isNotEmpty) 'alias':alias,
    if (number != null) 'number':number,
    if (type!='live') 'type':type,
    if (!autoUpdate) 'autoUpdate':false,
  };

  static Map<String,String> cleanHeaders(Object? values) {
    if (values is String && values.length < 8192) {
      try { values = jsonDecode(values); } on FormatException { return {}; }
    }
    if (values is! Map) return {};
    final out = <String,String>{};
    for (final entry in values.entries) {
      final key = const {
        'user-agent':'User-Agent','http-user-agent':'User-Agent',
        'referer':'Referer','referrer':'Referer','http-referrer':'Referer','http-referer':'Referer',
        'origin':'Origin','http-origin':'Origin',
      }[entry.key.toString().trim().toLowerCase()];
      final value = entry.value;
      if (key == null || value is! String || value.isEmpty || value.length > 1024 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) continue;
      if (key != 'User-Agent') {
        final uri = Uri.tryParse(value);
        if (uri == null || !{'http','https'}.contains(uri.scheme) || uri.userInfo.isNotEmpty ||
            uri.host.isEmpty || uri.hasQuery || uri.hasFragment) continue;
      }
      out[key] = value.trim();
    }
    return out;
  }

  static Station read(Json row) {
    String value(String key) => row[key] is String ? (row[key] as String).trim() : '';
    double? real(String key,double min,double max) {
      final n = double.tryParse(row[key].toString());
      return n != null && n.isFinite ? n.clamp(min,max) : null;
    }
    final template = value('template');
    final headers = cleanHeaders(row['headers']);
    return Station(
      mode:value('mode').toLowerCase(),template:template.length > 8192 ? '' : template,
      days:real('days',0,3650),correction:real('adjust',-168,168) ?? 0,
      hidden:row['hidden'] == true,number:int.tryParse(row['number'].toString()),
      alias:value('alias'),headers:headers.isEmpty ? const {} : Map.unmodifiable(headers),
      type:switch(value('type')) {'vod'=>'vod','series'=>'series',_=>'live'},
      autoUpdate:row['autoUpdate']!=false,
    );
  }

  /// The original player tries a local-clock playseek request on untagged
  /// streams. Only an explicit user choice should ever open that address.
  bool get implicitReplay=>mode.isEmpty && template.isEmpty;
  bool get needsProgrammeId=>template.contains('{catchup-id}') || mode=='vod' && template.isEmpty;

  String? unavailable(Programme programme,DateTime now,{Uri? live}) {
    if (!programme.end.isAfter(programme.start)) return '节目时间无效';
    if (programme.end.isAfter(now)) return '节目尚未结束';
    if (days == 0 || const {'off','none','disabled','0','false'}.contains(mode)) return '此频道已关闭回看';
    if (days != null && programme.end.isBefore(now.subtract(
      Duration(microseconds:(days! * Duration.microsecondsPerDay).round())))) return '已超出频道回看期限';
    if (needsProgrammeId && programme.catchupId.trim().isEmpty) return '节目单缺少回看标识';
    // These transports need a separate archive target. Appending playseek
    // or changing transport options would just reconnect to the live stream.
    if (live!=null && const {'udp','rtp','mms','srt'}.contains(live.scheme) &&
        mode!='vod' && (template.isEmpty || const {'append','shift','timeshift',
          'flussonic','flussonic-hls','flussonic-ts','fs','xc'}.contains(mode))) {
      return '此频道未配置回看方式';
    }
    if (template.isEmpty && mode.isNotEmpty && !const {'default','append','playseek','offset','timeshift','shift',
        'flussonic','flussonic-hls','flussonic-ts','fs','xc','vod'}.contains(mode)) {
      return '此频道未配置回看方式';
    }
    return null;
  }

  Uri playback(Uri live,Programme programme,DateTime now) {
    final problem = unavailable(programme,now,live:live);
    if (problem != null) throw Failure(Problem.unsupported,problem);
    final shift = Duration(microseconds:(correction*Duration.microsecondsPerHour).round());
    final start = programme.start.add(shift),end = programme.end.add(shift);
    final elapsed = now.difference(start).inSeconds.clamp(0,2147483647);
    final length = end.difference(start).inSeconds;
    int epoch(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
    String two(int n) => n.toString().padLeft(2,'0');
    Map<String,String> parts(DateTime d) => {
      'Y':d.year.toString().padLeft(4,'0'),'m':two(d.month),'d':two(d.day),
      'H':two(d.hour),'M':two(d.minute),'S':two(d.second),
    };
    String compact(DateTime d) => parts(d.toLocal()).values.join();
    String expand(String input) {
      final result = input.replaceAllMapped(RegExp(r'\$?\{([^{}]+)\}'),(m) {
        final token = m[1]!;
        final i = token.indexOf(':');
        final key = i < 0 ? token : token.substring(0,i);
        final fmt = i < 0 ? '' : token.substring(i+1);
        if (key == 'catchup-id') return programme.catchupId;
        if (key == 'duration' || key == 'offset') {
          final divisor = fmt.isEmpty ? 1 : int.tryParse(fmt);
          if (divisor != null && divisor > 0) return ((key == 'duration' ? length : elapsed) ~/ divisor).toString();
        }
        final time = switch (key) {
          'utc' || 'start' => start,
          'end' || 'utcend' => end,
          'lutc' || 'now' || 'timestamp' => now,
          _ => null,
        };
        if (time != null) {
          if (fmt.isEmpty) return epoch(time).toString();
          final values = parts(time.toUtc());
          return fmt.replaceAllMapped(RegExp(r'%?([YmdHMS])'),(t) => values[t[1]]!);
        }
        final digit = parts(start.toUtc())[key];
        if (digit != null) return digit;
        throw const Failure(Problem.malformed,'未识别的回看占位符');
      });
      if (RegExp(r'[{}\r\n]').hasMatch(result)) throw const Failure(Problem.malformed,'回看格式有误');
      return result;
    }

    Uri query(String text,{Set<String> replace = const {}}) {
      final args = [
        for (final pair in live.query.split('&'))
          if (pair.isNotEmpty && !replace.contains(pair.split('=').first)) pair,
        text.replaceFirst(RegExp(r'^[?&]+'),''),
      ];
      return live.replace(query:args.join('&'));
    }
    Uri? uri;
    if (mode == 'shift' || mode == 'timeshift') {
      uri = query('utc=' + epoch(start).toString() + '&lutc=' + epoch(now).toString(),replace:{'utc','lutc'});
    } else if (mode == 'append' && template.isNotEmpty) {
      uri = query(expand(template));
    } else if (template.isNotEmpty &&
        !const {'fs','flussonic','flussonic-ts','flussonic-hls','xc'}.contains(mode)) {
      uri = Uri.tryParse(expand(template));
    } else if (mode == 'vod') {
      uri = Uri.tryParse(programme.catchupId.trim());
    } else if (mode == 'offset') {
      uri = query('catchup=default&offset=' + elapsed.toString(),replace:{'catchup','offset'});
    } else if (const {'fs','flussonic','flussonic-ts','flussonic-hls'}.contains(mode)) {
      if (!const {'http','https'}.contains(live.scheme)) {
        throw const Failure(Problem.malformed,'频道回看地址无效');
      }
      final stem = live.pathSegments.lastOrNull ?? '';
      final ts = stem == 'mpegts' || !stem.endsWith('.m3u8') && (mode == 'fs' || mode == 'flussonic-ts');
      final prefix = stem.endsWith('.m3u8') && stem != 'index.m3u8' ? stem.substring(0,stem.length-5) + '-' : '';
      if (live.pathSegments.length > 1) {
        uri = live.replace(pathSegments:[
          ...live.pathSegments.take(live.pathSegments.length-1),
          ts ? 'timeshift_abs-' + epoch(start).toString() + '.ts' : prefix + 'timeshift_rel-' + elapsed.toString() + '.m3u8',
        ]);
      }
    } else if (mode == 'xc') {
      final path = live.pathSegments.toList();
      if (path.firstOrNull == 'live') path.removeAt(0);
      if (path.length == 3 && !live.hasQuery && RegExp(r'^[\w-]+(?:\.m3u8?)?$').hasMatch(path.last)) {
        final date = expand('{Y}-{m}-{d}:{H}-{M}');
        uri = live.replace(pathSegments:['timeshift',path.first,path[1],(length ~/ 60).toString(),date,
          path.last.contains('.') ? path.last : path.last + '.ts']);
      }
    } else {
      uri = query('playseek=' + compact(start) + '-' + compact(end),replace:{'playseek'});
    }
    if (uri==null || !isMediaUri(uri)) {
      throw const Failure(Problem.malformed,'频道回看地址无效');
    }
    return uri;
  }
}
