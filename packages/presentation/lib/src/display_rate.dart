part of '../astra_presentation.dart';

const _rateModes={'powerSaving':'跟随系统','balanced':'均衡','performance':'优先高刷新率'};
final _rateScopes=Expando<_DisplayRate>();
_DisplayRate _displayRateFor(Services services)=>_rateScopes[services]??=_DisplayRate(services);

/// One writer per host window. The last requested hint wins; reading media
/// metadata cannot bring a paused or superseded player back into the policy.
final class _DisplayRate {
  _DisplayRate(this.s);
  final Services s;
  final _touches=<int>{};
  bool _front=true,_high=false,_closed=false,_writing=false,_matching=false;
  bool _scheduled=false;
  int _epoch=0;
  Timer? _settle,_readAgain;
  StreamSubscription<double?>? _rates;
  String _mode='powerSaving';
  double? _fps;
  Object? _owner;
  Decoder? _player;
  (bool,double?)? _pending,_sent;
  bool get enabled=>s.operatingSystem=='android' && s.window is RefreshHints;
  bool get _balanced=>_front && _mode=='balanced';

  void configure({bool refresh=false}) {
    if (!enabled || _closed) return;
    final rate=s.library.preference('refreshRateMode');
    final mode=_rateModes.containsKey(rate)?rate as String:'powerSaving';
    final match=mode!='powerSaving' && s.library.preference('matchVideoFrameRate')!=false;
    if (refresh) _sent=null;
    if (mode!=_mode) {
      _mode=mode;
      _resetTouches();
    }
    if (_matching!=match) {
      _matching=match;
      _sample();
    }
    _send();
  }
  void foreground(bool active) {
    if (!enabled || _closed) return;
    if (_front!=active) {
      _front=active;
      if (!active) _resetTouches();
      _sample();
    }
    if (active) configure(refresh:true); else _send();
  }

  void playing(Object owner,Decoder? player) {
    if (!enabled || _closed || player==null && !identical(_owner,owner)) return;
    if (identical(_owner,owner) && identical(_player,player)) return;
    _owner=player==null?null:owner;
    _player=player;
    _sample();
    _send();
  }

  void _sample() {
    final ticket=++_epoch,player=_player;
    _fps=null;
    _readAgain?.cancel();
    unawaited(_rates?.cancel());
    _rates=null;
    if (_closed || !_front || !_matching || player is! MediaMetrics) return;
    var revised=false;
    if (player is FrameRateUpdates) {
      _rates=player.videoRates.listen((value) {
        if (_closed || ticket!=_epoch) return;
        revised=true;
        _readAgain?.cancel();
        _fps=VideoMetrics.validRate(value);
        _send();
      });
    }
    Future<void> read(int attempt) async {
      if (_closed || ticket!=_epoch) return;
      double? rate;
      try {
        final info=await player.metrics().timeout(const Duration(seconds:2));
        rate=info?.rate;
      } catch (_) {}
      if (_closed || ticket!=_epoch || revised) return;
      if (VideoMetrics.validRate(rate)!=null) {
        _fps=rate;
        _send();
      } else if (attempt<3) {
        _readAgain=Timer(Duration(seconds:1<<attempt),()=>read(attempt+1));
      }
    }
    unawaited(read(0));
  }

  void begin(int pointer) {
    if (!_balanced) return;
    _touches.add(pointer);
    _settle?.cancel();
    _boost();
  }
  void end(int pointer) {
    if (!_balanced) return;
    _touches.remove(pointer);
    _relax();
  }
  void scroll() {
    if (!_balanced) return;
    _boost();
    _relax();
  }
  void _boost() {
    if (_high) return;
    _high=true;
    _send();
  }
  void _relax() {
    if (_touches.isNotEmpty) return;
    _settle?.cancel();
    _settle=Timer(const Duration(milliseconds:1500),(){
      _high=false;
      _send();
    });
  }
  void _resetTouches() {
    _settle?.cancel();
    _touches.clear();
    _high=false;
  }

  void _send() {
    if (!enabled) return;
    final hint=_front && !_closed && _mode!='powerSaving'
        ? (_mode=='performance' || _high,_fps):(false,null);
    if (_pending==hint || _pending==null && _sent==hint) return;
    _pending=hint;
    if (_scheduled || _writing) return;
    _scheduled=true;
    scheduleMicrotask(_drain);
  }

  Future<void> _drain() async {
    _scheduled=false;
    _writing=true;
    try {
      while (_pending!=null) {
        final next=_pending!;
        _pending=null;
        if (_sent==next) continue;
        try {
          await (s.window as RefreshHints).refresh(high:next.$1,frameRate:next.$2)
              .timeout(const Duration(seconds:2));
          _sent=next;
        } catch (_) {
          _sent=null;
        }
      }
    } finally {
      _writing=false;
    }
  }
  void dispose() {
    _closed=true;
    _resetTouches();
    _readAgain?.cancel();
    unawaited(_rates?.cancel());
    _rates=null;
    _player=null;
    _owner=null;
    _epoch++;
    _send();
  }
}

Widget _rateMode(BuildContext ctx,Services services,bool tv,VoidCallback changed){
  final current=services.library.preference('refreshRateMode');
  return _systemLine(tv,'屏幕刷新率',() async {
    final choice=await _systemChoice(ctx,tv,ClientWords.of(ctx,'屏幕刷新率'),
        [for (final mode in _rateModes.values) ClientWords.of(ctx,mode)],
        selected:_rateModes.keys.toList().indexOf(current is String?current:'powerSaving'),
        info:ClientWords.of(ctx,'均衡模式在触摸或滚动时请求高刷新率，停止操作 1.5 秒后恢复。实际刷新率由设备决定。'));
    if (!ctx.mounted || choice==null) return;
    services.library.setPreference('refreshRateMode',_rateModes.keys.elementAt(choice));
    _displayRateFor(services).configure();
    changed();
  },value:ClientWords.of(ctx,_rateModes[current]??'跟随系统'),icon:Icons.speed);
}

Widget _matchRate(BuildContext ctx,Services services,bool tv,VoidCallback changed) {
  final active=services.library.preference('matchVideoFrameRate')!=false;
  return _systemLine(tv,'匹配视频帧率',(){
    services.library.setPreference('matchVideoFrameRate',!active);
    _displayRateFor(services).configure();
    changed();
  },toggle:active,value:ClientWords.of(ctx,'均衡或高刷新率模式下，优先请求视频帧率的整数倍。'));
}
