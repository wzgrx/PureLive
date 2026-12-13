part of '../astra_presentation.dart';

/// An application deadline survives route changes, unlike the player timer.
/// Count against the clock, without scheduling a repaint every second.
final class _ExitCountdown extends ChangeNotifier {
  _ExitCountdown(this.store,this.finish);
  final Library store;
  final Future<void> Function() finish;
  DateTime? _deadline;
  Timer? _alarm;
  bool _running=false,_disposed=false,_configured=false;
  int _duration=0;
  bool _enabled=false;
  int get minutes=>preferenceRules['autoShutDownTime']!.normalize(store.preference('autoShutDownTime')) as int;
  bool get enabled=>store.preference('enableAutoShutDownTime')==true;
  DateTime? get deadline=>_deadline;

  void configure({bool restart=false}) {
    if (_disposed) return;
    final nowEnabled=enabled,nowMinutes=minutes;
    if (!restart && _configured && nowEnabled==_enabled && nowMinutes==_duration) {
      _arm();
      return;
    }
    _configured=true;
    _enabled=nowEnabled;
    _duration=nowMinutes;
    _deadline=_enabled?DateTime.now().add(Duration(minutes:_duration)):null;
    _arm();
    notifyListeners();
  }

  void _arm() {
    _alarm?.cancel();
    final target=_deadline;
    if (target==null || _running || _disposed) return;
    final delta=target.difference(DateTime.now());
    _alarm=Timer(delta>const Duration(minutes:5)?const Duration(minutes:5):
        delta.isNegative?Duration.zero:delta,_tick);
  }

  Future<void> _tick() async {
    if (_disposed || _running) return;
    final target=_deadline;
    if (target==null || !enabled || _duration!=minutes) {configure();return;}
    if (target.isAfter(DateTime.now())) {_arm();return;}
    _running=true;
    _deadline=null;
    notifyListeners();
    try {
      await finish();
    } finally {
      _running=false;
      if (!_disposed) _arm();
    }
  }

  @override
  void dispose() {
    _disposed=true;
    _alarm?.cancel();
    super.dispose();
  }
}

extension _ExitPolicy on _ClientState {
  Future<void> _timedExit() async {
    if (!mounted || !s.recorder.owner) return;
    final desktop=s.desktop;
    void explain(String text) {
      final root=navigator.currentState?.overlay?.context;
      if (mounted && root!=null && root.mounted) notice(root,text);
    }
    if (desktop!=null) {
      try { await desktop.requestExit(); } catch (_) { explain('定时退出未完成'); }
      return;
    }
    if (s.recorder.tasks.any((e)=>e.running) || s.recorder.converting.isNotEmpty) {
      explain('正在录制或转码，已取消本次定时退出');
      return;
    }
    final closeActivity=s.operatingSystem=='android';
    void Function()? recover;
    try {
      if (closeActivity) {
        await s.recorder.prepareExit().timeout(const Duration(seconds:8));
        recover=WatchSession.finishJournal(store);
      }
      await _deck?.stop();
      if (!mounted) return;
      final active=playback.currentState;
      if (active!=null && active.mounted) await active.session.sleep();
      if (!mounted) return;
      if (_dock.active) _dock.close();
      navigator.currentState?.popUntil((route)=>route.isFirst);
      if (closeActivity) {
        await SystemNavigator.pop();
      } else {
        if (mounted) select(_landing);
        explain('定时已到，已停止播放并返回首页');
      }
    } catch (_) {
      recover?.call();
      if (closeActivity) s.recorder.cancelExit();
      explain('未能正常退出，请检查正在运行的任务');
    }
  }
}

class _ExitControl extends StatelessWidget {
  const _ExitControl(this.timer,{required this.tv,required this.homeOnly});
  final _ExitCountdown timer;
  final bool tv,homeOnly;
  String get title=>homeOnly?'定时返回首页':'定时退出应用';

  Future<void> _edit(BuildContext context) async {
    while (context.mounted && !timer._disposed) {
      final active=timer.enabled;
      final result=await _systemChoice(context,tv,title,[
        active?'关闭定时':'开启定时','时长 · '+timer.minutes.toString()+' 分钟',
        if (active) '重新计时',
      ],info:homeOnly?'开启后，每次启动从头计时。到时停止播放并返回首页。':
        '开启后，每次启动从头计时。调整时长会重新计时。录制或转码期间保留任务。');
      if (result==null || !context.mounted || timer._disposed) return;
      if (result==1) {
        final raw=await ask(context,'定时时长','1 至 525600 分钟',initial:timer.minutes.toString());
        if (!context.mounted || timer._disposed) return;
        if (raw==null) continue;
        final minutes=int.tryParse(raw);
        if (minutes==null || minutes<1 || minutes>525600) {
          notice(context,'请输入 1 至 525600 的整数');
          continue;
        }
        timer.store.setPreference('autoShutDownTime',minutes);
        timer.configure();
        if (active) return;
        continue;
      }
      if (result==0) timer.store.setPreference('enableAutoShutDownTime',!active);
      timer.configure(restart:true);
      return;
    }
  }

  @override
  Widget build(BuildContext context)=>ListenableBuilder(listenable:timer,builder:(ctx,_) {
    final at=timer.deadline;
    String pad(int v)=>v.toString().padLeft(2,'0');
    final value=at==null?(timer.enabled?'本次已结束':'关闭'):
        pad(at.month)+'/'+pad(at.day)+' '+pad(at.hour)+':'+pad(at.minute);
    return _systemLine(tv,title,()=>_edit(ctx),icon:Icons.timer_outlined,value:value);
  });
}
