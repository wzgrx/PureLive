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
      final staging=File(_under(output.parent,'.mirror-'+key+'.mp4'));
      for (final f in [output,tag,staging]) {
        if (await FileSystemEntity.type(f.path,followLinks:false)!=FileSystemEntityType.notFound) {
          throw const Failure(Problem.unavailable,'镜像文件名已被占用，请重试');
        }
      }
      return MirrorClip._(this,key,room,output,tag,staging);
    } catch (_) {
      _active.remove(key);
      rethrow;
    }
  }
}

final class MirrorClip {
  MirrorClip._(this._archive,this._id,this._room,this._output,this._tag,this.pending);
  final DiskArchive _archive;
  final Room _room;
  final String _id;
  String get id=>_id;
  final File _output,_tag,pending;
  bool _finished=false;

  Future<void> _discard(File file) async {
    try {
      if (await FileSystemEntity.type(file.path,followLinks:false)==FileSystemEntityType.file) {
        await file.delete();
      }
    } on FileSystemException {
      // A removed storage device cannot be cleaned up until it is remounted.
    }
  }

  Future<void> finish({required bool keep}) async {
    if (_finished) return;
    _finished=true;
    var published=false,created=false;
    try {
      if (!keep) return;
      if (!await DiskArchive._looksPlayable(pending)) {
        throw const Failure(Problem.unavailable,'镜像录像没有完整的视频数据，请稍后重试');
      }
      await _tag.create(exclusive:true);
      created=true;
      await _tag.writeAsString(jsonEncode({'archive':'astra-1','id':_id,
          'key':_room.id.key,'host':_room.name}),flush:true);
      if (await FileSystemEntity.type(_output.path,followLinks:false)!=FileSystemEntityType.notFound) {
        throw const Failure(Problem.unavailable,'已有同名录像，未覆盖原文件');
      }
      await pending.rename(_output.path);
      published=true;
    } finally {
      if (!published) {
        if (created) await _discard(_tag);
        await _discard(pending);
      }
      _archive._active.remove(_id);
    }
  }
}
