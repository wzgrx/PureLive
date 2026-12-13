part of 'astra_adapters.dart';

/// No platform can choose another platform's credentials or destination.
final class SignInSite {
  const SignInSite(this.id,this.title,this.url,this.hosts);
  final String id,title,url;
  final Set<String> hosts;
  Uri get page => Uri.parse(url);
  bool accepts(Uri endpoint) => endpoint.scheme == 'https' && endpoint.userInfo.isEmpty &&
      !endpoint.hasFragment && endpoint.port == 443 && hosts.contains(endpoint.host);
  static const supported = [
    SignInSite('bilibili','哔哩哔哩','https://passport.bilibili.com/login',
      {'api.bilibili.com','api.live.bilibili.com','live.bilibili.com'}),
    SignInSite('douyu','斗鱼','https://www.douyu.com/',{'www.douyu.com','m.douyu.com','v.douyu.com'}),
    SignInSite('huya','虎牙','https://www.huya.com/',{'www.huya.com','m.huya.com','mp.huya.com','liveapi.huya.com'}),
    SignInSite('douyin','抖音','https://live.douyin.com/',{'live.douyin.com','www.douyin.com'}),
    SignInSite('kuaishou','快手','https://live.kuaishou.com/',{'live.kuaishou.com'}),
    SignInSite('twitch','Twitch','https://www.twitch.tv/',{'gql.twitch.tv'}),
    SignInSite('yy','YY','https://www.yy.com/',{'www.yy.com'}),
    SignInSite('soop','SOOP','https://www.sooplive.com/',
      {'live.sooplive.com','play.sooplive.com','chapi.sooplive.com','www.sooplive.com','myapi.sooplive.com'}),
    SignInSite('xiaohongshu','小红书','https://www.xiaohongshu.com/',
      {'www.xiaohongshu.com','live-room.xiaohongshu.com'}),
  ];

  static SignInSite get(String name) => supported.firstWhere((item) => item.id == name);
}

class AccountInfo {
  const AccountInfo(this.id,this.title,this.updated,{required this.confirmed,required this.renewable,
    this.note=''});
  final String note;
  String get display=>note.isEmpty?title:note;
  String? uidFor(String site)=>site=='bilibili' && confirmed &&
      RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id)?id:null;
  AccountInfo metadata({DateTime? saved,String? label})=>AccountInfo(id,title,saved??updated,
      confirmed:confirmed,renewable:renewable,note:label??note);
  final String id,title;
  final DateTime updated;
  final bool confirmed,renewable;
}

class _Profile {
  const _Profile(this.info,this.cookies,this.renewal,this.device);
  final AccountInfo info;
  _Profile withInfo(AccountInfo value)=>_Profile(value,cookies,renewal,device);

  // A local label belongs to one saved profile, never to the platform.
  // No separate plaintext matching key is needed in shared preferences.
  bool sameLogin(_Profile previous)=>info.id==previous.info.id &&
      cookies.length==previous.cookies.length &&
      cookies.entries.every((e)=>previous.cookies[e.key]==e.value);
  final Map<String,String> cookies;
  final String renewal,device;
  Json encode() => {
    'id':info.id,'title':info.title,'updated':info.updated.millisecondsSinceEpoch,
    if (info.note.isNotEmpty) 'note':info.note,
    'confirmed':info.confirmed,'cookies':cookies,
    if (renewal.isNotEmpty) 'renewal':renewal,if (device.isNotEmpty) 'device':device,
  };
  factory _Profile.decode(Json data) {
    final a = data['renewal'] as String? ?? '', d = data['device'] as String? ?? '';
    final values = Map<String,String>.from(data['cookies'] as Map);
    final info = AccountInfo(data['id'] as String,data['title'] as String,
      DateTime.fromMillisecondsSinceEpoch(data['updated'] as int),
      confirmed:data['confirmed'] == true,renewable:a.isNotEmpty && d.isNotEmpty,
      note:data['note'] is String ? data['note'] as String : '');
    return _Profile(info,values,a,d);
  }
}

class _Accounts {
  const _Accounts(this.selected,this.profiles);
  final String? selected;
  final List<_Profile> profiles;
  _Profile? get current => profiles.where((item) => item.info.id == selected).firstOrNull;
}

class AccountBook {
  AccountBook(this._vault,this._forceRenew,{WebTransport? web}):_web=web??WebTransport();
  final WebTransport _web;
  final bool Function() _forceRenew;
  final SealedStore _vault;
  final _cache = <String,Future<_Accounts>>{};
  final _pending = <String,Future<void>>{};
  final _errors = <String,DateTime>{};
  final _revision = <String,int>{};
  final _clients = <String,_SignedSite>{};

  Transport forSite(String key) => _clients.putIfAbsent(key,() => _SignedSite(this,SignInSite.get(key)));
  int revision(String id) => _revision[id] ?? 0;
  String _binding(String site) => 'account/1/' + SignInSite.get(site).id;
  bool unreadable(String site) => _errors.containsKey(site);
  void retry(String site) {
    if (_errors.remove(site) != null) _cache.remove(site);
  }

  Future<_Accounts> _load(String site) async {
    try {
      final source = await _vault.read(_binding(site));
      if (source == null) return const _Accounts(null,[]);
      final raw = jsonDecode(source) as Json;
      if (raw['version'] != 1 || raw['site'] != site) throw const FormatException();
      final items = [for (final p in raw['profiles'] as List) _Profile.decode(p as Json)];
      final states = _Accounts(raw['selected'] as String?,List.unmodifiable(items));
      if (states.selected != null && states.current == null) throw const FormatException();
      return states;
    } catch (_) {
      _errors[site] = DateTime.now();
      throw const Failure(Problem.unavailable,'本机登录资料暂时不可读，原记录仍保留');
    }
  }
  Future<_Accounts> _snapshot(String site) {
    final error = _errors[site];
    if (error != null && DateTime.now().difference(error) >= const Duration(seconds:30)) retry(site);
    return _cache[site] ??= _load(site);
  }

  Future<({String? selected,List<AccountInfo> items})> list(String site) async {
    await _pending[site];
    final state = await _snapshot(site);
    return (selected:state.selected,items:[for (final p in state.profiles) p.info]);
  }

  Future<_Profile?> _active(String site) async {
    try {
      await _pending[site];
      return (await _snapshot(site)).current;
    } on Failure {
      // Leave the encrypted row intact. A public request may continue.
      return null;
    }
  }

  Future<void> _mutate(String site,_Accounts Function(_Accounts) apply) {
    final previous = _pending[site] ?? Future<void>.value();
    final work = previous.then<void>((_) async {
      final before = await _snapshot(site);
      final after = apply(before);
      if (identical(before,after)) return;
      if (after.profiles.isEmpty) {
        _vault.remove(_binding(site));
      } else {
        await _vault.put(_binding(site),jsonEncode({
          'version':1,'site':site,'selected':after.selected,
          'profiles':[for (final p in after.profiles) p.encode()],
        }));
      }
      _revision[site] = revision(site)+1;
      _errors.remove(site);
      _cache[site] = Future.value(after);
    });
    _pending[site] = work.then<void>((_) {},onError:(Object _) {});
    return work;
  }

  Future<void> labelRedAccount(AccountInfo expected,String input) => _mutate('xiaohongshu',(old) {
    final profile=old.current;
    if (profile==null || !identical(profile.info,expected)) {
      throw const Failure(Problem.cancelled,'当前账号已变化，请重新查看');
    }
    final value=input.trim();
    if (value.runes.length>40 || RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]').hasMatch(value)) {
      throw const Failure(Problem.malformed,'备注限 40 字，请去掉换行和控制字符');
    }
    if (profile.info.note==value) return old;
    return _Accounts(old.selected,[for(final p in old.profiles)
      if (identical(p,profile)) p.withInfo(p.info.metadata(label:value)) else p]);
  });

  Future<void> select(String site,String key) => _mutate(site,(old) {
    if (!old.profiles.any((p) => p.info.id == key)) throw const Failure(Problem.unavailable,'此账号已移除');
    return _Accounts(key,old.profiles);
  });

  Future<void> forget(String site,String key) => _mutate(site,(old) =>
    _Accounts(old.selected == key ? null : old.selected,old.profiles.where((p) => p.info.id != key).toList()));

  Future<void> _save(String site,_Profile next,int at) => _mutate(site,(old) {
    if (at != revision(site)) throw const Failure(Problem.cancelled,'账号已变化，请重新打开此页面');
    final previous=old.profiles.where((p)=>p.info.id==next.info.id).firstOrNull;
    var saved=next;
    if ((site=='douyu' || site=='xiaohongshu') && previous!=null && next.sameLogin(previous)) {
      saved=next.withInfo(next.info.metadata(saved:previous.info.updated,label:previous.info.note));
    }
    final rows = [saved,if (site == 'bilibili') ...old.profiles.where((p) => p.info.id != next.info.id)];
    if (rows.length > 12) throw const Failure(Problem.unavailable,'请先移除不再使用的哔哩哔哩账号');
    return _Accounts(next.info.id,rows);
  });
  static String cookieHeader(Map<String,String> cookies) =>
      cookies.entries.map((e) => e.key + '=' + e.value).join('; ');

  static Map<String,String> parse(String raw) {
    if (raw.length > 32768 || raw.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      throw const Failure(Problem.malformed,'请输入一行登录资料');
    }
    final result = <String,String>{};
    for (final entry in raw.replaceFirst(RegExp(r'^\s*cookie\s*:\s*',caseSensitive:false),'').split(';')) {
      if (entry.trim().isEmpty) continue;
      final cut = entry.indexOf('=');
      if (cut <= 0) throw const Failure(Problem.malformed,'请输入完整的 Cookie 名值对');
      final name = entry.substring(0,cut).trim(),value = entry.substring(cut+1).trim();
      if (!RegExp(r'^[a-zA-Z0-9_!#$%&*+.^|~-]{1,100}$').hasMatch(name) ||
          !RegExp(r'^[\x21-\x7e]*$').hasMatch(value) || value.length > 16384) {
        throw const Failure(Problem.malformed,'登录资料的名称或内容格式有误');
      }
      if (value.isNotEmpty) result[name] = value;
    }
    if (result.isEmpty || result.length > 180) throw const Failure(Problem.malformed,'登录资料为空或条目过多');
    return result;
  }

  static Future<({String body,List<Cookie> cookies})> _request(Uri endpoint,{String? cookie,String? origin}) async {
    final http = HttpClient()..connectionTimeout=const Duration(seconds:9);
    try {
      final req = await http.getUrl(endpoint);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader,'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/146.0.0.0 Safari/537.36');
      if (cookie != null) req.headers.set(HttpHeaders.cookieHeader,cookie);
      if (origin != null) {
        req.headers.set('Origin',origin);
        req.headers.set(HttpHeaders.refererHeader,origin + '/');
      }
      final reply = await req.close().timeout(const Duration(seconds:12));
      if (reply.statusCode == 401 || reply.statusCode == 403) {
        throw const Failure(Problem.login,'平台未确认登录状态，请重新登录');
      }
      if (reply.statusCode != 200) throw const Failure(Problem.unavailable,'平台暂时未返回账号状态');
      final output = _LimitedBytes(4194304);
      await for (final data in reply.timeout(const Duration(seconds:8))) { output.add(data); }
      return (body:utf8.decode(output.buffer.takeBytes(),allowMalformed:true),cookies:reply.cookies);
    } on Failure { rethrow; }
    catch (_) { throw const Failure(Problem.transport,'连接登录服务失败，已保留本机记录'); }
    finally { http.close(force:true); }
  }

  static Json _object(String raw) {
    try {
      final data = jsonDecode(raw);
      if (data is Json) return data;
    } catch (_) {}
    throw const Failure(Problem.malformed,'平台没有返回可识别的登录信息');
  }

  static const _douyuTokens = ['acf_jwt_token','acf_auth','dy_auth'];
  static DateTime? _expires(Map<String,String> cookies) {
    final token = _douyuTokens.map((key) => cookies[key]).whereType<String>().firstOrNull;
    if (token == null) return null;
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final data = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))));
      final exp = int.tryParse(data['exp'].toString());
      if (exp != null && exp > 0 && exp < 8640000000000) {
        return DateTime.fromMillisecondsSinceEpoch(exp*1000);
      }
    } catch (_) {}
    return null;
  }

  Future<AccountInfo> submit(String id,String cookie,{String renewal = '',String device = '',int? revisionAt,
      bool Function()? current}) async {
    final site = SignInSite.get(id);
    final stamp = revisionAt ?? revision(id);
    final fields = parse(cookie.trim());
    final now = DateTime.now();
    var name = site.title + '账号',key = 'main',verified = false;
    bool oneOf(Iterable<String> keys) => keys.any((k) => fields[k]?.isNotEmpty == true);
    const missing = Failure(Problem.login,'未检测到有效的登录字段，请在平台登录后再试');
    if (id == 'douyu') {
      renewal = renewal.trim().isEmpty ? fields.remove('LTP0') ?? '' : renewal.trim();
      fields.remove('LTP0');
      device = device.trim().isEmpty ? fields['dy_did'] ?? fields['acf_did'] ?? '' : device.trim();
      if (device.isNotEmpty && !RegExp(r'^[a-zA-Z0-9_-]{6,128}$').hasMatch(device)) {
        throw const Failure(Problem.malformed,'设备标识格式有误');
      }
      if (renewal.isNotEmpty && (device.isEmpty || !RegExp(r'^[^\s;\x00-\x1f\x7f]{1,8192}$').hasMatch(renewal))) {
        throw const Failure(Problem.malformed,'续期信息和设备标识需要来自同一次登录');
      }
      if (!oneOf(_douyuTokens)) throw missing;
      final end = _expires(fields);
      if (end != null && !end.isAfter(now)) throw const Failure(Problem.login,'此登录资料已过期');
      if (device.isNotEmpty) fields.addAll({'dy_did':device,'acf_did':device});
    } else {
      renewal = '';
      device = '';
    }
    final endpoint = switch (id) {
      'bilibili' => Uri.https('api.bilibili.com','/x/member/web/account'),
      'douyin' => Uri.https('live.douyin.com','/webcast/user/me/',{'aid':'6383'}),
      'soop' => Uri.https('myapi.sooplive.com','/api/favorite'),
      _ => null,
    };
    if (endpoint != null) {
      if (id == 'bilibili' && !oneOf(['SESSDATA']) ||
          id == 'soop' && !oneOf(['AuthTicket','UserTicket','PdboxTicket'])) throw missing;
      final answer = await _request(endpoint,cookie:cookieHeader(fields),origin:site.page.origin);
      final result = _object(answer.body);
      final data = result['data'];
      if (id == 'soop') {
        if (data is! List || !const {0,1,null,'0','1'}.contains(result['code'])) throw missing;
      } else {
        if (data is! Json) throw missing;
        final title = data[id == 'bilibili' ? 'uname' : 'nickname'];
        if (title is! String || title.trim().isEmpty || title.length > 256) throw missing;
        name = title.trim();
        if (id == 'bilibili') {
          key = data['mid'].toString();
          if (result['code'] != 0 || !RegExp(r'^[1-9]\d{0,18}$').hasMatch(key)) throw missing;
        } else if (result['status_code'] != 0) { throw missing; }
      }
      verified = true;
    } else if (id == 'huya' && !oneOf(['yyuid']) ||
               id == 'twitch' && !oneOf(['auth-token']) ||
               id == 'kuaishou' && !oneOf(['kuaishou.live.web_st','kuaishou.server.web_st','userId','kuaishou.live.user_st']) ||
               id == 'xiaohongshu' && !oneOf(['web_session']) ||
               id == 'yy' && !oneOf(['yyuid','udb_uid','udb_l','username','yylive_web_token'])) {
      throw missing;
    }
    if (current != null && !current()) throw const Failure(Problem.cancelled,'已取消登录');
    final info = AccountInfo(key,name,now,confirmed:verified,renewable:renewal.isNotEmpty && device.isNotEmpty);
    await _save(id,_Profile(info,Map.unmodifiable(fields),renewal,device),stamp);
    final state=await _snapshot(id);
    if (revision(id)!=stamp+1 || state.current?.info.id!=key) {
      throw const Failure(Problem.cancelled,'账号已变化，请重新查看');
    }
    return state.current!.info;
  }

  Future<AccountInfo> check(String site) async {
    final at = revision(site);
    final profile = await _active(site);
    if (profile == null) throw const Failure(Problem.login,'当前没有可核对的账号');
    if (!profile.info.confirmed) {
      if (site == 'douyu' && _expires(profile.cookies)?.isBefore(DateTime.now()) == true) {
        throw const Failure(Problem.login,'登录已过期，请续期或重新登录');
      }
      return profile.info;
    }
    return submit(site,cookieHeader(profile.cookies),revisionAt:at);
  }

  Future<void>? _renewing;
  DateTime? _recent;
  Future<void> renew({bool automatic = false}) async {
    final pending = _renewing;
    if (pending != null) return pending;
    final task = _refreshDouyu(automatic);
    _renewing = task;
    try { await task; } finally { _renewing = null; }
  }
  Future<void> _refreshDouyu(bool automatic) async {
    final revisionAt = revision('douyu');
    final profile = await _active('douyu');
    if (profile == null || !profile.info.renewable) {
      if (automatic) return;
      throw const Failure(Problem.login,'缺少续期信息，请重新登录斗鱼');
    }
    final now = DateTime.now();
    if (automatic) {
      if (_recent != null && now.difference(_recent!) < const Duration(minutes:5)) return;
      final expires = _expires(profile.cookies) ?? profile.info.updated.add(const Duration(days:7));
      if (!_forceRenew() && now.isBefore(expires.subtract(const Duration(days:1)))) return;
    }
    _recent = now;
    final instant = now.millisecondsSinceEpoch.toString();
    final reply = await _request(Uri.https('passport.douyu.com','/lapi/passport/iframe/safeAuth',{
      'client_id':'1','t':instant,'_':instant,'callback':'axiosJsonpCallback',
    }),cookie:cookieHeader({'dy_did':profile.device,'LTP0':profile.renewal}),origin:'https://www.douyu.com');
    final updated = {...profile.cookies};
    bool changed = false;
    String renewal = profile.renewal;
    for (final part in reply.cookies) {
      if (part.maxAge == 0 || part.expires?.isBefore(now) == true || part.value.isEmpty) {
        updated.remove(part.name);
        continue;
      }
      if (part.name == 'LTP0') {
        renewal = part.value;
      } else {
        if (_douyuTokens.contains(part.name) && updated[part.name] != part.value) changed = true;
        updated[part.name] = part.value;
      }
    }
    if (!changed) throw const Failure(Problem.unavailable,'斗鱼未返回新的登录状态，已保留上一次记录');
    await submit('douyu',cookieHeader(updated),device:profile.device,renewal:renewal,revisionAt:revisionAt);
  }

  Future<BiliLoginCode> beginBili() async {
    final stamp = revision('bilibili');
    final reply = await _request(Uri.https('passport.bilibili.com','/x/passport-login/web/qrcode/generate'));
    final info = _object(reply.body);
    final data = info['data'];
    const invalid = Failure(Problem.unavailable,'暂未获取有效二维码');
    if (info['code'] != 0 || data is! Json) throw invalid;
    final target = Uri.tryParse(data['url']?.toString() ?? '');
    final id = data['qrcode_key'];
    if (id is! String || id.isEmpty || id.length > 512 || target == null || target.scheme != 'https' ||
        target.userInfo.isNotEmpty || !target.host.endsWith('.bilibili.com') || target.port != 443 ||
        target.toString().length > 2048) throw invalid;
    return BiliLoginCode._(id,target,stamp);
  }

  Future<ScanStep> scanBili(BiliLoginCode code,bool Function() current) async {
    if (code.expired || !current()) return ScanStep.expired;
    final reply = await _request(Uri.https('passport.bilibili.com','/x/passport-login/web/qrcode/poll',
        {'qrcode_key':code._id}));
    if (code.expired || !current()) return ScanStep.expired;
    final info = _object(reply.body);
    final data = info['data'];
    if (info['code'] == 0 && data is Json) {
      switch (data['code']) {
        case 86101: return ScanStep.waiting;
        case 86090: return ScanStep.confirm;
        case 86038: return ScanStep.expired;
        case 0:
          final cookies = {for (final c in reply.cookies) if (c.value.isNotEmpty) c.name:c.value};
          await submit('bilibili',cookieHeader(cookies),current:current,revisionAt:code._revision);
          return ScanStep.done;
      }
    }
    throw const Failure(Problem.unavailable,'未能确认扫码状态');
  }
}

enum ScanStep { waiting,confirm,expired,done }

final class BiliLoginCode {
  BiliLoginCode._(this._id,this.url,this._revision);
  final String _id;
  final int _revision;
  final Uri url;
  final _since = Stopwatch()..start();
  bool get expired => _since.elapsed >= const Duration(seconds:180);
}

/// Auth headers exist for one trusted HTTPS API call only. They never become
/// part of Line, recorder requests, a redirected request or an HTTP trace.
class _SignedSite implements AccountContext,JsonPoster {
  _SignedSite(this.book,this.site);
  final AccountBook book;
  final SignInSite site;
  WebTransport get _public=>book._web;
  @override int get generation => book.revision(site.id);
  @override Transport get anonymous => _public;
  @override Future<String?> deviceId() async {
    if (site.id != 'douyu') return null;
    try { await book.renew(automatic:true); } on Failure { /* Preserve the current session. */ }
    return (await book._active(site.id))?.device;
  }
  @override Future<bool> hasLogin() async => await book._active(site.id) != null;

  Future<String> _send(Uri url,Map<String,String> headers,int maxBytes,{Json? json,Map<String,String>? form}) async {
    final at = generation;
    final signed = site.accepts(url) ? await book._active(site.id) : null;
    if (at != generation) throw const Failure(Problem.cancelled,'账号正在切换，请重试');
    final values = Map<String,String>.of(headers);
    if (signed != null) {
      values.removeWhere((key,_) => const {'cookie','authorization'}.contains(key.toLowerCase()));
      if (site.id == 'twitch') {
        values['Authorization'] = 'OAuth ' + signed.cookies['auth-token']!;
      } else {
        values['Cookie'] = AccountBook.cookieHeader(signed.cookies);
      }
    }
    final data = await _public.bytes(url,headers:values,payload:json,form:form,maxBytes:maxBytes,
      followRedirects:signed == null);
    if (at != generation) throw const Failure(Problem.cancelled,'账号已更改，请刷新房间');
    return utf8.decode(WebTransport.unpack(data,limit:maxBytes),allowMalformed:true);
  }
  @override
  Future<String> read(Uri url,{Map<String,String> headers=const {},Map<String,String>? form,int maxBytes=4194304}) =>
      _send(url,headers,maxBytes,form:form);
  @override
  Future<String> postJson(Uri url,Json body,{required Map<String,String> headers}) =>
      _send(url,headers,4194304,json:body);
}
