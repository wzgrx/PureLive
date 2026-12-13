import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:astra_contracts/astra_contracts.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

class DevicePlayback implements PlaybackWindow {
  final DesktopHost? desktop;
  DevicePlayback(this.desktop) {
    desktop?.modeChanged=_modes.add;
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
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
  Future<void> _screen = Future.value();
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
    if (prior != current) {
      _screen = _screen.then((_) async {
        try {
          await WakelockPlus.toggle(enable: current);
        } catch (_) {}
      });
    }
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
