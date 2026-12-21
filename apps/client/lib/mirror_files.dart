part of 'main.dart';

/// Only the already approved incoming video is eligible. No microphone,
/// navigation overlay, other app surface or local playback is a source.
extension _MirrorFiles on _ScreenLink {
  bool _canSave(_MirrorCall call) =>
      _owns(call) && !call.sending && call.painted && call.track!=null &&
      call.incoming!=null && call.incoming!.getAudioTracks().isEmpty &&
      call.incoming!.getVideoTracks().length==1 &&
      call.incoming!.getVideoTracks().single.id==call.track!.id &&
      WidgetsBinding.instance.lifecycleState==AppLifecycleState.resumed;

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
  bool _writerStarted=false;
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
    _writerStarted=true;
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
      if (Platform.isAndroid || Platform.isIOS) {
        await _mobile(clip);
      } else {
        await _desktop(clip.pending);
      }
      await clip.finish(keep:true);
      clip=null;
      message=_atLimit?'达到录像上限，已保存至录制中心':'镜像录像已保存至录制中心';
      try {await recorder.refresh();} catch (_) {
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
        if (clip!=null) {
          if (!_writerStarted) {
            await clip.finish(keep:false);
          } else if (await clip.interrupt()) {
            message='镜像录像中断，原片已保留在录制中心';
            await link.host.recorder.refresh();
          }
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
    final android=Platform.isAndroid ? rtc.MediaRecorder() : null;
    const apple=MethodChannel('astra/mirror_movie');
    final file=clip.pending;
    final owner=clip.id;
    Future<void> finish() async {
      if (android!=null) {
        await android.stop();
      } else {
        await apple.invokeMethod<void>('stop',{'owner':owner});
      }
    }
    final pending=android!=null
        ? android.start(file.path,videoTrack:call.track!)
        : apple.invokeMethod<void>('start',{
            'path':file.path,'owner':owner,'peer':call.incoming!.ownerTag,'track':call.track!.id,
          });
    try {
      await pending.timeout(const Duration(seconds:6));
    } on TimeoutException {
      // A late native start still owns a recorder; never leave it running.
      pending.then((_) async {
        try {await finish();} catch (_) {}
        try {await file.delete();} on FileSystemException {}
      }).ignore();
      rethrow;
    }
    _watch(file);
    if (!link._owns(call) && !stopping) _end.complete();
    await _end.future;
    await finish().timeout(const Duration(seconds:12));
  }

  // The desktop plug-in provides texture rendering and snapshots but no
  // recorder. Composite only the incoming texture. An even canvas keeps phone
  // rotations inside one playable clip. Back pressure limits us to one frame.
  Future<void> _desktop(File file) async {
    final renderer=call.renderer!;
    final ratio=renderer.value.aspectRatio;
    if (!ratio.isFinite || ratio<=0 || renderer.textureId==null ||
        renderer.videoWidth<2 || renderer.videoHeight<2) {
      throw const Failure(Problem.unavailable,'画面尚未就绪，请稍后重试');
    }
    final longest=math.max(renderer.videoWidth,renderer.videoHeight).clamp(2,1280).toInt();
    int even(double v)=>math.max(2,(v/2).round()*2);
    final width=even(ratio>=1?longest.toDouble():longest*ratio);
    final height=even(ratio>=1?longest/ratio:longest.toDouble());
    final output=await Process.start('ffmpeg',[
      '-hide_banner','-loglevel','error','-nostdin','-n',
      '-f','rawvideo','-pixel_format','rgba','-video_size',width.toString()+'x'+height.toString(),
      '-framerate','12','-use_wallclock_as_timestamps','1','-i','pipe:0',
      '-an','-c:v','libx264','-preset','veryfast','-pix_fmt','yuv420p',
      '-threads','2','-movflags','+faststart','-f','mp4',file.absolute.path,
    ]);
    output.stdout.drain<void>().ignore();
    output.stderr.drain<void>().ignore();
    var exited=false;
    final finished=output.exitCode.whenComplete(() {exited=true;});
    var frames=0;
    try {
      _watch(file);
      while (!stopping && !exited && link._owns(call)) {
        final started=elapsed.elapsedMicroseconds;
        final data=await _pixels(renderer,width,height);
        if (stopping || exited || !link._owns(call)) break;
        output.stdin.add(data);
        await output.stdin.flush().timeout(const Duration(seconds:3));
        frames++;
        final wait=83333-(elapsed.elapsedMicroseconds-started);
        if (wait>0) {
          await Future<void>.delayed(Duration(microseconds:wait));
        }
      }
      await output.stdin.close().timeout(const Duration(seconds:4));
      final result=await finished.timeout(const Duration(seconds:10));
      if (result!=0 || frames<1) {
        throw const Failure(Problem.unavailable,'未能写入视频，请确认 FFmpeg 支持 H.264 编码');
      }
    } finally {
      if (!exited) {
        output.kill();
        try {await finished.timeout(const Duration(seconds:2));}
        on TimeoutException {output.kill(ProcessSignal.sigkill);}
      }
    }
  }

  Future<Uint8List> _pixels(rtc.RTCVideoRenderer renderer,int width,int height) async {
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
        return Uint8List.sublistView(data);
      } finally {
        pixels.dispose();
      }
    } finally {
      scene.dispose();
      root.dispose();
    }
  }
}
