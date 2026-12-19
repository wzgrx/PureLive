part of 'astra_providers.dart';

/// Shared directory operations. A listing is never proof that a stream can
/// play, and polling a favorite must not start a media request.
abstract class _RegionalSite extends _DirectorySite implements AreaSource, HostSearch, VariantSource {
  _RegionalSite(super.http,super.id,super.title,super.home);

  @override
  Set<Capability> get capabilities=>{...super.capabilities,Capability.categories,Capability.chat};

  @override
  Future<List<Room>> search(String text,int page) async=>[
    for (final hit in await findHosts(text,page:page)) hit.room,
  ];

  void checkOwner(Room room,String owner) {
    if (room.id.source!=id || !valid(room.id.value)) {
      throw const Failure(Problem.malformed,'房间标识无效');
    }
    if (room.userId.isNotEmpty && owner.isNotEmpty && owner!=room.userId) {
      throw const Failure(Problem.unavailable,'房间对应的主播已变化，请重新确认');
    }
  }

  @override
  Future<StreamInfo> detail(Room room)=>variant(room,level:'',route:'',codec:'auto');

  @override
  Future<StreamInfo> variant(Room room,{required String level,required String route,required String codec}) async {
    checkOwner(room,'');
    final generation=_profileVersion;
    final result=await _resolveStreams(room,level,route);
    if (_profileVersion!=generation) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    return result;
  }

  Future<StreamInfo> _resolveStreams(Room room,String level,String route);

  StreamInfo _choose(Room current,List<Line> lines,String level,String route) {
    final generation=_profileVersion;
    final groups=<String,List<Line>>{};
    for (final row in lines) {
      final key=row.qualityId;
      if (key==null || key.isEmpty) continue;
      final group=groups.putIfAbsent(key,()=>[]);
      if (group.any((l)=>l.uri==row.uri && l.hlsPair?.video==row.hlsPair?.video &&
          l.hlsPair?.audio==row.hlsPair?.audio)) continue;
      if (row.routeId==route && route.isNotEmpty) {
        group.insert(0,row);
      } else {
        group.add(row);
      }
    }
    if (groups.isEmpty) throw const Failure(Problem.unavailable,'本场暂未返回可播放的公开线路');
    final chosen=groups.containsKey(level)?level:groups.keys.first;
    return StreamInfo.renditions(current,groups,chosen,current:()=>_profileVersion==generation);
  }

  // Keep external audio bound to the selected variant through the local relay.
  // A master which did not expose individual variants stays available as 自动.
  Future<StreamInfo> _adaptive(Room current,List<Line> masters,String level,String route,
      {required bool Function(String) trusted}) async {
    final lists=await Future.wait([
      for (final master in masters) _readRenditions(http,master,
        allowed:(v)=>v.scheme=='https' && (!v.hasPort || v.port==443) && trusted(v.host)),
    ]);
    final fixed=<(_HlsChoice,Line)>[];
    for (final (index,choices) in lists.indexed) {
      final master=masters[index];
      for (final choice in choices) {
        if (choice.audio || choice.height>10000 || choice.height==0 && choice.bps==0) continue;
        final name=choice.height==0?choice.rate:choice.height.toString()+'P'+
            (choice.fps>30?choice.fps.toString():'');
        final key=choice.height==0?'rate.'+choice.bps.toString():'size.'+name;
        fixed.add((choice,choice.line(master,site:id,name:name,key:key)));
      }
    }
    fixed.sort((a,b) {
      final order=b.$1.height.compareTo(a.$1.height);
      if (order!=0) return order;
      final rate=b.$1.fps.compareTo(a.$1.fps);
      if (rate!=0) return rate;
      final bits=b.$1.bps.compareTo(a.$1.bps);
      return bits!=0?bits:a.$2.label.compareTo(b.$2.label);
    });
    return _choose(current,[for (final pair in fixed) pair.$2,...masters],level,route);
  }

  // The public APIs use zone-less civil time. Reject overflow normalization
  // (such as February 31), then apply the provider's time zone explicitly.
  static DateTime? civilTime(Object? raw,{int utcHours=0}) {
    final m=RegExp(r'^(\d{4})-(\d\d)-(\d\d)[ T](\d\d):(\d\d):(\d\d)$').firstMatch(_str(raw));
    if (m==null) return null;
    final p=[for (var i=1;i<=6;i++) int.parse(m[i]!)];
    final d=DateTime.utc(p[0],p[1],p[2],p[3],p[4],p[5]);
    final parts=[d.year,d.month,d.day,d.hour,d.minute,d.second];
    if (d.year<2000 || p.indexed.any((v)=>v.$2!=parts[v.$1])) return null;
    final start=d.subtract(Duration(hours:utcHours));
    return start.isAfter(DateTime.now().add(const Duration(minutes:5)))?null:start.toLocal();
  }

  static String bio(Object? value) {
    if (value is! String || value.length>65536) return '';
    final raw=value.length<=8192?value:String.fromCharCodes(value.runes.take(4096));
    final text=_htmlChatText(raw.replaceAll(RegExp(r'<br\s*/?>',caseSensitive:false),'\n')).trim();
    return text.length<=1200?text:String.fromCharCodes(text.runes.take(1200));
  }

  static Uri? https(Object? value,bool Function(String) allowed) {
    if (value is! String || value.length>8192 || value.contains(RegExp(r'[\s\\\x00-\x1f]'))) return null;
    final url=Uri.tryParse(value);
    if (url==null || url.scheme!='https' || url.host.isEmpty || url.userInfo.isNotEmpty ||
        url.hasFragment || url.hasPort && url.port!=443 || !allowed(url.host.toLowerCase())) return null;
    return url;
  }

  static int? natural(Object? raw) {
    if (raw is! int && raw is! String) return null;
    final s=raw.toString().trim();
    if (!RegExp(r'^(?:0|[1-9]\d{0,18})$').hasMatch(s)) return null;
    return int.tryParse(s);
  }

  static List<T> slice<T>(List<T> values,int page,{int size=30}) {
    if (page<=0 || page>values.length) return [];
    return values.skip((page-1)*size).take(size).toList();
  }
}
