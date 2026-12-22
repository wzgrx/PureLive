part of 'main.dart';

/// A call always belongs to one paired endpoint and one video direction.
/// The peer does not grant consent, select a source or cause OS capture.
class _MirrorCall {
  _MirrorCall(this.serial,this.sending,this.device,this.client,this.name,this.navigator);
  final NavigatorState navigator;
  Route<void>? route;
  final int serial;
  final bool sending;
  final MirrorPeer? device;
  final Handset? client;
  final String name;
  final watch=Stopwatch()..start();
  Duration seen=Duration.zero;
  String? id;
  bool armed=false,negotiating=false,connected=false,painted=false,detached=false;
  rtc.RTCPeerConnection? peer;
  rtc.RTCDataChannel? presence;
  rtc.MediaStream? local,incoming;
  rtc.MediaStreamTrack? track;
  bool takingPicture=false;
  _MirrorMovie? movie;
  String note='';
  rtc.RTCVideoRenderer? renderer;
  Future<ResumeAfterMirror?>? suspension;
  StreamSubscription<String>? revoked;
  Timer? timer;
}

class _ScreenLink extends ChangeNotifier implements MirrorSignals {
  _ScreenLink(this.host) {
    host.mediaRemote.mirror=this;
    if (Platform.isAndroid || Platform.isIOS) _movieChannel.setMethodCallHandler((event) async {
      final movie=current?.movie;
      if (event.method=='failed' && movie!=null && event.arguments==movie._nativeOwner) {
        await movie.stop();
      }
    });
    if (Platform.isAndroid) _native.setMethodCallHandler((call) async {
      if (call.method=='stop' && current?.serial==call.arguments) await stop();
    });
    _life=AppLifecycleListener(onResume:_refresh,onHide:() {
      final call=current;
      if (call!=null && !choosing) unawaited(stop());
    });
  }
  static const _movieChannel=MethodChannel('astra/mirror_movie');
  static const _native=MethodChannel('astra/screen_share');
  final Host host;
  static const _heartbeat = Duration(seconds:2);
  late final AppLifecycleListener _life;
  DesktopHost? _desktop;
  StreamSubscription<WindowMode>? _windowModes;
  bool get _foreground=>_desktop?.playbackHidden!=true &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;

  // On Windows minimizing can leave Flutter at inactive. Unlike ordinary
  // focus changes, the shell's minimize event confirms the view is hidden.
  void bindDesktop(DevicePlayback playback) {
    if (_disposed) return;
    unawaited(_windowModes?.cancel());
    _desktop=playback.desktop;
    _windowModes=playback.modes.listen((mode) {
      if (mode==WindowMode.minimized && current!=null) unawaited(stop());
    });
  }

  int _serial=0;
  bool _disposed=false,choosing=false,closing=false;
  _MirrorCall? current;
  String status='';
  @override
  bool get occupied=>current!=null || closing || choosing;
  @override
  String? offeredTo(MirrorPeer peer) {
    final call=current;
    if (call==null || !identical(peer,call.device) || !call.armed) return null;
    return call.sending?'view':'push';
  }
  @override
  void revoke(MirrorPeer peer) {
    if (identical(current?.device,peer)) unawaited(stop());
  }
  void _refresh() { if (!_disposed) notifyListeners(); }
  bool _owns(_MirrorCall call)=>!_disposed && identical(current,call);
  void _guard(_MirrorCall call) {
    if (!_owns(call)) throw const Failure(Problem.cancelled,'本次共享已结束');
  }
  void _touch(_MirrorCall call) {
    call.seen=call.watch.elapsed;
    if (!call.connected) {call.connected=true;_refresh();}
  }

  Future<void> begin(BuildContext context,{required bool sending,MirrorPeer? device,Handset? client}) async {
    if (occupied || _disposed || (device==null)==(client==null)) return;
    if (host.movie?.active==true) {
      notice(context,'请先结束本机录屏');
      return;
    }
    final name=device?.title??client!.endpoint.authority;
    final answer=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:AstraText(sending?'共享本机画面？':'接收屏幕镜像？'),scrollable:true,
      content:Text([
        ClientWords.of(ctx,'配对设备  {name}',args:{'name':name}),
        ClientWords.of(ctx,sending?
          '仅共享画面，不传声音。对方可以保存截图或录像。请先关闭私人消息和其他敏感内容，只在可信局域网中共享。':
          '只接收这一台设备的画面。当前直播会暂停，结束后尝试恢复。'),
        if (!sending && Platform.isAndroid)
          ClientWords.of(ctx,'手动截图优先保存到系统相册的 PureLive 文件夹。'),
        if (device!=null)
          ClientWords.of(ctx,'本次允许仅有效一次，请在一分钟内从对端连接。'),
      ].join('\n\n')),
      actions:[
        TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:AstraText(sending?'选择共享画面':'允许接收')),
      ]));
    if (answer!=true || !context.mounted || occupied || _disposed ||
        ModalRoute.of(context)?.isCurrent!=true ||
        !_foreground ||
        host.movie?.active==true || device!=null && !host.mediaRemote.devices.contains(device)) return;
    final call=_MirrorCall(++_serial,sending,device,client,name,Navigator.of(context,rootNavigator:true));
    current=call;
    status='';
    _refresh();
    try {
      if (sending) {
        // The receiver may have withdrawn its invitation while our confirmation
        // dialog was open. Check again before requesting system capture.
        if (client!=null) {
          final latest=await client.status().timeout(const Duration(seconds:6));
          _guard(call);
          if (latest['mirror']!='push') {
            throw const Failure(Problem.cancelled,'共享邀请已失效，请对方重新邀请');
          }
          if (!context.mounted || !_foreground || ModalRoute.of(context)?.isCurrent!=true ||
              host.movie?.active==true) {
            throw const Failure(Problem.cancelled,'本次共享已结束');
          }
        }
        choosing=true;
        _refresh();
        try { await _capture(context,call); }
        finally {choosing=false;_refresh();}
      }
      _guard(call);
      if (_desktop?.playbackHidden==true || WidgetsBinding.instance.lifecycleState==AppLifecycleState.hidden ||
          WidgetsBinding.instance.lifecycleState==AppLifecycleState.paused) {
        throw const Failure(Problem.cancelled,'应用已离开前台');
      }
      call.watch.reset();
      call.timer=Timer.periodic(_heartbeat,(_)=>_check(call));
      if (device!=null) {
        call.armed=true;
        _refresh();
        return;
      }
      call.negotiating=true;
      _refresh();
      if (sending) {
        final peer=await _connect(call);
        final offer=await _describe(call,peer,true);
        final answer=await client!.mirror('push',offer);
        _guard(call);
        call.id=_readId(answer);
        await peer.setRemoteDescription(_video(answer,'answer'));
      } else {
        final offer=await client!.mirror('view',{});
        _guard(call);
        call.id=_readId(offer);
        final peer=await _connect(call);
        await peer.setRemoteDescription(_video(offer,'offer'));
        final answer=await _describe(call,peer,false);
        _guard(call);
        await client.mirror('answer',answer);
      }
    } catch (e) {
      if (_owns(call)) await stop(reason:e is Failure?e.description:'镜像连接未完成，请确认设备仍在前台且处于同一局域网');
    }
  }

  void _check(_MirrorCall call) {
    if (!_owns(call)) return;
    if (call.device!=null && !host.mediaRemote.devices.contains(call.device)) {
      unawaited(stop());return;
    }
    final elapsed=call.watch.elapsed;
    if (call.armed) {
      if (elapsed.inSeconds>=60) unawaited(stop(reason:'等待超时，请重新选择设备'));
      return;
    }
    if ((elapsed-call.seen).inSeconds>(call.connected?15:32) ||
        (!call.sending && !call.painted && elapsed.inSeconds>35)) {
      unawaited(stop(reason:'画面连接已中断'));return;
    }
    final channel=call.presence;
    if (channel?.state==rtc.RTCDataChannelState.RTCDataChannelOpen) {
      channel!.send(rtc.RTCDataChannelMessage('ping')).ignore();
    }
  }

  Future<void> _capture(BuildContext context,_MirrorCall call) async {
    final stopped=<String>{};
    String? source;
    if (Platform.isAndroid) {
      await host.movie?.permission();
      _guard(call);
      if (!await rtc.Helper.requestCapturePermission()) {
        throw const Failure(Problem.cancelled,'未授权屏幕共享');
      }
      _guard(call);
      final started=await _native.invokeMethod<bool>('begin',call.serial);
      if (started!=true) throw const Failure(Problem.unavailable,'请允许屏幕共享通知，并重新授权');
    } else if (!Platform.isIOS) {
      if (Platform.isMacOS && !await rtc.Helper.requestCapturePermission()) {
        throw const Failure(Problem.unavailable,'请在系统设置中允许屏幕录制');
      }
      _guard(call);
      final choices=await rtc.desktopCapturer.getSources(types:[rtc.SourceType.Window,rtc.SourceType.Screen]);
      _guard(call);
      if (choices.isEmpty || !context.mounted) throw const Failure(Problem.unavailable,'没有可共享的窗口或屏幕');
      String? chosen;
      source=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,draw){
        final selected=choices.where((item)=>item.id==chosen).firstOrNull;
        return AlertDialog(title:const Text('选择共享内容'),scrollable:true,
          content:SizedBox(width:580,child:Column(mainAxisSize:MainAxisSize.min,
              crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('仅将所选画面发送给「'+call.name+'」，不会共享声音。'),
            for (final type in [rtc.SourceType.Window,rtc.SourceType.Screen])
              if (choices.any((item)=>item.type==type)) ...[
                Padding(padding:const EdgeInsets.fromLTRB(12,12,12,4),child:Text(
                    type==rtc.SourceType.Window?'单个窗口':'整个屏幕',style:Theme.of(ctx).textTheme.titleSmall)),
                for (final item in choices.where((item)=>item.type==type))
                  ListTile(leading:Icon(type==rtc.SourceType.Window?Icons.web_asset:Icons.desktop_windows_outlined),
                    title:Text(item.name,maxLines:2,overflow:TextOverflow.ellipsis),
                    selected:item.id==chosen,trailing:item.id==chosen?const Icon(Icons.check):null,
                    onTap:()=>draw(()=>chosen=item.id)),
              ],
          ])),
          actions:[
            TextButton(autofocus:true,onPressed:()=>Navigator.pop(ctx),child:const AstraText('取消')),
            FilledButton(onPressed:selected==null?null:()=>Navigator.pop(ctx,selected.id),child:const Text('开始共享')),
          ]);
      }));
      if (source==null) throw const Failure(Problem.cancelled,'已取消共享');
    }
    _guard(call);
    if (Platform.isIOS || Platform.isAndroid) {
      call.revoked=rtc.ScreenCaptureEvents.stopped.listen((id) {
        if (!_owns(call)) return;
        if (call.local==null) {
          if (stopped.length<64) stopped.add(id);
        } else if (call.local!.getVideoTracks().any((t)=>t.id==id)) {
          unawaited(stop(reason:'系统已结束共享'));
        }
      });
    }
    final stream=await rtc.navigator.mediaDevices.getDisplayMedia({
      'audio':false,'video':source==null?true:{
        'deviceId':{'exact':source},'mandatory':{'frameRate':15.0},
      },
    });
    if (!_owns(call)) {await _release(stream);return;}
    call.local=stream;
    final tracks=stream.getVideoTracks();
    if (tracks.length!=1 || stream.getAudioTracks().isNotEmpty || stopped.contains(tracks.first.id)) {
      throw const Failure(Problem.unavailable,'未能取得有效的单路画面');
    }
    tracks.first.onEnded=() { if (_owns(call)) unawaited(stop()); };
  }

  void _observe(_MirrorCall call,rtc.RTCDataChannel channel) {
    if (!_owns(call) || call.presence!=null || channel.label!='purelive-presence') {
      channel.close().ignore();return;
    }
    call.presence=channel;
    channel.onMessage=(packet) {
      if (!_owns(call) || packet.isBinary) return;
      if (packet.text=='ping' || packet.text=='pong') _touch(call);
      if (packet.text=='ping') channel.send(rtc.RTCDataChannelMessage('pong')).ignore();
    };
    channel.onDataChannelState=(state) {
      if (_owns(call) && state==rtc.RTCDataChannelState.RTCDataChannelClosed) unawaited(stop());
    };
  }

  Future<rtc.RTCPeerConnection> _connect(_MirrorCall call) async {
    _guard(call);
    if (!call.sending) {
      call.suspension=host.remoteControls.suspendForMirror?.call();
      await call.suspension;
      _guard(call);
      final renderer=rtc.RTCVideoRenderer();
      try {
        await renderer.initialize();
        _guard(call);
      } catch (_) {
        await renderer.dispose();
        rethrow;
      }
      call.renderer=renderer;
      this._showVideo(call);
      renderer.onFirstFrameRendered=() {
        if (!_owns(call)) return;
        call.painted=true;
        _refresh();
      };
      _refresh();
    }
    final peer=await rtc.createPeerConnection({'iceServers':<Map<String,dynamic>>[],'sdpSemantics':'unified-plan'});
    if (!_owns(call)) {await peer.close();await peer.dispose();_guard(call);}
    call.peer=peer;
    peer.onConnectionState=(state) {
      if (!_owns(call)) return;
      if (state==rtc.RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state==rtc.RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        unawaited(stop(reason:'镜像连接已结束'));
      }
    };
    if (call.sending) {
      final local=call.local!;
      await peer.addTrack(local.getVideoTracks().single,local);
      _guard(call);
      _observe(call,await peer.createDataChannel('purelive-presence',rtc.RTCDataChannelInit()));
    } else {
      peer.onDataChannel=(channel)=>_observe(call,channel);
      peer.onTrack=(event) {
        if (!_owns(call)) return;
        final trackId=event.track.id;
        if (event.track.kind!='video' || trackId==null || trackId.isEmpty ||
            event.streams.length!=1 || call.incoming!=null ||
            event.streams.single.getAudioTracks().isNotEmpty ||
            event.streams.single.getVideoTracks().length!=1 ||
            event.streams.single.getVideoTracks().single.id!=trackId) {
          unawaited(stop(reason:'接收端只支持单路视频'));return;
        }
        call.track=event.track;
        call.incoming=event.streams.single;
        event.track.onEnded=() {if (_owns(call)) unawaited(stop());};
        // The binding defaults to "0", which the desktop renderer treats
        // as a literal track ID. Bind the exact track validated above.
        call.renderer!.setSrcObject(stream:call.incoming,trackId:trackId).catchError((Object _) {
          if (_owns(call)) unawaited(stop(reason:'镜像画面加载失败'));
        }).ignore();
      };
    }
    _guard(call);
    return peer;
  }

  Future<Json> _describe(_MirrorCall call,rtc.RTCPeerConnection peer,bool offer) async {
    _guard(call);
    final complete=Completer<void>();
    void gathered(rtc.RTCIceGatheringState? state) {
      if (!complete.isCompleted && state==rtc.RTCIceGatheringState.RTCIceGatheringStateComplete) complete.complete();
    }
    peer.onIceGatheringState=gathered;
    // The plugin defaults to offering both audio and video. A sender has
    // already added its single display track and never needs a return track.
    final options=<String,dynamic>{
      'mandatory':{'OfferToReceiveAudio':false,'OfferToReceiveVideo':!offer},
      'optional':<dynamic>[],
    };
    final local=offer?await peer.createOffer(options):await peer.createAnswer(options);
    _guard(call);
    await peer.setLocalDescription(local);
    gathered(await peer.getIceGatheringState());
    await complete.future.timeout(const Duration(seconds:9));
    _guard(call);
    final description=await peer.getLocalDescription();
    _guard(call);
    if (description?.sdp==null) throw const FormatException();
    final packet=<String,Object?>{
      'type':description!.type,'sdp':description.sdp,if (call.id!=null) 'id':call.id,
    };
    _video(packet,offer?'offer':'answer');
    return packet;
  }

  String _readId(Json data) {
    final id=data['id'];
    if (id is! String || !RegExp(r'^[a-zA-Z0-9_-]{16,64}$').hasMatch(id)) throw const FormatException();
    return id;
  }

  rtc.RTCSessionDescription _video(Json payload,String kind) {
    final value=payload['sdp'];
    if (payload['type']!=kind || value is! String || value.length>30000 ||
        !value.startsWith('v=0') || value.contains('\x00') ||
        RegExp(r'^m=video ',multiLine:true).allMatches(value).length!=1 ||
        RegExp(r'^m=(?!video |application )',multiLine:true).hasMatch(value)) throw const FormatException();
    return rtc.RTCSessionDescription(value,kind);
  }

  @override
  Future<Json> exchange(MirrorPeer peer,String operation,Json data) async {
    final call=current;
    if (call==null || !identical(call.device,peer) ||
        (operation!='stop' && !_foreground)) {
      throw const FormatException();
    }
    if (operation=='stop' || operation=='answer') {
      if (_readId(data)!=call.id) throw const FormatException();
      if (operation=='stop') {await stop();return {};}
      if (!call.sending || !call.negotiating || call.peer==null) throw const FormatException();
      call.negotiating=false;
      try {
        await call.peer!.setRemoteDescription(_video(data,'answer'));
        _guard(call);
        return {};
      } catch (_) {
        if (_owns(call)) await stop(reason:'接收设备未能连接');
        rethrow;
      }
    }
    if (!call.armed || operation!=(call.sending?'view':'push')) throw const FormatException();
    call.armed=false;
    call.negotiating=true;
    call.watch.reset();
    final random=math.Random.secure();
    call.id=base64Url.encode(List.generate(18,(_)=>random.nextInt(256)));
    _refresh();
    try {
      final remote=call.sending?null:_video(data,'offer');
      final connection=await _connect(call);
      if (remote!=null) await connection.setRemoteDescription(remote);
      return await _describe(call,connection,call.sending);
    } catch (_) {
      if (_owns(call)) await stop(reason:'镜像协商未完成');
      rethrow;
    }
  }

  Future<void> _release(rtc.MediaStream stream) async {
    for (final track in stream.getTracks()) {
      try {await track.stop();} catch (_) {}
    }
    try {await stream.dispose();} catch (_) {}
  }

  Future<void> stop({String reason=''}) async {
    final call=current;
    if (call==null) return;
    closing=true;
    current=null;
    call.timer?.cancel();
    // Signal the encoder before removing the view. It may still be draining
    // its final frame when the peer sends a concurrent stop event.
    final saving=call.movie?.stop();
    final route=call.route;
    if (!_disposed && route!=null && route.isActive && call.navigator.mounted) {
      call.navigator.removeRoute(route);
    }
    status=reason;
    _refresh();
    Future<void> attempt(Future<void> Function() operation) async {
      try {await operation().timeout(const Duration(seconds:4));} catch (_) {}
    }
    try {
      if (call.client!=null && call.id!=null) {
        call.client!.mirror('stop',{'id':call.id}).ignore();
      }
      if (saving!=null) {
        try {await saving.timeout(const Duration(seconds:20));}
        on TimeoutException {status='镜像已断开，录像仍在收尾，请稍后查看录制中心';}
        catch (_) {status='镜像已结束，录制文件未保存';}
      }
      if (call.revoked!=null) await attempt(call.revoked!.cancel);
      if (call.local!=null) {
        for (final track in call.local!.getVideoTracks()) {try {track.enabled=false;} catch (_) {}}
        await attempt(()=>_release(call.local!));
      }
      if (Platform.isAndroid && call.sending) {
        await attempt(()=>_native.invokeMethod<void>('stop',call.serial));
      }
      if (call.presence!=null) await attempt(call.presence!.close);
      if (call.peer!=null) {
        await attempt(call.peer!.close);
        await attempt(call.peer!.dispose);
      }
      if (call.renderer!=null) await attempt(call.renderer!.dispose);
      if (call.incoming!=null) await attempt(()=>_release(call.incoming!));
      if (call.detached && call.client!=null) await attempt(call.client!.close);
      if (!_disposed && call.suspension!=null) {
        // Closing during pause must not detach its eventual return callback.
        await attempt(() async {
          final resume=await call.suspension;
          if (!_disposed && current==null) await resume?.call();
        });
      }
    } finally {
      closing=false;
      _refresh();
    }
  }

  @override
  void dispose() {
    _disposed=true;
    _life.dispose();
    unawaited(_windowModes?.cancel());
    host.mediaRemote.mirror=null;
    if (Platform.isAndroid || Platform.isIOS) _movieChannel.setMethodCallHandler(null);
    if (Platform.isAndroid) _native.setMethodCallHandler(null);
    unawaited(stop());
    super.dispose();
  }
}
