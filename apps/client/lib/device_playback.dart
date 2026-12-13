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
