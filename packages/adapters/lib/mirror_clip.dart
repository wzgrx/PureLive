part of 'recordings.dart';

/// A received screen has no upstream URL and must never become a scheduled
/// recording. Stage it beside the final file so publication is one rename.
extension MirrorArchive on DiskArchive {
  Future<MirrorClip> createMirrorClip() async {
    final key=allocateKey();
    final room=Room(RoomId('direct','mirror-'+key),name:'屏幕镜像',title:'屏幕镜像');
    _active.add(key);
    try {
      await _folders.allocate(key,room);
      final output=_path(key+'.mp4');
      final tag=_side(key,'json');
      final staging=_path(key+'.mp4.part');
      for (final f in [output,tag,staging]) {
        if (await FileSystemEntity.type(f.path,followLinks:false)!=FileSystemEntityType.notFound) {
          throw const Failure(Problem.unavailable,'镜像文件名已被占用，请重试');
        }
      }
      // Register the take before opening the encoder. After an abrupt exit
      // the normal archive scanner can identify even an unsealed recording.
      final metadata=jsonEncode({'archive':'astra-1','id':key,
          'key':room.id.key,'host':room.name});
      await tag.create(exclusive:true);
      try {
        await tag.writeAsString(metadata,flush:true);
      } catch (_) {
        await MirrorClip._discard(tag);
        rethrow;
      }
      return MirrorClip._(this,key,metadata,tag,staging);
    } catch (_) {
      _active.remove(key);
      rethrow;
    }
  }
}

enum MirrorCaptureEnd { stopped, sourceLost }

final class MirrorClip {
  MirrorClip._(this._archive,this._id,this._metadata,this._tag,this.pending);
  final DiskArchive _archive;
  final String _metadata,_id;
  String get id=>_id;
  final File _tag,pending;
  bool _finished=false;

  // Compare between heartbeat confirmations. Texture readbacks are normally
  // aligned RGBA. Keep byte comparisons valid for offset buffer views too.
  static bool _samePixels(Uint8List a, Uint8List b) {
    if (a.length!=b.length) return false;
    final aligned=((a.offsetInBytes|b.offsetInBytes|a.length)&3)==0;
    final List<int> left=aligned?Uint32List.sublistView(a):a;
    final List<int> right=aligned?Uint32List.sublistView(b):b;
    for (var i=0;i<left.length;i++) {
      if (left[i]!=right[i]) return false;
    }
    return true;
  }

  /// Encode only the approved remote texture. Read the first frame before
  /// opening a file so cancellation cannot leave an empty MP4 header behind.
  Future<MirrorCaptureEnd> encodeDesktop({
    required int width,
    required int height,
    required bool Function() active,
    // Last confirmed heartbeat, or null while the peer is unresponsive.
    Duration? Function()? peerPulse,
    required Future<Uint8List> Function() readFrame,
    required void Function() onStarted,
  }) async {
    if (_finished || !active()) throw const Failure(Problem.cancelled,'已取消镜像录像');
    Future<Uint8List> frame() async {
      final data=await readFrame();
      if (data.length!=width*height*4) throw const FormatException('Invalid RGBA frame');
      return data;
    }
    var data=await frame();
    Uint8List? written;
    Duration? confirmed;
    var held=false;
    if (_finished || !active()) throw const Failure(Problem.cancelled,'已取消镜像录像');
    final output=await Process.start('ffmpeg',[
      '-hide_banner','-loglevel','error','-nostdin','-n',
      '-f','rawvideo','-pixel_format','rgba','-video_size',width.toString()+'x'+height.toString(),
      '-framerate','12','-use_wallclock_as_timestamps','1','-i','pipe:0',
      '-an','-c:v','libx264','-preset','veryfast','-pix_fmt','yuv420p',
      '-threads','2','-movflags','+faststart','-f','mp4',pending.absolute.path,
    ]);
    output.stdout.drain<void>().ignore();
    output.stderr.drain<void>().ignore();
    Future<void> writeFrame() async {
      output.stdin.add(data);
      await output.stdin.flush().timeout(const Duration(seconds:3));
    }
    var exited=false;
    final finished=output.exitCode.whenComplete(() {exited=true;});
    final clock=Stopwatch();
    var end=MirrorCaptureEnd.stopped;
    try {
      onStarted();
      clock.start();
      while (!exited) {
        // Only advance a still picture with evidence that the peer is alive.
        // Changed pixels always pass. FFmpeg uses wall time, so the next
        // confirmed frame fills the gap without buffering duplicate images.
        final pulse=peerPulse?.call();
        held=peerPulse!=null && written!=null && (pulse==null || pulse==confirmed) &&
            _samePixels(data,written);
        if (!held) {
          await writeFrame();
          written=data;
          confirmed=pulse;
        }
        final wait=83333-clock.elapsedMicroseconds;
        if (wait>0 && active()) {
          await Future<void>.delayed(Duration(microseconds:wait));
        }
        if (exited || !active()) break;
        clock.reset();
        try {
          data=await frame();
        } catch (_) {
          // A disappearing texture is an input EOF. Killing FFmpeg here
          // loses buffered frames and the MP4 index, even after a long take.
          if (active()) end=MirrorCaptureEnd.sourceLost;
          break;
        }
        if (!active()) break;
      }
      // A manual stop can fall between pulses on a healthy static screen.
      // Never extend the clip to the timeout when the sender vanished.
      if (held && !exited && end==MirrorCaptureEnd.stopped && peerPulse?.call()!=null) {
        await writeFrame();
      }
      await output.stdin.close().timeout(const Duration(seconds:4));
      final result=await finished.timeout(const Duration(seconds:10));
      if (result!=0) {
        throw const Failure(Problem.unavailable,'未能写入视频，请确认 FFmpeg 支持 H.264 编码');
      }
      return end;
    } finally {
      if (!exited) {
        output.kill();
        try {await finished.timeout(const Duration(seconds:2));}
        on TimeoutException {output.kill(ProcessSignal.sigkill);}
      }
    }
  }

  static Future<void> _discard(File file) async {
    try {
      if (await FileSystemEntity.type(file.path,followLinks:false)==FileSystemEntityType.file) {
        await file.delete();
      }
    } on FileSystemException {
      // A removed storage device cannot be cleaned up until it is remounted.
    }
  }

  Future<bool> _ownsTag() async =>
      await FileSystemEntity.type(_tag.path,followLinks:false)==FileSystemEntityType.file &&
      await _tag.length()<=32768 && await _tag.readAsString()==_metadata;

  // Only explicit cancellation may discard non-empty data. A failed encoder
  // can leave useful frames even when it never wrote the final MP4 index.
  Future<bool> interrupt() async {
    if (!_finished) {
      _finished=true;
      try {
        await _cleanEmpty();
      } finally {
        _archive._active.remove(_id);
      }
    }
    try {
      return await FileSystemEntity.type(pending.path,followLinks:false)==FileSystemEntityType.file &&
          await pending.length()>0 && await _ownsTag();
    } on FileSystemException {return false;}
    on FormatException {return false;}
  }

  Future<void> _cleanEmpty({bool discard=false}) async {
    try {
      if (!await _ownsTag()) return;
      final type=await FileSystemEntity.type(pending.path,followLinks:false);
      if (type==FileSystemEntityType.file && (discard || await pending.length()==0)) {
        await _discard(pending);
      }
      if (await FileSystemEntity.type(pending.path,followLinks:false)==FileSystemEntityType.notFound &&
          await FileSystemEntity.type(_archive._path(_id+'.mp4').path,followLinks:false)==FileSystemEntityType.notFound) {
        await _discard(_tag);
      }
    } on FileSystemException {
      // An unavailable volume is not proof that a recording is empty.
    } on FormatException {
      // Do not remove metadata replaced outside the recorder.
    }
  }

  Future<void> finish({required bool keep}) async {
    if (_finished) return;
    _finished=true;
    try {
      if (!keep) return await _cleanEmpty(discard:true);
      if (!await _ownsTag() ||
          await FileSystemEntity.type(pending.path,followLinks:false)!=FileSystemEntityType.file) {
        throw const Failure(Problem.unavailable,'镜像录像没有完整的视频数据，请稍后重试');
      }
      final length=await pending.length();
      if (!await DiskArchive._looksPlayable(pending,tracks:_movieVideo)) {
        throw const Failure(Problem.unavailable,'镜像录像没有完整的视频数据，请稍后重试');
      }
      await _archive._publishCapture(pending,_id+'.mp4',length,paired:false);
    } catch (_) {
      await _cleanEmpty();
      rethrow;
    } finally {
      _archive._active.remove(_id);
    }
  }
}
