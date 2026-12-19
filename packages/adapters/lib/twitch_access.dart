part of 'astra_adapters.dart';

/// An optional public-client device grant. The pairing value is for
/// display on this device only. Never include it in a diagnostic or URL.
final class TwitchPairing {
  TwitchPairing._(this._app,this._device,this.code,this._life,this._step,this._version)
      :_next=_step;
  final String _app,_device,code;
  final int _life,_version;
  int _step,_next;
  final _time=Stopwatch()..start();
  bool _busy=false,_used=false;
  bool get expired=>_used || _time.elapsed.inSeconds>=_life;
  Duration get delay {
    final seconds=_next-_time.elapsed.inSeconds;
    return Duration(seconds:seconds<1?1:seconds);
  }
}

class _TwitchPair {
  const _TwitchPair(this.app,this.access,this.refresh,this.user);
  final String app,access,refresh,user;
  String encode()=>jsonEncode({'client_id':app,'access_token':access,'refresh_token':refresh,'user_id':user});
}

final class _TwitchIdentity implements TwitchChatReader {
  _TwitchIdentity(this.owner,this.login,this._pair,this.version,this.deadline);
  final TwitchReadAccess owner;
  final String login;
  final _TwitchPair _pair;
  final int version;
  final Duration deadline;
  bool get current=>version==owner._version && identical(this,owner._identity) &&
      owner._clock.elapsed<deadline;
  @override
  TwitchChatReader? identify(TextDuplex wire) {
    // A scheduled validation may finish during the WebSocket handshake.
    // Use its current lease only within the same authorized identity.
    final active=owner._identity;
    if (active==null || version!=active.version || !active.current ||
        active._pair.user!=_pair.user || wire is! _Connection || !wire.twitchIrc) return null;
    wire.sendText('PASS oauth:'+active._pair.access);
    wire.sendText('NICK '+active.login);
    return active;
  }
  @override
  bool refused() {
    if (version!=owner._version || owner._identity?._pair.access!=_pair.access) return false;
    owner._invalidate();
    return true;
  }
}

final class _TwitchDenied implements Exception {
  const _TwitchDenied({this.expired=false});
  final bool expired;
}

/// Authorization for chat has its own device-bound namespace. In particular
/// it is never derived from website cookies, exported with accounts, passed
/// to a public source, or used to send user-authored messages.
final class TwitchReadAccess implements TwitchChatAccess {
  TwitchReadAccess(this._vault,this._settings);
  final SealedStore _vault;
  final Library _settings;
  static const configuredApp=String.fromEnvironment('PURELIVE_TWITCH_CLIENT_ID');
  static const _purpose='chat/twitch/1';
  static const _scope='chat:read';
  static const _failed=Failure(Problem.unavailable,'Twitch 弹幕授权暂不可用');
  static const _expired=Failure(Problem.login,'授权码已失效，请重新获取');
  static const _cancelled=Failure(Problem.cancelled,'已取消登录');
  static final _appPattern=RegExp(r'^[A-Za-z0-9]{8,128}$');
  static final _userPattern=RegExp(r'^[1-9][0-9]{0,23}$');
  static final _opaque=RegExp(r'^[\x21-\x7e]{1,1024}$');
  static final _nickname=RegExp(r'^[a-z0-9_]{1,25}$');
  static bool validApp(String value)=>_appPattern.hasMatch(value);
  static final activation=Uri.https('www.twitch.tv','/activate');
  final _clock=Stopwatch()..start();
  final _events=StreamController<bool>.broadcast(sync:true);
  @override Stream<bool> get changes=>_events.stream;
  Timer? _timer;
  _TwitchIdentity? _identity;
  Future<_TwitchIdentity?>? _checking;
  bool _empty=false,_disposed=false,_interrupted=false;
  int _version=0;
  String? get login=>_identity?.current==true?_identity!.login:null;
  bool get saved=>_identity!=null || _vault._store._db.select(
      'SELECT 1 FROM device_secrets WHERE purpose=?',[_purpose]).isNotEmpty;
  void _check(int version) {
    if (_disposed || version!=_version) throw _cancelled;
  }

  // No cookies, URL parameters, third-party redirects or raw response
  // bodies in errors. Only the official identity service receives a grant.
  Future<({int status,Json data})> _request(String operation,
      {Map<String,String>? form,String? bearer}) async {
    final httpClient=IOClient(routed(_settings));
    try {
      final request=http.Request(form==null?'GET':'POST',Uri.https('id.twitch.tv','/oauth2/'+operation))
        ..followRedirects=false;
      if (form!=null) request.bodyFields=form;
      if (bearer!=null) request.headers['Authorization']='OAuth '+bearer;
      final result=await httpClient.send(request).timeout(const Duration(seconds:10));
      if (!const {200,400,401,403,429}.contains(result.statusCode)) throw _failed;
      final input=_LimitedBytes(65536);
      await result.stream.forEach(input.add).timeout(const Duration(seconds:8));
      if (operation=='revoke' && result.statusCode==200) return (status:200,data:<String,Object?>{});
      final data=jsonDecode(utf8.decode(input.buffer.takeBytes()));
      if (data is! Json) throw _failed;
      return (status:result.statusCode,data:data);
    } catch (_) {
      throw _failed;
    } finally {
      httpClient.close();
    }
  }

  static String _field(Json obj,String key,RegExp pattern) {
    final value=obj[key];
    if (value is! String || !pattern.hasMatch(value)) throw _failed;
    return value;
  }

  Future<TwitchPairing> begin(String clientId) async {
    final version=_version;
    final app=clientId.trim();
    if (!validApp(app) || configuredApp.isNotEmpty && app!=configuredApp) {
      throw const Failure(Problem.malformed,'请检查 Twitch 应用 ID');
    }
    final reply=await _request('device',form:{'client_id':app,'scopes':_scope});
    _check(version);
    if (reply.status==400) throw const Failure(Problem.malformed,'请检查 Twitch 应用 ID');
    if (reply.status!=200) throw _failed;
    final data=reply.data;
    final seconds=data['expires_in'],step=data['interval']??5;
    if (seconds is! int || seconds<1 || seconds>86400 || step is! int || step<1 || step>seconds) throw _failed;
    return TwitchPairing._(app,_field(data,'device_code',_opaque),
      _field(data,'user_code',RegExp(r'^[A-Za-z0-9-]{4,20}$')),seconds,step,version);
  }

  Future<bool> poll(TwitchPairing pairing,bool Function() current) async {
    void live() {
      _check(pairing._version);
      if (!current()) throw _cancelled;
      if (pairing.expired) throw _expired;
    }
    live();
    if (pairing._busy || pairing._time.elapsed.inSeconds<pairing._next) return false;
    pairing._busy=true;
    try {
      final result=await _request('token',form:{
        'client_id':pairing._app,'scopes':_scope,'device_code':pairing._device,
        'grant_type':'urn:ietf:params:oauth:grant-type:device_code',
      });
      live();
      final reason=result.data['message']??result.data['error'];
      if (result.status==429 || reason=='slow_down') {
        pairing._step+=5;
        return false;
      }
      if (result.status==400 && reason=='authorization_pending') return false;
      if (reason=='access_denied' || result.status==403) throw _cancelled;
      if (result.status!=200) throw _expired;
      final pair=_TwitchPair(pairing._app,_field(result.data,'access_token',_opaque),
          _field(result.data,'refresh_token',_opaque),'');
      final verified=await _validate(pair);
      live();
      await _save(verified,pairing._version,live,notify:true);
      pairing._used=true;
      return true;
    } on _TwitchDenied {
      throw _expired;
    } finally {
      pairing._busy=false;
      pairing._next=pairing._time.elapsed.inSeconds+pairing._step;
    }
  }

  Future<(_TwitchPair,String,int)> _validate(_TwitchPair pair) async {
    final result=await _request('validate',bearer:pair.access);
    if (result.status==401) throw const _TwitchDenied(expired:true);
    if (result.status!=200) throw _failed;
    final data=result.data;
    final scopes=data['scopes'],life=data['expires_in'];
    final user=_field(data,'user_id',_userPattern);
    if (data['client_id']!=pair.app || pair.user.isNotEmpty && pair.user!=user ||
        scopes is! List || !scopes.contains(_scope) || life is! int || life<1) throw const _TwitchDenied();
    final login=_field(data,'login',_nickname);
    return (_TwitchPair(pair.app,pair.access,pair.refresh,user),login,life);
  }

  void _install((_TwitchPair,String,int) result,int version,{required bool notify}) {
    _check(version);
    _timer?.cancel();
    if (notify) { _version++; _checking=null; }
    final recovering=_interrupted;
    _empty=false;
    _interrupted=false;
    final life=result.$3;
    final usable=Duration(seconds:life>3600?3600:life);
    _identity=_TwitchIdentity(this,result.$2,result.$1,_version,_clock.elapsed+usable);
    final seconds=life>3450?3300:life>180?life-120:life;
    _timer=Timer(Duration(seconds:seconds),()=>unawaited(resume()));
    if (notify || recovering) _events.add(false);
  }

  Future<void> _save((_TwitchPair,String,int) result,int version,void Function() guard,
      {required bool notify}) async {
    guard();
    // The final guard runs in the same DB transaction as the write. A
    // cancelled pairing or a sign-out during encryption rolls it back.
    await _vault.put(_purpose,result.$1.encode(),persist:guard);
    _install(result,version,notify:notify);
  }

  Future<_TwitchIdentity?> _restore(int version) async {
    _check(version);
    final raw=await _vault.read(_purpose);
    _check(version);
    if (raw==null) { _empty=true; return null; }
    final data=jsonDecode(raw);
    if (data is! Json) throw _failed;
    final original=_TwitchPair(_field(data,'client_id',_appPattern),
        _field(data,'access_token',_opaque),_field(data,'refresh_token',_opaque),
        _field(data,'user_id',_userPattern));
    if (configuredApp.isNotEmpty && original.app!=configuredApp) throw _failed;
    try {
      final verified=await _validate(original);
      _check(version);
      if (verified.$3>180) {
        _install(verified,version,notify:false);
        return _identity;
      }
    } on _TwitchDenied catch (denied) {
      if (!denied.expired) rethrow;
      _check(version);
    }
    // Refresh tokens for public device grants rotate. One shared check
    // owns the exchange for all rooms, viewers, rewind and recorders.
    final result=await _request('token',form:{'client_id':original.app,
      'grant_type':'refresh_token','refresh_token':original.refresh});
    _check(version);
    if (result.status==400 || result.status==401) throw const _TwitchDenied();
    if (result.status!=200) throw _failed;
    final fresh=_TwitchPair(original.app,_field(result.data,'access_token',_opaque),
        _field(result.data,'refresh_token',_opaque),original.user);
    // Persist a newly rotated pair before the network check. A transient
    // validation failure must not strand this device with a spent refresh
    // token. It cannot sign in until validation confirms the same owner.
    await _vault.put(_purpose,fresh.encode(),persist:()=>_check(version));
    _check(version);
    final checked=await _validate(fresh);
    _check(version);
    _install(checked,version,notify:false);
    return _identity;
  }

  Future<_TwitchIdentity?> _checkOnce() {
    if (_empty || _disposed) return Future.value(null);
    final existing=_checking;
    if (existing!=null) return existing;
    final version=_version;
    late final Future<_TwitchIdentity?> work;
    work=_restore(version).onError((error,stack) {
      if (version!=_version || _disposed) return null;
      if (error is _TwitchDenied) {
        _invalidate();
        return null;
      }
      _timer?.cancel();
      _timer=Timer(const Duration(minutes:2),()=>unawaited(resume()));
      if (!_interrupted && _identity?.current!=true) {
        _interrupted=true;
        final hadReader=_identity!=null;
        _identity=null;
        if (hadReader) _events.add(false);
      }
      throw _failed;
    }).whenComplete((){
      if (identical(_checking,work)) _checking=null;
    });
    return _checking=work;
  }

  Future<void> resume() async {
    try { await _checkOnce(); } catch (_) { /* Retry after service recovery. */ }
  }
  @override
  Future<TwitchChatReader?> prepare() async {
    if (_identity?.current==true) return _identity;
    if (_interrupted && _timer?.isActive==true && _checking==null) throw _failed;
    return _checkOnce();
  }

  void _invalidate({bool refused=true}) {
    _version++;
    _timer?.cancel();
    _identity=null;
    _empty=true;
    _interrupted=false;
    _checking=null;
    try { _vault.remove(_purpose); } finally {
      if (!_disposed) _events.add(refused);
    }
  }

  Future<void> disconnect() async {
    final before=_identity?._pair;
    _invalidate(refused:false);
    if (before!=null) {
      try {
        await _request('revoke',form:{'client_id':before.app,'token':before.access});
      } catch (_) { /* Local sign-out takes effect even when offline. */ }
    }
  }

  void dispose() {
    _disposed=true;
    _version++;
    _identity=null;
    _timer?.cancel();
    unawaited(_events.close());
  }
}
