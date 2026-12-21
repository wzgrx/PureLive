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

final class MirrorClip {
  MirrorClip._(this._archive,this._id,this._metadata,this._tag,this.pending);
  final DiskArchive _archive;
  final String _metadata,_id;
  String get id=>_id;
  final File _tag,pending;
  bool _finished=false;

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
