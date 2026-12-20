part of 'astra_adapters.dart';

/// Opaque native envelopes are kept in a separate namespace from ordinary
/// preferences. Failed reads and lost keys never overwrite the old record.
class SealedStore {
  SealedStore(this._store,this._cipher);
  final RoomStore _store;
  final SecretBoxStore _cipher;

  Future<String?> read(String purpose) async {
    final row = _store._db.select('SELECT envelope FROM device_secrets WHERE purpose=?',[purpose]).firstOrNull;
    if (row == null) return null;
    return _cipher.open(purpose,row['envelope'] as Uint8List);
  }

  Future<void> put(String purpose,String value,{void Function()? persist}) async {
    final envelope = await _cipher.seal(purpose,value);
    if (await _cipher.open(purpose,envelope) != value) {
      throw const Failure(Problem.unavailable,'密钥写入未通过回读校验');
    }
    _store._write(() {
      _store._db.execute('INSERT OR REPLACE INTO device_secrets(purpose,envelope) VALUES(?,?)',[purpose,envelope]);
      persist?.call();
    });
  }

  void remove(String purpose,{void Function()? persist}) {
    _store._write(() {
      _store._db.execute('DELETE FROM device_secrets WHERE purpose=?',[purpose]);
      persist?.call();
    });
  }
}

final class PreviousStore {
  PreviousStore._(this.schema,this.guideSchema,this.unknown,this.protectedCount,this.endpoints);
  final int schema,unknown,protectedCount;
  final int? guideSchema;
  final List<DavEndpoint> endpoints;

  // Old full backups stored a list of server objects. Project only their
  // public labels and base addresses. Never select a server on import.
  static List<DavEndpoint> readServerAddresses(Object? rows) {
    if (rows is! List) return const [];
    final found=<String,DavEndpoint>{};
    for (final row in rows.whereType<Json>()) {
      final endpoint=_publicAddress(row['name'],row['address']);
      if (endpoint!=null) found.putIfAbsent(endpoint.id,()=>endpoint);
    }
    return List.unmodifiable(found.values);
  }

  static DavEndpoint? _publicAddress(Object? name,Object? address) {
    if (name is! String || address is! String || name.length>256 || address.length>4096 ||
        name.contains('://') || RegExp(r'[\x00-\x1f\x7f]').hasMatch(name) ||
        address.contains('?') || address.contains('#')) return null;
    final uri=Uri.tryParse(address.trim());
    if (uri==null || uri.userInfo.isNotEmpty || uri.authority.contains('@') ||
        uri.authority.toLowerCase().contains('%40') || uri.hasQuery || uri.hasFragment) return null;
    try {
      return DavEndpoint.create(name,address);
    } on FormatException {
      return null;
    }
  }

  static PreviousStore read(Database db,Set<String> tables,Set<String> handled) {
    int unknown = 0, protectedCount = 0;
    int? guideVersion;
    final endpoints = <DavEndpoint>[];
    final seenAddresses=<String>{};
    if (tables.contains('meta')) {
      final value = db.select("SELECT value FROM meta WHERE key='iptv.schemaVersion'").firstOrNull?['value'];
      guideVersion = int.tryParse(value.toString());
      handled.add('meta');
    }
    if (tables.contains('legacy_values')) {
      unknown = db.select('SELECT COUNT(*) AS n FROM legacy_values').first['n'] as int;
    }
    if (tables.contains('secrets')) {
      protectedCount = db.select('SELECT COUNT(*) AS n FROM secrets WHERE length(sealed)>0').first['n'] as int;
    }
    if (tables.contains('webdav_profiles')) {
      for (final row in db.select('SELECT name,address FROM webdav_profiles '
          'WHERE length(name)<=256 AND length(address)<=4096 ORDER BY position')) {
        final endpoint=_publicAddress(row['name'],row['address']);
        if (endpoint!=null && seenAddresses.add(endpoint.id)) endpoints.add(endpoint);
      }
      handled.add('webdav_profiles');
    }
    return PreviousStore._(db.userVersion,guideVersion,unknown,protectedCount,List.unmodifiable(endpoints));
  }

  bool _apply(RoomStore store,String signature,bool includeAddresses) {
    final db = store._db;
    db.execute('INSERT OR IGNORE INTO previous_versions(signature,schema_version,guide_version,unclaimed,protected_count) '
        'VALUES(?,?,?,?,?)',[signature,schema,guideSchema,unknown,protectedCount]);
    if (!includeAddresses) return false;
    return mergeAddresses(store,endpoints);
  }

  static bool mergeAddresses(RoomStore store,List<DavEndpoint> endpoints) {
    if (endpoints.isEmpty) return false;
    final db=store._db;
    final existing = db.select('SELECT id FROM dav_endpoints').map((r) => r['id'] as String).toSet();
    var added = false;
    for (final server in endpoints) {
      if (!existing.add(server.id)) continue;
      db.execute('INSERT INTO dav_endpoints(id,label,base) VALUES(?,?,?)',
        [server.id,server.label,server.base.toString()]);
      added = true;
    }
    return added;
  }
}

final class DavEndpoint {
  DavEndpoint._(this.id,this.label,this.base);
  final String id,label;
  final Uri base;

  static bool validSegment(String value) {
    if (value.isEmpty || value.length > 255 || value != value.trim()) return false;
    if (value == '.' || value == '..' || RegExp(r'[/\\\x00-\x1f\x7f?#]').hasMatch(value)) return false;
    return !RegExp(r'%[a-f0-9]{2}',caseSensitive:false).hasMatch(value);
  }

  factory DavEndpoint.create(String label,String address) {
    label = label.trim();
    address = address.trim();
    final uri = Uri.tryParse(address);
    if (label.isEmpty || label.length > 80 || label.contains('\n') || address.length > 4096 ||
        uri == null || !const {'http','https'}.contains(uri.scheme) || !uri.hasAuthority || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.authority.contains('@') || uri.hasFragment || uri.hasQuery ||
        uri.port < 1 || uri.port > 65535 || RegExp(r'[\x00-\x1f\\]').hasMatch(address)) {
      throw const FormatException('请使用不含登录资料、查询或片段的 HTTP 或 HTTPS 目录地址');
    }
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (!parts.every(validSegment)) throw const FormatException('目录地址格式有误');
    final root = uri.replace(pathSegments:[...parts,'']);
    final id = sha256.convert(utf8.encode(jsonEncode([label,root.toString()]))).toString();
    return DavEndpoint._(id,label,root);
  }

  Uri under(List<String> segments,{bool directory = false}) {
    if (segments.length > 32 || !segments.every(validSegment)) throw const FormatException('请检查相对路径');
    return base.replace(pathSegments:[
      ...base.pathSegments.where((s) => s.isNotEmpty),...segments,if (directory) '',
    ]);
  }
}

final class DavLogin {
  const DavLogin(this.user,this.password);
  final String user,password;
  bool get empty => user.isEmpty && password.isEmpty;
  void validate() {
    if (user.contains(':') || user.length > 256 || password.length > 16384 ||
        user.isEmpty && password.isNotEmpty || RegExp(r'[\r\n\x00]').hasMatch(user + password)) {
      throw const FormatException('请检查登录信息');
    }
  }
}

class DavProfiles {
  DavProfiles(this.store,this.vault);
  final RoomStore store;
  final SealedStore vault;
  List<DavEndpoint> get entries => [
    for (final row in store._db.select('SELECT label,base FROM dav_endpoints ORDER BY rowid'))
      DavEndpoint.create(row['label'] as String,row['base'] as String),
  ];
  DavEndpoint? get selected {
    // The scheduler checks this repeatedly. Avoid decoding every inactive
    // endpoint or re-reading dav.active for each configured address.
    final id=store.preference('dav.active');
    if (id is! String) return null;
    final row=store._db.select('SELECT label,base FROM dav_endpoints WHERE id=?',[id]).firstOrNull;
    if (row==null) return null;
    final endpoint=DavEndpoint.create(row['label'] as String,row['base'] as String);
    return endpoint.id==id?endpoint:null;
  }

  // A label and base URL alone cannot distinguish logins. A local revision
  // partitions receipts without storing a username or hashing credentials.
  int? _destinationVersion(DavEndpoint server) {
    final value=store.preference('dav.destination.'+server.id);
    return value is int && value>0?value:null;
  }

  int get policyVersion {
    final current=store.preference('dav.policyRevision');
    return current is int && current>=0 ? current : 0;
  }

  void _advance() => store.setPreference('dav.policyRevision',policyVersion+1);

  // Browsing a folder survives changes of schedule, but not selecting,
  // replacing or removing the active connection in another window.
  int get connectionVersion {
    final revision=store.preference('dav.connectionRevision');
    return revision is int && revision>=0?revision:0;
  }

  void _checkPolicy(int? expected) {
    if (expected!=null && policyVersion!=expected) {
      throw const Failure(Problem.cancelled,'备份位置已更改，请重新选择');
    }
  }

  void _disableAuto() {
    _advance();
    store.setPreference('dav.connectionRevision',policyVersion);
    store.setPreference('webdavAutoBackupEnabled',false);
    store.setPreference('webdavAutoBackupIncludeAccounts',false);
    store.setPreference('dav.protection',null);
    store._db.execute('DELETE FROM device_secrets WHERE purpose=?',[_autoPurpose]);
  }
  static const _autoPurpose='dav-backup/v1/schedule';

  void select(DavEndpoint? server,{int? expectedPolicy}) {
    store._write(() {
      _checkPolicy(expectedPolicy);
      if (server!=null && !entries.any((e)=>e.id==server.id)) {
        throw const Failure(Problem.cancelled,'备份位置已更改，请重新选择');
      }
      if (store.preference('dav.active') != server?.id) {
        _disableAuto();
        store.setPreference('dav.active',server?.id);
      }
    });
  }

  Future<void> save(DavEndpoint server,DavLogin login,{int? expectedPolicy,bool Function()? current}) async {
    final policy=expectedPolicy??policyVersion;
    _checkPolicy(policy);
    login.validate();
    await vault.put('dav/' + server.id,jsonEncode({'user':login.user,'password':login.password}),persist:() {
      _checkPolicy(policy);
      if (current?.call()==false) throw const Failure(Problem.cancelled,'已取消备份');
      store._db.execute('INSERT OR IGNORE INTO dav_endpoints(id,label,base) VALUES(?,?,?)',
        [server.id,server.label,server.base.toString()]);
      store.setPreference('dav.active',server.id);
      _disableAuto();
      store.setPreference('dav.destination.'+server.id,policyVersion);
    });
  }

  bool ready(DavEndpoint server) =>
      store._db.select('SELECT 1 FROM device_secrets WHERE purpose=?',['dav/' + server.id]).isNotEmpty;
  Future<DavLogin> login(DavEndpoint server) async {
    final raw = await vault.read('dav/' + server.id);
    if (raw == null) throw const Failure(Problem.login,'请先填写此服务器的连接信息');
    final map = jsonDecode(raw) as Json;
    return DavLogin(map['user'] as String,map['password'] as String)..validate();
  }
  void delete(DavEndpoint server,{int? expectedPolicy}) {
    vault.remove('dav/' + server.id,persist:() {
      _checkPolicy(expectedPolicy);
      store._db.execute('DELETE FROM dav_endpoints WHERE id=?',[server.id]);
      if (store.preference('dav.active') == server.id) {
        store.setPreference('dav.active',null);
        _disableAuto();
      }
    });
  }
}
