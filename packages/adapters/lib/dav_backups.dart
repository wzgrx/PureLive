part of 'astra_adapters.dart';

/// A server selection and a backup policy belong to one installation.
/// Automatic uploads are disabled until explicitly enabled for that server.
final class DavBackups implements ForegroundBackup {
  DavBackups(this.profiles);
  final DavProfiles profiles;
  RoomStore get store => profiles.store;
  Timer? _warm,_interval;
  bool _started = false,_running = false,_reported = false;
  int _revision = 0;
  void Function(String)? _notify;
  Object _option(String key) => preferenceRules[key]!.normalize(store.preference(key));
  int get hours => _option('webdavAutoBackupHours') as int;
  int get keep => _option('webdavAutoBackupKeep') as int;
  String get directory => _option('webdavAutoBackupFolder') as String;
  bool get active => _option('webdavAutoBackupEnabled') == true;
  bool get follows => _option('webdavAutoBackupScope') == 'follows';
  static List<String> path(String value) {
    final words = value.trim().split('/');
    if (words.isEmpty || words.length > 8 || !words.every(DavEndpoint.validSegment)) {
      throw const FormatException('请填写相对目录，最多八层');
    }
    return words;
  }

  void change({required String directory,required bool enable,required int hours,
      required int keep,required bool follows}) {
    final name = path(directory).join('/');
    if (enable && profiles.selected == null) throw const FormatException('请先选择要使用的服务器');
    store._write(() {
      for (final item in {
        'webdavAutoBackupEnabled':enable,'webdavAutoBackupHours':hours.clamp(1,168),
        'webdavAutoBackupKeep':keep.clamp(1,100),'webdavAutoBackupFolder':name,
        'webdavAutoBackupScope':follows ? 'follows' : 'all','webdavAutoBackupIncludeAccounts':false,
      }.entries) {
        store.setPreference(item.key,item.value);
      }
    });
    reschedule();
  }

  @override
  void foreground(bool active,void Function(String) notify) {
    _started = active;
    _notify = active ? notify : null;
    reschedule();
  }

  void reschedule() {
    _revision++;
    _warm?.cancel();
    _interval?.cancel();
    if (!_started || !active) return;
    _warm = Timer(const Duration(seconds:3),() => unawaited(check()));
    _interval = Timer.periodic(const Duration(minutes:15),(_) => unawaited(check()));
  }

  static String _nonce() {
    final random = Random.secure();
    return List.generate(12,(_) => random.nextInt(256).toRadixString(16).padLeft(2,'0')).join();
  }

  Uint8List snapshot({required bool onlyFollows}) {
    final data = utf8.encode(onlyFollows ? store.exportFavorites() : store.exportProfile());
    if (data.length > DavRemote.maxBytes) throw const Failure(Problem.unavailable,'资料超过 32 MB，请尝试仅关注');
    return Uint8List.fromList(gzip.encode(data));
  }

  String _stamp(String type) =>
      'PureLive-' + type + '-' + DateTime.now().toUtc().millisecondsSinceEpoch.toString() + '-' + _nonce() + '.json.gz';

  Future<void> manual(DavRemote remote,List<String> folder,{required bool onlyFollows}) =>
      remote.save(folder,_stamp(onlyFollows ? 'follows' : 'manual'),snapshot(onlyFollows:onlyFollows));

  String _slot(DavEndpoint profile) => 'dav.backup.' +
      sha256.convert(utf8.encode(jsonEncode([profile.id,directory,follows]))).toString();
  DateTime? last(DavEndpoint server) {
    final at = store.preference(_slot(server) + '.last');
    return at is int ? DateTime.fromMillisecondsSinceEpoch(at) : null;
  }

  Future<void> check() async {
    if (_running || !_started || !active) return;
    final profile = profiles.selected;
    if (profile == null || !profiles.ready(profile)) return;
    final ticket = _revision;
    final slot = _slot(profile);
    final token = _nonce();
    bool claimed = false;
    _running = true;
    bool allowed() => _started && ticket == _revision && active && profiles.selected?.id == profile.id &&
        store.preference(slot + '.owner') == token;
    try {
      store._write(() {
        final now = DateTime.now();
        final done = last(profile);
        if (done != null && now.difference(done) < Duration(hours:hours)) return;
        final until = store.preference(slot + '.lease');
        if (until is int && until > now.millisecondsSinceEpoch &&
            until <= now.add(const Duration(minutes:20)).millisecondsSinceEpoch) return;
        store.setPreference(slot + '.owner',token);
        store.setPreference(slot + '.lease',now.add(const Duration(minutes:20)).millisecondsSinceEpoch);
        claimed = true;
      });
      if (!claimed) return;
      final folder = path(directory);
      final remote = DavRemote(profile,await profiles.login(profile));
      for (int i = 1;i <= folder.length;i++) {
        if (!allowed()) return;
        await remote.create(folder.take(i).toList());
      }
      if (!allowed()) return;
      final filename = _stamp('auto');
      String? revision;
      await remote.save(folder,filename,snapshot(onlyFollows:follows),captureTag:(tag) => revision = tag);
      if (store.preference(slot + '.owner') != token) return;
      final history = store.preference(slot + '.created');
      final owned = <String>[
        filename,
        if (history is List) ...history.whereType<String>().where((e) =>
            RegExp(r'^PureLive-auto-\d{13}-[0-9a-f]{24}\.json\.gz$').hasMatch(e)).take(500),
      ];
      final prior = store.preference(slot + '.versions');
      final versions = <String,String>{
        for (final name in owned)
          if (prior is Json && prior[name] is String) name:prior[name] as String,
        if (revision != null) filename:revision!,
      };
      store._write(() {
        store.setPreference(slot + '.versions',versions);
        store.setPreference(slot + '.created',owned);
        store.setPreference(slot + '.last',DateTime.now().millisecondsSinceEpoch);
      });
      if (!allowed()) return;
      _notify?.call('自动备份已保存到 ' + profile.label);
      if (owned.length <= keep) return;
      final rows = await remote.list(folder);
      final files = {for (final row in rows) if (!row.folder) row.name:row};
      if (revision == null || files[filename]?.tag != revision) return;
      for (final name in owned.skip(keep).toList()) {
        if (!allowed()) return;
        final previous = files[name];
        // If the server lacks a strong ETag, prefer keeping an extra copy.
        if (previous != null && (previous.tag == null || versions[name] != previous.tag)) continue;
        if (previous != null) await remote.remove(folder,previous);
        versions.remove(name);
        owned.remove(name);
      }
      if (allowed()) {
        store._write(() {
          store.setPreference(slot + '.versions',versions);
          store.setPreference(slot + '.created',owned);
        });
      }
    } catch (e) {
      if (_started && !_reported && ticket == _revision) {
        _reported = true;
        _notify?.call(e is Failure ? e.description : '自动备份未完全完成，请检查目录设置');
      }
    } finally {
      _running = false;
      if (claimed) {
        store._write(() {
          if (store.preference(slot + '.owner') == token) {
            store.setPreference(slot + '.lease',0);
            store.setPreference(slot + '.owner',null);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _started = false;
    _notify = null;
    reschedule();
  }
}
