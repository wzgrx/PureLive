part of 'main.dart';

/// Only the already approved incoming video is eligible. No microphone,
/// navigation overlay, other app surface or local playback is a source.
extension _MirrorFiles on _ScreenLink {
  bool _canSave(_MirrorCall call) =>
      _owns(call) && !call.sending && call.painted && call.track!=null &&
      call.incoming!=null && call.incoming!.getAudioTracks().isEmpty &&
      call.incoming!.getVideoTracks().length==1 &&
      call.incoming!.getVideoTracks().single.id==call.track!.id &&
      _foreground;

  Future<void> snapshot(_MirrorCall call) async {
    if (!_canSave(call) || call.takingPicture) return;
    call.takingPicture=true;
    call.note='正在截取镜像画面';
    _refresh();
    try {
      final bytes=await _readMirrorPng(call);
      if (!_canSave(call)) return;
      call.note=await host.savePicture(bytes,preferGallery:Platform.isAndroid)?'镜像截图已保存':'已取消保存截图';
    } catch (_) {
      call.note='截图失败，请等待画面稳定后重试';
    } finally {
      call.takingPicture=false;
      if (_owns(call)) _refresh();
    }
  }

  Future<Uint8List> _readMirrorPng(_MirrorCall call) async {
    final renderer=call.renderer;
    if (Platform.isWindows && renderer!=null && _canSave(call) &&
        identical(renderer.srcObject,call.incoming)) {
      // The Windows plugin uses fopen with a narrow path. Avoid that path
      // and the platform-thread wait for another frame on a static screen.
      final rotation=renderer.value.rotation;
      final swap=rotation==90 || rotation==270;
      final width=swap?renderer.videoHeight:renderer.videoWidth;
      final height=swap?renderer.videoWidth:renderer.videoHeight;
      if (width>0 && height>0 && width*height<=16777216) {
        try {
          return await _mirrorPixels(renderer,width,height,png:true);
        } on Exception {
          // Retain native capture for backends without texture readback.
          if (!_canSave(call)) rethrow;
        }
      }
    }
    final temp=await getTemporaryDirectory();
    final work=await temp.createTemp('purelive-mirror-');
    final image=File.fromUri(work.uri.resolve('frame.png'));
    try {
      final track=call.track;
      if (!_canSave(call) || track?.id==null) throw const FormatException();
      // The default plugin filename is shared by all desktop windows. Request
      // our own temporary file via the pinned plugin's captureFrame channel.
      await rtc.WebRTC.invokeMethod<void,dynamic>('captureFrame',{
        'trackId':track!.id,'peerConnectionId':call.incoming!.ownerTag,
        'path':image.path,
      }).timeout(const Duration(seconds:8));
      if (!_canSave(call) || await image.length()>67108864) throw const FormatException();
      final bytes=await image.readAsBytes();
      if (bytes.length<16) throw const FormatException();
      if (ByteData.sublistView(bytes).getUint32(0)==0x89504e47) return bytes;
      // Android's video sink writes JPEG even when the requested name is PNG.
      // Normalize the actual format before sending it to the shared PNG saver.
      if (bytes[0]!=0xff || bytes[1]!=0xd8) throw const FormatException();
      final codec=await ui.instantiateImageCodec(bytes);
      try {
        final frame=await codec.getNextFrame();
        try {
          final pixels=await frame.image.toByteData(format:ui.ImageByteFormat.png);
          if (pixels==null) throw const FormatException();
          return Uint8List.sublistView(pixels);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      try { if (await image.exists()) await image.delete(); } on FileSystemException {}
      try { await work.delete(); } on FileSystemException {}
    }
  }

  Future<void> toggleMovie(_MirrorCall call) async {
    final previous=call.movie;
    if (previous!=null) {
      await previous.stop();
      return;
    }
    if (!_canSave(call)) return;
    final movie=_MirrorMovie(this,call);
    call.movie=movie;
    call.note='';
    _refresh();
    await movie.done;
  }
}

final class _MirrorMovie {
  _MirrorMovie(this.link,this.call);
  final _ScreenLink link;
  final _MirrorCall call;
  final _end=Completer<void>();
  final elapsed=Stopwatch();
  static const _maxBytes=128*1024*1024;
  static const _maxDuration=Duration(minutes:10);
  late final Future<void> done=_run();
  bool get stopping=>_end.isCompleted;
  bool get _live=>!stopping && link._canSave(call);
  String get duration {
    final time=elapsed.elapsed;
    return time.inMinutes.toString().padLeft(2,'0')+':'+
        time.inSeconds.remainder(60).toString().padLeft(2,'0');
  }
  String label(BuildContext context)=>ClientWords.of(context,stopping?'正在保存镜像录像':
      !elapsed.isRunning?'正在开始镜像录像':'无声录像 · {time}',args:{'time':duration});
  Timer? _timer;
  String? _nativeOwner;
  bool _measuring=false;
  bool _atLimit=false;

  Future<void> stop() {
    if (!stopping) {
      _end.complete();
      _timer?.cancel();
      elapsed.stop();
      if (link._owns(call)) link._refresh();
    }
    return done;
  }

  void _watch(File file) {
    if (stopping) return;
    elapsed.start();
    link._refresh();
    _timer=Timer.periodic(const Duration(seconds:1),(_) async {
      if (stopping) return;
      if (!link._owns(call) || elapsed.elapsed>=_maxDuration) {
        _atLimit=elapsed.elapsed>=_maxDuration;
        unawaited(stop());
        return;
      }
      link._refresh();
      if (_measuring) return;
      _measuring=true;
      try {
        if (await file.exists() && await file.length()>=_maxBytes && !stopping) {
          _atLimit=true;
          unawaited(stop());
        }
      } on FileSystemException {
        // Finalization independently checks the actual output file.
      } finally {
        _measuring=false;
      }
    });
  }

  Future<void> _run() async {
    MirrorClip? clip;
    var message='已取消镜像录像';
    try {
      if (!_live) return;
      final recorder=link.host.recorder;
      final archive=recorder.archive;
      if (!recorder.owner || archive is! DiskArchive) {
        throw const Failure(Problem.unsupported,'请在主窗口使用镜像录像');
      }
      if (!recorder.trackMirror(this,stop)) {
        throw const Failure(Problem.unavailable,'请等待上一段录像保存完成');
      }
      clip=await archive.createMirrorClip();
      if (!_live) return;
      var end=MirrorCaptureEnd.stopped;
      if (Platform.isAndroid || Platform.isIOS) {
        await _mobile(clip);
      } else {
        end=await _desktop(clip);
      }
      await clip.finish(keep:true);
      clip=null;
      message=end==MirrorCaptureEnd.sourceLost?'镜像录像中断，原片已保留在录制中心':
          _atLimit?'达到录像上限，已保存至录制中心':'镜像录像已保存至录制中心';
      if (!await recorder.refreshFiles()) {
        message='已保存镜像录像，请在录制中心刷新文件列表';
      }
    } on Failure catch (problem) {
      message=problem.description;
    } on ProcessException {
      message='桌面镜像录像需要本机 FFmpeg，也可在浏览器接收时录像';
    } catch (_) {
      message='镜像录像未保存，请检查设备支持和可用空间';
    } finally {
      _timer?.cancel();
      elapsed.stop();
      try {
        // A missing start acknowledgement does not mean the encoder wrote
        // nothing. Only clean up an empty take, including on a failed start.
        if (clip!=null && await clip.interrupt()) {
          message='镜像录像中断，原片已保留在录制中心';
          await link.host.recorder.refreshFiles();
        }
      } finally {
        link.host.recorder.releaseMirror(this);
      }
      if (identical(call.movie,this)) {
        call.movie=null;
        if (link._owns(call)) {
          call.note=message;
          link._refresh();
        } else if (!link._disposed && link.current==null) {
          link.status=link.status.isEmpty?message:link.status+' · '+message;
          link._refresh();
        }
      }
    }
  }

  Future<void> _mobile(MirrorClip clip) async {
    const channel=_ScreenLink._movieChannel;
    final file=clip.pending;
    final owner=clip.id;
    _nativeOwner=owner;
    Future<void> finish()=>channel.invokeMethod<void>('stop',{'owner':owner});
    final size=Platform.isAndroid?_canvas(call.renderer!,maxEdge:8192):null;
    final pending=channel.invokeMethod<void>('start',{
      'path':file.path,'owner':owner,'peer':call.incoming!.ownerTag,'track':call.track!.id,
      if (size!=null) ...{
        'width':size.$1,'height':size.$2,'library':link.host._recordingLibrary(file),
      },
    });
    // The channel delivers commands in order. Stop this owner even if the
    // start reply is delayed. A late reply must never delete or stop a take.
    final ready=await Future.any<bool>([
      pending.then((_)=>true),
      _end.future.then((_)=>false),
    ]).timeout(const Duration(seconds:6),onTimeout:()=>false);
    if (!ready || !link._owns(call)) unawaited(stop());
    if (!stopping) _watch(file);
    await _end.future;
    // ScreenLink bounds the wait for the view separately. Keep the file
    // reserved until the native writer actually closes its descriptor.
    await finish();
  }

  // Fix the canvas for the entire file. Both renderers fit each incoming
  // frame inside it, including after a rotation or a source size change.
  (int,int) _canvas(rtc.RTCVideoRenderer renderer,{int maxEdge=1280}) {
    final ratio=renderer.value.aspectRatio;
    if (!ratio.isFinite || ratio<=0 || renderer.textureId==null ||
        renderer.videoWidth<2 || renderer.videoHeight<2) {
      throw const Failure(Problem.unavailable,'画面尚未就绪，请稍后重试');
    }
    final longest=math.max(renderer.videoWidth,renderer.videoHeight).clamp(2,maxEdge).toInt();
    int even(double v)=>math.max(2,(v/2).round()*2);
    final width=even(ratio>=1?longest.toDouble():longest*ratio);
    final height=even(ratio>=1?longest/ratio:longest.toDouble());
    return (width,height);
  }

  // The desktop plug-in provides texture rendering and snapshots but no
  // recorder. Composite only the incoming texture. An even canvas keeps phone
  // rotations inside one playable clip. Back pressure limits us to one frame.
  Future<MirrorCaptureEnd> _desktop(MirrorClip clip) async {
    final renderer=call.renderer!;
    final (width,height)=_canvas(renderer);
    return clip.encodeDesktop(
      width:width,height:height,
      active:()=>!stopping && link._owns(call),
      // A lost sender can leave a fully readable last texture for the
      // entire reconnection grace period. A static but responsive peer
      // still needs a recording that spans the full elapsed time.
      peerPulse:()=>call.watch.elapsed-call.seen <=
          _ScreenLink._heartbeat+const Duration(milliseconds:500)?call.seen:null,
      readFrame:()=>_mirrorPixels(renderer,width,height),
      onStarted:()=>_watch(clip.pending),
    );
  }
}

// Capture the remote texture alone, never the Flutter view or desktop.
Future<Uint8List> _mirrorPixels(rtc.RTCVideoRenderer renderer,int width,int height,{bool png=false}) async {
  final id=renderer.textureId;
  final aspect=renderer.value.aspectRatio;
  if (id==null || !aspect.isFinite || aspect<=0) throw const FormatException();
  final w=math.min(width.toDouble(),height*aspect);
  final h=w/aspect;
  final builder=ui.SceneBuilder();
  final root=builder.pushOffset(0,0);
  builder.addTexture(id,width:w,height:h,offset:ui.Offset((width-w)/2,(height-h)/2));
  builder.pop();
  final scene=builder.build();
  try {
    final request=scene.toImage(width,height);
    final ui.Image pixels;
    try {
      pixels=await request.timeout(const Duration(seconds:4));
    } on TimeoutException {
      request.then((image)=>image.dispose()).ignore();
      rethrow;
    }
    try {
      final data=await pixels.toByteData(format:ui.ImageByteFormat.rawRgba);
      if (data==null || data.lengthInBytes!=width*height*4 ||
          data.getUint8(((height~/2)*width+(width~/2))*4+3)==0) {
        throw const Failure(Problem.unavailable,'桌面渲染器未提供镜像像素，请在浏览器接收时录像');
      }
      if (!png) return Uint8List.sublistView(data);
      final encoded=await pixels.toByteData(format:ui.ImageByteFormat.png);
      if (encoded==null || encoded.lengthInBytes>67108864) throw const FormatException();
      return Uint8List.sublistView(encoded);
    } finally {
      pixels.dispose();
    }
  } finally {
    scene.dispose();
    root.dispose();
  }
}
