import 'dart:async';

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';

import 'astra_media.dart';

/// Keep the primary Android surface, clock and decoder pool on Media3.
/// Extra network transports use a Flutter texture from the mpv backend.
final class AndroidStreamDecoder extends MpvDecoder implements AudioFocusOutput {
  AndroidStreamDecoder._({required super.hardware,required super.settings,super.memoryMiB});

  static const _channel=MethodChannel('astra/stream-output');
  static const _other={'rtmp','rtmps','rtsps','mms'};
  static final _audible=<int,AndroidStreamDecoder>{};
  static Future<void>? _preparing;
  static int _sequence=0;

  static Future<Decoder Function()>? select(Line line,bool software,Library settings,int? memoryMiB) {
    if (!_other.contains(line.uri.scheme)) return null;
    return _factory(software,settings,memoryMiB);
  }

  static Future<Decoder Function()> _factory(bool software,Library settings,int? memoryMiB) async {
    final pending=_preparing??=_prepare();
    try {
      await pending;
    } catch (_) {
      if (identical(_preparing,pending)) _preparing=null;
      throw const Failure(Problem.unavailable,'兼容播放内核加载失败');
    }
    return ()=>AndroidStreamDecoder._(hardware:!software && settings.preference('hardware')!=false,
        settings:settings,memoryMiB:memoryMiB);
  }

  static Future<void> _prepare() async {
    final available=await _channel.invokeMethod<bool>('prepare').timeout(const Duration(seconds:8));
    if (available!=true) throw const Failure(Problem.unavailable,'兼容播放内核加载失败');
    MpvDecoder.initialize();
    _channel.setMethodCallHandler(_event);
  }

  static Future<void> _event(MethodCall event) async {
    final args=event.arguments;
    if (event.method=='loss' && args is int) {
      final target=_audible.remove(args);
      if (target==null || target._retired) return;
      target._joined=false;
      target._playing=false;
      target._gain=0;
      target._adjust().ignore();
      target._interrupted?.call();
    } else if (event.method=='gain' && args is Map) {
      final target=_audible[args['id']],gain=args['value'];
      if (target!=null && !target._retired && gain is num && gain.isFinite) {
        target._gain=gain.clamp(0.0,1.0).toDouble();
        target._gainChange++;
        target._adjust().ignore();
      }
    }
  }

  final _id=++_sequence;
  bool _manage=false,_playing=false,_joined=false,_retired=false;
  double _level=100,_gain=1;
  int _gainChange=0;
  void Function()? _interrupted;
  Future<void> _last=Future.value();

  @override
  void singleSession({required bool allowMixing,required void Function() interrupted}) {
    _manage=!allowMixing;
    _interrupted=interrupted;
  }

  Future<void> _leave(bool switching) async {
    final wasPresent=_audible.remove(_id)!=null;
    _joined=false;
    if (!wasPresent) return;
    try {
      await _channel.invokeMethod<void>('leave',{'id':_id,'switching':switching})
          .timeout(const Duration(seconds:2));
    } catch (_) {
      // Native engine teardown also releases its audio-focus participants.
    }
  }

  /// Serialize gain notifications with user and mixer volume changes.
  /// A muted tile gives up its membership before the next tile unmutes.
  Future<void> _adjust() {
    final result=_last.then<void>((_)=>_applyLevel());
    _last=result.catchError((Object _){});
    return result;
  }

  Future<void> _applyLevel() async {
    if (_retired) return;
    if (!_playing || _level<=0) {
      await super.volume(0);
      await _leave(_playing);
      return;
    }
    if (_manage && !_joined) {
      _audible[_id]=this;
      final revision=_gainChange;
      try {
        final gain=await _channel.invokeMethod<double>('join',{'id':_id})
            .timeout(const Duration(seconds:3));
        if (_retired || !identical(_audible[_id],this)) return;
        if (gain==null || !gain.isFinite) throw const Failure(Problem.unavailable,'没有取得音频焦点');
        _joined=true;
        if (_gainChange==revision) _gain=gain.clamp(0.0,1.0).toDouble();
      } catch (_) {
        await _leave(false);
        if (!_retired) throw const Failure(Problem.unavailable,'没有取得音频焦点');
        return;
      }
    }
    if (!_retired) await super.volume(_playing?_level*(_manage?_gain:1.0):0);
  }

  @override
  Future<void> volume(double percent) {
    _level=percent.isFinite?percent.clamp(0.0,150.0).toDouble():0;
    return _adjust();
  }

  @override
  Future<void> open(Line line) async {
    if (_retired) return;
    if (!_other.contains(line.uri.scheme)) throw const Failure(Problem.unsupported,'当前播放内核未提供此协议');
    _playing=true;
    await _adjust();
    if (_retired || !_playing) return;
    await super.open(line);
  }

  @override
  Future<void> pause(bool paused) async {
    if (_retired) return;
    _playing=!paused;
    if (paused) {
      await super.pause(true);
      await _adjust();
    } else {
      await _adjust();
      if (!_retired && _playing) await super.pause(false);
    }
  }

  // Discard transport-specific state before a different station can open.
  @override Future<void> retireForReuse()=>close();

  Future<void>? _closing;
  @override Future<void> close()=>_closing??=_releaseStream();
  Future<void> _releaseStream() async {
    _retired=true;
    _playing=false;
    _interrupted=null;
    final closing=super.close();
    await Future.wait<void>([closing,_leave(false)]);
  }
}
