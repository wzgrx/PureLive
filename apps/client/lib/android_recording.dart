part of 'main.dart';

/// Bridge only the aggregate activity of the archive. No room identities,
/// addresses, authorization or destination paths are sent to the notification.
class _AndroidRecording with WidgetsBindingObserver {
  _AndroidRecording(this.jobs) {
    WidgetsBinding.instance.addObserver(this);
    _port.setMethodCallHandler(_control);
    _subscription=jobs.changes.listen((_)=>_sync(),onDone:_close);
    unawaited(_ready());
  }
  static const _port=MethodChannel('astra/recorder');
  final Recorder jobs;
  final _visits=StreamController<void>();
  Stream<void> get visits=>_visits.stream;
  late final StreamSubscription<void> _subscription;
  (int,int,bool)? _last;
  bool _closed=false,_blocked=false,_available=false;
  int _version=0,_reportedFailures=0;

  Future<void> _failureNotice() async {
    try { await _port.invokeMethod<bool>('failure'); }
    catch (_) { /* The task status is always available in the recording center. */ }
  }

  Future<bool> notifications() async {
    try {return await _port.invokeMethod<bool>('notifications')==true;}
    catch (_) {return false;}
  }
  Future<void> _checkNotifications() async {
    final revision=_version;
    final visible=await notifications();
    if(_closed || _blocked || revision!=_version || (_last?.$1??0)==0) return;
    jobs.reportBackground(visible?null:'系统未显示录制通知，可在录制设置中检查通知权限');
  }

  Future<void> _ready() async {
    try {
      final open=await _port.invokeMethod<bool>('ready');
      if(_closed) return;
      _available=true;
      if(open==true) _visits.add(null);
      _sync();
    } catch (_) {
      if(!_closed) jobs.reportBackground('录制服务尚未连接，请保持应用在前台');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if(_closed || state!=AppLifecycleState.resumed) return;
    if(!_available) {
      unawaited(_ready());
    } else if(_blocked) {
      _blocked=false;
      _last=null;
      _sync();
    } else if((_last?.$1??0)>0) {
      unawaited(_checkNotifications());
    }
  }

  Future<void> _control(MethodCall call) async {
    if(_closed) return;
    switch(call.method) {
      case 'open':
        _visits.add(null);
      case 'stop':
        jobs.stopAll();
      case 'removed':
      case 'timeout':
        _blocked=true;
        _version++;
        jobs.stopAll();
        jobs.reportBackground(call.method=='timeout'?
            '系统后台录制时限已到，正在保存已有内容。返回应用后可以重新开始。':
            '应用已从最近任务移除，正在结束录制');
      case 'unavailable':
        _blocked=true;
        _version++;
        jobs.reportBackground('系统未启动录制服务，请保持应用在前台');
      case 'running':
        _blocked=false;
        unawaited(_checkNotifications());
    }
  }

  void _sync() {
    if(_closed || !_available) return;
    if(_reportedFailures!=jobs.terminalFailures) {
      _reportedFailures=jobs.terminalFailures;
      unawaited(_failureNotice());
    }
    final active=jobs.tasks.where((t)=>t.phase==RecordPhase.recording ||
        t.phase==RecordPhase.stopping).toList();
    final clock=active.map((t)=>t.started?.millisecondsSinceEpoch??0).where((n)=>n>0).toList()..sort();
    final state=(active.length,clock.firstOrNull??0,active.isNotEmpty &&
        active.every((t)=>t.phase==RecordPhase.stopping));
    if(_last==state) return;
    _last=state;
    if(_blocked && active.isNotEmpty) return;
    if(active.isEmpty && WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) {
      _blocked=false;
    }
    final version=++_version;
    unawaited(_send(version,state));
  }

  Future<void> _send(int version,(int,int,bool) state) async {
    var accepted=false;
    try {
      accepted=await _port.invokeMethod<bool>('state',
          {'count':state.$1,'since':state.$2,'saving':state.$3})==true;
    } catch (_) {}
    if(_closed || version!=_version || state.$1==0) return;
    if(!accepted) {
      _blocked=true;
      jobs.reportBackground('录制服务不可用，请保持应用在前台');
    }
  }

  void _close() {
    if(_closed) return;
    _closed=true;
    WidgetsBinding.instance.removeObserver(this);
    _port.setMethodCallHandler(null);
    unawaited(_subscription.cancel());
    unawaited(_visits.close());
    unawaited(_port.invokeMethod<bool>('state',{'count':0}).then<void>((_) {},
        onError:(Object _){ }));
  }
}
