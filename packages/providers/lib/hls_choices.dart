part of 'astra_providers.dart';

/// A master rendition is either self-contained or bound to an explicitly
/// advertised audio playlist. Never expose a detached video track as HLS.
final class _HlsChoice {
  const _HlsChoice(this.uri,this.width,this.height,this.fps,this.bps,this.codec,this.group,this.pair,this.videoName);
  final Uri uri;
  final int width,height,fps,bps;
  final String codec,group,videoName;
  final HlsPair? pair;
  bool get original=>group=='chunked' || group=='source';
  bool get audio=>group=='audio_only' || group=='audio';
  String get resolution=>height>0?'$height'+'P'+(fps>=45?'$fps':''):'';
  String get rate=>bps>=1000?(bps/1000000).toStringAsFixed(2)+' Mbps':'';
  String get label {
    if (audio) return '仅音频';
    if (original) return resolution.isEmpty?'原画':'原画 · '+resolution;
    return resolution.isNotEmpty?resolution:rate;
  }
  String get tier=>original?'source':audio?'audio':height>0?
      'video.$height.$fps':group.isNotEmpty?'group.'+group:'bitrate.$bps';

  Line line(Line master,{required String site,required String name,required String key,
      String? route,String requested='',Iterable<String> aliases=const []}) {
    final binding=pair;
    final logical=route??master.routeId;
    final track=binding==null?null:sha256.convert(utf8.encode(jsonEncode(
        [binding.language,binding.name]))).toString().substring(0,20);
    final first=_MediaDeadlines.of(site,uri,parent:master.validity,format:'hls')??master.validity;
    final second=binding==null?null:_MediaDeadlines.of(site,binding.audio,format:'hls');
    final validity=second!=null && (first==null || second.refreshAt.isBefore(first.refreshAt))?second:first;
    return Line(binding==null?uri:master.uri,headers:master.headers,
        quality:name,qualityId:key,qualityAliases:aliases,codec:codec,audioOnly:audio,requestedCodec:requested,
        routeId:track==null?logical:(logical??'hls')+'|audio.'+track,
        formatId:'hls',label:master.label,hlsPair:binding,validity:validity,
        declaredSize:width>0 && height>0?(width:width,height:height):null,
        declaredBitrate:bps>0?bps:null);
  }
}

final _hlsField=RegExp(r'(?:^|,)\s*([A-Z0-9-]+)\s*=\s*(?:"([^"\r\n]*)"|([^,"\r\n]*))\s*',caseSensitive:false);
Map<String,String> _hlsFields(String line) {
  final result=<String,String>{};
  final attributes=line.substring(line.indexOf(':')+1);
  var end=0;
  for(final match in _hlsField.allMatches(attributes)) {
    final key=match[1]!.toUpperCase();
    final value=(match[2]??match[3]??'').trim();
    if(match.start!=end || result.length>=48 || result.containsKey(key)) return const {};
    end=match.end;
    result[key]=value;
  }
  return end==attributes.length?result:const {};
}

String _hlsCodec(String raw) {
  for (final item in raw.toLowerCase().split(',')) {
    switch(item.trim().split('.').first) {
      case 'avc1' || 'avc3' || 'h264': return 'h264';
      case 'hev1' || 'hvc1' || 'hevc' || 'h265': return 'h265';
      case 'av01' || 'av1': return 'av1';
      case 'vp09' || 'vp9': return 'vp9';
      case 'vp08' || 'vp8': return 'vp8';
    }
  }
  return '';
}

typedef _AudioOption=({Uri? uri,String name,String language,bool preferred});

List<_HlsChoice> _hlsChoices(String source,Uri parent,{required bool Function(Uri) allowed,bool optionalSubtitles=false}) {
  if(source.length>524288 || !source.trimLeft().startsWith('#EXTM3U') ||
      RegExp(r'#EXT-X-(?:SESSION-KEY|KEY|DEFINE|START|CONTENT-STEERING):').hasMatch(source)) return const [];
  final lines=const LineSplitter().convert(source.trimLeft());
  if(lines.length>4096 || lines.first.trim()!='#EXTM3U') return const [];
  final externalVideo=<String>{},unusable=<String>{};
  final videoNames=<String,String>{};
  final tracks=<String,List<_AudioOption>>{};
  final attached=<Uri>{};
  int version=0;
  bool independent=false;
  Uri? resolve(String raw) {
    if(raw.isEmpty || raw.length>8192 || raw.contains(r'{$') || raw.contains(RegExp(r'[\s\\\x00-\x1f]'))) return null;
    try {
      final uri=parent.resolve(raw);
      if(uri==parent || uri.userInfo.isNotEmpty || uri.hasFragment ||
          !const {'http','https'}.contains(uri.scheme) || uri.host.isEmpty ||
          parent.scheme=='https' && uri.scheme!='https' || !allowed(uri)) return null;
      return uri;
    } on FormatException {return null;}
  }
  for(final item in lines) {
    final line=item.trim();
    if(line.length>8192) return const [];
    if(line=='#EXT-X-INDEPENDENT-SEGMENTS') independent=true;
    if(line.startsWith('#EXT-X-VERSION:')) {
      if(version!=0) return const [];
      version=int.tryParse(line.split(':').last)??0;
      if(version<1 || version>99) return const [];
    }
    if(!line.startsWith('#EXT-X-MEDIA:')) continue;
    final fields=_hlsFields(line);
    final type=fields['TYPE']?.toUpperCase(),group=fields['GROUP-ID'];
    if(type==null || type.isEmpty || group==null || group.isEmpty) return const [];
    if (type=='VIDEO') {
      if (fields.containsKey('URI')) externalVideo.add(group);
      final name=fields['NAME']??'';
      if (RegExp(r'^[1-9]\d{1,4}p(?:[1-9]\d{0,2})?$').hasMatch(name)) {
        videoNames[group]=name;
      }
    }
    if(type!='AUDIO') continue;
    final raw=fields['URI'],name=fields['NAME']??'',language=fields['LANGUAGE']??'';
    final url=raw==null?null:resolve(raw);
    final audio=tracks.putIfAbsent(group,()=>[]);
    if(name.isEmpty || name.length>96 || name.contains(RegExp(r'[\x00-\x1f]')) ||
        audio.length>=16 || raw!=null && url==null || audio.any((r)=>r.name==name)) {
      unusable.add(group);
      continue;
    }
    if(url!=null) attached.add(url);
    final entry=(uri:url,name:name,language:RegExp(r'^[a-zA-Z0-9-]{1,35}$').hasMatch(language)?language:'',
        preferred:fields['DEFAULT']=='YES');
    if(entry.preferred) { audio.insert(0,entry); } else { audio.add(entry); }
  }
  final seen=<(Uri,String?)>{};
  final output=<_HlsChoice>[];
  Map<String,String>? next;
  for(final item in lines) {
    final line=item.trim();
    if(line.startsWith('#EXT-X-STREAM-INF:')) {
      if(next!=null) return const [];
      next=_hlsFields(line);
      continue;
    }
    if(line.isEmpty || line.startsWith('#') || next==null) continue;
    final fields=next;
    next=null;
    if(fields.isEmpty || fields['CODECS']=='' || fields.containsKey('HDCP-LEVEL') ||
        externalVideo.contains(fields['VIDEO']) ||
        !optionalSubtitles && fields.containsKey('SUBTITLES') ||
        fields.containsKey('CLOSED-CAPTIONS') && fields['CLOSED-CAPTIONS']!='NONE') continue;
    final uri=resolve(line);
    if(uri==null || attached.contains(uri)) continue;
    // A master may legitimately repeat a video URI for different audio
    // groups. Collapse duplicate declarations without dropping other tiers.
    final size=RegExp(r'^([1-9]\d{0,4})x([1-9]\d{0,4})$',caseSensitive:false)
        .firstMatch(fields['RESOLUTION']??'');
    final width=int.tryParse(size?[1]??'')??0,height=int.tryParse(size?[2]??'')??0;
    final frames=double.tryParse(fields['FRAME-RATE']??'')??0;
    final bps=int.tryParse(fields['BANDWIDTH']??'')??0;
    final avg=int.tryParse(fields['AVERAGE-BANDWIDTH']??'')??0;
    if(fields.containsKey('RESOLUTION') && size==null || width>16384 || height>16384 ||
        bps<=0 || bps>1000000000 || fields.containsKey('AVERAGE-BANDWIDTH') && avg<=0 ||
        fields.containsKey('FRAME-RATE') && (!frames.isFinite || frames<=0 || frames>480)) continue;
    final group=(fields['VIDEO']??'').toLowerCase();
    final family=RegExp(r'^[a-z0-9_.-]{1,48}$').hasMatch(group)?group:'';
    final codecs=fields['CODECS']??'';
    final audio=fields['AUDIO'];
    if(audio!=null && (unusable.contains(audio) || tracks[audio]?.isNotEmpty!=true)) continue;
    if (!seen.add((uri,audio))) continue;
    final options=audio==null?const <_AudioOption?>[null]:tracks[audio]!;
    for(final track in options) {
      final reference=track?.uri;
      if(reference!=null && (parent.scheme!='https' || family=='audio' || family=='audio_only')) continue;
      final pair=reference==null || track==null?null:HlsPair(video:uri,audio:reference,
          name:track.name,language:track.language,bandwidth:bps,version:version,independent:independent,
          width:width,height:height,frameRate:frames,codecs:codecs);
      final choice=_HlsChoice(uri,width,height,frames.round(),bps,_hlsCodec(codecs),family,pair,
          videoNames[fields['VIDEO']]??'');
      if(choice.label.isEmpty) continue;
      output.add(choice);
      if(output.length>=96) return output;
    }
  }
  return next==null?output:const [];
}

/// All custom headers here are public media headers. A playlist request must
/// not use a signed-in directory transport or forward account state to CDNs.
Future<List<_HlsChoice>> _readRenditions(
    Transport http,Line master,{required bool Function(Uri) allowed,bool selecting=false,bool optionalSubtitles=false}) async {
  try {
    final client=http is AccountContext?http.anonymous:http;
    // A requested fixed level needs the media list. Do not convert a
    // temporary fetch failure into a report that this level disappeared.
    final source=await client.read(master.uri,headers:master.headers,maxBytes:524288)
        .timeout(Duration(seconds:selecting?6:3));
    return _hlsChoices(source,master.uri,allowed:allowed,optionalSubtitles:optionalSubtitles);
  } on Failure catch (e) {
    if (selecting || e.kind==Problem.cancelled) rethrow;
  } on Exception {
    if (selecting) rethrow;
    // Preserve the native adaptive master if extra metadata is unavailable.
  }
  return const [];
}
