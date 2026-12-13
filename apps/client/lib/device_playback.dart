import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding, AppLifecycleState;
import 'package:astra_contracts/astra_contracts.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class DevicePlayback implements PhonePlayback,RefreshHints,OverlayOptions {
  @override
  Future<bool> allowed() async {
    if (!Platform.isAndroid) return false;
    try { return await _channel.invokeMethod<bool>('overlayAllowed')??false; }
    catch (_) { return false; }
  }
  @override
  Future<bool> manage() async {
    if (!Platform.isAndroid) return false;
    try { return await _channel.invokeMethod<bool>('overlaySettings')??false; }
    catch (_) { return false; }
  }
  @override
  Future<void> refresh({required bool high,double? frameRate}) async {
    if (Platform.isAndroid) {
      await const MethodChannel('astra/controls').invokeMethod<void>(
          'displayRate',{'high':high,'fps':frameRate});
    }
  }

  final DesktopHost? desktop;
  DevicePlayback(this.desktop) {
    desktop?.modeChanged=_modes.add;
    if (Platform.isAndroid || Platform.isIOS) {
      _channel.setMethodCallHandler((call) async {
        if (call.method=='media' && call.arguments is Map) {
          final value=call.arguments as Map;
          if (value['id']!=_playId) return;
          for (final action in TransportAction.values) {
            if (value['command']==action.name) {
              _handler?.call(action);
              return;
            }
          }
        }
        if (call.method == 'pip')
          _modes.add(
            call.arguments == true ? WindowMode.floating : WindowMode.normal,
          );
        if (call.method == 'dismiss') _modes.add(WindowMode.dismissed);
      });
    }
  }
  static const _channel = MethodChannel('astra/window');
  final _modes = StreamController<WindowMode>.broadcast();
  final _watching = <Object>{};
  final _autoOwners = <Object>{};
  bool _auto = false;
  final _screen = _VideoWake();
  Object? _owner;
  Decoder? _decoder;
  void Function(TransportAction)? _handler;
  (int,int?,bool,double)? _lastShape;
  int _playId=DateTime.now().microsecondsSinceEpoch & 0x3fffffff;
  (int,bool,bool,bool)? _last;

  @override
  void playback(Object owner, Decoder? decoder,{bool playing=false,bool background=false,int pipRatio=1778,bool systemPip=true,double windowScale=1,
      bool mixing=false,void Function(TransportAction)? control}) {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (decoder==null && !identical(owner,_owner)) return;
    if (!identical(_decoder,decoder) || !identical(owner,_owner)) {
      _playId=(_playId+1)&0x7fffffff;
      if (_playId==0) _playId++;
    }
    _owner=decoder==null ? null : owner;
    _decoder=decoder;
    _handler=control;
    if (Platform.isAndroid) {
      final shape=decoder==null?1778:pipRatio.clamp(430,2320).toInt();
      final output=decoder is VideoSurfaceIdentity?(decoder as VideoSurfaceIdentity).outputId:null;
      final layout=(shape,output,systemPip,windowScale);
      if (layout!=_lastShape) {
        _lastShape=layout;
        unawaited(_channel.invokeMethod<void>('shape',{
          'ratio':shape,'output':output,'system':systemPip,'scale':windowScale,
        }).catchError((Object _) {
          if (_lastShape==layout) _lastShape=null;
        }));
      }
    }
    final state=(decoder==null ? 0 : _playId,playing,background,mixing);
    if (state==_last) return;
    _last=state;
    unawaited(_report(state));
  }

  Future<void> _report((int,bool,bool,bool) state) async {
    bool ok;
    try {
      ok=await _channel.invokeMethod<bool>('playback',{
        'id':state.$1,'playing':state.$2,'background':state.$3,'mixing':state.$4,
      })==true;
    } catch (_) {
      ok=false;
    }
    if (!ok && _last==state && state.$2 && state.$3) _handler?.call(TransportAction.unavailable);
  }

  @override
  Stream<WindowMode> get modes => _modes.stream;
  @override
  bool get canFloat => Platform.isAndroid || desktop!=null;
  @override
  void active(
    Object owner, {
    required bool on,
    required bool auto,
    required bool awake,
  }) {
    final prior = _watching.isNotEmpty;
    if (on && awake) {
      _watching.add(owner);
    } else {
      _watching.remove(owner);
    }
    final current = _watching.isNotEmpty;
    if (prior != current) _screen.watch(current);
    if (!Platform.isAndroid) return;
    if (auto && on) {
      _autoOwners.add(owner);
    } else {
      _autoOwners.remove(owner);
    }
    final desired = _autoOwners.isNotEmpty;
    if (desired != _auto) {
      _auto = desired;
      unawaited(
        _channel.invokeMethod<void>('auto', desired).catchError((Object _) {}),
      );
    }
  }

  @override
  Future<bool> enter() async {
    if (desktop!=null) return desktop!.enterMiniature();
    if (!canFloat) return false;
    try {
      return await _channel.invokeMethod<bool>('enter') ?? false;
    } catch (_) {
      return false;
    }
  }
}

final class MobileScreen implements ScreenControls {
  static const _control=MethodChannel('astra/controls');
  final _landscape=const [DeviceOrientation.landscapeLeft,DeviceOrientation.landscapeRight];
  Object? _owner;
  int _turn=0;
  bool _sideways=false;
  Timer? _restore;
  Future<void> _axis(int ticket,String target) async {
    if (_turn!=ticket) return;
    try {
      await SystemChrome.setPreferredOrientations(switch(target) {
        'portrait'=>const [DeviceOrientation.portraitUp],
        'landscape'=>_landscape,
        _=>const <DeviceOrientation>[],
      });
      if (ticket==_turn && target=='landscape' && Platform.isAndroid) {
        await _control.invokeMethod<void>('landscape');
      }
    } catch (_) { /* Some tablet configurations are managed by the system. */ }
  }

  @override
  Future<void> enterVideo(Object owner,{required bool wasWide,required String target}) async {
    _restore?.cancel();
    final ticket=++_turn;
    if (!identical(_owner,owner)) _sideways=wasWide;
    _owner=owner;
    await _axis(ticket,target);
    if (_turn==ticket) {
      try { await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky); } catch (_) {}
    }
  }
  @override
  Future<void> leaveVideo(Object owner) async {
    if (!identical(owner,_owner)) return;
    _owner=null;
    final ticket=++_turn;
    try {await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);} catch (_) {}
    bool system=!Platform.isAndroid;
    if (!system) {
      try {system=await _control.invokeMethod<bool>('rotates')??false;} catch (_) {}
    }
    if (_turn!=ticket) return;
    if (system) {
      await _axis(ticket,'system');
    } else {
      await _axis(ticket,_sideways?'landscape':'portrait');
      if (ticket==_turn) _restore=Timer(const Duration(seconds:3),()=>_axis(ticket,'system'));
    }
  }
  Future<double?> _value(String kind,double? level) async {
    try {
      return (await _control.invokeMethod<num>(kind,level))?.toDouble();
    } catch (_) { return null; }
  }
  @override Future<double?> volume([double? level])=>_value('volume',level);
  @override Future<double?> brightness([double? level])=>_value('brightness',level);
  @override Future<int?> battery() async=>(await _value('battery',null))?.toInt();
  @override Future<void> reset() async {
    try { await _control.invokeMethod<void>('reset'); } catch (_) {}
  }
}

/// Owns a single native lock independently of the number of visible players.
/// Changes during a slow platform call replace the pending target.
final class _VideoWake {
  AppLifecycleListener? _observer;
  Timer? _check;
  bool _visible = false;
  bool _busy = false;
  bool _pending = false;
  int _failures = 0;
  bool get _wanted => _observer != null && _visible;

  void watch(bool playing) {
    if (playing) {
      _observer ??= AppLifecycleListener(onStateChange:_lifecycle);
      _lifecycle(WidgetsBinding.instance.lifecycleState);
    } else {
      _observer?.dispose();
      _observer = null;
      _visible = false;
      _request();
    }
  }

  void _lifecycle(AppLifecycleState? phase) {
    _visible = phase == null || phase == AppLifecycleState.resumed ||
        phase == AppLifecycleState.inactive;
    _request();
  }

  void _request() {
    _check?.cancel();
    _check = null;
    _pending = true;
    if (!_busy) unawaited(_apply());
  }

  Future<void> _apply() async {
    _busy = true;
    try {
      while (_pending) {
        _pending = false;
        final target = _wanted;
        try {
          await WakelockPlus.toggle(enable:target);
          if (_pending) continue;
          if (target && !await WakelockPlus.enabled) {
            // An idle-timer assertion may have expired while backgrounded.
            if (_pending) continue;
            await WakelockPlus.disable();
            if (_pending || !_wanted) continue;
            await WakelockPlus.enable();
            if (!await WakelockPlus.enabled) throw StateError('wake');
          }
          _failures = 0;
        } catch (_) {
          _failures++;
        }
      }
    } finally {
      _busy = false;
      if (_wanted || _failures > 0 && _failures <= 3) {
        final wait = switch (_failures) { 1 => 1, 2 => 2, 3 => 5, _ => 15 };
        _check = Timer(Duration(seconds:wait),_request);
      }
    }
  }
}
