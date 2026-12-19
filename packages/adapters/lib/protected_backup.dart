part of 'astra_adapters.dart';

/// Portable encryption for an opted-in backup. A device-bound record stays
/// sealed by its original platform, even inside this encrypted container.
/// The passphrase never goes into application preferences or DAV requests.
final class BackupLock {
  BackupLock._(this._salt,this._material);
  final Uint8List _salt,_material;
  bool _closed=false;
  static const _signature=[0x50,0x4c,0x42,0x4b,0x01,0x0d,0x0a,0x1a];
  static const _header=36; // Versioned magic, 16-byte salt, 12-byte nonce.
  static const _tag=16;
  static const _bad=Failure(Problem.malformed,'备份口令不正确或加密文件已损坏');
  static const _large=Failure(Problem.unavailable,'加密备份超过 32 MB，请减少内容或仅备份关注');
  static const _rounds=600000;

  static bool protected(List<int> bytes) {
    if (bytes.length<_signature.length) return false;
    for (var i=0;i<_signature.length;i++) {
      if (bytes[i]!=_signature[i]) return false;
    }
    return true;
  }

  static Uint8List _random(int length) {
    final random=Random.secure();
    return Uint8List.fromList(List<int>.generate(length,(_)=>random.nextInt(256)));
  }

  static void validate(String value) {
    if (value.trim().runes.length<12 || value.length>256 || value.contains(RegExp(r'[\u0000-\u001f\u007f]'))) {
      throw const FormatException('请使用 12 至 256 个字符的独立备份口令');
    }
  }

  static Future<BackupLock> create(String passphrase) async {
    validate(passphrase);
    final salt=_random(16);
    return BackupLock._(salt,await _derive(passphrase,salt));
  }

  static Future<Uint8List> _derive(String phrase,Uint8List salt)=>Isolate.run(() async {
    final raw=utf8.encode(phrase);
    try {
      final key=await crypt.Pbkdf2.hmacSha256(iterations:_rounds,bits:256)
          .deriveKey(secretKey:crypt.SecretKey(raw),nonce:salt);
      return Uint8List.fromList(await key.extractBytes());
    } finally {
      raw.fillRange(0,raw.length,0);
    }
  });

  // Only this derived key, protected again by the local device store, is kept
  // for a schedule. Separate it by DAV profile and the configured folder.
  String _encode() {
    if (_closed) throw StateError('备份密钥已释放');
    return base64Encode([..._salt,..._material]);
  }

  static BackupLock _decode(String? encoded) {
    if (encoded!=null && encoded.length==64) {
      final raw=base64Decode(encoded);
      if (raw.length==48) return BackupLock._(Uint8List.sublistView(raw,0,16),Uint8List.sublistView(raw,16));
    }
    throw const Failure(Problem.unavailable,'请重新设置加密备份口令');
  }

  void dispose() {
    _closed=true;
    _material.fillRange(0,_material.length,0);
  }

  Future<Uint8List> _pack(Uint8List content,Map<String,Uint8List> sealed) {
    if (_closed) throw StateError('备份密钥已释放');
    final key=Uint8List.fromList(_material);
    final header=Uint8List.fromList([..._signature,..._salt,..._random(12)]);
    return _encrypt(key,header,content,sealed).whenComplete(()=>key.fillRange(0,key.length,0));
  }

  static Future<Uint8List> _encrypt(Uint8List key,Uint8List header,
      Uint8List content,Map<String,Uint8List> sealed)=>Isolate.run(() async {
    // Length-delimited binary fields avoid JSON/base64 expansion and let us
    // enforce the whole-file cap before allocating the encryption buffer.
    final size=5+content.length+sealed.entries.fold<int>(0,
        (n,item)=>n+1+item.key.length+4+item.value.length);
    if (size+_header+_tag>DavRemote.maxBytes) throw _large;
    final clear=Uint8List(size);
    final data=ByteData.sublistView(clear);
    data.setUint32(0,content.length);
    clear.setAll(4,content);
    var at=4+content.length;
    clear[at++]=sealed.length;
    for (final entry in sealed.entries) {
      final name=ascii.encode(entry.key);
      clear[at++]=name.length;
      clear.setAll(at,name);
      at+=name.length;
      data.setUint32(at,entry.value.length);
      at+=4;
      clear.setAll(at,entry.value);
      at+=entry.value.length;
    }
    try {
      final result=await crypt.AesGcm.with256bits().encrypt(clear,secretKey:crypt.SecretKey(key),
          nonce:Uint8List.sublistView(header,24),aad:header);
      final bytes=Uint8List(_header+size+_tag);
      bytes.setAll(0,header);
      bytes.setAll(_header,result.cipherText);
      bytes.setAll(_header+size,result.mac.bytes);
      return bytes;
    } finally {
      key.fillRange(0,key.length,0);
      clear.fillRange(0,clear.length,0);
    }
  });

  static Future<OpenedBackup> open(Uint8List bytes,String passphrase) async {
    if (bytes.length>DavRemote.maxBytes || bytes.length<=_header+_tag+5 || !protected(bytes) ||
        passphrase.isEmpty || passphrase.length>256) throw _bad;
    try {
      final key=await _derive(passphrase,Uint8List.fromList(bytes.sublist(8,24)));
      try {
        return await _decrypt(key,bytes);
      } finally {
        key.fillRange(0,key.length,0);
      }
    } catch (_) {
      throw _bad;
    }
  }

  static Future<OpenedBackup> _decrypt(Uint8List key,Uint8List file)=>Isolate.run(() async {
    final end=file.length-_tag;
    final packet=crypt.SecretBox(Uint8List.sublistView(file,_header,end),
        nonce:Uint8List.sublistView(file,24,_header),mac:crypt.Mac(Uint8List.sublistView(file,end)));
    final decoded=await crypt.AesGcm.with256bits().decrypt(packet,secretKey:crypt.SecretKey(key),
        aad:Uint8List.sublistView(file,0,_header));
    final clear=decoded is Uint8List?decoded:Uint8List.fromList(decoded);
    try {
      final data=ByteData.sublistView(clear);
      final length=data.getUint32(0);
      if (length==0 || length+4>=clear.length) throw _bad;
      var at=4+length;
      final count=clear[at++];
      if (count>SignInSite.supported.length) throw _bad;
      final sealed=<String,Uint8List>{};
      for (var i=0;i<count;i++) {
        final n=clear[at++];
        final name=ascii.decode(Uint8List.sublistView(clear,at,at+n));
        at+=n;
        if (sealed.containsKey(name) || !SignInSite.supported.any((s)=>s.id==name)) throw _bad;
        final size=data.getUint32(at);
        at+=4;
        if (size<5 || size>1114112 || size>clear.length-at) throw _bad;
        sealed[name]=clear.sublist(at,at+size);
        at+=size;
      }
      if (at!=clear.length) throw _bad;
      return OpenedBackup._(clear.sublist(4,4+length),sealed);
    } finally {
      key.fillRange(0,key.length,0);
      clear.fillRange(0,clear.length,0);
    }
  });
}

/// Recovered application data and device-sealed account slots are separate.
/// A portable passphrase does not grant a new device access to a login.
final class OpenedBackup {
  OpenedBackup._(this.profile,this._sealed);
  final Uint8List profile;
  final Map<String,Uint8List> _sealed;
  List<SignInSite> get sites=>[
    for (final site in SignInSite.supported) if (_sealed.containsKey(site.id)) site,
  ];

  Future<RecoveryChoices> review(AccountBook book) async {
    final possible=<String>{},existing=<String>{};
    final store=book._vault._store;
    for (final site in sites) {
      final key=book._binding(site.id);
      await book._pending[site.id];
      if (store._db.select('SELECT 1 FROM device_secrets WHERE purpose=?',[key]).isNotEmpty) {
        existing.add(site.id);
        continue;
      }
      try {
        // Verify device and purpose binding with the plugin which owns this
        // record. Do not display, log, or transplant clear login material.
        final local=await book._vault._cipher.open(key,_sealed[site.id]!);
        final data=jsonDecode(local);
        if (data is Json && data['version']==1 && data['site']==site.id &&
            data['profiles'] is List && (data['profiles'] as List).isNotEmpty) {
          possible.add(site.id);
        }
      } catch (_) {
        // A different device, new key or unreadable entry needs sign-in.
      }
    }
    return RecoveryChoices._(book,this,Set.unmodifiable(possible),Set.unmodifiable(existing));
  }
}

final class RecoveryChoices {
  RecoveryChoices._(this._book,this._backup,this.available,this.existing);
  final AccountBook _book;
  final OpenedBackup _backup;
  final Set<String> available,existing;
  final Set<String> _applied={};

  Future<int> restoreConfirmed(Set<String> chosen,{required bool Function() current}) async {
    final selected=chosen.toSet();
    if (selected.isEmpty) return 0;
    if (!available.containsAll(selected) || selected.any(_applied.contains)) {
      throw const Failure(Problem.cancelled,'账号状态已变化，请重新预览');
    }
    final pending={for (final name in selected) name:_book._pending[name]};
    await Future.wait(pending.values.whereType<Future<void>>());
    if (!current() || selected.any((name)=>!identical(pending[name],_book._pending[name]))) {
      throw const Failure(Problem.cancelled,'账号状态已变化，请重新预览');
    }
    final store=_book._vault._store;
    store._write(() {
      for (final site in selected) {
        final purpose=_book._binding(site);
        if (store._db.select('SELECT 1 FROM device_secrets WHERE purpose=?',[purpose]).isNotEmpty) {
          throw const Failure(Problem.cancelled,'本机已有账号，未覆盖任何资料');
        }
        store._db.execute('INSERT INTO device_secrets(purpose,envelope) VALUES(?,?)',
            [purpose,_backup._sealed[site]!]);
      }
    });
    for (final site in selected) {
      _book._errors.remove(site);
      _book._retrying.remove(site);
      _book._cache.remove(site);
      _book._revision[site]=_book.revision(site)+1;
    }
    _applied.addAll(selected);
    // Invalidate every restored site before any observer opens a new feed.
    for (final site in selected) { _book._publishLogin(site); }
    return selected.length;
  }
}

extension _ProtectedExport on DavBackups {
  Map<String,Uint8List> _accountRecords() {
    final result=<String,Uint8List>{};
    // A single consistent SQLite read. Include only app-owned site slots,
    // never DAV profiles, other device secrets or application encryption keys.
    final keys={for (final site in SignInSite.supported) 'account/1/'+site.id:site.id};
    final marks=List.filled(keys.length,'?').join(',');
    final rows=store._db.select('SELECT purpose,envelope FROM device_secrets WHERE purpose IN ('+
        marks+')',keys.keys.toList());
    for (final row in rows) {
      final site=keys[row['purpose']];
      final bytes=row['envelope'];
      if (site==null || bytes is! Uint8List || bytes.length<5 || bytes.length>1114112) {
        throw const Failure(Problem.unavailable,'部分账号记录不可读，已取消本次加密备份');
      }
      result[site]=Uint8List.fromList(bytes);
    }
    return result;
  }
}
