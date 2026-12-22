import 'dart:async';
import 'dart:math' as math;

import 'package:astra_contracts/astra_contracts.dart';
import 'package:flutter/services.dart';

import 'android_flv.dart';
import 'android_playback_audio.dart';
import 'astra_media.dart';

/// Keep the primary Android surface, clock and decoder pool on Media3.
/// Extra transports and incompatible AVC streams use an mpv texture.
final class AndroidStreamDecoder extends MpvDecoder implements AudioFocusOutput, FlvAudioRelayProvider {
  AndroidStreamDecoder._({required super.hardware,required super.settings,super.memoryMiB,
      required this._liveFlv});
  final bool _liveFlv;

  Future<AudioSource?> speechInput() async {
    if (!_liveFlv || _retired) return null;
    final input=await translationInput().timeout(const Duration(seconds:12),onTimeout:()=>null);
    final pipe=input?.relay;
    if (pipe is! AndroidFlvPipe || _retired) return null;
    return AndroidPlaybackAudio(() async=>_retired?null:_id,channel:_channel,flv:pipe);
  }

  @override
  Future<LocalPlaylist?> prepareFlvAudio(Line line) async {
    final prefs=settings;
    // Decide the playback transport once. Caption leases can start or stop
    // later without reopening a stream or consuming another signed URL.
    if (!_liveFlv || _retired || prefs==null || !AndroidFlvPipe.accepts(line.uri) ||
        line.headers.keys.any((k)=>!const {'accept','user-agent','referer','origin','accept-language'}.contains(k.toLowerCase()))) {
      return null;
    }
    try {
      final pipe=await AndroidFlvPipe.bind(line,()=>translationPosition,
          proxy:prefs.route(RouteScope.video,line.uri));
      if (!_retired && prefs.route(RouteScope.video,pipe.entry)==null) return pipe;
      await pipe.close();
    } on Exception {
      // Keep direct playback available when the optional observer cannot bind.
    }
    return null;
  }

  static const _channel=MethodChannel('astra/stream-output');
  static const _other={'rtmp','rtmps','rtsps','mms'};
  static final _audible=<int,AndroidStreamDecoder>{};
  static Future<void>? _preparing;
  static int _sequence=0;

  static Future<Decoder Function()?>? select(Room room, Line line, bool software,
      Library settings, int? memoryMiB) {
    if (_other.contains(line.uri.scheme)) return _factory(software,settings,memoryMiB);
    if (room.id.source!='kuaishou' || room.finitePlayback || room.roomRecording ||
        !_avcLive(line)) return null;
    return _liveFactory(software || settings.preference('hardware')==false,settings,memoryMiB);
  }

  static bool _avcLive(Line line) => (line.uri.scheme=='https' || line.uri.scheme=='http') &&
      line.isFlvStream && !line.audioOnly && !line.mayBeVoice && !line.needsAssembly &&
      (line.codec.isEmpty || line.codec=='avc' || line.codec=='h264');

  // Older MediaCodec can signal successful output while decoding Kuaishou
  // co-hosted AVC as solid green, even with OMX.google.h264.decoder.
  static Future<Decoder Function()?> _liveFactory(bool software, Library settings, int? memoryMiB) async {
    try {
      if (!software && await _channel.invokeMethod<bool>('legacyAvc')!=true) return null;
      return await _factory(true,settings,memoryMiB,liveFlv:true);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on Failure {
      // Media3 remains available if the optional engine cannot load.
      return null;
    }
  }

  static Future<Decoder Function()> _factory(bool software,Library settings,int? memoryMiB,
      {bool liveFlv=false}) async {
    final pending=_preparing??=_prepare();
    try {
      await pending;
    } catch (_) {
      if (identical(_preparing,pending)) _preparing=null;
      throw const Failure(Problem.unavailable,'兼容播放内核加载失败');
    }
    return ()=>AndroidStreamDecoder._(hardware:!software && settings.preference('hardware')!=false,
        settings:settings,memoryMiB:memoryMiB,liveFlv:liveFlv);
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
    if (_retired) return;
    // Android's room level and focus ducking are linear amplitudes. mpv
    // cubes its volume control. Convert once at the backend boundary so
    // switching away from Media3 preserves both levels and the separate dB trim.
    final amplitude=_playing?_level/100*(_manage?_gain:1.0):0.0;
    await super.volume(100.0*math.pow(amplitude,1/3));
  }

  @override
  Future<void> volume(double percent) {
    _level=percent.isFinite?percent.clamp(0.0,150.0).toDouble():0;
    return _adjust();
  }

  @override
  Future<void> open(Line line) async {
    if (_retired) return;
    if (_liveFlv ? !_avcLive(line) : !_other.contains(line.uri.scheme)) throw const Failure(Problem.unsupported,'当前播放内核未提供此协议');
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
