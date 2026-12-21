part of 'astra_adapters.dart';

/// Local receipt for a single scheduled PUT. The slot already partitions the
/// server, directory and selected sections. Never retain the payload itself.
final class _DavAttempt {
  const _DavAttempt(this.name,this.size,this.digest,this.policy);
  final String name,digest;
  final int size,policy;
  static final _filename=RegExp(r'^PureLive-auto-(\d{13})-[0-9a-f]{24}\.(plb|json\.gz)$');
  static Future<String> digestOf(Uint8List data)=>Isolate.run(()=>sha256.convert(data).toString());
  Json toJson()=>{'name':name,'size':size,'digest':digest,'policy':policy};
  DateTime get started=>DateTime.fromMillisecondsSinceEpoch(int.parse(_filename.firstMatch(name)![1]!));

  static _DavAttempt? read(Object? raw) {
    if (raw is! Json) return null;
    final name=raw['name'],size=raw['size'],digest=raw['digest'],policy=raw['policy'];
    if (name is! String || name.length>80 || !_filename.hasMatch(name) ||
        policy is! int || size is! int || size<1 || size>DavRemote.maxBytes ||
        digest is! String || !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) return null;
    return _DavAttempt(name,size,digest,policy);
  }

  static _DavAttempt? pending(Object? raw,int policy,{required bool locked,required int hours}) {
    final result=read(raw);
    if (result==null || result.policy!=policy || result.name.endsWith('.plb')!=locked) return null;
    final age=DateTime.now().difference(result.started);
    // A failed receipt lookup must never hold up the next full interval,
    // including on upload-only servers without read access.
    return age.isNegative || age>=Duration(hours:hours)?null:result;
  }
}

/// A server selection and a backup policy belong to one installation.
/// Automatic uploads are disabled until explicitly enabled for that server.
final class DavBackups implements ForegroundBackup {
  DavBackups(this.profiles);
  final DavProfiles profiles;
  RoomStore get store => profiles.store;
  static const _poll=Duration(minutes:15);
  static const _lease=Duration(minutes:20);
  static const _delays=[15,30,60,120,240,360];
  Timer? _interval;
  Future<void>? _checking;
  // If the server acknowledged an upload but SQLite could not commit the
  // history, returning to this process must not upload the same job again.
  final _unrecorded=<String,DateTime>{};
  bool _started=false,_disposed=false;
  String? _reportedSlot;
  final _receipts=StreamController<void>.broadcast();
  Stream<void> get receiptChanges=>_receipts.stream;
  int _revision = 0;
  void Function(String)? _notify;
  Object _option(String key) => preferenceRules[key]!.normalize(store.preference(key));
  int get hours => _option('webdavAutoBackupHours') as int;
  int get keep => _option('webdavAutoBackupKeep') as int;
  String get directory => _option('webdavAutoBackupFolder') as String;
  bool get active => _option('webdavAutoBackupEnabled') == true;
  bool get follows => _option('webdavAutoBackupScope') == 'follows';
  static List<String> path(String value) {
    final relative=value.trim();
    final words=relative.split('/').where((part)=>part.isNotEmpty).toList();
    if (relative.startsWith('//') || relative.contains('://') || words.isEmpty ||
        words.length>8 || !words.every(DavEndpoint.validSegment)) {
      throw const FormatException('请填写相对目录，最多八层');
    }
    return words;
  }

  bool get includesAccounts=>active && !follows && _option('webdavAutoBackupIncludeAccounts')==true;
  String _scope(DavEndpoint server,String folder)=>sha256.convert(
      utf8.encode(jsonEncode([server.id,folder]))).toString();

  void _policy({required String name,required bool enable,required int hours,
      required int keep,required bool follows,String? scope}) {
    profiles._advance();
    for (final item in {
      'webdavAutoBackupEnabled':enable,'webdavAutoBackupHours':hours.clamp(1,168),
      'webdavAutoBackupKeep':keep.clamp(1,100),'webdavAutoBackupFolder':name,
      'webdavAutoBackupScope':follows ? 'follows' : 'all','webdavAutoBackupIncludeAccounts':scope!=null,
      'dav.protection':scope,
    }.entries) {
      store.setPreference(item.key,item.value);
    }
  }

  // Keep the existing ordinary schedule API. Disabling protection also drops
  // the wrapped scheduling key in the same transaction.
  void change({required String directory,required bool enable,required int hours,
      required int keep,required bool follows,int? expectedPolicy,DavEndpoint? server}) {
    final name = path(directory).join('/');
    final policy=expectedPolicy??profiles.policyVersion;
    profiles.vault.remove(DavProfiles._autoPurpose,persist:() {
      // A stale editor must not clear a newer schedule or its protection.
      // SealedStore rolls back the deletion together with this callback.
      profiles._checkPolicy(policy);
      final selected=profiles.selected;
      if (server!=null && selected?.id!=server.id) {
        throw const Failure(Problem.cancelled,'备份位置已更改，请重新选择');
      }
      if (enable && (selected==null || !profiles.ready(selected))) {
        throw const FormatException('请先填写服务器登录信息。');
      }
      _policy(name:name,enable:enable,hours:hours,keep:keep,follows:follows);
    });
    reschedule();
  }

  bool canReuse(DavEndpoint server,String folder) =>
      includesAccounts && profiles.selected?.id==server.id &&
      server.base.scheme=='https' && directory==folder &&
      store.preference('dav.protection')==_scope(server,folder);

  Future<void> protect({required DavEndpoint server,required String directory,
      required int hours,required int keep,required bool Function() current,BackupLock? lock}) async {
    final name=path(directory).join('/');
    final scope=_scope(server,name);
    if (server.base.scheme!='https') throw const FormatException('加密账号备份需要 HTTPS');
    final ticket=_revision,policy=profiles.policyVersion;
    void ensure() {
      if (!current() || ticket!=_revision || profiles.policyVersion!=policy || profiles.selected?.id!=server.id || !profiles.ready(server)) {
        throw const Failure(Problem.cancelled,'服务器或配置已更改，请重新打开自动备份');
      }
    }
    void persist() {
      ensure();
      _policy(name:name,enable:true,hours:hours,keep:keep,follows:false,scope:scope);
    }
    ensure();
    if (lock==null) {
      if (!canReuse(server,name)) throw const Failure(Problem.unavailable,'请先设置此目录的备份口令');
      final saved=await _scheduledLock(scope);
      saved.dispose();
      store._write(persist);
    } else {
      await profiles.vault.put(DavProfiles._autoPurpose,
          jsonEncode({'scope':scope,'lock':lock._encode()}),persist:persist);
    }
    reschedule();
  }

  Future<BackupLock> _scheduledLock(String scope) async {
    try {
      final data=jsonDecode(await profiles.vault.read(DavProfiles._autoPurpose)??'');
      if (data is Json && data['scope']==scope && store.preference('dav.protection')==scope) {
        return BackupLock._decode(data['lock'] as String?);
      }
    } catch (_) {
      // Losing access must never downgrade an encrypted backup to plaintext.
    }
    throw const Failure(Problem.unavailable,'自动备份口令不可用，请重新设置口令');
  }

  @override
  void foreground(bool active,void Function(String) notify) {
    if (_disposed) return;
    _notify = active ? notify : null;
    if (_started==active) return;
    _started = active;
    reschedule();
  }

  void reschedule() {
    _revision++;
    _interval?.cancel();
    _interval=null;
    if (_started && !_disposed) unawaited(check());
  }

  static String _nonce() {
    final random = Random.secure();
    return List.generate(12,(_) => random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  }

  Future<Uint8List> snapshot({required bool onlyFollows,bool includeSettings=true,
      bool includeTv=false,bool includeWall=false,bool includeInteractions=false,
      BackupLock? lock,bool Function()? current}) async {
    if (lock == null) {
      final data=onlyFollows ? store.exportFavorites() : store.exportProfile(
          includeSettings:includeSettings,includeTv:includeTv,includeWall:includeWall,
          includeInteractions:includeInteractions);
      return _compress(data);
    }
    if (onlyFollows) throw const FormatException('仅关注备份不包含账号记录');
    // Collect the opted-in envelopes at the same revision as the profile.
    // Compression may take long enough for a different account to sign in.
    // Release the SQLite snapshot before serialization or any async work.
    final data = store._readTransfer(() => (
      profile: store._profileData(includeSettings:includeSettings, includeTv:includeTv,
          includeWall:includeWall, includeInteractions:includeInteractions),
      accounts: _accountRecords(),
    ));
    final content = await _compress(jsonEncode(data.profile));
    if (current?.call() == false) throw const Failure(Problem.cancelled,'已取消备份');
    return lock._pack(content, data.accounts);
  }

  Future<Uint8List> localArchive(BackupLock lock,{required bool includeSettings,required bool includeTv,
      bool includeWall=false,bool includeInteractions=false}) =>
      snapshot(onlyFollows:false,includeSettings:includeSettings,includeTv:includeTv,
          includeWall:includeWall,includeInteractions:includeInteractions,lock:lock);

  static Future<Uint8List> _compress(String payload)=>Isolate.run(() {
    final data=utf8.encode(payload);
    if (data.length>DavRemote.maxBytes) throw const Failure(Problem.unavailable,'资料超过 32 MB，请尝试仅关注');
    final compressed=Uint8List.fromList(gzip.encode(data));
    if (compressed.length>DavRemote.maxBytes) throw const Failure(Problem.unavailable,'压缩文件超过 32 MB');
    return compressed;
  });

  String _stamp(String type,{bool locked=false}) =>
      'PureLive-' + type + '-' + DateTime.now().toUtc().millisecondsSinceEpoch.toString() + '-' + _nonce() +
      (locked?'.plb':'.json.gz');

  Future<void> manual(DavRemote remote,List<String> folder,{required bool onlyFollows,
      bool includeSettings=true,bool includeTv=false,bool includeWall=false,bool includeInteractions=false,
      bool Function()? current,BackupLock? lock}) async {
    if (includeInteractions && (onlyFollows || remote.server.base.scheme!='https')) {
      throw const FormatException('手动上传本地互动记录需要 HTTPS 连接。');
    }
    if (lock!=null && (onlyFollows || remote.server.base.scheme!='https')) {
      throw const FormatException('加密账号备份需要 HTTPS 和完整资料');
    }
    if (includeTv && (onlyFollows || !includeSettings || remote.server.base.scheme!='https')) {
      throw const FormatException('网络电视资料需要使用 HTTPS 手动备份');
    }
    if (includeWall && (onlyFollows || !includeSettings || remote.server.base.scheme!='https')) {
      throw const FormatException('多画面布局需要使用 HTTPS 手动备份');
    }
    final bytes=await snapshot(onlyFollows:onlyFollows,includeSettings:includeSettings,
        includeTv:includeTv,includeWall:includeWall,includeInteractions:includeInteractions,
        lock:lock,current:current);
    if (current?.call()==false || profiles.selected?.id!=remote.server.id) {
      throw const Failure(Problem.cancelled,'备份位置已更改，请重新选择');
    }
    await remote.save(folder,_stamp(onlyFollows?'follows':'manual',locked:lock!=null),bytes,current:current);
  }

  String _slot(DavEndpoint profile) {
    final destination=profiles._destinationVersion(profile);
    // Existing installations keep their receipts until that specific
    // connection is re-saved. Switching away and back is not a login edit.
    return 'dav.backup.' + sha256.convert(utf8.encode(jsonEncode([
      profile.id,directory,follows,if (includesAccounts) 'encrypted-v1',
      if (destination!=null) destination,
    ]))).toString();
  }
  DateTime? _storedTime(String key) {
    final at=store.preference(key);
    return at is int && at>0 && at<=8640000000000000
        ?DateTime.fromMillisecondsSinceEpoch(at):null;
  }

  DateTime? _lastSuccess(String slot) {
    final stored=_storedTime(slot+'.last');
    final pending=_unrecorded[slot];
    return pending!=null && (stored==null || pending.isAfter(stored))?pending:stored;
  }

  DateTime? last(DavEndpoint server)=>_lastSuccess(_slot(server));

  DateTime? retryAt(DavEndpoint server) {
    if (!active || server.id!=profiles.selected?.id) return null;
    final slot=_slot(server);
    if (_unrecorded.containsKey(slot) || _failures(slot)==0) return null;
    return _due(slot);
  }

  int _failures(String slot) {
    final count=store.preference(slot+'.failures');
    return count is int?count.clamp(0,_delays.length).toInt():0;
  }

  // Failures and successes belong to the same server, folder and contents.
  // Changing the target does not inherit an unrelated server's backoff.
  DateTime? _due(String slot) {
    final interval=Duration(hours:hours);
    // A restored clock must not suppress scheduled uploads indefinitely.
    // Tolerate small corrections within one foreground polling period.
    final ceiling=DateTime.now().add(_poll);
    DateTime? valid(DateTime? time)=>time!=null && !time.isAfter(ceiling)?time:null;
    final last=valid(_lastSuccess(slot));
    final failures=_failures(slot);
    final attempt=failures==0?null:valid(_storedTime(slot+'.attempt'));
    var due=last==null?null:last.millisecondsSinceEpoch+interval.inMilliseconds;
    if (attempt!=null) {
      final delay=Duration(minutes:_delays[failures-1]);
      final next=attempt.millisecondsSinceEpoch+(delay<interval?delay:interval).inMilliseconds;
      if (due==null || next>due) due=next;
    }
    if (due==null || due>8640000000000000) return null;
    return DateTime.fromMillisecondsSinceEpoch(due);
  }

  Future<void> check() {
    if (_disposed || !_started) return Future<void>.value();
    // Install the flight before touching storage. Re-entry, including a
    // foreground change during an upload, joins the same completion.
    return _checking??=Future<void>.microtask(_runChecks);
  }

  void _report(Object error,int ticket) {
    if (_disposed || !_started || ticket!=_revision) return;
    try {
      final server=profiles.selected;
      final slot=server==null?'':_slot(server);
      if (_reportedSlot==slot) return;
      _reportedSlot=slot;
      _notify?.call(error is Failure?error.description:'自动备份未完全完成，请检查目录设置');
    } catch (_) {
      // A page closing cannot prevent the next check.
    }
  }

  Future<void> _runChecks() async {
    try {
      while (_started && !_disposed) {
        final ticket=_revision;
        var delay=_poll;
        try {
          if (!active) return;
          // Capture BEFORE reading any field. Another window has its own
          // scheduler revision, but shares the committed policy version.
          final policy=profiles.policyVersion;
          await _attempt(ticket,policy);
          if (!_started || _disposed) return;
          if (ticket!=_revision || policy!=profiles.policyVersion) continue;
          if (!active) return;
          final profile=profiles.selected;
          if (profile!=null) {
            final slot=_slot(profile);
            final now=DateTime.now().millisecondsSinceEpoch;
            final at=_due(slot)?.millisecondsSinceEpoch;
            final lease=store.preference(slot+'.lease');
            final until=lease is int && lease>now && lease-now<=_lease.inMilliseconds?lease:now;
            final next=at!=null && at>until?at:until;
            if (next>now && next-now<delay.inMilliseconds) delay=Duration(milliseconds:next-now);
          }
        } catch (error) {
          _report(error,ticket);
        }
        if (!_started || _disposed) return;
        // An earlier check can finish after pause/resume or a target edit.
        // Retest the latest policy as soon as its predecessor releases.
        if (ticket!=_revision) continue;
        _interval?.cancel();
        _interval=Timer(delay,()=>unawaited(check()));
        return;
      }
    } finally {
      _checking=null;
    }
  }

  // Retention is best effort and runs only after the upload receipt commits.
  // A failed listing or proof must not turn the backup into a failed transfer.
  Future<void> _prune(DavRemote remote, List<String> folder, String slot,
      _DavAttempt latestUpload, List<String> owned, Map<String, Object> versions,
      bool Function() allowed) async {
    final filename=latestUpload.name;
    if (owned.length<=keep || !allowed()) return;
    final rows = await remote.list(folder);
    final files = {for (final row in rows) if (!row.folder) row.name:row};
    final latest=files[filename];
    if (latest==null || latest.tag==null ||
        latest.size>=0 && latest.size!=latestUpload.size) return;
    // Recover at most two missing validators per run. A successful GET
    // must match both our original bytes and the current listing tag.
    // Do not download unbounded history or revisit known tag conflicts.
    var reads=0,confirmed=0;
    var updated=false;
    final retain=keep;
    final removed=<String>{};
    for (final name in owned) {
      final previous=files[name];
      if (previous==null || previous.tag==null ||
          previous.size==0 || previous.size>DavRemote.maxBytes) continue;
      final proof=versions[name];
      if (proof is Json && reads<2) {
        final saved=_DavAttempt.read(proof);
        if (saved!=null && saved.name==name &&
            (previous.size<0 || saved.size==previous.size)) {
          if (!allowed()) return;
          reads++;
          final match=await remote._uploaded(folder,saved);
          if (match?.tag==previous.tag) {
            versions[name]=previous.tag!;
            updated=true;
          }
        }
      }
      if (previous.tag!=versions[name]) {
        if (name==filename) return;
        continue;
      }
      if (++confirmed<=retain) continue;
      if (!allowed() || keep!=retain) return;
      await remote.remove(folder,previous);
      removed.add(name);
      versions.remove(name);
    }
    if ((updated || removed.isNotEmpty) && allowed()) {
      owned.removeWhere(removed.contains);
      store._write(() {
        if (!allowed()) return;
        store.setPreference(slot + '.versions',versions);
        store.setPreference(slot + '.created',owned);
      });
    }
  }

  Future<void> _attempt(int ticket,int policy) async {
    final profile = profiles.selected;
    if (profile == null || !profiles.ready(profile)) return;
    final target=directory,onlyFollows=follows,locked=includesAccounts;
    final List<String> folder;
    try {
      folder=path(target);
    } on FormatException {
      return; // An invalid schedule has not attempted an upload.
    }
    final slot = _slot(profile);
    final token = _nonce();
    bool claimed=false,uploaded=false,recorded=false;
    int attemptedAt=0;
    // Read the generation last, including in the write-locked lease
    // claim. Never combine a previous directory with a newer schedule.
    bool current()=>active && store.preference('dav.active')==profile.id &&
        _slot(profile)==slot && policy==profiles.policyVersion;
    bool owns()=>store.preference(slot+'.owner')==token;
    bool allowed()=>_started && ticket==_revision && current() && owns();
    try {
      store._write(() {
        if (!current()) return;
        final now = DateTime.now();
        final due=_due(slot);
        if (due!=null && due.isAfter(now)) return;
        final until = store.preference(slot + '.lease');
        if (until is int && until > now.millisecondsSinceEpoch &&
            until <= now.add(_lease).millisecondsSinceEpoch) return;
        store.setPreference(slot + '.owner',token);
        store.setPreference(slot + '.lease',now.add(_lease).millisecondsSinceEpoch);
        attemptedAt=now.millisecondsSinceEpoch;
        claimed = true;
      });
      if (!claimed) return;
      if (locked && profile.base.scheme!='https' || !locked && _option('webdavAutoBackupIncludeAccounts')==true) {
        throw const Failure(Problem.unavailable,'请检查加密备份范围与 HTTPS 服务器');
      }
      final remote = DavRemote(profile,await profiles.login(profile),connected:allowed);
      for (int i = 1;i <= folder.length;i++) {
        if (!allowed()) return;
        await remote.create(folder.take(i).toList());
      }
      if (!allowed()) return;
      final receiptKey=slot+'.pendingUpload';
      final pending=_DavAttempt.pending(store.preference(receiptKey),policy,locked:locked,hours:hours);
      final priorUpload=pending==null?null:await remote._uploaded(folder,pending);
      if (!allowed()) return;
      final _DavAttempt attempt;
      final DateTime completed;
      String? revision;
      if (pending!=null && priorUpload!=null) {
        attempt=pending;
        revision=priorUpload.tag;
        // Recovery time is not the snapshot time. A late confirmation
        // must not defer the next scheduled backup by another interval.
        completed=pending.started;
      } else {
        final lock=locked?await _scheduledLock(_scope(profile,target)):null;
        final Uint8List bytes;
        try {
          if (!allowed()) return;
          bytes=await snapshot(onlyFollows:onlyFollows,lock:lock,current:allowed);
        } finally {
          lock?.dispose();
        }
        if (!allowed()) return;
        if (bytes.isEmpty || bytes.length>DavRemote.maxBytes) {
          throw const Failure(Problem.unavailable,'备份过大，请选择仅关注');
        }
        final filename=_stamp('auto',locked:locked);
        attempt=_DavAttempt(filename,bytes.length,await _DavAttempt.digestOf(bytes),policy);
        if (!allowed()) return;
        store._write(() {
          if (!allowed()) throw const Failure(Problem.cancelled,'已取消备份');
          store.setPreference(receiptKey,attempt.toJson());
        });
        if (!allowed()) return;
        await remote.save(folder,filename,bytes,captureTag:(tag)=>revision=tag);
        completed=DateTime.now();
      }
      uploaded=true;
      // A pause can race a successful upload. Record the receipt in its
      // original slot, but never continue pruning or notify a stale view.
      if (!owns() || !current()) return;
      _unrecorded[slot]=completed;
      final filename=attempt.name;
      final history = store.preference(slot + '.created');
      final owned = <String>{
        filename,
        if (history is List) ...history.whereType<String>().where((e) =>
            (locked ? RegExp(r'^PureLive-auto-\d{13}-[0-9a-f]{24}\.plb$') :
                RegExp(r'^PureLive-auto-\d{13}-[0-9a-f]{24}\.json\.gz$')).hasMatch(e)).take(500),
      }.toList();
      final prior = store.preference(slot + '.versions');
      // Some servers omit ETag on PUT. Keep the upload receipt until
      // retention actually needs proof, never treating a filename as proof.
      final versions = <String,Object>{
        if (prior is Json)
          for (final name in owned)
            if (prior[name] is String || prior[name] is Json) name:prior[name]!,
        filename:revision ?? attempt.toJson(),
      };
      var written=false;
      store._write(() {
        if (!owns() || !current()) return;
        store.setPreference(slot + '.versions',versions);
        store.setPreference(slot + '.created',owned);
        store.setPreference(slot + '.attempt',attemptedAt);
        store.setPreference(slot + '.failures',0);
        store.setPreference(slot + '.last',completed.millisecondsSinceEpoch);
        store.setPreference(receiptKey,null);
        written=true;
      });
      _unrecorded.remove(slot);
      if (!written) return;
      recorded=true;
      if (_reportedSlot==slot) _reportedSlot=null;
      if (!allowed()) return;
      _notify?.call('自动备份已保存到 ' + profile.label);
      await _prune(remote,folder,slot,attempt,owned,versions,allowed);
    } catch (e) {
      // A retention error cannot undo a completed upload. A rejected or
      // abandoned request must not delay an unrelated configuration.
      if (e is Failure && e.kind==Problem.cancelled) return;
      if (claimed && !uploaded && !_disposed) {
        store._write(() {
          if (!owns() || !current()) return;
          // A long timeout must not consume the whole retry interval.
          store.setPreference(slot+'.attempt',DateTime.now().millisecondsSinceEpoch);
          store.setPreference(slot+'.failures',(_failures(slot)+1).clamp(1,_delays.length));
        });
      }
      if (!recorded && !_disposed && policy==profiles.policyVersion) _report(e,ticket);
    } finally {
      if (claimed) {
        if (!_disposed) _receipts.add(null);
        store._write(() {
          if (owns()) {
            store.setPreference(slot + '.lease',0);
            store.setPreference(slot + '.owner',null);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed=true;
    unawaited(_receipts.close());
    _started = false;
    _notify = null;
    reschedule();
  }
}
