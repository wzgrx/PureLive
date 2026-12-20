part of 'main.dart';

Future<Directory?> _androidRecordingFolder() async {
  try {
    final path=await const MethodChannel('astra/host').invokeMethod<String>('recordingFolder');
    if (path==null) return null;
    if (!path.startsWith('/') || path.length>4096) {
      throw const Failure(Problem.malformed,'目录选择器未返回有效的本地路径');
    }
    return Directory(path);
  } on PlatformException catch (error) {
    throw Failure(Problem.unavailable,error.message??'选择录制目录失败，已保留原位置');
  }
}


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
  (int,int,String)? _last;
  bool _closed=false,_blocked=false,_available=false,_connecting=false;
  int _noticeCheck=0;
  int? _unpublished;
  int _version=DateTime.now().microsecondsSinceEpoch,_reportedFailures=0;
  Set<Object> _owners={};

  Future<void> _failureNotice() async {
    try { await _port.invokeMethod<bool>('failure'); }
    catch (_) { /* The task status is always available in the recording center. */ }
  }

  Future<bool> notifications() async {
    try {return await _port.invokeMethod<bool>('notifications')==true;}
    catch (_) {return false;}
  }
  Future<void> _checkNotifications() async {
    final revision=_version,check=++_noticeCheck;
    final visible=_unpublished!=revision && await notifications();
    if(_closed || _blocked || revision!=_version || check!=_noticeCheck || (_last?.$1??0)==0) return;
    jobs.reportBackground(visible?null:'系统未显示录制通知，可在录制设置中检查通知权限');
  }

  Future<void> _ready() async {
    if (_connecting || _available || _closed) return;
    _connecting=true;
    try {
      final open=await _port.invokeMethod<bool>('ready');
      if(_closed) return;
      _available=true;
      if(open==true) _visits.add(null);
      _sync();
    } catch (_) {
      if(!_closed) jobs.reportBackground('录制服务尚未连接，请保持应用在前台');
    } finally {
      _connecting=false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if(_closed || state!=AppLifecycleState.resumed) return;
    jobs.resumeAfterSystemInterruption();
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
        // Read the membership again before honouring an action queued by
        // Android. The visible count can stay the same across a room swap.
        _sync();
        if (call.arguments!=_version || (_last?.$1??0)==0 || _blocked) return;
        jobs.stopNotificationCaptures(_owners);
      case 'removed':
      case 'timeout':
        // A service retired by Android can report its end after the next
        // recording has already acquired another revision of the service.
        if (call.arguments!=_version || (_last?.$1??0)==0) return;
        _blocked=true;
        _version++;
        jobs.interruptForSystem();
        // A queued system event can arrive after the return to the app.
        if (WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) {
          _blocked=false;
          _last=null;
          jobs.resumeAfterSystemInterruption();
          _sync();
        }
        jobs.reportBackground(call.method=='timeout'?
            '系统后台录制时限已到，正在保存已有内容。返回应用后可以重新开始。':
            '应用已从最近任务移除，正在结束录制');
      case 'unavailable':
        if (call.arguments!=_version || (_last?.$1??0)==0) return;
        _blocked=true;
        _version++;
        jobs.reportBackground('系统未启动录制服务，请保持应用在前台');
      case 'noticeUnavailable':
      case 'running':
        if (call.arguments!=_version || (_last?.$1??0)==0) return;
        _blocked=false;
        _unpublished=call.method=='noticeUnavailable'?_version:null;
        unawaited(_checkNotifications());
    }
  }

  void _sync() {
    if(_closed || !_available) return;
    if(_reportedFailures!=jobs.terminalFailures) {
      _reportedFailures=jobs.terminalFailures;
      unawaited(_failureNotice());
    }
    // Keep one continuous service across a short reconnect and the
    // transition from writer flush to MP4 packaging. No idle polling.
    var active=0,waiting=0,opening=0,saving=0;
    int? earliest;
    for (final t in jobs.tasks) {
      if (t.phase==RecordPhase.recording) {
        active++;
        final start=t.started?.millisecondsSinceEpoch;
        if (start!=null && start>0 && (earliest==null || start<earliest)) earliest=start;
      } else if (t.reconnecting) {
        waiting++;
      } else if (t.startingCapture) {
        opening++;
      } else if (t.phase==RecordPhase.stopping && !t.exporting) {
        saving++;
      }
    }
    final packing=jobs.converting.length;
    final phase=active>0?'writing':waiting>0?'retry':opening>0?'starting':
        saving>0?'saving':packing>0?'packing':'idle';
    final count=active>0?active:waiting+opening+saving+packing;
    final since=count==0?0:earliest??((_last?.$2??0)>0?_last!.$2:DateTime.now().millisecondsSinceEpoch);
    final state=(count,since,phase);
    final owners=jobs.notificationCaptures;
    if (_last==state && _owners.length==owners.length && _owners.containsAll(owners)) return;
    _owners=owners;
    _last=state;
    if(_blocked && count>0) return;
    if(count==0 && WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed) {
      _blocked=false;
    }
    final version=++_version;
    unawaited(_send(version,state));
  }

  Future<void> _send(int version,(int,int,String) state) async {
    var accepted=false;
    try {
      accepted=await _port.invokeMethod<bool>('state',
          {'count':state.$1,'since':state.$2,'phase':state.$3,'revision':version,
            'saving':state.$3=='saving' || state.$3=='packing'})==true;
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
    _owners.clear();
    WidgetsBinding.instance.removeObserver(this);
    _port.setMethodCallHandler(null);
    unawaited(_subscription.cancel());
    unawaited(_visits.close());
    unawaited(_port.invokeMethod<bool>('state',{'count':0}).then<void>((_) {},
        onError:(Object _){ }));
  }
}
