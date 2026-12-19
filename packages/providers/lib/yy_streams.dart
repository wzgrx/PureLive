part of 'astra_providers.dart';

typedef _YyFeed=({Map<String,String> labels,String applied,List<Line> lines,Set<int> extra});

/// FLV declares a set of gears, then returns only some address records.
/// Each additional line must explicitly refer to the same served gear.
extension _YyStreams on YyLive {
  static const _desktopFirst=bool.fromEnvironment('YY_FLV_FIRST',defaultValue:true);
  static const _mobile='mobile-hls:';

  Future<Json> _streams((String,String) channel,int gear,int line) async {
    final client=http;
    if (client is! JsonPoster) throw const Failure(Problem.unsupported,'当前连接不支持 YY 桌面线路');
    final (sid,sub)=channel;
    final now=DateTime.now().millisecondsSinceEpoch;
    const sdk='5.23.0-beta.2';
    final request=Uri.https('stream-manager.yy.com','/v3/channel/streams',{
      'uid':'0','cid':sid,'sid':sub,'appid':'0','sequence':now.toString(),'encode':'json',
    });
    final reply=await (client as JsonPoster).postJson(request,{
      'head':{
        'seq':now,'cidstr':sid,'sidstr':sub,'uid64':0,'bidstr':'121','appidstr':'0',
        'client_type':108,'client_ver':sdk,'stream_sys_ver':1,'app':'yylive_web',
        'playersdk_ver':sdk,'streamsdk_ver':sdk,'thundersdk_ver':'0',
      },
      'client_attribute':{
        'client':'web','client_type':8,'model':'web0','os':'chrome','osversion':'128.0.0.0',
        'cpu':'','graphics_card':'','business':'','vsdk_version':'','app_identify':'',
        'app_version':'','width':'1366','height':'768','scale':'','h265':0,
      },
      'avp_parameter':{
        'version':1,'client_type':8,'service_type':0,'imsi':0,'send_time':now~/1000,
        'line_seq':line,'gear':gear,'ssl':1,'stream_format':0,
      },
    },headers:{...headers,'Origin':'https://'+home,'Referer':'https://$home/$sid/$sub',
        'Content-Type':'text/plain;charset=UTF-8'})
        .timeout(Duration(seconds:line<0?4:2));
    return _map(jsonDecode(reply));
  }

  Map<String,String> get _mediaHeaders=>{...headers,'Origin':'https://'+home};

  static ({int width,int height})? _size(Object? width,Object? height) {
    final w=_number(width),h=_number(height);
    return w>0 && h>0 && w<=16384 && h<=16384?(width:w,height:h):null;
  }

  _YyFeed _readFeed(Json body,int requested,DateTime issued) {
    final streams=<String,({String gear,int rate,({int width,int height})? size})>{};
    final ambiguous=<String>{};
    final tiers=<String,({int rate,String name})>{};
    final digits=RegExp(r'^\d{1,8}$');
    for (final entry in _rows(_map(body['channel_stream_info'])['streams']).take(96)) {
      final key=_str(entry['stream_key']);
      if (key.isEmpty || key.length>256 || ambiguous.contains(key)) continue;
      final raw=entry['json'];
      final row=raw is String?_map(_jsonAt(raw,0)):_map(raw);
      final info=_map(row['gear_info']);
      final gear=_str(info['gear']),name=_hostName(info['name'],'');
      if (!digits.hasMatch(gear)) continue;
      if (streams[key]!=null && streams[key]!.gear!=gear) {
        streams.remove(key);
        ambiguous.add(key);
        continue;
      }
      final rate=_number(row['rate']);
      streams[key]=(gear:gear,rate:rate,size:_size(row['width'],row['height']));
      if (name.isNotEmpty) tiers.putIfAbsent(gear,()=>(rate:rate,name:name));
    }
    final offered=streams.values.map((s)=>s.gear).toSet();
    final codes=tiers.keys.where(offered.contains).toList()..sort((a,b) {
      final rank=tiers[b]!.rate.compareTo(tiers[a]!.rate);
      return rank==0?a.compareTo(b):rank;
    });
    final labels=<String,String>{};
    for (final gear in codes) {
      final name=tiers[gear]!.name;
      final duplicate=codes.any((k)=>k!=gear && tiers[k]!.name==name);
      labels[gear]=duplicate?name+' · '+gear:name;
    }

    final delivery=_map(body['avp_info_res']);
    final addresses=_map(delivery['stream_line_addr']);
    final candidates=<({String key,Uri url,String gear,int? seq})>[];
    for (final entry in addresses.entries.take(32)) {
      if (ambiguous.contains(entry.key)) continue;
      final item=_map(entry.value);
      final uri=_webUrl(_map(item['cdn_info'])['url']);
      if (uri==null || uri.userInfo.isNotEmpty || uri.hasFragment) continue;
      final seq=_str(item['line_seq']);
      candidates.add((key:entry.key,url:uri,gear:streams[entry.key]?.gear??'',
          seq:digits.hasMatch(seq)?int.parse(seq):null));
    }
    // A requested gear can be substituted. Only the address-to-stream
    // join identifies the result. An unlabelled address must not eclipse
    // a later confirmed gear or get attached to it as an alternate CDN.
    final target=requested.toString();
    final confirmed=candidates.where((e)=>e.gear.isNotEmpty);
    final selected=confirmed.any((e)=>e.gear==target)?target:confirmed.firstOrNull?.gear??'';
    final served=<int>{},extra=<int>{};
    final seen=<Uri>{};
    final lines=<Line>[];
    for (final candidate in candidates) {
      if (candidate.gear!=selected) continue;
      final uri=candidate.url,seq=candidate.seq;
      if (seen.contains(uri) || seq!=null && served.contains(seq)) continue;
      seen.add(uri);
      if (seq!=null) served.add(seq);
      final meta=streams[candidate.key];
      final rate=meta?.rate??0;
      final type=uri.path.toLowerCase().endsWith('.m3u8')?'hls':'flv';
      lines.add(Line(uri,headers:_mediaHeaders,
          validity:_MediaDeadlines.of('yy',uri,format:type,issued:issued),
          quality:labels[selected]??'自动',qualityId:selected.isEmpty?null:selected,
          declaredSize:meta?.size,declaredBitrate:rate>0 && rate<=1000000?rate*1000:null,
          routeId:seq?.toString(),formatId:type,label:type));
      if (selected.isEmpty) continue;
      final group=_map(_map(delivery['stream_line_list'])[candidate.key]);
      for (final value in _rows(group['line_infos']).take(32)) {
        final option=_str(value['line_seq']);
        if (digits.hasMatch(option)) extra.add(int.parse(option));
      }
    }
    extra.removeAll(served);
    return (labels:labels,applied:selected,lines:lines,extra:extra);
  }

  Future<StreamInfo?> _desktop(Room room,(String,String) channel,String level,String route) async {
    final requested=int.tryParse(level)??(level==_mobile+'4000'?2:1);
    final selected=int.tryParse(route)??-1;
    void check() {
      if (_forBroadcast(room)!=channel) {
        throw const Failure(Problem.cancelled,'YY 频道已切换，请刷新房间');
      }
    }
    Future<_YyFeed> resolveFeed(int gear,int seq) async {
      check();
      final issued=DateTime.now().toUtc();
      final data=await _streams(channel,gear,seq);
      check();
      return _readFeed(data,gear,issued);
    }
    _YyFeed? candidate;
    // A previous sequence number can disappear at renewal. Ask the
    // dispatcher's current primary once before switching transports.
    if (selected>=0) {
      try {
        final preferred=await resolveFeed(requested,selected);
        if (preferred.lines.isNotEmpty && preferred.applied==requested.toString()) candidate=preferred;
      } on Failure catch (e) {
        if (!_canTryAnother(e)) rethrow;
      } on Exception {
        // No usable response for the saved route.
      }
    }
    final answer=candidate??await resolveFeed(requested,-1);
    if (answer.lines.isEmpty) return null;
    final current=int.tryParse(answer.applied);
    if (current!=null && answer.extra.isNotEmpty) {
      final queue=answer.extra.toList();
      final collected=List<List<Line>?>.filled(queue.length,null);
      var cursor=0;
      final clock=Stopwatch()..start();
      Future<void> worker() async {
        while (cursor<queue.length && clock.elapsedMilliseconds<2600) {
          final slot=cursor++;
          try {
            final reply=await resolveFeed(current,queue[slot]);
            if (reply.applied==answer.applied) collected[slot]=reply.lines;
          } on Failure catch (e) {
            if (e.kind==Problem.cancelled) rethrow;
            if (!_canTryAnother(e)) return;
          } on Exception {
            // An optional CDN failure does not invalidate the primary.
          }
        }
      }
      await Future.wait([for(var i=0;i<min(3,queue.length);i++) worker()]);
      final links={for(final line in answer.lines) line.uri};
      final tags={for(final line in answer.lines) if(line.routeId!=null) line.routeId!};
      for (final batch in collected.nonNulls) {
        for (final line in batch) {
          if (links.contains(line.uri) || line.routeId!=null && tags.contains(line.routeId)) continue;
          links.add(line.uri);
          if (line.routeId!=null) tags.add(line.routeId!);
          answer.lines.add(line);
        }
      }
    }
    final slot=answer.lines.indexWhere((line)=>line.routeId==route);
    if (slot>0) answer.lines.insert(0,answer.lines.removeAt(slot));
    return StreamInfo(room,answer.lines,levels:answer.labels,currentLevel:answer.applied,
        currentRoute:answer.lines.first.routeId??'');
  }

  static bool _canTryAnother(Failure e)=>!const {
    Problem.cancelled,Problem.offline,Problem.throttled,Problem.login,
  }.contains(e.kind) && !const {401,403,451}.contains(e.httpStatus);

  Future<StreamInfo?> _handset(Room room,(String,String) channel,String level) async {
    final (sid,sub)=channel;
    Future<({String key,String code,Line line})?> load(String rate) async {
      try {
        // A missing value and an explicit empty callback are distinct here.
        final source=Uri.parse('https://interface.yy.com/hls/new/get/$sid/$sub/$rate?source=wapyy&callback=');
        final text=await http.read(source,headers:{
          'User-Agent':'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/144.0 Mobile Safari/537.36',
          'Referer':'https://wap.yy.com/mobileweb/$sid/$sub','Origin':'https://wap.yy.com',
        },maxBytes:262144).timeout(const Duration(seconds:4));
        final raw=_map(_jsonAt(text,text.indexOf('{')));
        if (_str(raw['code'])!='0') return null;
        final uri=_webUrl(raw['hls']);
        if (uri==null || uri.hasFragment || uri.userInfo.isNotEmpty) return null;
        final size=_size(raw['width'],raw['height']);
        final w=size?.width??0,h=size?.height??0;
        final edge=min(w,h);
        final key=_firstLabel([raw['video'],if (edge>0) '$w/$h',uri.toString()]);
        final name=(rate=='4000'?'高清':'流畅')+(edge>0?' · '+edge.toString()+'P':'');
        return (key:key,code:_mobile+rate,line:Line(uri,quality:name,qualityId:_mobile+rate,
            label:'hls',formatId:'hls',declaredSize:size,headers:_mediaHeaders));
      } on Failure catch (e) {
        if (!_canTryAnother(e)) rethrow;
        return null;
      } on Exception {
        return null;
      }
    }
    final result=await Future.wait(['4000','1200'].map(load));
    if (_forBroadcast(room)!=channel) {
      throw const Failure(Problem.cancelled,'YY 频道已切换，请刷新房间');
    }
    final byLevel=<String,Line>{};
    final seen=<String>{},urls=<Uri>{};
    for (final entry in result.nonNulls) {
      if (seen.contains(entry.key) || urls.contains(entry.line.uri)) continue;
      seen.add(entry.key);
      urls.add(entry.line.uri);
      byLevel[entry.code]=entry.line;
    }
    if (byLevel.isEmpty) return null;
    final preferred=level=='1'?_mobile+'1200':level;
    final selected=byLevel.containsKey(preferred)?preferred:byLevel.keys.first;
    final version=_profileVersion;
    return StreamInfo.renditions(room,{for (final e in byLevel.entries) e.key:[e.value]},selected,
        current:()=>_profileVersion==version && _forBroadcast(room)==channel);
  }

  Future<StreamInfo> _address(Room room,(String,String) channel,String level,String route) async {
    final mobileFirst=level.startsWith(_mobile) || level.isEmpty && !_desktopFirst;
    Object? last;
    for (final mobile in [mobileFirst,!mobileFirst]) {
      try {
        final result=mobile?await _handset(room,channel,level):
            await _desktop(room,channel,level,route);
        if (result!=null) return result;
      } on Failure catch (e) {
        if (!_canTryAnother(e)) rethrow;
        last=e;
      } on Exception catch (e) {
        last=e;
      }
    }
    if (last is Failure && last.kind==Problem.transport) throw last;
    throw const Failure(Problem.unavailable,'YY 当前没有可播放的线路');
  }
}
