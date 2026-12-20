part of 'astra_providers.dart';

/// The index of real DASH deliveries belongs to a single playurl answer.
/// A quality label alone does not grant either half of a playable track.
typedef _BiliTracks=({String selected,Map<String,List<Line>> choices,
    Map<String,String> names,Map<String,String> unavailable});
typedef _BiliPartMedia=({Json player,List<Json> files,_BiliTracks? tracks});

extension _BiliVideoFiles on _OnDemand {
  Future<_BiliPartMedia> _videoMedia({required int viewer,required String cid,
      required String? requested,String? video,String episode='',bool progressive=false}) async {
    final series=episode.isNotEmpty;
    if (viewer!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重新打开');
    if (!_OnDemand._id.hasMatch(cid) || (series?!_OnDemand._id.hasMatch(episode):
        video==null || !source._valid('bilibili',video))) {
      throw const Failure(Problem.malformed,'视频编号无效');
    }
    Future<Json> fetch(bool whole) async {
      if (viewer!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重新打开');
      final answer=_map(await response(series?'/pgc/player/web/playurl':'/x/player/playurl',{
        if (series) 'ep_id':episode else 'bvid':video!,
        'cid':cid,'qn':requested??(whole?'80':'0'),'fnval':whole?(series?'0':'1'):'4048','fnver':'0','fourk':'1',
        if (whole && !series) 'platform':'html5',
      }));
      if (viewer!=generation) throw const Failure(Problem.cancelled,'账号已更换，请重新打开');
      if (answer['cid']!=null && _str(answer['cid'])!=cid ||
          series && answer['ep_id']!=null && _str(answer['ep_id'])!=episode ||
          !series && answer['bvid']!=null && answer['bvid']!=video) {
        throw const Failure(Problem.unavailable,'原视频分集已变化');
      }
      if (answer['is_preview']==true || _number(answer['is_preview'])==1 ||
          _number(answer['status'])==13 || _number(answer['error_code'])==-10403) {
        throw const Failure(Problem.login,'请在哔哩哔哩确认观看资格');
      }
      if (answer.isEmpty || answer['is_drm']==true || _number(answer['is_drm'])>0 ||
          answer['drm_tech_type']!=null && _number(answer['drm_tech_type'])>0) {
        throw const Failure(Problem.unavailable,'该剧集未开放播放，请在哔哩哔哩确认');
      }
      return answer;
    }

    var player=await fetch(progressive);
    if (!progressive) {
      final tracks=_dashTracks(player,requested);
      if (tracks!=null) {
        // One pair spans the entire episode. It has no ordinal in the
        // independent list of progressive media files.
        final ms=_number(player['timelength']);
        final seconds=double.tryParse(_str(_map(player['dash'])['duration']));
        final duration=ms>0 && ms<=604800000?ms:
            seconds!=null && seconds>0 && seconds<=604800?(seconds*1000).round():0;
        return (player:player,tracks:tracks,files:<Json>[{'length':duration}]);
      }
      // Only a successful play response without a usable pair may try the
      // regular download format. Do not retry access or account failures.
      if (_rows(player['durl']).isEmpty && player['dash'] is Json) player=await fetch(true);
    }
    final files=_rows(player['durl']);
    if (files.isEmpty || files.length>1000 || files.length!=(player['durl'] as List).length) {
      throw const Failure(Problem.unavailable,'未找到对应视频分段');
    }
    return (player:player,files:files,tracks:null);
  }

  _BiliTracks? _dashTracks(Json player,String? requested) {
    final dash=_map(player['dash']);
    if (dash.isEmpty) return null;
    final quality=RegExp(r'^[1-9]\d{0,3}$');
    List<Uri> urls(Json item,String kind) {
      final mime=_str(item['mimeType']??item['mime_type']).toLowerCase();
      if (mime.isNotEmpty && mime!=kind+'/mp4' || item['drm']!=null || item['widevine_pssh']!=null) {
        return const [];
      }
      return _candidates(item).where(Line.validTrack).take(3).toList();
    }
    final audio=_rows(dash['audio']).take(32).toList()
      ..sort((a,b)=>_number(b['bandwidth']).compareTo(_number(a['bandwidth'])));
    List<Uri> sound=const [];
    for (final track in [...audio,_map(_map(dash['flac'])['audio']),
        ..._rows(_map(dash['dolby'])['audio']).take(2)]) {
      sound=urls(track,'audio');
      if (sound.isNotEmpty) break;
    }
    if (sound.isEmpty) return null;

    final videos=<String,List<({Json data,List<Uri> urls,String codec})>>{};
    for (final track in _rows(dash['video']).take(128)) {
      final key=_str(track['id']);
      if (!quality.hasMatch(key)) continue;
      final paths=urls(track,'video');
      if (paths.isEmpty || paths.any(sound.contains)) continue;
      final spec=_str(track['codecs']).toLowerCase();
      final codec=spec.startsWith('avc')?'h264':spec.startsWith('hev') || spec.startsWith('hvc')?'h265':
          spec.startsWith('av01')?'av1':'';
      (videos[key]??=[]).add((data:track,urls:paths,codec:codec));
    }
    if (videos.isEmpty) return null;
    final keys=videos.keys.toList()..sort((a,b)=>int.parse(b).compareTo(int.parse(a)));
    final current=_str(player['quality']);
    if (requested!=null && !videos.containsKey(requested)) {
      throw const Failure(Problem.unavailable,'平台未提供所选画质，请检查账号权限。已保留原画质');
    }
    final preferred=quality.hasMatch(current)?int.parse(current):80;
    final selected=requested??keys.firstWhere((k)=>int.parse(k)<=preferred,orElse:()=>keys.last);
    final options=formats({...player,'quality':selected},selected);
    final names=options.names;
    final choices=<String,List<Line>>{};
    const priority={'h264':0,'h265':1,'av1':2};
    final headers=source.headers('bilibili');
    for (final key in keys) {
      final offered=videos[key]!..sort((a,b)=>
          (priority[a.codec]??3).compareTo(priority[b.codec]??3));
      final lines=<Line>[],seen=<(Uri,Uri)>{};
      if (!names.containsKey(key) || names[key]=='当前画质' || names[key]=='QN '+key) {
        final pixels=min(_number(offered.first.data['height']),_number(offered.first.data['width']));
        names[key]=_OnDemand._qualityNames[key]??
            (pixels>0 && pixels<=16384?pixels.toString()+'P':'QN '+key);
      }
      // Pair primary and backup edges in order. A missing backup on one
      // side reuses its primary. No Cartesian product of every audio URL.
      for (final row in offered) {
        final w=_number(row.data['width']),h=_number(row.data['height']);
        final bps=_number(row.data['bandwidth']);
        for (var i=0;i<max(row.urls.length,sound.length);i++) {
          final picture=i<row.urls.length?row.urls[i]:row.urls.first;
          final audio=i<sound.length?sound[i]:sound.first;
          if (!seen.add((picture,audio))) continue;
          lines.add(Line(picture,audioFile:audio,headers:headers,formatId:'dash',label:'DASH',
              qualityId:key,quality:names[key]!,codec:row.codec,
              declaredSize:w>0 && h>0 && w<=16384 && h<=16384?(width:w,height:h):null,
              declaredBitrate:bps>0 && bps<=1000000000?bps:null));
          if (lines.length>=12) break;
        }
        if (lines.length>=12) break;
      }
      choices[key]=lines;
    }
    return (selected:selected,choices:choices,names:names,unavailable:{
      for (final k in names.keys) if (!choices.containsKey(k)) k:options.notes[k]??'平台未开放此画质',
    });
  }
}
