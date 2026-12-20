import 'dart:async';
import 'dart:io';
import 'dart:typed_data' as typed;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding, AppLifecycleState;
import 'package:astra_contracts/astra_contracts.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

part 'playback_artwork.dart';

class DevicePlayback implements PhonePlayback,RefreshHints,OverlayOptions,OverlayChatSink {
  int? _overlayId;
  int _binding=0;
  final Future<String?> Function()? overlayFace;
  bool _tucked=false;

  @override
  bool overlayVisible(Object owner)=>!_tucked && _overlayId!=null && _inAndroidPicture &&
      identical(owner,_owner) && _decoder!=null && _removedAndroid!=_playId;

  @override
  OverlayPaint? bindOverlayChat(Object owner) {
    final token=_overlayId,id=_playId,output=_lastShape?.$2;
    if (!Platform.isAndroid || token==null || output==null || _lastShape?.$3!=false) return null;
    if (!identical(owner,_owner) || !_inAndroidPicture || _removedAndroid==id || _decoder==null) return null;
    final binding=++_binding;
    bool active()=>binding==_binding && identical(owner,_owner) && _inAndroidPicture && _overlayId==token &&
        _playId==id && _removedAndroid!=id && _lastShape?.$2==output && _decoder!=null;
    Future<List<int>?> paint(Json payload) async {
      if (!active()) return null;
      try {
        final pending=await _channel.invokeListMethod<int>('overlayChat',{
          'id':id,'output':output,'window':token,'paint':payload,
        });
        return active()?pending:null;
      } catch (_) {
        return null;
      }
    }

    // Resolve the selected weight once, off the per-message path. Bind the
    // reply to this window generation even when the same output is reused.
    Future<void> prepare() async {
      String? face;
      try {
        face=await overlayFace?.call();
      } catch (_) {
        // A missing catalogue entry should fall back to the system face.
      }
      if (active()) await paint({'typeface':face??''});
    }
    final ready=prepare();
    var revision=0;
    return (Json payload) async {
      if (payload['clear']==true) revision++;
      if (payload.containsKey('text')) {
        final current=revision;
        await ready;
        if (current!=revision || !overlayVisible(owner)) return const <int>[];
      }
      return paint(payload);
    };
  }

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
  final bool iosPicture;
  bool _inApplePicture=false;
  static Future<bool> supportsPicture() async {
    if (!Platform.isIOS) return false;
    try {
      return await _channel.invokeMethod<bool>('pipSupported')==true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
  final Covers? covers;
  final _artwork=_PlaybackArtwork();
  DevicePlayback(this.desktop,{this.iosPicture=false,this.covers,this.overlayFace}) {
    desktop?.modeChanged=_modes.add;
    if (Platform.isAndroid || Platform.isIOS) {
      _channel.setMethodCallHandler((call) async {
        if (call.method=='media' && call.arguments is Map) {
          final value=call.arguments as Map;
          if (value['id']!=_playId || _removedAndroid==_playId ||
              value.containsKey('texture') && value['texture']!=_last?.$6) return;
          if (Platform.isAndroid && value['command']=='removed') {
            // A launcher may tear down the task without delivering a final
            // onPictureInPictureModeChanged(false). Retire the local state
            // before the stop callback can synchronously detach its owner.
            final owner=_owner;
            final stop=_handler;
            if (owner==null) return;
            _removedAndroid=_playId;
            _reportSerial++;
            _overlayId=null;
            _autoOwners.remove(owner);
            if (_inAndroidPicture) {
              _inAndroidPicture=false;
              _modes.add(WindowMode.dismissed);
            }
            _updateAuto();
            stop?.call(TransportAction.removed);
            return;
          }
          final track=_last?.$7;
          if (track!=null && _decoder!=null) {
            switch(value['command']) {
              case 'previous':if (track.previous) _skip?.call(-1);return;
              case 'next':if (track.next) _skip?.call(1);return;
              case 'seek':
                final ms=value['positionMs'];
                if (ms is int && track.lengthMs>0 && ms>=0 && ms<=track.lengthMs) {
                  _seek?.call(Duration(milliseconds:ms));
                }
                return;
            }
          }
          for (final action in TransportAction.values) {
            if (value['command']==action.name) {
              _handler?.call(action);
              return;
            }
          }
        }
        if (iosPicture && call.method=='pictureAnchorReady' && call.arguments is Map) {
          final texture=(call.arguments as Map)['texture'];
          // Rotation can attach a replacement UIView with the same texture.
          // A previous room's late anchor must not displace the current one.
          if (texture is int && texture>=0) _refreshApplePicture(anchor:texture);
          return;
        }
        if (iosPicture && call.method=='picture' && call.arguments is Map) {
          final fields=call.arguments as Map;
          if (fields['id']!=_playId || _decoder==null || fields['texture']!=_last?.$6) return;
          final mode=switch (fields['mode']) {
            'floating'=>WindowMode.floating,
            'dismissed'=>WindowMode.dismissed,
            'normal'=>WindowMode.normal,
            _=>null,
          };
          if (mode==null || _inApplePicture==(mode==WindowMode.floating)) return;
          _inApplePicture=mode==WindowMode.floating;
          _modes.add(mode);
          return;
        }
        if (Platform.isAndroid && call.method=='overlayPlaced' && call.arguments is Map) {
          final fields=call.arguments as Map;
          final shape=_lastShape;
          if (!_inAndroidPicture || _overlayId==null || fields['window']!=_overlayId ||
              fields['id']!=_playId || _removedAndroid==_playId ||
              _decoder==null || _owner==null || shape==null || shape.$3 || shape.$2==null ||
              shape.$2!=fields['output'] || shape.$1!=fields['ratio'] || _placement==null) return;
          final slot=MiniPlacement.parse(fields['position']);
          final scale=fields['factor'];
          if (slot==null || scale is! num || !scale.isFinite || scale<.25 || scale>4) return;
          _tucked=slot.edge!=null;
          _placed?.call(MiniPlacement.encode(slot.x,slot.y,slot.edge),scale.toDouble());
          return;
        }
        if (Platform.isAndroid && call.method=='androidPicture' && call.arguments is Map) {
          final fields=call.arguments as Map;
          if(fields['id']!=_playId || _owner==null || _removedAndroid==_playId) return;
          final mode=switch(fields['mode']) {
            'floating'=>WindowMode.floating,'normal'=>WindowMode.normal,
            'dismissed'=>WindowMode.dismissed,_=>null,
          };
          if(mode==null || mode==WindowMode.floating && _decoder==null) return;
          _inAndroidPicture=mode==WindowMode.floating;
          final window=fields['window'];
          _overlayId=_inAndroidPicture && window is int && window>0?window:null;
          _tucked=fields['tucked']==true;
          _modes.add(mode);
        }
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
  Object? _waitingFor;
  Decoder? _decoder;
  void Function(TransportAction)? _handler;
  void Function(int)? _skip;
  void Function(Duration)? _seek;
  bool _inAndroidPicture=false;
  OverlayPlacement? _placement;
  void Function(String,double)? _placed;
  int? _removedAndroid;
  PictureTextureChanges? _observed;
  void Function()? _detachPicture;
  int _reportSerial=0;
  (int,int?,bool,double,bool?,bool)? _lastShape;
  int _playId=DateTime.now().microsecondsSinceEpoch & 0x3fffffff;
  (int,bool,bool,bool,SystemMedia?,int?,SystemTrack?)? _last;

  void _watchPicture(Decoder? decoder,bool enabled) {
    final next=enabled && decoder is PictureTextureChanges ? decoder as PictureTextureChanges : null;
    if (identical(next,_observed) && _detachPicture!=null) return;
    _detachPicture?.call();
    _detachPicture=null;
    _observed=next;
    if (next!=null) {
      _detachPicture=next.listenPicture(() {
        if (identical(next,_observed) && identical(next,_decoder)) _refreshApplePicture();
      });
    }
  }

  void _refreshApplePicture({int? anchor}) {
    final state=_last,shape=_lastShape;
    final player=_decoder;
    if (!iosPicture || player is! PictureOutput || _owner==null || state==null || shape==null ||
        state.$1!=_playId || !shape.$3 || shape.$6) return;
    final texture=(player as PictureOutput).pictureTexture;
    if (anchor!=null && texture!=anchor || anchor==null && texture==state.$6) return;
    if (_inApplePicture && texture!=state.$6) {
      _inApplePicture=false;
      _modes.add(WindowMode.normal);
    }
    // Keep the existing command callbacks, metadata and playback clock.
    // Submit the surface before any auto or manual enter request.
    final next=(state.$1,state.$2,state.$3,state.$4,state.$5,texture,state.$7);
    _last=next;
    _sendReport(next,shape,pictureOnly:true);
    _updateAuto();
  }

  @override
  void playback(Object owner, Decoder? decoder,{bool playing=false,bool background=false,int pipRatio=1778,bool systemPip=true,double windowScale=1,
      bool mixing=false,bool waiting=false,Object? waitingFor,bool? muted,SystemMedia? media,void Function(TransportAction)? control,
      SystemTrack? track,void Function(int direction)? skip,void Function(Duration value)? seek,
      OverlayPlacement? placement,void Function(String anchor,double factor)? placed}) {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (decoder==null && !identical(owner,_owner)) return;
    final attached=decoder!=null || waiting;
    // The stop callback can emit final position or volume changes before
    // disposal. Only a new binding or an explicit detach may follow removal.
    if (_removedAndroid==_playId && attached && identical(owner,_owner) &&
        identical(_decoder,decoder) && (!waiting || _waitingFor==waitingFor)) return;
    // Two consecutive opens can both have a null decoder. Retire the
    // pending command target when the room or queue request has changed.
    if (!identical(_decoder,decoder) || !identical(owner,_owner) || !attached ||
        waiting && _waitingFor!=waitingFor) {
      _playId=(_playId+1)&0x7fffffff;
      if (_playId==0) _playId++;
      _removedAndroid=null;
      _overlayId=null;
      if (_inAndroidPicture && (!identical(owner,_owner) || !attached)) {
        _inAndroidPicture=false;
        _modes.add(WindowMode.normal);
      }
    }
    _owner=attached?owner:null;
    _waitingFor=waiting?waitingFor:null;
    _decoder=decoder;
    _handler=attached?control:null;
    _skip=decoder==null?null:skip;
    _seek=decoder==null?null:seek;
    final output=decoder is VideoSurfaceIdentity?(decoder as VideoSurfaceIdentity).outputId:null;
    final layout=(pipRatio.clamp(430,2320).toInt(),output,systemPip,windowScale,
        Platform.isAndroid && decoder!=null?muted:null,waiting);
    final texture=iosPicture && systemPip && decoder is PictureOutput
        ? (decoder as PictureOutput).pictureTexture : null;
    if (iosPicture) _watchPicture(decoder,systemPip && attached && !waiting);
    final state=(attached?_playId:0,playing,background,mixing,attached?media:null,texture,decoder==null?null:track);
    if (_inApplePicture && (_playId!=_last?.$1 || texture!=_last?.$6)) {
      _inApplePicture=false;
      _modes.add(WindowMode.normal);
    }
    _placed=placement==null?null:placed;
    if (state==_last && layout==_lastShape && placement==_placement) return;
    _placement=placement;
    _last=state;
    _lastShape=layout;
    _sendReport(state,layout);
    if (Platform.isAndroid || iosPicture) _updateAuto();
  }

  void _sendReport((int,bool,bool,bool,SystemMedia?,int?,SystemTrack?) state,
      (int,int?,bool,double,bool?,bool) layout,{bool pictureOnly=false}) {
    final showArt=state.$1>0 && state.$3 && !layout.$6 && (!Platform.isIOS || !state.$4);
    final artwork=_artwork.bind(covers,state.$1,showArt?state.$5?.artwork:null);
    unawaited(_report(state,layout,++_reportSerial,artwork,pictureOnly:pictureOnly));
  }

  Future<void> _report((int,bool,bool,bool,SystemMedia?,int?,SystemTrack?) state,
      (int,int?,bool,double,bool?,bool) layout,int serial,int artwork,{required bool pictureOnly}) async {
    bool ok;
    try {
      ok=await _channel.invokeMethod<bool>('playback',{
        'id':state.$1,'playing':state.$2,'background':state.$3,'mixing':state.$4,
        'waiting':layout.$6,'artworkRevision':artwork,'auto':_wantsAuto,
        if (pictureOnly) 'pictureOnly':true,
        if (Platform.isAndroid) ...{
          'ratio':layout.$1,'output':layout.$2,'system':layout.$3,'scale':layout.$4,
          'muted':layout.$5,
          if (_placement case final slot?) ...{'placement':slot.anchor,'preset':slot.preset},
        },
        if (state.$6!=null) 'texture':state.$6,
        if (state.$7 case final track?) ...{
          'timed':true,'queue':track.music,'previous':track.previous,'next':track.next,
          'positionMs':track.positionMs,'lengthMs':track.lengthMs,'rate':track.rate,
        },
        if (state.$5 case final media?) ...{
          'title':media.title,'subtitle':media.subtitle,'live':media.live,
        },
      })==true;
    } catch (_) {
      ok=false;
    }
    if (!ok && serial==_reportSerial && (state.$2 || layout.$6) && state.$3) {
      _handler?.call(TransportAction.unavailable);
    }
  }

  @override
  Stream<WindowMode> get modes => _modes.stream;
  @override
  bool get canFloat => Platform.isAndroid || iosPicture || desktop!=null;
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
    if (!Platform.isAndroid && !iosPicture) return;
    if (auto && on) {
      _autoOwners.add(owner);
    } else {
      _autoOwners.remove(owner);
    }
    _updateAuto();
  }

  bool get _wantsAuto=>_owner!=null && _removedAndroid!=_playId &&
      _decoder!=null && _last?.$2==true &&
      _autoOwners.contains(_owner) && (iosPicture?_last?.$6!=null:_lastShape?.$5!=null);

  void _updateAuto() {
    final desired=_wantsAuto;
    if (desired != _auto) {
      _auto = desired;
      unawaited(
        _channel.invokeMethod<void>('auto',{
          'id':_last?.$1??0,'enabled':desired,
          if (iosPicture) 'texture':_last?.$6??-1,
        }).catchError((Object _) {}),
      );
    }
  }

  @override
  Future<bool> enter() async {
    if (desktop!=null) return desktop!.enterMiniature();
    if (!canFloat) return false;
    try {
      if (iosPicture) {
        _refreshApplePicture();
        final owner=_playId,texture=_last?.$6;
        if (texture==null || _last?.$2!=true) return false;
        final started=await _channel.invokeMethod<bool>('enter',{'id':owner,'texture':texture});
        return started==true && owner==_playId && texture==_last?.$6;
      }
      final id=_playId;
      if (_removedAndroid==id || _last?.$2!=true || _lastShape?.$5==null) return false;
      final ok=await _channel.invokeMethod<bool>('enter',{'id':id});
      return ok==true && _playId==id && _removedAndroid!=id;
    } catch (_) {
      return false;
    }
  }
}

final class MobileScreen implements ScreenControls,SceneBrightness {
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
    if (ticket!=_turn) return;
    bool system=!Platform.isAndroid;
    if (!system) {
      // Pre-Q ignores edgeToEdge. A later fullscreen owner takes precedence
      // over any pending restoration, including a quick switch between rooms.
      try {
        final legacy=await _control.invokeMethod<bool>('legacyBars');
        if (ticket!=_turn) return;
        if (legacy==true) {
          await SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,overlays:SystemUiOverlay.values);
        }
      } on MissingPluginException {
        // Hosts without a version probe keep the standard Flutter mode.
      } on PlatformException {
        // The activity may already have detached.
      }
      if (ticket!=_turn) return;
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
  Future<void> _screenAction(String action) async {
    try { await _control.invokeMethod<void>(action); } catch (_) {}
  }
  @override Future<void> reset()=>_screenAction('reset');
  @override Future<void> suspendBrightness()=>Platform.isIOS?_screenAction('suspendBrightness'):reset();
  @override Future<void> resumeBrightness()=>Platform.isIOS?_screenAction('resumeBrightness'):Future<void>.value();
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
