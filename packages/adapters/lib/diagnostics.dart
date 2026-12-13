part of 'astra_adapters.dart';

mixin _SystemJournal implements LocalDiagnostics {
  Database get _db;
  Object? preference(String key);
  void setPreference(String key,Object? value);
  void _write(void Function() op);
  final _opened=DateTime.now().millisecondsSinceEpoch;

  @override
  void report(SystemEvent event,{int? status}) {
    try {
      if (preference('enableLocalLog')!=true ||
          event.level.index<ReportLevel.read(preference('logLevel')).index) return;
      final now=DateTime.now().millisecondsSinceEpoch;
      final code=status!=null && status>=100 && status<=599?status:null;
      _write((){
        _db.execute('INSERT INTO runtime_log(at,event,status) VALUES(?,?,?)',[now,event.name,code]);
        _db.execute('DELETE FROM runtime_log WHERE at<? OR rowid <= '
          '(SELECT rowid FROM runtime_log ORDER BY rowid DESC LIMIT 1 OFFSET 500)',
          [now-const Duration(days:7).inMilliseconds]);
      });
    } catch (_) {
      // A busy disk must not turn logging into a playback error.
    }
  }

  @override
  List<SystemRow> entries({required bool session}) {
    final since=session?_opened:DateTime.now().subtract(const Duration(days:7)).millisecondsSinceEpoch;
    final list=<SystemRow>[];
    for (final row in _db.select(
        'SELECT at,event,status FROM runtime_log WHERE at>=? ORDER BY rowid DESC LIMIT 500',[since])) {
      final event=SystemEvent.values.where((e)=>e.name==row['event']).firstOrNull;
      if (event==null) continue;
      final status=row['status'];
      list.add((at:DateTime.fromMillisecondsSinceEpoch(row['at'] as int),event:event,
          status:status is int && status>=100 && status<=599?status:null));
    }
    return list;
  }

  @override
  void erase()=>_db.execute('DELETE FROM runtime_log');

  @override
  void setEndpoint(RouteScope scope,ProxyEndpoint? value,{required bool enabled}) {
    if (enabled && value==null) throw const Failure(Problem.malformed,'请填写有效的代理地址和端口');
    final app=scope==RouteScope.app;
    _write((){
      if (value!=null) {
        setPreference(app?'appProxyHost':'proxyHost',value.host);
        setPreference(app?'appProxyPort':'proxyPort',value.port);
      }
      setPreference(app?'enableAppProxy':'enableProxy',enabled);
    });
    report(SystemEvent.proxy);
  }

  /// Use the declared schema, never dump arbitrary user-maintained values.
  @override
  Json preview() {
    final rows={for (final row in _db.select('SELECT name,data FROM preferences'))
        row['name'] as String:row['data'] as String};
    final safe=<String,Object?>{};
    for (final pair in preferenceRules.entries) {
      final rule=pair.value;
      if (rule.scope==PreferenceScope.internal || !rule.portable) continue;
      final raw=rows[rule.client??pair.key]??rows[pair.key];
      if (raw==null) continue;
      try {
        final value=rule.read(jsonDecode(raw));
        if (value==null) continue;
        safe[pair.key]=switch (value) {
          bool b=>b,
          num n=>n,
          String text when rule.choices?.contains(text)==true=>text,
          List items=>'共 '+items.length.toString()+' 项',
          Map items=>'共 '+items.length.toString()+' 项',
          _=>'已设置（内容已隐藏）',
        };
      } catch (_) { safe[pair.key]='无效值'; }
    }
    return safe;
  }
}
